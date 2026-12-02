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

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

TEST_COUNT=0
FAIL_COUNT=0

assert_equals() {
  local desc="$1"
  local expected="$2"
  local actual="$3"
  TEST_COUNT=$((TEST_COUNT + 1))
  if [[ "$expected" == "$actual" ]]; then
    echo "  [PASS] ${desc}"
  else
    echo "  [FAIL] ${desc} (expected '$expected', got '$actual')"
    FAIL_COUNT=$((FAIL_COUNT + 1))
  fi
}

echo "==> Running tools/run_shellcheck.sh Unit Tests"

TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT

# Builds a minimal Git repository that uses the real script. Files are only
# staged, which is enough for `git ls-files`.
REPO="${TMP}/repo"
mkdir -p "${REPO}/tools" "${REPO}/scripts" "${REPO}/modules/mod" \
  "${REPO}/tests/fixtures" "${REPO}/templates"
cp "${REPO_ROOT}/tools/run_shellcheck.sh" "${REPO}/tools/"
printf '#!/bin/bash\necho ok\n' >"${REPO}/scripts/good.sh"
printf '#!/usr/bin/env bash\necho ok\n' >"${REPO}/scripts/env-bash"
printf '#!/bin/sh\necho ok\n' >"${REPO}/scripts/posix"
printf '#!/usr/bin/env python3\nprint(1)\n' >"${REPO}/scripts/py-tool"
printf 'plain text\n' >"${REPO}/scripts/NOTES"
# shellcheck disable=SC2016 # Literal Terraform interpolation in a template.
printf '#!/bin/bash\necho ${var}\n' >"${REPO}/templates/startup.sh.tpl"
printf '#!/bin/bash\necho upstream\n' >"${REPO}/modules/mod/run.sh"
printf '#!/bin/bash\necho upstream\n' >"${REPO}/tests/fixtures/run.sh"
ln -s good.sh "${REPO}/scripts/link.sh"
git -C "${REPO}" init -q
git -C "${REPO}" add -A
printf '#!/bin/bash\necho untracked\n' >"${REPO}/scripts/untracked.sh"

# The stub records its arguments and exits with STUB_STATUS.
STUB="${TMP}/shellcheck-stub"
cat >"${STUB}" <<'EOF'
#!/bin/bash
if [[ "${1:-}" == "--version" ]]; then
  printf 'ShellCheck - stub\nversion: 0.0.0\n'
  exit 0
fi
printf '%s\n' "$@" >"${STUB_ARGS}"
exit "${STUB_STATUS:-0}"
EOF
chmod +x "${STUB}"
export STUB_ARGS="${TMP}/args.txt"

run() {
  local status=0
  SHELLCHECK="${SHELLCHECK_BIN:-${STUB}}" bash "${REPO}/tools/run_shellcheck.sh" "$@" \
    >"${TMP}/out.txt" 2>&1 || status=$?
  echo "${status}"
}

EXPECTED_FILES="scripts/env-bash
scripts/good.sh
scripts/posix
tools/run_shellcheck.sh"

assert_equals "--list exits 0" "0" "$(run --list)"
assert_equals "--list selects tracked shell scripts only" \
  "${EXPECTED_FILES}" "$(sort "${TMP}/out.txt")"

assert_equals "passes when ShellCheck reports no findings" "0" "$(run)"
assert_equals "passes warning severity and the file set to ShellCheck" \
  "--severity=warning
--
${EXPECTED_FILES}" "$(cat "${STUB_ARGS}")"

assert_equals "fails when ShellCheck reports findings" "1" \
  "$(STUB_STATUS=1 run)"

assert_equals "fails closed when ShellCheck is missing" "1" \
  "$(SHELLCHECK_BIN="${TMP}/missing-shellcheck" run)"

assert_equals "rejects unknown arguments" "2" "$(run --bogus)"

# The real binary must flag a warning-level finding (SC2034, unused variable)
# and accept a clean script. Version differences between local installs and CI
# do not matter for these two fixtures.
if command -v shellcheck >/dev/null; then
  printf '#!/bin/bash\nunused="value"\n' >"${REPO}/scripts/bad.sh"
  git -C "${REPO}" add scripts/bad.sh
  assert_equals "real ShellCheck fails on a warning-level finding" "1" \
    "$(SHELLCHECK_BIN=shellcheck run)"
  git -C "${REPO}" rm -q --cached scripts/bad.sh
  rm "${REPO}/scripts/bad.sh"
  assert_equals "real ShellCheck passes on clean scripts" "0" \
    "$(SHELLCHECK_BIN=shellcheck run)"
else
  echo "  [SKIP] shellcheck is not installed; skipping real-binary cases."
fi

git -C "${REPO}" rm -q -r --cached scripts tools
assert_equals "fails when no shell script is tracked" "1" "$(run --list)"

echo ""
echo "Summary: ${TEST_COUNT} tests run, ${FAIL_COUNT} failures."
if [[ ${FAIL_COUNT} -gt 0 ]]; then
  exit 1
fi
