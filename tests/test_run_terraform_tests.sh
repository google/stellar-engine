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

# Unit tests for tools/run_terraform_tests.sh using a stub terraform binary.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUNNER="${REPO_ROOT}/tools/run_terraform_tests.sh"

TMP_ROOT="$(mktemp -d)"
trap 'rm -rf "${TMP_ROOT}"' EXIT

PASS=0
FAIL=0

assert_eq() {
  local name="$1" expected="$2" actual="$3"
  if [ "${expected}" = "${actual}" ]; then
    echo "  [PASS] ${name}"
    PASS=$((PASS + 1))
  else
    echo "  [FAIL] ${name}: expected '${expected}', got '${actual}'" >&2
    FAIL=$((FAIL + 1))
  fi
}

make_sandbox() {
  local dir="$1"
  mkdir -p "${dir}/tools" "${dir}/blueprints/il5/sample/tests" "${dir}/blueprints/fedramp-high" "${dir}/fast" "${dir}/modules" "${dir}/bin"
  cp "${RUNNER}" "${dir}/tools/run_terraform_tests.sh"
  chmod +x "${dir}/tools/run_terraform_tests.sh"
  touch "${dir}/blueprints/il5/sample/tests/plan.tftest.hcl"
  ln -s "../il5/sample" "${dir}/blueprints/fedramp-high/sample"
  cat > "${dir}/bin/terraform" <<'EOF'
#!/bin/bash
set -euo pipefail
base="$(basename "$(pwd)")"
echo "$(pwd) $*" >> "${STUB_LOG}"
if [ -n "${STUB_PHASE_LOG:-}" ]; then
  echo "$1:${base}" >> "${STUB_PHASE_LOG}"
fi

if [ "$1" = "init" ]; then
  if [ -n "${STUB_INIT_ENV_LOG:-}" ]; then
    printf 'CACHE_LOCK=%s\n' "${TF_PLUGIN_CACHE_MAY_BREAK_DEPENDENCY_LOCK_FILE:-}" > "${STUB_INIT_ENV_LOG}"
  fi
  if [ -n "${STUB_INIT_CONC_DIR:-}" ]; then
    active_file="${STUB_INIT_CONC_DIR}/active/$$"
    touch "${active_file}"
    trap 'rm -f "${active_file}"' EXIT
    count="$(find "${STUB_INIT_CONC_DIR}/active" -type f | wc -l | tr -d ' ')"
    echo "${count}" >> "${STUB_INIT_CONC_DIR}/counts.log"
    rm -f "${active_file}"
  fi
  if [ "${STUB_FAIL_INIT_DIR:-}" = "${base}" ]; then
    echo "INIT_ERR:${base}" >&2
    exit 1
  fi
  exit 0
fi

if [ "$1" = "test" ]; then
  if [ -n "${STUB_ENV_LOG:-}" ]; then
    printf 'ADC=%s CRED=%s TOKEN=%s\n' \
      "${GOOGLE_APPLICATION_CREDENTIALS:-}" \
      "${GOOGLE_CREDENTIALS:-}" \
      "${GOOGLE_OAUTH_ACCESS_TOKEN:-}" > "${STUB_ENV_LOG}"
  fi
  if [ -n "${STUB_CONC_DIR:-}" ]; then
    active_file="${STUB_CONC_DIR}/active/$$"
    touch "${active_file}"
    trap 'rm -f "${active_file}"' EXIT
    count="$(find "${STUB_CONC_DIR}/active" -type f | wc -l | tr -d ' ')"
    echo "${count}" >> "${STUB_CONC_DIR}/counts.log"
    if [ "${STUB_BARRIER_TARGET:-0}" -gt 0 ] && [ ! -f "${STUB_CONC_DIR}/barrier.done" ]; then
      attempt=0
      while [ "${attempt}" -lt 40 ] && [ ! -f "${STUB_CONC_DIR}/barrier.done" ]; do
        count="$(find "${STUB_CONC_DIR}/active" -type f | wc -l | tr -d ' ')"
        echo "${count}" >> "${STUB_CONC_DIR}/counts.log"
        if [ "${count}" -ge "${STUB_BARRIER_TARGET}" ]; then
          touch "${STUB_CONC_DIR}/barrier.done"
          break
        fi
        sleep 0.05
        attempt=$((attempt + 1))
      done
    fi
  fi
  if [ "${STUB_EMIT_LINES:-0}" = "1" ]; then
    echo "LINE1:${base}"
    if [ "${base}" = "a" ]; then
      sleep 0.12
    else
      sleep 0.02
    fi
    echo "LINE2:${base}"
  fi
  if [ -n "${STUB_CONC_DIR:-}" ]; then
    count="$(find "${STUB_CONC_DIR}/active" -type f | wc -l | tr -d ' ')"
    echo "${count}" >> "${STUB_CONC_DIR}/counts.log"
    rm -f "${STUB_CONC_DIR}/active/$$"
  fi
  if [ "${STUB_FAIL_TEST:-0}" = "1" ] || [ "${STUB_FAIL_TEST_DIR:-}" = "${base}" ]; then
    exit 1
  fi
fi
exit 0
EOF
  chmod +x "${dir}/bin/terraform"
}

