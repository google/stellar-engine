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

# Runs ShellCheck at warning severity on every tracked shell script and fails
# on any finding. A shell script is a tracked `*.sh` file or a tracked file
# without an extension whose first line is a sh, bash, dash, or ksh shebang.
#
# Skipped paths:
#   modules/ and tests/fixtures/ are synced from upstream Cloud Foundation
#   Fabric (see tools/cff-sync.bases), so findings there are fixed upstream.
#   Terraform templates (*.tpl, *.tftpl) are skipped because `${var}`
#   interpolation is not shell syntax.
#   Symbolic links are skipped so each script is checked once.
#
# Set SHELLCHECK to choose the binary. CI sets it to a pinned release that it
# verifies by SHA-256 checksum. Pass --list to print the file set and exit.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SHELLCHECK="${SHELLCHECK:-shellcheck}"
SEVERITY="warning"

LIST_ONLY=0
for arg in "$@"; do
  case "${arg}" in
    --list) LIST_ONLY=1 ;;
    *)
      echo "Unknown argument: ${arg}" >&2
      echo "Usage: $(basename "$0") [--list]" >&2
      exit 2
      ;;
  esac
done

# Returns 0 when the first line of the file is a supported shell shebang.
has_shell_shebang() {
  local first_line=""
  IFS= read -r first_line <"$1" || true
  [[ "${first_line}" =~ ^#![[:space:]]*/[^[:space:]]*/(env[[:space:]]+)?(ba|da|k)?sh([[:space:]]|$) ]]
}

cd "${REPO_ROOT}"

SCRIPTS=()
while IFS= read -r -d '' path; do
  [[ -f "${path}" && ! -L "${path}" ]] || continue
  case "${path##*/}" in
    *.sh) SCRIPTS+=("${path}") ;;
    *.*) ;;
    *) if has_shell_shebang "${path}"; then SCRIPTS+=("${path}"); fi ;;
  esac
done < <(
  git ls-files -z -- . ':(exclude)modules/' ':(exclude)tests/fixtures/'
)

if [[ ${#SCRIPTS[@]} -eq 0 ]]; then
  echo "No shell scripts found."
  exit 1
fi

if [[ ${LIST_ONLY} -eq 1 ]]; then
  printf '%s\n' "${SCRIPTS[@]}"
  exit 0
fi

command -v "${SHELLCHECK}" >/dev/null || {
  echo "shellcheck not found; install it from https://www.shellcheck.net" >&2
  exit 1
}

echo "Running $("${SHELLCHECK}" --version | sed -n 's/^version: /ShellCheck /p')" \
  "on ${#SCRIPTS[@]} shell scripts at ${SEVERITY} severity."
if ! "${SHELLCHECK}" --severity="${SEVERITY}" -- "${SCRIPTS[@]}"; then
  echo "ShellCheck reported findings. Fix them, or add a" \
    "'# shellcheck disable=SCxxxx # reason' directive on the line above."
  exit 1
fi
echo "ShellCheck found no issues."
