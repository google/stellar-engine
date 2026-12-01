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
RESTORE="${REPO_ROOT}/scripts/restore.sh"
COMMON_FUNCTIONS="${REPO_ROOT}/scripts/common-functions.sh"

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
    echo "  [FAIL] ${desc}"
    echo "    expected: ${expected}"
    echo "    actual:   ${actual}"
    FAIL_COUNT=$((FAIL_COUNT + 1))
  fi
}

assert_contains() {
  local desc="$1"
  local needle="$2"
  local haystack="$3"
  TEST_COUNT=$((TEST_COUNT + 1))
  if [[ "$haystack" == *"$needle"* ]]; then
    echo "  [PASS] ${desc}"
  else
    echo "  [FAIL] ${desc} (missing '${needle}')"
    FAIL_COUNT=$((FAIL_COUNT + 1))
  fi
}

assert_not_contains() {
  local desc="$1"
  local needle="$2"
  local haystack="$3"
  TEST_COUNT=$((TEST_COUNT + 1))
  if [[ "$haystack" != *"$needle"* ]]; then
    echo "  [PASS] ${desc}"
  else
    echo "  [FAIL] ${desc} (unexpected '${needle}')"
    FAIL_COUNT=$((FAIL_COUNT + 1))
  fi
}

echo "==> Running scripts/restore.sh Unit Tests"

TMP_TEST_DIR=$(mktemp -d)
trap 'rm -rf "$TMP_TEST_DIR"' EXIT

STUB_DIR="${TMP_TEST_DIR}/bin"
CALL_LOG="${TMP_TEST_DIR}/calls.log"
mkdir -p "$STUB_DIR"

cat > "${STUB_DIR}/gcloud" << 'EOF'
#!/bin/sh
echo "gcloud $*" >> "$CALL_LOG"
EOF

cat > "${STUB_DIR}/terraform" << 'EOF'
#!/bin/sh
echo "terraform (${PWD}) $*" >> "$CALL_LOG"
EOF

cat > "${STUB_DIR}/sleep" << 'EOF'
#!/bin/sh
echo "sleep $*" >> "$CALL_LOG"
EOF

chmod +x "${STUB_DIR}/gcloud" "${STUB_DIR}/terraform" "${STUB_DIR}/sleep"

# Isolated layout mirroring scripts/ and fast/stages-aw/ so config.env loading
# can be tested without modifying the repository checkout.
ISO_ROOT="${TMP_TEST_DIR}/repo"
mkdir -p "${ISO_ROOT}/scripts" \
  "${ISO_ROOT}/fast/stages-aw/2-networking-a-fedramp" \
  "${ISO_ROOT}/fast/stages-aw/2-networking-b-il5-ngfw"
cp "$RESTORE" "${ISO_ROOT}/scripts/restore.sh"
cp "$COMMON_FUNCTIONS" "${ISO_ROOT}/scripts/common-functions.sh"

run_restore() {
  local script_path="$1"
  local stdin_data="$2"
  shift 2
  : > "$CALL_LOG"
  set +e
  RESTORE_OUTPUT=$(
    env -i \
      PATH="${STUB_DIR}:${PATH}" \
      CALL_LOG="$CALL_LOG" \
      "$@" \
      bash "$script_path" <<< "$stdin_data" 2>&1
  )
  RESTORE_STATUS=$?
  set -e
  RESTORE_CALLS=$(cat "$CALL_LOG")
}

# 1. Fails cleanly when config.env and required env vars are absent.
run_restore "${ISO_ROOT}/scripts/restore.sh" $'n\n'
assert_equals "fails without config.env or env vars" "1" "$RESTORE_STATUS"
assert_equals "makes no tool calls when unconfigured" "" "$RESTORE_CALLS"
assert_contains "reports missing config.env" "config.env" "$RESTORE_OUTPUT"

# 2. Loads config.env automatically and skips cleanly on 'n'.
cat > "${ISO_ROOT}/scripts/config.env" << 'EOF'
PREFIX="pfx"
BILLING_ACCOUNT="000000-AAAAAA-000000"
REGION="us-east4"
EOF

run_restore "${ISO_ROOT}/scripts/restore.sh" $'n\n'
assert_equals "exits 0 when user answers n" "0" "$RESTORE_STATUS"
assert_equals "makes no tool calls when user answers n" "" "$RESTORE_CALLS"

