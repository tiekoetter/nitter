#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
fixture="$(mktemp -d)"
trap 'rm -rf -- "${fixture}"' EXIT
cd "${fixture}"
git init -q
git config user.name "Build selection test"
git config user.email "test@example.invalid"
git config commit.gpgsign false
mkdir -p patches patches-mv12star
echo baseline > README
git add .
git commit -qm "Create fixture"
base="$(git rev-parse HEAD)"

check_selection() {
  local expected="$1"
  local actual
  actual="$("${root}/scripts/select-builds.sh" "${base}" HEAD)"
  if [[ "${actual}" != "forks=${expected}" ]]; then
    echo "Expected ${expected}, got ${actual}" >&2
    exit 1
  fi
  base="$(git rev-parse HEAD)"
}

check_selection '[]'
echo upstream > patches/example.patch
git add .
git commit -qm "Change upstream patches"
check_selection '["nitter"]'
echo fork > patches-mv12star/example.patch
git add .
git commit -qm "Change fork patches"
check_selection '["mv12star"]'
git mv patches/example.patch patches-mv12star/moved.patch
git commit -qm "Move patch between forks"
check_selection '["nitter","mv12star"]'
echo '{}' > build-tools.json
git add .
git commit -qm "Change shared toolchain manifest"
check_selection '["nitter","mv12star"]'
git update-index --add --cacheinfo "160000,$(git rev-parse HEAD),zedeus/nitter"
git commit -qm "Update upstream pointer"
check_selection '["nitter"]'
git update-index --add --cacheinfo "160000,$(git rev-parse HEAD),nitter-mv12star"
git commit -qm "Update fork pointer"
check_selection '["mv12star"]'

echo "Build selection tests passed."