make_multi_sandbox() {
  local dir="$1"
  make_sandbox "${dir}"
  rm -rf "${dir}/blueprints/il5/sample" "${dir}/blueprints/fedramp-high/sample"
  local name
  for name in a b c d; do
    mkdir -p "${dir}/blueprints/il5/${name}/tests"
    touch "${dir}/blueprints/il5/${name}/tests/plan.tftest.hcl"
  done
  ln -s "../il5/a" "${dir}/blueprints/fedramp-high/a"
}

echo "Running tools/run_terraform_tests.sh unit tests..."

# 1. Discovers canonical directory once and skips symlink alias.
SB1="${TMP_ROOT}/sb1"
make_sandbox "${SB1}"
LOG1="${TMP_ROOT}/log1.txt"
: > "${LOG1}"
OUT1="$(PATH="${SB1}/bin:${PATH}" STUB_LOG="${LOG1}" bash "${SB1}/tools/run_terraform_tests.sh")"
INIT_COUNT="$(grep -c "init -backend=false -input=false" "${LOG1}")"
TEST_COUNT="$(grep -c " test$" "${LOG1}")"
assert_eq "canonical discovery runs init once" "1" "${INIT_COUNT}"
assert_eq "canonical discovery runs test once" "1" "${TEST_COUNT}"
assert_eq "summary reports 1 directory 0 failed" "1" "$(printf '%s\n' "${OUT1}" | grep -c 'checked 1 directories, 0 failed.')"

# 2. Fails closed when terraform test exits non-zero.
LOG2="${TMP_ROOT}/log2.txt"
: > "${LOG2}"
RC2=0
PATH="${SB1}/bin:${PATH}" STUB_LOG="${LOG2}" STUB_FAIL_TEST=1 bash "${SB1}/tools/run_terraform_tests.sh" >/dev/null 2>&1 || RC2=$?
assert_eq "fails closed on terraform test error" "1" "${RC2}"

# 3. Fails closed when an explicit directory argument does not exist.
RC3=0
PATH="${SB1}/bin:${PATH}" STUB_LOG="${LOG2}" bash "${SB1}/tools/run_terraform_tests.sh" blueprints/il5/does-not-exist >/dev/null 2>&1 || RC3=$?
assert_eq "fails closed on missing explicit directory" "1" "${RC3}"

# 4. Scrubs ambient GCP credentials before invoking terraform test.
ENV_LOG="${TMP_ROOT}/env.txt"
PATH="${SB1}/bin:${PATH}" STUB_LOG="${LOG2}" STUB_ENV_LOG="${ENV_LOG}" \
  GOOGLE_CREDENTIALS='placeholder' \
  GOOGLE_OAUTH_ACCESS_TOKEN='placeholder' \
  GOOGLE_APPLICATION_CREDENTIALS='/tmp/should-be-overridden.json' \
  bash "${SB1}/tools/run_terraform_tests.sh" >/dev/null
assert_eq "scrubs ambient GCP credentials" "ADC=/dev/null CRED= TOKEN=" "$(cat "${ENV_LOG}")"