# 3. Exits 0 and makes no calls when user answers 's'.
run_restore "${ISO_ROOT}/scripts/restore.sh" $'s\n'
assert_equals "exits 0 when user answers s" "0" "$RESTORE_STATUS"
assert_equals "makes no tool calls when user answers s" "" "$RESTORE_CALLS"

# 4. Rejects invalid choice without running gcloud or terraform.
run_restore "${ISO_ROOT}/scripts/restore.sh" $'y\n9\n'
assert_equals "fails on invalid paradigm choice" "1" "$RESTORE_STATUS"
assert_equals "makes no tool calls on invalid choice" "" "$RESTORE_CALLS"
assert_contains "reports invalid choice" "Invalid choice" "$RESTORE_OUTPUT"

# 5. Choice 2 restores FedRAMP/IL2 in 2-networking-a-fedramp using config.env.
run_restore "${ISO_ROOT}/scripts/restore.sh" $'y\n2\n'
assert_equals "choice 2 exits 0" "0" "$RESTORE_STATUS"
assert_contains "choice 2 undeletes hub host" "gcloud projects undelete pfx-net-hub-host" "$RESTORE_CALLS"
assert_contains "choice 2 undeletes prod spoke" "gcloud projects undelete pfx-prod-net-host" "$RESTORE_CALLS"
assert_contains "choice 2 links billing via GA gcloud billing" "gcloud billing projects link pfx-net-hub-host --billing-account 000000-AAAAAA-000000" "$RESTORE_CALLS"
assert_contains "choice 2 imports hub-project in 2-networking-a-fedramp" \
  "terraform (${ISO_ROOT}/fast/stages-aw/2-networking-a-fedramp) import module.hub-project.google_project.project[0] pfx-net-hub-host" \
  "$RESTORE_CALLS"
assert_not_contains "choice 2 does not invoke kms restore" "gcloud kms" "$RESTORE_CALLS"

# 6. Choice 3 restores IL4/IL5 in 2-networking-b-il5-ngfw including KMS.
run_restore "${ISO_ROOT}/scripts/restore.sh" $'y\n3\n'
assert_equals "choice 3 exits 0" "0" "$RESTORE_STATUS"
assert_contains "choice 3 undeletes vdss host" "gcloud projects undelete pfx-net-vdss-host" "$RESTORE_CALLS"
assert_contains "choice 3 imports vdss-host-project in 2-networking-b-il5-ngfw" \
  "terraform (${ISO_ROOT}/fast/stages-aw/2-networking-b-il5-ngfw) import module.vdss-host-project.google_project.project[0] pfx-net-vdss-host" \
  "$RESTORE_CALLS"
assert_contains "choice 3 restores kms key version" \
  "gcloud kms keys versions restore 1 --location=us-east4 --keyring=vdss-keyring --key=default --project=pfx-net-vdss-host" \
  "$RESTORE_CALLS"
assert_contains "choice 3 enables kms key version" \
  "gcloud kms keys versions enable 1 --location=us-east4 --keyring=vdss-keyring --key=default --project=pfx-net-vdss-host" \
  "$RESTORE_CALLS"
assert_contains "choice 3 imports kms keyring" \
  "terraform (${ISO_ROOT}/fast/stages-aw/2-networking-b-il5-ngfw) import module.kms.google_kms_key_ring.default[0] projects/pfx-net-vdss-host/locations/us-east4/keyRings/vdss-keyring" \
  "$RESTORE_CALLS"
assert_contains "choice 3 imports kms crypto key" \
  'terraform ('"${ISO_ROOT}"'/fast/stages-aw/2-networking-b-il5-ngfw) import module.kms.google_kms_crypto_key.default["default"] projects/pfx-net-vdss-host/locations/us-east4/keyRings/vdss-keyring/cryptoKeys/default' \
  "$RESTORE_CALLS"

