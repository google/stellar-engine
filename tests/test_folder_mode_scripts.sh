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

COMMON_FUNCTIONS="${REPO_ROOT}/scripts/common-functions.sh"
DEPLOY_SH="${REPO_ROOT}/scripts/deploy.sh"
DESTROY_SH="${REPO_ROOT}/scripts/destroy.sh"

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
    echo "  [FAIL] ${desc} (expected '${expected}', got '${actual}')"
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

echo "==> Running multi-enclave / folder-mode script guard tests"

TMP_TEST_DIR=$(mktemp -d)
trap 'rm -rf "$TMP_TEST_DIR"' EXIT

# ---------------------------------------------------------------------------
# 1. load_bootstrap_enclave_settings defaults, tfvars parsing, and overrides
# ---------------------------------------------------------------------------
EMPTY_BOOT="${TMP_TEST_DIR}/empty_boot"
mkdir -p "$EMPTY_BOOT"

DEFAULT_OUT=$(bash -c '
  source "$1"
  PREFIX="acme"
  load_bootstrap_enclave_settings "$2"
  printf "%s|%s|%s|%s|%s|%s|%s|%s|%s\n" \
    "$ENCLAVE_ENV" "$BOOTSTRAP_PREFIX" "$DEPLOY_ORG_CUSTOM_ROLES" \
    "$DEPLOY_ORG_IAM" "$DEPLOY_ORG_LOGGING_SINKS" "$DEPLOY_ORG_POLICIES" \
    "$DEPLOY_ORG_POLICY_CUSTOM_CONSTRAINTS" "$EXISTING_ENCLAVE_FOLDER_ID" \
    "$IS_ENCLAVE_FOLDER_MODE"
' _ "$COMMON_FUNCTIONS" "$EMPTY_BOOT")
assert_equals "defaults preserve single-org prod mode" \
  "prod|acme-prod|true|true|true|true|true||false" "$DEFAULT_OUT"

ENCLAVE_BOOT="${TMP_TEST_DIR}/enclave_boot"
mkdir -p "$ENCLAVE_BOOT"
cat > "${ENCLAVE_BOOT}/terraform.tfvars" << 'EOF'
# Multi-enclave Stage 0 config
prefix = "acmedev"
env    = "dev" # non-prod enclave token

deploy_org_resources = {
  audit_config            = false
  custom_roles            = false
  iam                     = false
  logging_settings        = false
  logging_sinks           = false
  org_policies            = false
  workforce_identity_pool = false
}

assured_workloads = {
  regime             = "IL5"
  location           = "us-east4"
  existing_folder_id = "folders/123456789012"
}
EOF

ENCLAVE_OUT=$(bash -c '
  source "$1"
  PREFIX="acmedev"
  load_bootstrap_enclave_settings "$2"
  printf "%s|%s|%s|%s|%s|%s|%s|%s|%s|%s\n" \
    "$ENCLAVE_ENV" "$BOOTSTRAP_PREFIX" "$DEPLOY_ORG_CUSTOM_ROLES" \
    "$DEPLOY_ORG_IAM" "$DEPLOY_ORG_LOGGING_SINKS" "$DEPLOY_ORG_POLICIES" \
    "$DEPLOY_ORG_POLICY_CUSTOM_CONSTRAINTS" "$EXISTING_ENCLAVE_FOLDER_ID" \
    "$TARGET_ENCLAVE_FOLDER_ID" "$IS_ENCLAVE_FOLDER_MODE"
' _ "$COMMON_FUNCTIONS" "$ENCLAVE_BOOT")
assert_equals "parses tfvars env, deploy_org_resources, and existing_folder_id" \
  "dev|acmedev-dev|false|false|false|false|false|folders/123456789012|folders/123456789012|true" \
  "$ENCLAVE_OUT"

# Decoupled custom constraints (#742): org_policies=false, org_policy_custom_constraints=true
DECOUPLED_BOOT="${TMP_TEST_DIR}/decoupled_boot"
mkdir -p "$DECOUPLED_BOOT"
cat > "${DECOUPLED_BOOT}/terraform.tfvars" << 'EOF'
deploy_org_resources = {
  org_policies                  = false
  org_policy_custom_constraints = true
}
assured_workloads = {
  provisioned_resources_parent = "folders/555666777"
}
EOF

DECOUPLED_OUT=$(bash -c '
  source "$1"
  PREFIX="acme"
  load_bootstrap_enclave_settings "$2"
  printf "%s|%s|%s|%s\n" \
    "$DEPLOY_ORG_POLICIES" "$DEPLOY_ORG_POLICY_CUSTOM_CONSTRAINTS" \
    "$PROVISIONED_RESOURCES_PARENT" "$TARGET_ENCLAVE_FOLDER_ID"
' _ "$COMMON_FUNCTIONS" "$DECOUPLED_BOOT")
assert_equals "honors decoupled org_policy_custom_constraints and provisioned_resources_parent" \
  "false|true|folders/555666777|folders/555666777" "$DECOUPLED_OUT"

# Re-reading after tfvars is written updates defaults without locking stale values
REFRESH_BOOT="${TMP_TEST_DIR}/refresh_boot"
mkdir -p "$REFRESH_BOOT"
REFRESH_OUT=$(bash -c '
  source "$1"
  PREFIX="acme"
  load_bootstrap_enclave_settings "$2"
  first="${ENCLAVE_ENV}:${DEPLOY_ORG_IAM}"
  cat > "${2}/terraform.tfvars" << "TFEOF"
env = "stage"
deploy_org_resources = {
  iam = false
}
TFEOF
  load_bootstrap_enclave_settings "$2"
  printf "%s->%s:%s\n" "$first" "$ENCLAVE_ENV" "$DEPLOY_ORG_IAM"
' _ "$COMMON_FUNCTIONS" "$REFRESH_BOOT")
assert_equals "re-reading terraform.tfvars updates discovered enclave settings" \
  "prod:true->stage:false" "$REFRESH_OUT"

# FOLDER_MODE=true shorthand sets all org flags to false when tfvars omits them
FOLDER_MODE_OUT=$(bash -c '
  source "$1"
  PREFIX="acme"
  FOLDER_MODE=true
  load_bootstrap_enclave_settings "$2"
  printf "%s|%s|%s|%s|%s|%s\n" \
    "$DEPLOY_ORG_CUSTOM_ROLES" "$DEPLOY_ORG_IAM" "$DEPLOY_ORG_LOGGING_SINKS" \
    "$DEPLOY_ORG_POLICIES" "$DEPLOY_ORG_POLICY_CUSTOM_CONSTRAINTS" "$IS_ENCLAVE_FOLDER_MODE"
' _ "$COMMON_FUNCTIONS" "$EMPTY_BOOT")
assert_equals "FOLDER_MODE=true disables all org-level flags by default" \
  "false|false|false|false|false|true" "$FOLDER_MODE_OUT"

# 0-bootstrap.auto.tfvars.json fallback derives env and deploy_org_resources
JSON_BOOT="${TMP_TEST_DIR}/json_boot"
mkdir -p "$JSON_BOOT"
cat > "${JSON_BOOT}/0-bootstrap.auto.tfvars.json" << 'EOF'
{
  "automation": {
    "project_id": "acmedev-qa-iac-core-0"
  },
  "deploy_org_resources": {
    "custom_roles": false,
    "iam": false,
    "logging_sinks": false,
    "org_policies": false
  }
}
EOF
JSON_OUT=$(bash -c '
  source "$1"
  PREFIX="acmedev"
  load_bootstrap_enclave_settings "$2"
  printf "%s|%s|%s|%s\n" \
    "$ENCLAVE_ENV" "$BOOTSTRAP_PREFIX" "$DEPLOY_ORG_IAM" "$DEPLOY_ORG_POLICIES"
' _ "$COMMON_FUNCTIONS" "$JSON_BOOT")
assert_equals "derives env and org flags from 0-bootstrap.auto.tfvars.json" \
  "qa|acmedev-qa|false|false" "$JSON_OUT"

# ---------------------------------------------------------------------------
# 2. deploy.sh helper guards (org cleanup, org imports, targeted AW apply)
# ---------------------------------------------------------------------------
DEPLOY_FUNCS="${TMP_TEST_DIR}/deploy_funcs.sh"
sed -n \
  '/^cleanup_existing_org_bootstrap_resources() {$/,/^}$/p;/^import_existing_org_bootstrap_resources() {$/,/^}$/p;/^run_targeted_enclave_folder_apply() {$/,/^}$/p;/^cleanup_old_deployment_files() {$/,/^}$/p' \
  "$DEPLOY_SH" > "$DEPLOY_FUNCS"

DEPLOY_LOG="${TMP_TEST_DIR}/deploy_calls.log"
: > "$DEPLOY_LOG"
TEST_LOG="$DEPLOY_LOG" bash -c '
  source "$1"
  source "$2"
  ORGANIZATION_ID="123456789012"
  DEPLOY_ORG_CUSTOM_ROLES="false"
  DEPLOY_ORG_LOGGING_SINKS="false"
  EXISTING_ENCLAVE_FOLDER_ID="folders/999888777"
  gcloud() { echo "gcloud $*" >> "$TEST_LOG"; return 0; }
  terraform() { echo "terraform $*" >> "$TEST_LOG"; return 0; }
  terraform_safe() { echo "terraform_safe $*" >> "$TEST_LOG"; return 0; }
  handle_prompt_if() { echo "prompt $*" >> "$TEST_LOG"; return 0; }
  cleanup_existing_org_bootstrap_resources >/dev/null 2>&1
  import_existing_org_bootstrap_resources >/dev/null 2>&1
  run_targeted_enclave_folder_apply -var bootstrap_user="admin@example.com" >/dev/null 2>&1
' _ "$COMMON_FUNCTIONS" "$DEPLOY_FUNCS"
DEPLOY_CALLS=$(cat "$DEPLOY_LOG")
assert_equals "deploy.sh enclave mode makes zero org gcloud/terraform import or targeted AW calls" \
  "" "$DEPLOY_CALLS"

# Partial mode: custom_roles=true, logging_sinks=false, no existing_folder_id
: > "$DEPLOY_LOG"
TEST_LOG="$DEPLOY_LOG" bash -c '
  source "$1"
  source "$2"
  ORGANIZATION_ID="123456789012"
  DEPLOY_ORG_CUSTOM_ROLES="true"
  DEPLOY_ORG_LOGGING_SINKS="false"
  EXISTING_ENCLAVE_FOLDER_ID=""
  gcloud() { echo "gcloud $*" >> "$TEST_LOG"; return 0; }
  terraform() {
    echo "terraform $*" >> "$TEST_LOG"
    if [[ "${1:-}" == "state" ]]; then return 1; fi
    return 0
  }
  terraform_safe() { echo "terraform_safe $*" >> "$TEST_LOG"; return 0; }
  handle_prompt_if() { return 1; }
  cleanup_existing_org_bootstrap_resources >/dev/null 2>&1
  import_existing_org_bootstrap_resources >/dev/null 2>&1
  run_targeted_enclave_folder_apply -var bootstrap_user="admin@example.com" >/dev/null 2>&1
' _ "$COMMON_FUNCTIONS" "$DEPLOY_FUNCS"
DEPLOY_PARTIAL_CALLS=$(cat "$DEPLOY_LOG")
assert_contains "deploy.sh partial mode checks/imports org custom roles when enabled" \
  "gcloud iam roles describe" "$DEPLOY_PARTIAL_CALLS"
assert_not_contains "deploy.sh partial mode skips org logging sinks when disabled" \
  "logging sinks" "$DEPLOY_PARTIAL_CALLS"
assert_contains "deploy.sh runs targeted AW apply when existing_folder_id is empty" \
  "terraform_safe apply -auto-approve -target=google_assured_workloads_workload.primary" \
  "$DEPLOY_PARTIAL_CALLS"

# cleanup_old_deployment_files handles non-prod <prefix>-<env> across all stages
CLEANUP_REPO="${TMP_TEST_DIR}/cleanup_repo"
mkdir -p "${CLEANUP_REPO}/scripts" \
  "${CLEANUP_REPO}/fast/stages-aw/0-bootstrap/.terraform" \
  "${CLEANUP_REPO}/fast/stages-aw/1-resman"

cat > "${CLEANUP_REPO}/fast/stages-aw/0-bootstrap/0-bootstrap-providers.tf" << 'EOF'
terraform {
  backend "gcs" {
    bucket                      = "oldencl-dev-iac-core-bootstrap-0"
    impersonate_service_account = "oldencl-dev-bootstrap-0@oldencl-dev-iac-core-0.iam.gserviceaccount.com"
  }
}
provider "google" {
  alias   = "billing"
  project = "oldencl-dev-iac-core-0"
}
# oldencl-dev-resman-0 and oldencl-security-0
EOF

cat > "${CLEANUP_REPO}/fast/stages-aw/0-bootstrap/0-bootstrap.auto.tfvars.json" << 'EOF'
{
  "automation": {
    "project_id": "oldencl-dev-iac-core-0"
  }
}
EOF

cat > "${CLEANUP_REPO}/fast/stages-aw/0-bootstrap/terraform.tfstate.backup" << 'EOF'
{"project_id": "oldencl-dev-iac-core-0"}
EOF

cat > "${CLEANUP_REPO}/fast/stages-aw/0-bootstrap/.terraform/terraform.tfstate" << 'EOF'
{"backend": {"type": "gcs", "config": {"bucket": "oldencl-dev-iac-core-0"}}}
EOF

cat > "${CLEANUP_REPO}/fast/stages-aw/1-resman/0-globals.auto.tfvars.json" << 'EOF'
{"prefix": "newencl"}
EOF

cat > "${CLEANUP_REPO}/fast/stages-aw/1-resman/0-bootstrap.auto.tfvars.json" << 'EOF'
{"automation": {"project_id": "newencl-stage-iac-core-0"}}
EOF

CLEANUP_LOG="${TMP_TEST_DIR}/cleanup_calls.log"
: > "$CLEANUP_LOG"
TEST_LOG="$CLEANUP_LOG" bash -c '
  source "$1"
  source "$2"
  SCRIPT_DIR="$3"
  PREFIX="newencl"
  BOOTSTRAP_PREFIX="newencl-stage"
  handle_prompt_if() { echo "prompt $*" >> "$TEST_LOG"; return 0; }
  cleanup_old_deployment_files >/dev/null 2>&1
' _ "$COMMON_FUNCTIONS" "$DEPLOY_FUNCS" "${CLEANUP_REPO}/scripts"

UPDATED_PROVIDERS=$(cat "${CLEANUP_REPO}/fast/stages-aw/0-bootstrap/0-bootstrap-providers.tf")
assert_contains "cleanup_old_deployment_files rewrites non-prod iac-core bucket and project" \
  "newencl-stage-iac-core-bootstrap-0" "$UPDATED_PROVIDERS"
assert_contains "cleanup_old_deployment_files rewrites non-prod bootstrap SA" \
  "newencl-stage-bootstrap-0@newencl-stage-iac-core-0.iam.gserviceaccount.com" "$UPDATED_PROVIDERS"
assert_contains "cleanup_old_deployment_files rewrites non-prod resman and security refs" \
  "newencl-stage-resman-0 and newencl-security-0" "$UPDATED_PROVIDERS"
assert_not_contains "cleanup_old_deployment_files leaves zero oldencl-dev refs in providers.tf" \
  "oldencl-dev" "$UPDATED_PROVIDERS"
assert_equals "cleanup_old_deployment_files removes old non-prod auto.tfvars.json" \
  "missing" "$([[ -f "${CLEANUP_REPO}/fast/stages-aw/0-bootstrap/0-bootstrap.auto.tfvars.json" ]] && echo present || echo missing)"
assert_equals "cleanup_old_deployment_files removes old non-prod state backup" \
  "missing" "$([[ -f "${CLEANUP_REPO}/fast/stages-aw/0-bootstrap/terraform.tfstate.backup" ]] && echo present || echo missing)"
assert_equals "cleanup_old_deployment_files removes stale .terraform cache" \
  "missing" "$([[ -d "${CLEANUP_REPO}/fast/stages-aw/0-bootstrap/.terraform" ]] && echo present || echo missing)"
assert_equals "cleanup_old_deployment_files preserves matching non-prod auto.tfvars.json" \
  "present" "$([[ -f "${CLEANUP_REPO}/fast/stages-aw/1-resman/0-bootstrap.auto.tfvars.json" ]] && echo present || echo missing)"
assert_equals "cleanup_old_deployment_files preserves matching 0-globals.auto.tfvars.json" \
  "present" "$([[ -f "${CLEANUP_REPO}/fast/stages-aw/1-resman/0-globals.auto.tfvars.json" ]] && echo present || echo missing)"

# Second pass with only matching newencl-stage files should not prompt for cleanup
mkdir -p "${CLEANUP_REPO}/fast/stages-aw/0-bootstrap/.terraform"
cat > "${CLEANUP_REPO}/fast/stages-aw/0-bootstrap/.terraform/terraform.tfstate" << 'EOF'
{"backend": {"type": "gcs", "config": {"bucket": "newencl-stage-iac-core-0"}}}
EOF
: > "$CLEANUP_LOG"
TEST_LOG="$CLEANUP_LOG" bash -c '
  source "$1"
  source "$2"
  SCRIPT_DIR="$3"
  PREFIX="newencl"
  BOOTSTRAP_PREFIX="newencl-stage"
  handle_prompt_if() { echo "prompt $*" >> "$TEST_LOG"; return 0; }
  cleanup_old_deployment_files >/dev/null 2>&1
' _ "$COMMON_FUNCTIONS" "$DEPLOY_FUNCS" "${CLEANUP_REPO}/scripts"
assert_equals "cleanup_old_deployment_files does not flag matching non-prod deployment files" \
  "" "$(cat "$CLEANUP_LOG")"
assert_equals "cleanup_old_deployment_files preserves matching non-prod .terraform cache" \
  "present" "$([[ -d "${CLEANUP_REPO}/fast/stages-aw/0-bootstrap/.terraform" ]] && echo present || echo missing)"

# ---------------------------------------------------------------------------
# 3. destroy.sh helper guards (custom constraints, setIAM, Stage 0 retry, AW)
# ---------------------------------------------------------------------------
DESTROY_FUNCS="${TMP_TEST_DIR}/destroy_funcs.sh"
sed -n \
  '/^disable_org_policies_for_destroy() {$/,/^}$/p;/^cleanup_org_custom_constraints_after_destroy() {$/,/^}$/p;/^restore_destroy_iam_permissions() {$/,/^}$/p' \
  "$DESTROY_SH" > "$DESTROY_FUNCS"

DESTROY_LOG="${TMP_TEST_DIR}/destroy_calls.log"
: > "$DESTROY_LOG"
TEST_LOG="$DESTROY_LOG" bash -c '
  source "$1"
  source "$2"
  ORGANIZATION_ID="123456789012"
  PREFIX="acmedev"
  DEPLOY_ORG_POLICIES="false"
  DEPLOY_ORG_POLICY_CUSTOM_CONSTRAINTS="false"
  promptUser() { echo "prompt $*" >> "$TEST_LOG"; return 0; }
  safe_delete() { echo "safe_delete $*" >> "$TEST_LOG"; return 0; }
  gcloud_safe() { echo "gcloud_safe $*" >> "$TEST_LOG"; return 0; }
  gcloud() { echo "gcloud $*" >> "$TEST_LOG"; return 0; }
  sleep() { :; }
  disable_org_policies_for_destroy >/dev/null 2>&1
  cleanup_org_custom_constraints_after_destroy >/dev/null 2>&1
' _ "$COMMON_FUNCTIONS" "$DESTROY_FUNCS"
DESTROY_ENCLAVE_CALLS=$(cat "$DESTROY_LOG")
assert_equals "destroy.sh folder mode skips all org custom constraint mutations" \
  "" "$DESTROY_ENCLAVE_CALLS"

# Decoupled custom constraints: org_policies=false, org_policy_custom_constraints=true
: > "$DESTROY_LOG"
TEST_LOG="$DESTROY_LOG" bash -c '
  source "$1"
  source "$2"
  ORGANIZATION_ID="123456789012"
  PREFIX="acmedev"
  DEPLOY_ORG_POLICIES="false"
  DEPLOY_ORG_POLICY_CUSTOM_CONSTRAINTS="true"
  promptUser() { return 0; }
  safe_delete() { echo "safe_delete $*" >> "$TEST_LOG"; return 0; }
  gcloud_safe() { echo "gcloud_safe $*" >> "$TEST_LOG"; return 0; }
  gcloud() { echo "gcloud $*" >> "$TEST_LOG"; return 0; }
  sleep() { :; }
  disable_org_policies_for_destroy >/dev/null 2>&1
' _ "$COMMON_FUNCTIONS" "$DESTROY_FUNCS"
DESTROY_DECOUPLED_CALLS=$(cat "$DESTROY_LOG")
assert_contains "destroy.sh decoupled mode deletes custom constraint when enabled" \
  "safe_delete custom-constraint custom.kmsRotationacmedev --organization=123456789012" \
  "$DESTROY_DECOUPLED_CALLS"
assert_not_contains "destroy.sh decoupled mode never toggles org compute.requireOsLogin" \
  "compute.requireOsLogin" "$DESTROY_DECOUPLED_CALLS"

# restore_destroy_iam_permissions in folder mode invokes setIAM.sh --folder
MOCK_REPO="${TMP_TEST_DIR}/mock_repo"
mkdir -p "${MOCK_REPO}/scripts" "${MOCK_REPO}/fast/stages-aw/0-bootstrap"
cat > "${MOCK_REPO}/fast/stages-aw/0-bootstrap/setIAM.sh" << 'EOF'
#!/bin/bash
echo "setIAM.sh $*" >> "$TEST_LOG"
echo "No new roles to add. User already has all specified roles."
EOF
chmod +x "${MOCK_REPO}/fast/stages-aw/0-bootstrap/setIAM.sh"

: > "$DESTROY_LOG"
TEST_LOG="$DESTROY_LOG" bash -c '
  source "$1"
  source "$2"
  SCRIPT_DIR="$3"
  ORGANIZATION_ID="123456789012"
  DEPLOYER_EMAIL_ADDRESS="enclave-admin@example.com"
  DEPLOY_ORG_IAM="false"
  TARGET_ENCLAVE_FOLDER_ID="folders/555666777"
  gcloud() {
    echo "gcloud $*" >> "$TEST_LOG"
    case "$*" in
      *"config list"*) echo "enclave-admin@example.com" ;;
      *"resource-manager folders get-iam-policy 555666777"*)
        printf "roles/resourcemanager.projectDeleter\nroles/resourcemanager.folderAdmin\nroles/owner\n"
        ;;
    esac
  }
  promptUser() { echo "prompt $*" >> "$TEST_LOG"; return 1; }
  restore_destroy_iam_permissions >/dev/null 2>&1
' _ "$COMMON_FUNCTIONS" "$DESTROY_FUNCS" "${MOCK_REPO}/scripts"
DESTROY_IAM_CALLS=$(cat "$DESTROY_LOG")
assert_contains "destroy.sh folder mode invokes setIAM.sh --folder" \
  "setIAM.sh --folder folders/555666777 enclave-admin@example.com" "$DESTROY_IAM_CALLS"
assert_contains "destroy.sh folder mode checks folder IAM policy" \
  "gcloud resource-manager folders get-iam-policy 555666777" "$DESTROY_IAM_CALLS"
assert_not_contains "destroy.sh folder mode makes zero organization IAM calls" \
  "gcloud organizations" "$DESTROY_IAM_CALLS"

# restore_destroy_iam_permissions fails fast without sleeping when setIAM.sh fails
FAIL_MOCK_REPO="${TMP_TEST_DIR}/fail_mock_repo"
mkdir -p "${FAIL_MOCK_REPO}/scripts" "${FAIL_MOCK_REPO}/fast/stages-aw/0-bootstrap"
cat > "${FAIL_MOCK_REPO}/fast/stages-aw/0-bootstrap/setIAM.sh" << 'EOF'
#!/bin/bash
echo "setIAM.sh $*" >> "$TEST_LOG"
echo "ERROR: permission denied"
exit 1
EOF
chmod +x "${FAIL_MOCK_REPO}/fast/stages-aw/0-bootstrap/setIAM.sh"

: > "$DESTROY_LOG"
ORG_FAIL_STATUS=0
ORG_FAIL_OUT=$(TEST_LOG="$DESTROY_LOG" bash -c '
  source "$1"
  source "$2"
  SCRIPT_DIR="$3"
  ORGANIZATION_ID="123456789012"
  DEPLOYER_EMAIL_ADDRESS="admin@example.com"
  DEPLOY_ORG_IAM="true"
  sleep() { echo "sleep $*" >> "$TEST_LOG"; }
  gcloud() { echo "gcloud $*" >> "$TEST_LOG"; }
  restore_destroy_iam_permissions
' _ "$COMMON_FUNCTIONS" "$DESTROY_FUNCS" "${FAIL_MOCK_REPO}/scripts" 2>&1) || ORG_FAIL_STATUS=$?
assert_equals "restore_destroy_iam_permissions org branch exits non-zero when setIAM.sh fails" \
  "1" "$ORG_FAIL_STATUS"
assert_not_contains "restore_destroy_iam_permissions org branch does not sleep on setIAM.sh failure" \
  "sleep" "$(cat "$DESTROY_LOG")"
assert_not_contains "restore_destroy_iam_permissions org branch does not log success on failure" \
  "updated successfully" "$ORG_FAIL_OUT"

: > "$DESTROY_LOG"
FOLDER_FAIL_STATUS=0
FOLDER_FAIL_OUT=$(TEST_LOG="$DESTROY_LOG" bash -c '
  source "$1"
  source "$2"
  SCRIPT_DIR="$3"
  ORGANIZATION_ID="123456789012"
  DEPLOYER_EMAIL_ADDRESS="enclave-admin@example.com"
  DEPLOY_ORG_IAM="false"
  TARGET_ENCLAVE_FOLDER_ID="folders/555666777"
  sleep() { echo "sleep $*" >> "$TEST_LOG"; }
  gcloud() { echo "gcloud $*" >> "$TEST_LOG"; }
  restore_destroy_iam_permissions
' _ "$COMMON_FUNCTIONS" "$DESTROY_FUNCS" "${FAIL_MOCK_REPO}/scripts" 2>&1) || FOLDER_FAIL_STATUS=$?
assert_equals "restore_destroy_iam_permissions folder branch exits non-zero when setIAM.sh fails" \
  "1" "$FOLDER_FAIL_STATUS"
assert_not_contains "restore_destroy_iam_permissions folder branch does not sleep on setIAM.sh failure" \
  "sleep" "$(cat "$DESTROY_LOG")"
assert_not_contains "restore_destroy_iam_permissions folder branch does not log success on failure" \
  "updated successfully" "$FOLDER_FAIL_OUT"

# Stage 0 retry block routes through restore_destroy_iam_permissions instead of
# calling setIAM.sh directly at organization scope.
STAGE0_RETRY_BLOCK="${TMP_TEST_DIR}/stage0_retry.sh"
sed -n '/^  if promptUser "Did you receive any errors deleting projects or Assured Workloads resources?"; then$/,/^  fi$/p' \
  "$DESTROY_SH" > "$STAGE0_RETRY_BLOCK"
assert_not_contains "destroy.sh Stage 0 retry block does not call setIAM.sh directly" \
  "setIAM.sh" "$(cat "$STAGE0_RETRY_BLOCK")"

: > "$DESTROY_LOG"
TEST_LOG="$DESTROY_LOG" bash -c '
  source "$1"
  source "$2"
  SCRIPT_DIR="$3"
  ORGANIZATION_ID="123456789012"
  DEPLOYER_EMAIL_ADDRESS="enclave-admin@example.com"
  DEPLOY_ORG_IAM="false"
  TARGET_ENCLAVE_FOLDER_ID="folders/555666777"
  promptUser() { return 0; }
  release_project_metadata_from_state() { echo "release_project_metadata_from_state" >> "$TEST_LOG"; }
  terraform() { echo "terraform $*" >> "$TEST_LOG"; return 0; }
  gcloud() {
    echo "gcloud $*" >> "$TEST_LOG"
    case "$*" in
      *"config list"*) echo "enclave-admin@example.com" ;;
      *"resource-manager folders get-iam-policy 555666777"*)
        printf "roles/resourcemanager.projectDeleter\nroles/resourcemanager.folderAdmin\nroles/owner\n"
        ;;
    esac
  }
  source "$4" >/dev/null 2>&1
' _ "$COMMON_FUNCTIONS" "$DESTROY_FUNCS" "${MOCK_REPO}/scripts" "$STAGE0_RETRY_BLOCK"
STAGE0_RETRY_CALLS=$(cat "$DESTROY_LOG")
assert_contains "destroy.sh Stage 0 retry invokes setIAM.sh --folder in folder mode" \
  "setIAM.sh --folder folders/555666777 enclave-admin@example.com" "$STAGE0_RETRY_CALLS"
assert_contains "destroy.sh Stage 0 retry releases project metadata before retry destroy" \
  "release_project_metadata_from_state" "$STAGE0_RETRY_CALLS"
assert_not_contains "destroy.sh Stage 0 retry makes zero organization IAM calls in folder mode" \
  "gcloud organizations" "$STAGE0_RETRY_CALLS"

: > "$DESTROY_LOG"
TEST_LOG="$DESTROY_LOG" bash -c '
  source "$1"
  source "$2"
  SCRIPT_DIR="$3"
  ORGANIZATION_ID="123456789012"
  DEPLOYER_EMAIL_ADDRESS="enclave-admin@example.com"
  DEPLOY_ORG_IAM="false"
  TARGET_ENCLAVE_FOLDER_ID=""
  promptUser() { return 0; }
  release_project_metadata_from_state() { echo "release_project_metadata_from_state" >> "$TEST_LOG"; }
  terraform() { echo "terraform $*" >> "$TEST_LOG"; return 0; }
  gcloud() { echo "gcloud $*" >> "$TEST_LOG"; return 0; }
  source "$4" >/dev/null 2>&1
' _ "$COMMON_FUNCTIONS" "$DESTROY_FUNCS" "${MOCK_REPO}/scripts" "$STAGE0_RETRY_BLOCK"
STAGE0_RETRY_NO_FOLDER_CALLS=$(cat "$DESTROY_LOG")
assert_not_contains "destroy.sh Stage 0 retry skips setIAM.sh when folder target is unknown" \
  "setIAM.sh" "$STAGE0_RETRY_NO_FOLDER_CALLS"
assert_not_contains "destroy.sh Stage 0 retry makes zero org calls when folder target is unknown" \
  "gcloud organizations" "$STAGE0_RETRY_NO_FOLDER_CALLS"

# handle_assured_workloads_deletion skips org IAM grant when DEPLOY_ORG_IAM=false
# and skips deletion entirely when EXISTING_ENCLAVE_FOLDER_ID is set.
AW_DELETE_FUNC="${TMP_TEST_DIR}/aw_delete_func.sh"
sed -n '/^        handle_assured_workloads_deletion() {$/,/^        }$/p' "$DESTROY_SH" > "$AW_DELETE_FUNC"
AW_REGIONS_FUNC="${TMP_TEST_DIR}/aw_regions_funcs.sh"
sed -n '/^add_aw_region() {$/,/^}$/p;/^populate_aw_regions() {$/,/^}$/p;/^workload_belongs_to_enclave() {$/,/^}$/p;/^list_aw_workload_projects() {$/,/^}$/p;/^invalidate_aw_workload_inventory() {$/,/^}$/p' "$DESTROY_SH" > "$AW_REGIONS_FUNC"

: > "$DESTROY_LOG"
TEST_LOG="$DESTROY_LOG" bash -c '
  source "$1"
  source "$2"
  source "$3"
  SCRIPT_DIR="$4"
  ORGANIZATION_ID="123456789012"
  PREFIX="encl1"
  DEPLOY_ORG_IAM="false"
  EXISTING_ENCLAVE_FOLDER_ID=""
  AW_REGION="us-east4"
  REGION=""
  sleep() { :; }
  gcloud_safe() { gcloud "$@"; }
  gcloud() {
    echo "gcloud $*" >> "$TEST_LOG"
    case "$*" in
      *"config list"*) echo "enclave-admin@example.com" ;;
      *"get-iam-policy"*) echo "" ;;
      *"workloads list"*) echo "" ;;
      *) return 0 ;;
    esac
  }
  handle_assured_workloads_deletion >/dev/null 2>&1
