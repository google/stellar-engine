#!/bin/bash
# Copyright 2026 Google LLC
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

# Discovers canonical (non-symlink) Terraform roots that contain
# tests/*.tftest.hcl under blueprints/, fast/, and modules/ (or under explicit
# target directories passed as arguments), initializes each directory serially
# with a shared plugin cache to avoid concurrent plugin-cache writes, and runs
# `terraform test` in parallel (configurable via TF_TEST_JOBS) ordered by
# descending `run` block count so the largest roots start first.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

command -v terraform >/dev/null || {
  echo "terraform not found in PATH." >&2
  exit 1
}

detect_default_jobs() {
  local cpus=""
  if command -v nproc >/dev/null 2>&1; then
    cpus="$(nproc 2>/dev/null || true)"
  elif command -v getconf >/dev/null 2>&1; then
    cpus="$(getconf _NPROCESSORS_ONLN 2>/dev/null || true)"
  elif command -v sysctl >/dev/null 2>&1; then
    cpus="$(sysctl -n hw.ncpu 2>/dev/null || true)"
  fi
  case "${cpus}" in
    ''|*[!0-9]*|0) cpus=1 ;;
  esac
  if [ "${cpus}" -gt 4 ]; then
    cpus=4
  fi
  printf '%s\n' "${cpus}"
}

JOBS="${TF_TEST_JOBS:-$(detect_default_jobs)}"
case "${JOBS}" in
  ''|*[!0-9]*|0)
    echo "Invalid TF_TEST_JOBS value: ${JOBS}" >&2
    exit 1
    ;;
esac

TMP_BASE="${TMPDIR:-/tmp}"
TMP_BASE="${TMP_BASE%/}"

CREATED_CACHE=false
if [ -z "${TF_PLUGIN_CACHE_DIR:-}" ]; then
  TF_PLUGIN_CACHE_DIR="$(mktemp -d "${TMP_BASE}/stellar-tf-plugin-cache.XXXXXX")"
  export TF_PLUGIN_CACHE_DIR
  CREATED_CACHE=true
else
  mkdir -p "${TF_PLUGIN_CACHE_DIR}"
fi

WORK_DIR="$(mktemp -d "${TMP_BASE}/stellar-tf-test-work.XXXXXX")"

cleanup() {
  if [ "${CREATED_CACHE}" = "true" ] && [ -n "${TF_PLUGIN_CACHE_DIR:-}" ]; then
    rm -rf "${TF_PLUGIN_CACHE_DIR}"
  fi
  if [ -n "${WORK_DIR:-}" ]; then
    rm -rf "${WORK_DIR}"
  fi
}
trap cleanup EXIT

cd "${REPO_ROOT}"

discover_canonical_dirs() {
  find "$@" \
    \( -name .git -o -name .terraform -o -name .venv -o -name venv \
    -o -name node_modules -o -name __pycache__ \) -prune \
    -o -type f -path '*/tests/*.tftest.hcl' -print |
    awk '{sub(/\/tests\/[^\/]+$/, ""); print}' |
    sort -u
}