# 7. Real scripts/restore.sh runs from repo checkout with exported env vars
# when no local gitignored scripts/config.env overrides exported inputs.
if [[ ! -f "${REPO_ROOT}/scripts/config.env" ]]; then
  run_restore "$RESTORE" $'y\n3\n' \
    PREFIX="real" BILLING_ACCOUNT="111111-BBBBBB-111111" REGION="us-central1"
  assert_equals "real scripts/restore.sh exits 0" "0" "$RESTORE_STATUS"
  assert_contains "real scripts/restore.sh imports in repo 2-networking-b-il5-ngfw" \
    "terraform (${REPO_ROOT}/fast/stages-aw/2-networking-b-il5-ngfw) import module.vdss-host-project.google_project.project[0] real-net-vdss-host" \
    "$RESTORE_CALLS"
fi

# 8. Choice 3 rejects missing REGION before running gcloud or terraform.
cat > "${ISO_ROOT}/scripts/config.env" << 'EOF'
PREFIX="pfx"
BILLING_ACCOUNT="000000-AAAAAA-000000"
EOF
run_restore "${ISO_ROOT}/scripts/restore.sh" $'y\n3\n'
assert_equals "choice 3 fails when REGION is unset" "1" "$RESTORE_STATUS"
assert_equals "choice 3 makes no tool calls when REGION is unset" "" "$RESTORE_CALLS"

# Restore valid config.env for dynamic spoke discovery tests.
cat > "${ISO_ROOT}/scripts/config.env" << 'EOF'
PREFIX="pfx"
BILLING_ACCOUNT="000000-AAAAAA-000000"
REGION="us-east4"
EOF
mkdir -p \
  "${ISO_ROOT}/fast/stages-aw/0-bootstrap" \
  "${ISO_ROOT}/fast/stages-aw/1-resman"

# 9. RESTORE_ENVS comma-separated override discovers custom environments.
run_restore "${ISO_ROOT}/scripts/restore.sh" $'y\n2\n' RESTORE_ENVS="Dev,Stage,Prod"
assert_equals "RESTORE_ENVS comma list exits 0" "0" "$RESTORE_STATUS"
assert_contains "RESTORE_ENVS undeletes Dev spoke" "gcloud projects undelete pfx-dev-net-host" "$RESTORE_CALLS"
assert_contains "RESTORE_ENVS undeletes Stage spoke" "gcloud projects undelete pfx-stage-net-host" "$RESTORE_CALLS"
assert_contains "RESTORE_ENVS undeletes Prod spoke" "gcloud projects undelete pfx-prod-net-host" "$RESTORE_CALLS"
assert_contains "RESTORE_ENVS imports Dev spoke" \
  'import module.env-spoke-projects["Dev"].google_project.project[0] pfx-dev-net-host' \
  "$RESTORE_CALLS"
assert_contains "RESTORE_ENVS imports Stage spoke" \
  'import module.env-spoke-projects["Stage"].google_project.project[0] pfx-stage-net-host' \
  "$RESTORE_CALLS"
assert_not_contains "RESTORE_ENVS skips fallback Test spoke" "pfx-test-net-host" "$RESTORE_CALLS"
assert_not_contains "RESTORE_ENVS skips fallback Int spoke" "pfx-int-net-host" "$RESTORE_CALLS"

# 10. RESTORE_ENVS space/comma mix deduplicates environment keys.
run_restore "${ISO_ROOT}/scripts/restore.sh" $'y\n2\n' RESTORE_ENVS="Sandbox  QA , Sandbox "
assert_equals "RESTORE_ENVS mixed separator exits 0" "0" "$RESTORE_STATUS"
assert_contains "RESTORE_ENVS imports Sandbox spoke" \
  'import module.env-spoke-projects["Sandbox"].google_project.project[0] pfx-sandbox-net-host' \
  "$RESTORE_CALLS"
assert_contains "RESTORE_ENVS imports QA spoke" \
  'import module.env-spoke-projects["QA"].google_project.project[0] pfx-qa-net-host' \
  "$RESTORE_CALLS"
sandbox_imports=$(printf '%s\n' "$RESTORE_CALLS" | grep -c 'module.env-spoke-projects\["Sandbox"\]' || true)
assert_equals "RESTORE_ENVS deduplicates Sandbox import" "1" "$sandbox_imports"