' _ "$COMMON_FUNCTIONS" "$AW_REGIONS_FUNC" "$AW_DELETE_FUNC" "$TMP_TEST_DIR"
AW_NO_IAM_CALLS=$(cat "$DESTROY_LOG")
assert_not_contains "handle_assured_workloads_deletion skips org IAM bind when deploy_org_resources.iam=false" \
  "organizations add-iam-policy-binding" "$AW_NO_IAM_CALLS"

: > "$DESTROY_LOG"
TEST_LOG="$DESTROY_LOG" bash -c '
  source "$1"
  source "$2"
  source "$3"
  SCRIPT_DIR="$4"
  ORGANIZATION_ID="123456789012"
  PREFIX="encl1"
  EXISTING_ENCLAVE_FOLDER_ID="folders/999000111"
  gcloud() { echo "gcloud $*" >> "$TEST_LOG"; return 0; }
  gcloud_safe() { echo "gcloud_safe $*" >> "$TEST_LOG"; return 0; }
  handle_assured_workloads_deletion >/dev/null 2>&1
' _ "$COMMON_FUNCTIONS" "$AW_REGIONS_FUNC" "$AW_DELETE_FUNC" "$TMP_TEST_DIR"
AW_ADOPTED_CALLS=$(cat "$DESTROY_LOG")
assert_equals "handle_assured_workloads_deletion skips all gcloud calls for adopted existing_folder_id" \
  "" "$AW_ADOPTED_CALLS"