# 5. Serial init precedes parallel test (TF_TEST_JOBS=2) with non-interleaved deterministic output.
SB5="${TMP_ROOT}/sb5"
make_multi_sandbox "${SB5}"
LOG5="${TMP_ROOT}/log5.txt"
PHASE5="${TMP_ROOT}/phase5.txt"
INIT_CONC5="${TMP_ROOT}/init_conc5"
TEST_CONC5="${TMP_ROOT}/test_conc5"
mkdir -p "${INIT_CONC5}/active" "${TEST_CONC5}/active"
: > "${LOG5}"
: > "${PHASE5}"
OUT5="$(
  PATH="${SB5}/bin:${PATH}" \
  STUB_LOG="${LOG5}" \
  STUB_PHASE_LOG="${PHASE5}" \
  STUB_INIT_CONC_DIR="${INIT_CONC5}" \
  STUB_CONC_DIR="${TEST_CONC5}" \
  STUB_BARRIER_TARGET=2 \
  STUB_EMIT_LINES=1 \
  TF_TEST_JOBS=2 \
  bash "${SB5}/tools/run_terraform_tests.sh"
)"
FIRST_FOUR_PHASES="$(head -n 4 "${PHASE5}" | tr '\n' ',')"
TOTAL_TEST_COUNT5="$(grep -c '^test:' "${PHASE5}")"
LAST_FOUR_TEST_COUNT="$(tail -n 4 "${PHASE5}" | grep -c '^test:')"
MAX_INIT_CONC="$(sort -n "${INIT_CONC5}/counts.log" | tail -n 1)"
MAX_TEST_CONC="$(sort -n "${TEST_CONC5}/counts.log" | tail -n 1)"
assert_eq "serial init runs all 4 dirs before any test" "init:a,init:b,init:c,init:d," "${FIRST_FOUR_PHASES}"
assert_eq "exactly 4 tests run in parallel pool" "4" "${TOTAL_TEST_COUNT5}"
assert_eq "all 4 tests run after serial init" "4" "${LAST_FOUR_TEST_COUNT}"
assert_eq "init concurrency never exceeds 1" "1" "${MAX_INIT_CONC}"
assert_eq "parallel test respects TF_TEST_JOBS=2" "2" "${MAX_TEST_CONC}"

EXPECTED_OUT5="$(cat <<'EOF'
Running terraform test across 4 directories (jobs=2)...
=== Running terraform test in blueprints/il5/a ===
LINE1:a
LINE2:a
=== Running terraform test in blueprints/il5/b ===
LINE1:b
LINE2:b
=== Running terraform test in blueprints/il5/c ===
LINE1:c
LINE2:c
=== Running terraform test in blueprints/il5/d ===
LINE1:d
LINE2:d
terraform test checked 4 directories, 0 failed.
EOF
)"
assert_eq "output is non-interleaved in deterministic directory order" "${EXPECTED_OUT5}" "${OUT5}"

# 6. Failure in one directory still executes all other directories and returns exit 1.
LOG6="${TMP_ROOT}/log6.txt"
PHASE6="${TMP_ROOT}/phase6.txt"
ERR6="${TMP_ROOT}/err6.txt"
: > "${LOG6}"
: > "${PHASE6}"
RC6=0
OUT6="$(
  PATH="${SB5}/bin:${PATH}" \
  STUB_LOG="${LOG6}" \
  STUB_PHASE_LOG="${PHASE6}" \
  STUB_FAIL_TEST_DIR=b \
  TF_TEST_JOBS=2 \
  bash "${SB5}/tools/run_terraform_tests.sh" 2>"${ERR6}"
)" || RC6=$?
assert_eq "single directory test failure returns exit 1" "1" "${RC6}"
assert_eq "all 4 directories still run terraform test" "4" "$(grep -c '^test:' "${PHASE6}")"
assert_eq "summary reports 4 checked 1 failed on test failure" "1" "$(printf '%s\n' "${OUT6}" | grep -c 'terraform test checked 4 directories, 1 failed.')"
assert_eq "stderr identifies failing test directory" "1" "$(grep -c 'terraform test failed in blueprints/il5/b' "${ERR6}")"

# 7. Init failure in one directory skips test for that dir, runs others, and returns exit 1.
LOG7="${TMP_ROOT}/log7.txt"
PHASE7="${TMP_ROOT}/phase7.txt"
ERR7="${TMP_ROOT}/err7.txt"
: > "${LOG7}"
: > "${PHASE7}"
RC7=0
OUT7="$(
  PATH="${SB5}/bin:${PATH}" \
  STUB_LOG="${LOG7}" \
  STUB_PHASE_LOG="${PHASE7}" \
  STUB_FAIL_INIT_DIR=b \
  TF_TEST_JOBS=2 \
  bash "${SB5}/tools/run_terraform_tests.sh" 2>"${ERR7}"
)" || RC7=$?
assert_eq "single directory init failure returns exit 1" "1" "${RC7}"
assert_eq "other 3 directories still run terraform test after init failure" "3" "$(grep -c '^test:' "${PHASE7}")"
assert_eq "init-failed directory skips terraform test" "0" "$(grep -c '^test:b$' "${PHASE7}" || true)"
assert_eq "captured init error is surfaced in output" "1" "$(printf '%s\n' "${OUT7}" | grep -c 'INIT_ERR:b')"
assert_eq "summary reports 4 checked 1 failed on init failure" "1" "$(printf '%s\n' "${OUT7}" | grep -c 'terraform test checked 4 directories, 1 failed.')"
assert_eq "stderr identifies failing init directory" "1" "$(grep -c 'terraform init failed in blueprints/il5/b' "${ERR7}")"

