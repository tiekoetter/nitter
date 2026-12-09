#!/usr/bin/env bash
set -euo pipefail

cd "$(git rev-parse --show-toplevel)"
source_dir="${1:-zedeus/nitter}"
patch_dir="${2:-patches}"
root="$PWD"

if [[ ! -d "${source_dir}/src" || ! -d "${patch_dir}" ]]; then
  echo "Source or patch directory is missing: ${source_dir}, ${patch_dir}" >&2
  exit 1
fi

shopt -s nullglob
patches=("${patch_dir}"/*.patch "${patch_dir}"/*.diff)
if [[ "${#patches[@]}" -eq 0 ]]; then
  echo "No patches to apply in ${patch_dir}."
  exit 0
fi

for patch in "${patches[@]}"; do
  echo "Applying ${patch}"
  patch_path="${root}/${patch}"
  if ! grep -q '^ ' "${patch}"; then
    git -C "${source_dir}" apply --unidiff-zero --check "${patch_path}"
    git -C "${source_dir}" apply --unidiff-zero "${patch_path}"
  elif git -C "${source_dir}" apply --check "${patch_path}" 2>/dev/null; then
    git -C "${source_dir}" apply "${patch_path}"
  elif git -C "${source_dir}" apply --3way --check "${patch_path}" 2>/dev/null; then
    git -C "${source_dir}" apply --3way "${patch_path}"
  else
    git -C "${source_dir}" apply --unidiff-zero --check "${patch_path}"
    git -C "${source_dir}" apply --unidiff-zero "${patch_path}"
  fi
done
