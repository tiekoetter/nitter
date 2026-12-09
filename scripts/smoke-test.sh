#!/usr/bin/env bash
set -euo pipefail

image="${1:?Application image is required}"
redis_image="${2:?Redis image is required}"
prefix="nitter-smoke-$$-${RANDOM}"
network="${prefix}-network"
redis="${prefix}-redis"
app="${prefix}-app"
fixture="$(mktemp -d)"
network_created=false

cleanup() {
  local status=$?
  for container in "${app}" "${redis}"; do
    if docker container inspect "${container}" >/dev/null 2>&1; then
      if [[ "${status}" != 0 ]]; then
        docker container inspect --format '{{json .State}}' "${container}" >&2
        docker logs "${container}" >&2
      fi
      docker rm -f "${container}" >/dev/null
    fi
  done
  if [[ "${network_created}" == true ]]; then docker network rm "${network}" >/dev/null; fi
  rm -f -- "${fixture}/nitter.conf" "${fixture}/sessions.jsonl" "${fixture}/about.html" \
    "${fixture}/home.html" "${fixture}/style.css" "${fixture}/favicon.png"
  rmdir "${fixture}"
  exit "${status}"
}
trap cleanup EXIT

docker network create "${network}" >/dev/null
network_created=true
docker run -d --platform linux/amd64 --name "${redis}" --network "${network}" \
  "${redis_image}" redis-server --save "" --appendonly no >/dev/null

ready=false
for ((attempt=0; attempt<30; attempt++)); do
  if [[ "$(docker exec "${redis}" redis-cli ping)" == PONG ]]; then
    ready=true
    break
  fi
  sleep 1
done
if [[ "${ready}" != true ]]; then
  echo "Redis did not become ready." >&2
  exit 1
fi

cat > "${fixture}/nitter.conf" <<EOF
[Server]
hostname = "localhost"
title = "Nitter smoke test"
address = "0.0.0.0"
port = 8080
https = false
[Cache]
redisHost = "${redis}"
redisConnections = 1
redisMaxConnections = 2
[Config]
hmacKey = "${prefix}-smoke-test-only"
enableSearch = false
enableProfiles = false
EOF
touch "${fixture}/sessions.jsonl"
chmod 644 "${fixture}/nitter.conf" "${fixture}/sessions.jsonl"
docker run -d --platform linux/amd64 --name "${app}" --network "${network}" \
  --publish 127.0.0.1::8080 \
  --mount "type=bind,src=${fixture}/nitter.conf,dst=/src/nitter.conf,readonly" \
  --mount "type=bind,src=${fixture}/sessions.jsonl,dst=/src/sessions.jsonl,readonly" \
  "${image}" >/dev/null
address="http://$(docker port "${app}" 8080/tcp)"
curl --fail --silent --show-error --retry 30 --retry-all-errors \
  --retry-delay 1 --retry-max-time 60 --max-time 3 \
  "${address}/about" > "${fixture}/about.html"
grep -q '<title>Nitter smoke test</title>' "${fixture}/about.html"
curl --fail --silent --show-error --max-time 10 "${address}/" > "${fixture}/home.html"
grep -q 'Search disabled' "${fixture}/home.html"
curl --fail --silent --show-error --max-time 10 "${address}/css/style.css" > "${fixture}/style.css"
test -s "${fixture}/style.css"
curl --fail --silent --show-error --max-time 10 "${address}/favicon-32x32.png" > "${fixture}/favicon.png"
test -s "${fixture}/favicon.png"
echo "Runtime smoke test passed."