# FINAL ASSURED WORKLOADS CLEANUP skips workload deletion when EXISTING_ENCLAVE_FOLDER_ID is set
FINAL_SWEEP_BLOCK="${TMP_TEST_DIR}/final_sweep.sh"
sed -n '/^  # List and handle enclave-scoped workloads across configured regions$/,/^  # Custom Constraint Cleanup$/p' "$DESTROY_SH" |
  sed '$d' > "$FINAL_SWEEP_BLOCK"

: > "$DESTROY_LOG"
TEST_LOG="$DESTROY_LOG" bash -c '
  source "$1"
  source "$2"
  ORGANIZATION_ID="123456789012"
  PREFIX="encl1"
  AW_FOLDER_ID="folders/999000111"
  EXISTING_ENCLAVE_FOLDER_ID="folders/999000111"
  AW_REGIONS=("us-east4")
  gcloud() { echo "gcloud $*" >> "$TEST_LOG"; return 0; }
  gcloud_safe() { echo "gcloud_safe $*" >> "$TEST_LOG"; return 0; }
  source "$3" >/dev/null 2>&1
' _ "$COMMON_FUNCTIONS" "$AW_REGIONS_FUNC" "$FINAL_SWEEP_BLOCK"
FINAL_ADOPTED_CALLS=$(cat "$DESTROY_LOG")
assert_equals "FINAL ASSURED WORKLOADS CLEANUP preserves adopted existing_folder_id workload" \
  "" "$FINAL_ADOPTED_CALLS"

echo ""
echo "Summary: ${TEST_COUNT} folder-mode script tests run, ${FAIL_COUNT} failures."

if [[ ${FAIL_COUNT} -gt 0 ]]; then
  exit 1
fi
exit 0