# 11. Stage 2 1-resman.auto.tfvars.json discovers envs_folders dynamically (including minified JSON).
cat > "${ISO_ROOT}/fast/stages-aw/2-networking-a-fedramp/1-resman.auto.tfvars.json" << 'EOF'
{"folder_ids":{"envs":{"Dev":"folders/1"}},"envs_folders":{"Dev":{"admin":"group:admins@example.com"},"PreProd":{"admin":"group:admins@example.com"},"Prod":{"admin":"group:admins@example.com"}}}
EOF
run_restore "${ISO_ROOT}/scripts/restore.sh" $'y\n2\n'
assert_equals "Stage 2 1-resman.auto.tfvars.json exits 0" "0" "$RESTORE_STATUS"
assert_contains "Stage 2 JSON preserves PreProd module key and lowercases project" \
  'import module.env-spoke-projects["PreProd"].google_project.project[0] pfx-preprod-net-host' \
  "$RESTORE_CALLS"
assert_not_contains "Stage 2 JSON skips fallback Test spoke" "pfx-test-net-host" "$RESTORE_CALLS"

# 12. RESTORE_ENVS overrides Stage 2 1-resman.auto.tfvars.json.
run_restore "${ISO_ROOT}/scripts/restore.sh" $'y\n2\n' RESTORE_ENVS="OnlyEnv"
assert_equals "RESTORE_ENVS precedence over JSON exits 0" "0" "$RESTORE_STATUS"
assert_contains "RESTORE_ENVS precedence imports OnlyEnv" \
  'import module.env-spoke-projects["OnlyEnv"].google_project.project[0] pfx-onlyenv-net-host' \
  "$RESTORE_CALLS"
assert_not_contains "RESTORE_ENVS precedence skips PreProd from JSON" "pfx-preprod-net-host" "$RESTORE_CALLS"
rm -f "${ISO_ROOT}/fast/stages-aw/2-networking-a-fedramp/1-resman.auto.tfvars.json"

# 13. Repo outputs/tfvars/1-resman.auto.tfvars.json fallback discovery.
mkdir -p "${ISO_ROOT}/outputs/tfvars"
cat > "${ISO_ROOT}/outputs/tfvars/1-resman.auto.tfvars.json" << 'EOF'
{
  "envs_folders": {
    "Lab": {},
    "Live": {}
  }
}
EOF
run_restore "${ISO_ROOT}/scripts/restore.sh" $'y\n2\n'
assert_equals "outputs/tfvars/1-resman.auto.tfvars.json exits 0" "0" "$RESTORE_STATUS"
assert_contains "outputs/tfvars imports Lab" \
  'import module.env-spoke-projects["Lab"].google_project.project[0] pfx-lab-net-host' \
  "$RESTORE_CALLS"
assert_contains "outputs/tfvars imports Live" \
  'import module.env-spoke-projects["Live"].google_project.project[0] pfx-live-net-host' \
  "$RESTORE_CALLS"
rm -rf "${ISO_ROOT}/outputs"

# 14. 0-bootstrap outputs_location discovery finds external fast-config tfvars.
mkdir -p "${TMP_TEST_DIR}/fast-config/tfvars"
cat > "${TMP_TEST_DIR}/fast-config/tfvars/1-resman.auto.tfvars.json" << 'EOF'
{
  "envs_folders": {
    "StageA": {},
    "StageB": {}
  }
}
EOF
cat > "${ISO_ROOT}/fast/stages-aw/0-bootstrap/terraform.tfvars" << EOF
outputs_location = "${TMP_TEST_DIR}/fast-config"
EOF
run_restore "${ISO_ROOT}/scripts/restore.sh" $'y\n3\n'
assert_equals "0-bootstrap outputs_location exits 0" "0" "$RESTORE_STATUS"
assert_contains "0-bootstrap outputs_location imports StageA" \
  'import module.env-spoke-projects["StageA"].google_project.project[0] pfx-stagea-net-host' \
  "$RESTORE_CALLS"
assert_contains "0-bootstrap outputs_location imports StageB" \
  'import module.env-spoke-projects["StageB"].google_project.project[0] pfx-stageb-net-host' \
  "$RESTORE_CALLS"
rm -f "${ISO_ROOT}/fast/stages-aw/0-bootstrap/terraform.tfvars"

