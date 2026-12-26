#!/usr/bin/env bash
set -euo pipefail

mv12star=false
changes="$(mktemp)"
trap 'rm -f -- "${changes}"' EXIT
git diff --no-renames --name-only -z "$1" "$2" > "${changes}"

while IFS= read -r -d '' path; do
  case "${path}" in
    zedeus/nitter|patches/*)
      continue ;;
    nitter-mv12star|patches-mv12star/*)
      mv12star=true ;;
    *)
      mv12star=true ;;
  esac
done < "${changes}"

forks=()
if [[ "${mv12star}" == true ]]; then forks+=('"mv12star"'); fi
IFS=,
printf 'forks=[%s]\n' "${forks[*]-}"