count_run_blocks() {
  local dir="$1"
  local files=()
  local f
  for f in "${dir}"/tests/*.tftest.hcl; do
    [ -f "${f}" ] && files+=("${f}")
  done
  if [ "${#files[@]}" -eq 0 ]; then
    printf '0\n'
    return
  fi
  awk '/^[[:space:]]*run[[:space:]]+"/ { count++ } END { print count + 0 }' \
    "${files[@]}"
}

RAW_DIRS=()
if [ "$#" -gt 0 ]; then
  for arg in "$@"; do
    arg="${arg%/}"
    if [ ! -d "${arg}" ]; then
      RAW_DIRS+=("${arg}")
      continue
    fi
    found_any=false
    while IFS= read -r tf_dir; do
      if [ -n "${tf_dir}" ]; then
        RAW_DIRS+=("${tf_dir}")
        found_any=true
      fi
    done < <(discover_canonical_dirs "${arg}")
    if [ "${found_any}" = "false" ]; then
      RAW_DIRS+=("${arg}")
    fi
  done
else
  while IFS= read -r tf_dir; do
    [ -n "${tf_dir}" ] && RAW_DIRS+=("${tf_dir}")
  done < <(discover_canonical_dirs blueprints fast modules)
fi

DIRS=()
if [ "${#RAW_DIRS[@]}" -gt 0 ]; then
  while IFS=$'\t' read -r _count tf_dir; do
    [ -n "${tf_dir}" ] && DIRS+=("${tf_dir}")
  done < <(
    printf '%s\n' "${RAW_DIRS[@]}" | sort -u |
      while IFS= read -r tf_dir; do
        [ -z "${tf_dir}" ] && continue
        printf '%s\t%s\n' "$(count_run_blocks "${tf_dir}")" "${tf_dir}"
      done |
      LC_ALL=C sort -t $'\t' -k1,1nr -k2,2
  )
fi

if [ "${#DIRS[@]}" -eq 0 ]; then
  echo "No Terraform test directories found."
  exit 0
fi

FAILED=0
TOTAL=0
INIT_INDICES=()

# Phase 1: Initialize each directory serially so TF_PLUGIN_CACHE_DIR never sees
# concurrent provider extraction writes.
idx=0
for dir in "${DIRS[@]}"; do
  idx=$((idx + 1))
  if [ ! -d "${dir}" ]; then
    echo "Terraform test directory not found: ${dir}" >&2
    FAILED=$((FAILED + 1))
    continue
  fi
  TOTAL=$((TOTAL + 1))
  printf '%s' "${dir}" >"${WORK_DIR}/${idx}.dir"
  init_rc=0
  (
    cd "${dir}"
    terraform init -backend=false -input=false >/dev/null
  ) >"${WORK_DIR}/${idx}.init.log" 2>&1 || init_rc=$?
  if [ "${init_rc}" -ne 0 ]; then
    echo "=== Running terraform test in ${dir} ==="
    cat "${WORK_DIR}/${idx}.init.log" >&2
    echo "terraform init failed in ${dir}" >&2
    FAILED=$((FAILED + 1))
    continue
  fi
  INIT_INDICES+=("${idx}")
done

# Phase 2: Run offline `terraform test` in parallel across initialized roots.
if [ "${#INIT_INDICES[@]}" -gt 0 ]; then
  export TF_TEST_WORK_DIR="${WORK_DIR}"
  # shellcheck disable=SC2016 # Single-quoted script expands inside child bash.
  printf '%s\0' "${INIT_INDICES[@]}" | xargs -0 -P "${JOBS}" -n 1 bash -c '
    set -euo pipefail
    idx="$1"
    dir="$(cat "${TF_TEST_WORK_DIR}/${idx}.dir")"
    rc=0
    (
      cd "${dir}"
      # Prevent unmocked Google providers from falling back to ambient ADC or
      # GCE metadata locally, so missing mock_provider blocks fail here as in CI.
      unset GOOGLE_CREDENTIALS GOOGLE_CLOUD_KEYFILE_JSON GCLOUD_KEYFILE_JSON \
        GOOGLE_OAUTH_ACCESS_TOKEN GOOGLE_IMPERSONATE_SERVICE_ACCOUNT \
        CLOUDSDK_AUTH_ACCESS_TOKEN
      GOOGLE_APPLICATION_CREDENTIALS=/dev/null terraform test
    ) >"${TF_TEST_WORK_DIR}/${idx}.log" 2>&1 || rc=$?
    printf "%s\n" "${rc}" >"${TF_TEST_WORK_DIR}/${idx}.rc"
  ' _

  for idx in "${INIT_INDICES[@]}"; do
    dir="$(cat "${WORK_DIR}/${idx}.dir")"
    echo "=== Running terraform test in ${dir} ==="
    if [ -f "${WORK_DIR}/${idx}.log" ]; then
      cat "${WORK_DIR}/${idx}.log"
    fi
    rc=1
    if [ -f "${WORK_DIR}/${idx}.rc" ]; then
      rc="$(cat "${WORK_DIR}/${idx}.rc")"
    fi
    if [ "${rc}" -ne 0 ]; then
      echo "terraform test failed in ${dir}" >&2
      FAILED=$((FAILED + 1))
    fi
  done
fi

echo "terraform test checked ${TOTAL} directories, ${FAILED} failed."
if [ "${FAILED}" -gt 0 ]; then
  exit 1
fi
