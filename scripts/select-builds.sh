#!/usr/bin/env bash
set -euo pipefail

nitter=false
mv12star=false
changes="$(mktemp)"
trap 'rm -f -- "${changes}"' EXIT
git diff --no-renames --name-only -z "$1" "$2" > "${changes}"

while IFS= read -r -d '' path; do
  case "${path}" in
    zedeus/nitter|patches/*)
      nitter=true ;;
    nitter-mv12star|patches-mv12star/*)
      mv12star=true ;;
    *)
      nitter=true
      mv12star=true ;;
  esac
done < "${changes}"

forks=()
if [[ "${nitter}" == true ]]; then forks+=('"nitter"'); fi
if [[ "${mv12star}" == true ]]; then forks+=('"mv12star"'); fi
IFS=,
printf 'forks=[%s]\n' "${forks[*]-}"