# 14b. Tilde outputs_location expands HOME safely.
mkdir -p "${TMP_TEST_DIR}/home/fast-config/tfvars"
cat > "${TMP_TEST_DIR}/home/fast-config/tfvars/1-resman.auto.tfvars.json" << 'EOF'
{
  "envs_folders": {
    "TildeEnv": {}
  }
}
EOF
cat > "${ISO_ROOT}/fast/stages-aw/0-bootstrap/terraform.tfvars" << 'EOF'
outputs_location = "~/fast-config"
EOF
run_restore "${ISO_ROOT}/scripts/restore.sh" $'y\n2\n' HOME="${TMP_TEST_DIR}/home"
assert_equals "tilde outputs_location exits 0" "0" "$RESTORE_STATUS"
assert_contains "tilde outputs_location imports TildeEnv" \
  'import module.env-spoke-projects["TildeEnv"].google_project.project[0] pfx-tildeenv-net-host' \
  "$RESTORE_CALLS"
rm -f "${ISO_ROOT}/fast/stages-aw/0-bootstrap/terraform.tfvars"

# 15. 1-resman/terraform.tfvars HCL envs_folders discovery (ignoring comments).
cat > "${ISO_ROOT}/fast/stages-aw/1-resman/terraform.tfvars" << 'EOF'
# envs_folders = { Commented = {} }
tenants = {
  ten-1 = { admin_principal = "group:devops@example.com" }
}
envs_folders = {
  # Legacy = {}
  Alpha = {
    admin = "group:admins@example.com" # inline comment
  },
  "Beta-Env" = { admin = "group:admins@example.com" },
  Gamma = {}
}
EOF
run_restore "${ISO_ROOT}/scripts/restore.sh" $'y\n2\n'
assert_equals "1-resman HCL tfvars exits 0" "0" "$RESTORE_STATUS"
assert_contains "1-resman HCL imports Alpha" \
  'import module.env-spoke-projects["Alpha"].google_project.project[0] pfx-alpha-net-host' \
  "$RESTORE_CALLS"
assert_contains "1-resman HCL imports Beta-Env" \
  'import module.env-spoke-projects["Beta-Env"].google_project.project[0] pfx-beta-env-net-host' \
  "$RESTORE_CALLS"
assert_contains "1-resman HCL imports Gamma" \
  'import module.env-spoke-projects["Gamma"].google_project.project[0] pfx-gamma-net-host' \
  "$RESTORE_CALLS"
assert_not_contains "1-resman HCL ignores commented Legacy env" "pfx-legacy-net-host" "$RESTORE_CALLS"
assert_not_contains "1-resman HCL ignores tenants block" "pfx-ten-1-net-host" "$RESTORE_CALLS"

# 16. HCL envs_folders with null value followed by next key without trailing comma.
cat > "${ISO_ROOT}/fast/stages-aw/1-resman/terraform.tfvars" << 'EOF'
envs_folders = {
  Dev = null
  Prod = {}
}
EOF
run_restore "${ISO_ROOT}/scripts/restore.sh" $'y\n2\n'
assert_equals "HCL null value without comma exits 0" "0" "$RESTORE_STATUS"
assert_contains "HCL null value imports Dev" \
  'import module.env-spoke-projects["Dev"].google_project.project[0] pfx-dev-net-host' \
  "$RESTORE_CALLS"
assert_contains "HCL null value imports Prod" \
  'import module.env-spoke-projects["Prod"].google_project.project[0] pfx-prod-net-host' \
  "$RESTORE_CALLS"
assert_not_contains "HCL null value does not concatenate nullProd" "nullProd" "$RESTORE_CALLS"

# 17. HCL envs_folders with quoted string value followed by next key without trailing comma.
cat > "${ISO_ROOT}/fast/stages-aw/1-resman/terraform.tfvars" << 'EOF'
envs_folders = {
  Dev = "folders/123"
  Prod = {}
}
EOF
run_restore "${ISO_ROOT}/scripts/restore.sh" $'y\n2\n'
assert_equals "HCL string value without comma exits 0" "0" "$RESTORE_STATUS"
assert_contains "HCL string value imports Dev" \
  'import module.env-spoke-projects["Dev"].google_project.project[0] pfx-dev-net-host' \
  "$RESTORE_CALLS"
assert_contains "HCL string value imports Prod" \
  'import module.env-spoke-projects["Prod"].google_project.project[0] pfx-prod-net-host' \
  "$RESTORE_CALLS"
assert_not_contains "HCL string value does not leak folders/123 into key" "folders/123" "$RESTORE_CALLS"