# 8. Invalid TF_TEST_JOBS fails clearly without running terraform.
for bad_jobs in 0 -1 abc 02; do
  LOG_BAD="${TMP_ROOT}/log_bad_${bad_jobs}.txt"
  ERR_BAD="${TMP_ROOT}/err_bad_${bad_jobs}.txt"
  : > "${LOG_BAD}"
  RC_BAD=0
  PATH="${SB5}/bin:${PATH}" STUB_LOG="${LOG_BAD}" TF_TEST_JOBS="${bad_jobs}" \
    bash "${SB5}/tools/run_terraform_tests.sh" >/dev/null 2>"${ERR_BAD}" || RC_BAD=$?
  assert_eq "invalid TF_TEST_JOBS=${bad_jobs} returns exit 1" "1" "${RC_BAD}"
  assert_eq "invalid TF_TEST_JOBS=${bad_jobs} prints clear error" "1" "$(grep -c 'Invalid TF_TEST_JOBS' "${ERR_BAD}")"
  assert_eq "invalid TF_TEST_JOBS=${bad_jobs} does not invoke terraform" "0" "$(wc -l < "${LOG_BAD}" | tr -d ' ')"
done

# 9. TF_TEST_JOBS=1 runs serially with identical deterministic output.
LOG9="${TMP_ROOT}/log9.txt"
TEST_CONC9="${TMP_ROOT}/test_conc9"
INIT_ENV9="${TMP_ROOT}/init_env9.txt"
mkdir -p "${TEST_CONC9}/active"
: > "${LOG9}"
OUT9="$(
  PATH="${SB5}/bin:${PATH}" \
  STUB_LOG="${LOG9}" \
  STUB_INIT_ENV_LOG="${INIT_ENV9}" \
  STUB_CONC_DIR="${TEST_CONC9}" \
  STUB_EMIT_LINES=1 \
  TF_TEST_JOBS=1 \
  bash "${SB5}/tools/run_terraform_tests.sh"
)"
MAX_TEST_CONC9="$(sort -n "${TEST_CONC9}/counts.log" | tail -n 1)"
EXPECTED_OUT9="$(printf '%s\n' "${EXPECTED_OUT5}" | sed 's/(jobs=2)/(jobs=1)/')"
assert_eq "TF_TEST_JOBS=1 keeps max concurrency at 1" "1" "${MAX_TEST_CONC9}"
assert_eq "TF_TEST_JOBS=1 produces identical deterministic output" "${EXPECTED_OUT9}" "${OUT9}"
assert_eq "plugin cache reuse flag exported for init" "CACHE_LOCK=true" "$(cat "${INIT_ENV9}")"

# 10. Parallel Phase 2 schedules larger suites first while preserving sorted output.
SB10="${TMP_ROOT}/sb10"
make_multi_sandbox "${SB10}"
cat > "${SB10}/blueprints/il5/d/tests/plan.tftest.hcl" <<'EOF'
run "r1" {}
run "r2" {}
run "r3" {}
run "r4" {}
run "r5" {}
EOF
LOG10="${TMP_ROOT}/log10.txt"
PHASE10="${TMP_ROOT}/phase10.txt"
: > "${LOG10}"
: > "${PHASE10}"
OUT10="$(
  PATH="${SB10}/bin:${PATH}" \
  STUB_LOG="${LOG10}" \
  STUB_PHASE_LOG="${PHASE10}" \
  STUB_EMIT_LINES=1 \
  TF_TEST_JOBS=2 \
  bash "${SB10}/tools/run_terraform_tests.sh"
)"
FIRST_TWO_TESTS10="$(tail -n 4 "${PHASE10}" | head -n 2 | tr '\n' ',')"
assert_eq "LPT run executes exactly 4 tests" "4" "$(grep -c '^test:' "${PHASE10}")"
assert_eq "heaviest suite (d) starts in the initial parallel wave" "1" "$(printf '%s\n' "${FIRST_TWO_TESTS10}" | grep -c 'test:d')"
assert_eq "output still prints in alphabetical order after LPT scheduling" "${EXPECTED_OUT5}" "${OUT10}"

echo "Summary: ${PASS} passed, ${FAIL} failed."
[ "${FAIL}" -eq 0 ]
