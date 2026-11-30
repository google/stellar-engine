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
# tests/*.tftest.hcl under blueprints/, fast/, and modules/ (or explicit
# target directories passed as arguments), initializes each directory serially
# offline to warm a shared plugin cache without write races, and runs
# `terraform test` in parallel (controlled by TF_TEST_JOBS) with buffered,
# deterministic output ordering.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

command -v terraform >/dev/null || {
  echo "terraform not found in PATH." >&2
  exit 1
}

detect_jobs() {
  local detected=""
  if command -v nproc >/dev/null 2>&1; then
    detected="$(nproc 2>/dev/null || true)"
  elif command -v sysctl >/dev/null 2>&1; then
    detected="$(sysctl -n hw.ncpu 2>/dev/null || true)"
  fi
  case "${detected}" in
    ''|0*|*[!0-9]*) detected=4 ;;
  esac
  printf '%s\n' "${detected}"
}

if [ -n "${TF_TEST_JOBS:-}" ]; then
  JOBS="${TF_TEST_JOBS}"
else
  JOBS="$(detect_jobs)"
fi

case "${JOBS}" in
  ''|0*|*[!0-9]*)
    echo "Invalid TF_TEST_JOBS value: '${JOBS}' (must be a positive integer)." >&2
    exit 1
    ;;
esac

TMP_BASE="${TMPDIR:-/tmp}"
TMP_BASE="${TMP_BASE%/}"

WORK_DIR="$(mktemp -d "${TMP_BASE}/stellar-tf-test-run.XXXXXX")"
WORKER_PIDS=()

CREATED_CACHE=false
if [ -z "${TF_PLUGIN_CACHE_DIR:-}" ]; then
  TF_PLUGIN_CACHE_DIR="$(mktemp -d "${TMP_BASE}/stellar-tf-plugin-cache.XXXXXX")"
  export TF_PLUGIN_CACHE_DIR
  CREATED_CACHE=true
else
  mkdir -p "${TF_PLUGIN_CACHE_DIR}"
fi
# Ephemeral .terraform.lock.hcl files are gitignored; allow Terraform to reuse
# cached provider binaries across directories instead of re-downloading per dir.
export TF_PLUGIN_CACHE_MAY_BREAK_DEPENDENCY_LOCK_FILE="${TF_PLUGIN_CACHE_MAY_BREAK_DEPENDENCY_LOCK_FILE:-true}"