# 18. HCL envs_folders with inline comma-separated null and object values on one line.
cat > "${ISO_ROOT}/fast/stages-aw/1-resman/terraform.tfvars" << 'EOF'
envs_folders = { Dev = null, Prod = {} }
EOF
run_restore "${ISO_ROOT}/scripts/restore.sh" $'y\n2\n'
assert_equals "HCL inline comma-separated values exits 0" "0" "$RESTORE_STATUS"
assert_contains "HCL inline comma imports Dev" \
  'import module.env-spoke-projects["Dev"].google_project.project[0] pfx-dev-net-host' \
  "$RESTORE_CALLS"
assert_contains "HCL inline comma imports Prod" \
  'import module.env-spoke-projects["Prod"].google_project.project[0] pfx-prod-net-host' \
  "$RESTORE_CALLS"
assert_not_contains "HCL inline comma does not concatenate nullProd" "nullProd" "$RESTORE_CALLS"

# 19. HCL envs_folders with multi-line nested blocks and block/line comments.
cat > "${ISO_ROOT}/fast/stages-aw/1-resman/terraform.tfvars" << 'EOF'
envs_folders = {
  /*
   * CommentedBlock = {
   *   nested = "ignored"
   * }
   */
  Dev = {
    // nested single-line comment
    nested = {
      /* inline nested block comment
         FakeNested = {} */
      tags = ["a", "b"]
    }
  }
  /* inline block comment */ "Stage-1" = null # trailing line comment
  Prod = {
    admin = "group:prod@example.com"
  }
}
EOF
run_restore "${ISO_ROOT}/scripts/restore.sh" $'y\n2\n'
assert_equals "HCL nested blocks with comments exits 0" "0" "$RESTORE_STATUS"
assert_contains "HCL nested blocks imports Dev" \
  'import module.env-spoke-projects["Dev"].google_project.project[0] pfx-dev-net-host' \
  "$RESTORE_CALLS"
assert_contains "HCL nested blocks imports Stage-1" \
  'import module.env-spoke-projects["Stage-1"].google_project.project[0] pfx-stage-1-net-host' \
  "$RESTORE_CALLS"
assert_contains "HCL nested blocks imports Prod" \
  'import module.env-spoke-projects["Prod"].google_project.project[0] pfx-prod-net-host' \
  "$RESTORE_CALLS"
assert_not_contains "HCL nested blocks ignores CommentedBlock" "CommentedBlock" "$RESTORE_CALLS"
assert_not_contains "HCL nested blocks ignores FakeNested" "FakeNested" "$RESTORE_CALLS"
assert_not_contains "HCL nested blocks ignores nested key" '["nested"]' "$RESTORE_CALLS"
assert_not_contains "HCL nested blocks ignores tags key" '["tags"]' "$RESTORE_CALLS"
rm -f "${ISO_ROOT}/fast/stages-aw/1-resman/terraform.tfvars"

# 20. HCL block comment containing envs_folders above the active envs_folders block is ignored.
cat > "${ISO_ROOT}/fast/stages-aw/1-resman/terraform.tfvars" << 'EOF'
/* envs_folders = { StaleOld = {} } */
/*
envs_folders = {
  StaleMultiline = {}
}
*/
envs_folders = {
  ActiveEnv = {}
}
EOF
run_restore "${ISO_ROOT}/scripts/restore.sh" $'y\n2\n'
assert_equals "HCL pre-block comment exits 0" "0" "$RESTORE_STATUS"
assert_contains "HCL pre-block comment imports ActiveEnv" \
  'import module.env-spoke-projects["ActiveEnv"].google_project.project[0] pfx-activeenv-net-host' \
  "$RESTORE_CALLS"
assert_not_contains "HCL pre-block comment ignores StaleOld" "StaleOld" "$RESTORE_CALLS"
assert_not_contains "HCL pre-block comment ignores StaleMultiline" "StaleMultiline" "$RESTORE_CALLS"
rm -f "${ISO_ROOT}/fast/stages-aw/1-resman/terraform.tfvars"

