#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
manifest="${root}/build-tools.json"
digest_pattern='^sha256:[a-f0-9]{64}$'

if ! jq -e '
  (.go | test("^[0-9]+\\.[0-9]+\\.[0-9]+$")) and
  ([.buildx, .crane] | all(test("^v[0-9]+\\.[0-9]+\\.[0-9]+$"))) and
  (.images | keys == ["alpine", "buildkit", "mv12star", "nim", "redis"]) and
  (.images | all(
    (.image | test("^[a-z0-9][a-z0-9./_-]+$")) and
    (.mirror | test("^ghcr\\.io/[a-z0-9._-]+/[a-z0-9._-]+$")) and
    (.tag | test("^v?[0-9]+\\.[0-9]+\\.[0-9]+(-[a-zA-Z0-9._-]+)?$")) and
    (.digest | test("^sha256:[a-f0-9]{64}$"))
  ))
' "${manifest}" >/dev/null; then
  echo "Invalid build tool manifest: ${manifest}" >&2
  exit 1
fi

case "${1:-}" in
  config)
    jq -c . "${manifest}"
    ;;
  image)
    jq -er --arg name "${2:?Image name is required}" '
      .images[$name] // error("Unknown image: " + $name) |
      "\(.image):\(.tag)@\(.digest)"
    ' "${manifest}"
    ;;
  resolve)
    mode="${2:?Expected upstream or mirror}"
    if [[ "${mode}" != upstream && "${mode}" != mirror ]]; then
      echo "Unknown image resolution mode: ${mode}" >&2
      exit 1
    fi
    images='{}'
    while IFS=$'\t' read -r name image tag digest mirror; do
      source="${image}:${tag}@${digest}"
      platform_digest="$(crane digest --platform linux/amd64 "${source}")"
      if [[ ! "${platform_digest}" =~ ${digest_pattern} ]]; then
        echo "Invalid linux/amd64 digest for ${source}: ${platform_digest}" >&2
        exit 1
      fi
      destination="${image}:${tag}"
      if [[ "${mode}" == mirror ]]; then
        destination="${mirror}:${tag}"
        crane copy --platform linux/amd64 "${source}" "${destination}" >&2
        mirrored_digest="$(crane digest "${destination}")"
        if [[ "${mirrored_digest}" != "${platform_digest}" ]]; then
          echo "Mirror digest mismatch for ${destination}: expected ${platform_digest}, got ${mirrored_digest}" >&2
          exit 1
        fi
      fi
      images="$(jq -cn --argjson images "${images}" --arg name "${name}" \
        --arg image "${destination}@${platform_digest}" '$images + {($name): $image}')"
    done < <(jq -r '.images | to_entries[] | [.key, .value.image, .value.tag, .value.digest, .value.mirror] | @tsv' "${manifest}")
    printf '%s\n' "${images}"
    ;;
  *)
    echo "Usage: $0 config | image NAME | resolve upstream|mirror" >&2
    exit 1
    ;;
esac