cleanup() {
  local pid
  if [ "${#WORKER_PIDS[@]}" -gt 0 ]; then
    for pid in "${WORKER_PIDS[@]}"; do
      kill "${pid}" 2>/dev/null || true
    done
    for pid in "${WORKER_PIDS[@]}"; do
      wait "${pid}" 2>/dev/null || true
    done
  fi
  if [ -n "${WORK_DIR:-}" ] && [ -d "${WORK_DIR}" ]; then
    rm -rf "${WORK_DIR}"
  fi
  if [ "${CREATED_CACHE}" = "true" ] && [ -n "${TF_PLUGIN_CACHE_DIR:-}" ]; then
    rm -rf "${TF_PLUGIN_CACHE_DIR}"
  fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

cd "${REPO_ROOT}"

DIRS=()
if [ "$#" -gt 0 ]; then
  for arg in "$@"; do
    DIRS+=("${arg%/}")
  done
else
  while IFS= read -r tf_dir; do
    [ -n "${tf_dir}" ] && DIRS+=("${tf_dir}")
  done < <(
    find blueprints fast modules \
      \( -name .git -o -name .terraform -o -name .venv -o -name venv \
      -o -name node_modules -o -name __pycache__ \) -prune \
      -o -type f -path '*/tests/*.tftest.hcl' -print |
      awk '{sub(/\/tests\/[^\/]+$/, ""); print}' |
      sort -u
  )
fi

NUM_DIRS="${#DIRS[@]}"
if [ "${NUM_DIRS}" -eq 0 ]; then
  echo "No Terraform test directories found."
  exit 0
fi

# Phase 1: Serial terraform init to populate TF_PLUGIN_CACHE_DIR without
# concurrent provider-cache write races.
FAILED=0
TOTAL=0
READY_INDICES=()
DIR_STATE=()

for ((idx = 0; idx < NUM_DIRS; idx++)); do
  dir="${DIRS[idx]}"
  if [ ! -d "${dir}" ]; then
    echo "Terraform test directory not found: ${dir}" >&2
    DIR_STATE[idx]="missing"
    FAILED=$((FAILED + 1))
    continue
  fi
  TOTAL=$((TOTAL + 1))
  init_log="${WORK_DIR}/init.${idx}"
  init_rc=0
  (
    cd "${dir}"
    terraform init -backend=false -input=false
  ) >"${init_log}" 2>&1 || init_rc=$?
  if [ "${init_rc}" -ne 0 ]; then
    DIR_STATE[idx]="init_failed"
  else
    DIR_STATE[idx]="ready"
    READY_INDICES+=("${idx}")
  fi
done

run_test_for_index() {
  local idx="$1"
  local dir="${DIRS[idx]}"
  local log_file="${WORK_DIR}/log.${idx}"
  local rc_file="${WORK_DIR}/rc.${idx}"
  local rc=0

  (
    cd "${dir}"
    # Prevent unmocked Google providers from falling back to ambient ADC or GCE
    # metadata locally, so missing mock_provider blocks fail here as in CI.
    unset GOOGLE_CREDENTIALS GOOGLE_CLOUD_KEYFILE_JSON GCLOUD_KEYFILE_JSON \
      GOOGLE_OAUTH_ACCESS_TOKEN GOOGLE_IMPERSONATE_SERVICE_ACCOUNT \
      CLOUDSDK_AUTH_ACCESS_TOKEN
    GOOGLE_APPLICATION_CREDENTIALS=/dev/null terraform test
  ) >"${log_file}" 2>&1 || rc=$?

  printf '%s\n' "${rc}" > "${rc_file}"
}

# Phase 2: Parallel terraform test across initialized directories using a
# Bash 3.2-compatible rolling worker pool (kernel-atomic O_CREAT|O_EXCL claims
# via Bash noclobber, avoiding external mkdir TOCTOU bugs on uutils coreutils).
READY_COUNT="${#READY_INDICES[@]}"
if [ "${READY_COUNT}" -gt 0 ]; then
  WORKER_COUNT="${JOBS}"
  if [ "${WORKER_COUNT}" -gt "${READY_COUNT}" ]; then
    WORKER_COUNT="${READY_COUNT}"
  fi

  echo "Running terraform test across ${READY_COUNT} directories (jobs=${WORKER_COUNT})..."

  if [ "${WORKER_COUNT}" -eq 1 ]; then
    for idx in "${READY_INDICES[@]}"; do
      run_test_for_index "${idx}"
    done
  else
    # Schedule larger test suites first (by `run` block count descending,
    # tie-broken by index) so heavy stages start at t=0 rather than forming a
    # single-worker tail at the end of the run.
    SCHED_INDICES=()
    while IFS= read -r sched_idx; do
      [ -n "${sched_idx}" ] && SCHED_INDICES+=("${sched_idx}")
    done < <(
      for idx in "${READY_INDICES[@]}"; do
        dir="${DIRS[idx]}"
        run_count="$(
          shopt -s nullglob
          files=("${dir}"/tests/*.tftest.hcl)
          if [ "${#files[@]}" -gt 0 ]; then
            awk '/^[[:space:]]*run[[:space:]]*"/ { c++ } END { print c + 0 }' "${files[@]}"
          else
            echo 0
          fi
        )"
        printf '%d %d\n' "${run_count}" "${idx}"
      done | sort -k1,1nr -k2,2n | awk '{ print $2 }'
    )

    mkdir -p "${WORK_DIR}/claims"
    for ((w = 0; w < WORKER_COUNT; w++)); do
      (
        trap - EXIT INT TERM
        for idx in "${SCHED_INDICES[@]}"; do
          if (set -C; : > "${WORK_DIR}/claims/${idx}") 2>/dev/null; then
            run_test_for_index "${idx}"
          fi
        done
      ) &
      WORKER_PIDS+=("$!")
    done

    for pid in "${WORKER_PIDS[@]}"; do
      wait "${pid}" || true
    done
    WORKER_PIDS=()
  fi
fi

# Phase 3: Emit buffered results in deterministic directory order.
for ((idx = 0; idx < NUM_DIRS; idx++)); do
  dir="${DIRS[idx]}"
  state="${DIR_STATE[idx]}"
  if [ "${state}" = "missing" ]; then
    continue
  fi

  echo "=== Running terraform test in ${dir} ==="
  if [ "${state}" = "init_failed" ]; then
    if [ -s "${WORK_DIR}/init.${idx}" ]; then
      cat "${WORK_DIR}/init.${idx}"
    fi
    echo "terraform init failed in ${dir}" >&2
    FAILED=$((FAILED + 1))
    continue
  fi

  if [ -s "${WORK_DIR}/log.${idx}" ]; then
    cat "${WORK_DIR}/log.${idx}"
  fi

  rc=""
  if [ -f "${WORK_DIR}/rc.${idx}" ]; then
    rc="$(cat "${WORK_DIR}/rc.${idx}")"
  fi
  if [ "${rc}" != "0" ]; then
    echo "terraform test failed in ${dir}" >&2
    FAILED=$((FAILED + 1))
  fi
done

echo "terraform test checked ${TOTAL} directories, ${FAILED} failed."
if [ "${FAILED}" -gt 0 ]; then
  exit 1
fi