# 21. HCL key with newline before '=' is preserved while Dev = null\nProd = {} still resets.
cat > "${ISO_ROOT}/fast/stages-aw/1-resman/terraform.tfvars" << 'EOF'
envs_folders = {
  Staging
    = {}
  Dev = null
  Prod = {}
}
EOF
run_restore "${ISO_ROOT}/scripts/restore.sh" $'y\n2\n'
assert_equals "HCL newline before equals exits 0" "0" "$RESTORE_STATUS"
assert_contains "HCL newline before equals imports Staging" \
  'import module.env-spoke-projects["Staging"].google_project.project[0] pfx-staging-net-host' \
  "$RESTORE_CALLS"
assert_contains "HCL newline before equals imports Dev" \
  'import module.env-spoke-projects["Dev"].google_project.project[0] pfx-dev-net-host' \
  "$RESTORE_CALLS"
assert_contains "HCL newline before equals imports Prod" \
  'import module.env-spoke-projects["Prod"].google_project.project[0] pfx-prod-net-host' \
  "$RESTORE_CALLS"
rm -f "${ISO_ROOT}/fast/stages-aw/1-resman/terraform.tfvars"

# 22. Unquoted outputs_location = null returns empty and does not construct a bogus path.
cat > "${ISO_ROOT}/fast/stages-aw/0-bootstrap/terraform.tfvars" << 'EOF'
outputs_location = null
EOF
OUTPUTS_LOC_FUNC="${TMP_TEST_DIR}/parse_outputs_loc.sh"
sed -n '/^parse_hcl_outputs_location() {$/,/^}$/p' "${ISO_ROOT}/scripts/restore.sh" > "$OUTPUTS_LOC_FUNC"
NULL_LOC_OUT=$(bash -c 'source "$1"; parse_hcl_outputs_location "$2"' \
  _ "$OUTPUTS_LOC_FUNC" "${ISO_ROOT}/fast/stages-aw/0-bootstrap/terraform.tfvars")
assert_equals "parse_hcl_outputs_location returns empty for outputs_location = null" "" "$NULL_LOC_OUT"
rm -f "${ISO_ROOT}/fast/stages-aw/0-bootstrap/terraform.tfvars"

# 23. Explicit empty envs_folders = {} (HCL and JSON) returns empty and does NOT fall back to Test/Int/Prod.
cat > "${ISO_ROOT}/fast/stages-aw/1-resman/terraform.tfvars" << 'EOF'
envs_folders = {}
EOF
run_restore "${ISO_ROOT}/scripts/restore.sh" $'y\n2\n'
assert_equals "explicit empty HCL envs_folders exits 0" "0" "$RESTORE_STATUS"
assert_contains "explicit empty HCL still imports hub-project" \
  'import module.hub-project.google_project.project[0] pfx-net-hub-host' \
  "$RESTORE_CALLS"
assert_not_contains "explicit empty HCL does not fall back to Test" "pfx-test-net-host" "$RESTORE_CALLS"
assert_not_contains "explicit empty HCL does not fall back to Int" "pfx-int-net-host" "$RESTORE_CALLS"
assert_not_contains "explicit empty HCL does not fall back to Prod" "pfx-prod-net-host" "$RESTORE_CALLS"
rm -f "${ISO_ROOT}/fast/stages-aw/1-resman/terraform.tfvars"

cat > "${ISO_ROOT}/fast/stages-aw/2-networking-a-fedramp/1-resman.auto.tfvars.json" << 'EOF'
{"envs_folders": {}}
EOF
run_restore "${ISO_ROOT}/scripts/restore.sh" $'y\n2\n'
assert_equals "explicit empty JSON envs_folders exits 0" "0" "$RESTORE_STATUS"
assert_not_contains "explicit empty JSON does not fall back to Test" "pfx-test-net-host" "$RESTORE_CALLS"
assert_not_contains "explicit empty JSON does not fall back to Int" "pfx-int-net-host" "$RESTORE_CALLS"
assert_not_contains "explicit empty JSON does not fall back to Prod" "pfx-prod-net-host" "$RESTORE_CALLS"
rm -f "${ISO_ROOT}/fast/stages-aw/2-networking-a-fedramp/1-resman.auto.tfvars.json"

echo ""
echo "Summary: ${TEST_COUNT} restore.sh unit tests run, ${FAIL_COUNT} failures."

if [[ ${FAIL_COUNT} -gt 0 ]]; then
  exit 1
fi
exit 0
