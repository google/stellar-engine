#!/bin/bash
# Copyright 2026 Google LLC
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#      http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
DEPLOY_SH="${REPO_ROOT}/blueprints/gemini-enterprise/deploy.sh"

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

echo "==> Running blueprints/gemini-enterprise/deploy.sh Unit Tests"

TMP_TEST_DIR=$(mktemp -d)
trap 'rm -rf "$TMP_TEST_DIR"' EXIT

# Source deploy.sh without executing main_menu (restoring nounset afterwards).
set +u
# shellcheck source=../blueprints/gemini-enterprise/deploy.sh
source "$DEPLOY_SH"
set -euo pipefail

# 1. update_tfvar_string escapes /, &, \, and quotes without corrupting comments.
TFVARS_FILE="${TMP_TEST_DIR}/terraform.tfvars"
cat > "$TFVARS_FILE" << 'EOF'
# prefix = "comment-keep"
other_prefix = "keep-other"
prefix = "old"
environment = "dev"
terraform_state_bucket = "old-bucket"
custom_domain = "old-domain"
EOF

update_tfvar_string "$TFVARS_FILE" "prefix" 'a/b&c\d"e'
update_tfvar_string "$TFVARS_FILE" "environment" 'prod&1/2'
update_tfvar_string "$TFVARS_FILE" "terraform_state_bucket" 'my-bucket/sub&1'
update_tfvar_string "$TFVARS_FILE" "custom_domain" 'lit-${var.x}-%{if true}y%{endif}'

UPDATED_TFVARS=$(cat "$TFVARS_FILE")
assert_contains "preserves comment line" '# prefix = "comment-keep"' "$UPDATED_TFVARS"
assert_contains "preserves other_prefix key" 'other_prefix = "keep-other"' "$UPDATED_TFVARS"
assert_contains "escapes special chars in prefix" 'prefix = "a/b&c\\d\"e"' "$UPDATED_TFVARS"
assert_contains "escapes & and / in environment" 'environment = "prod&1/2"' "$UPDATED_TFVARS"
assert_contains "escapes / and & in bucket" 'terraform_state_bucket = "my-bucket/sub&1"' "$UPDATED_TFVARS"
assert_contains "escapes HCL interpolation and directive sequences" 'custom_domain = "lit-$${var.x}-%%{if true}y%%{endif}"' "$UPDATED_TFVARS"

# 2. select_from_json_array validates integer bounds before $((...)) arithmetic.
SAMPLE_JSON='[{"name":"item-one"},{"name":"item-two"}]'
SEL1=$(select_from_json_array "$SAMPLE_JSON" "1" "name")
SEL2=$(select_from_json_array "$SAMPLE_JSON" "2" "name")
assert_equals "valid selection 1 returns first item" "item-one" "$SEL1"
assert_equals "valid selection 2 returns second item" "item-two" "$SEL2"

for bad_sel in 'a[0]' '$(echo pwn)' '1+1' '0' '08' '09' '010' '3' '-1' ''; do
  set +e
  BAD_OUT=$(select_from_json_array "$SAMPLE_JSON" "$bad_sel" "name" 2>&1)
  BAD_RC=$?
  set -e
  TEST_COUNT=$((TEST_COUNT + 1))
  if [[ $BAD_RC -ne 0 && -z "$BAD_OUT" ]]; then
    echo "  [PASS] rejects invalid selection '${bad_sel}'"
  else
    echo "  [FAIL] invalid selection '${bad_sel}' returned rc=${BAD_RC} out='${BAD_OUT}'"
    FAIL_COUNT=$((FAIL_COUNT + 1))
  fi
done

TEN_JSON='[{"name":"n1"},{"name":"n2"},{"name":"n3"},{"name":"n4"},{"name":"n5"},{"name":"n6"},{"name":"n7"},{"name":"n8"},{"name":"n9"},{"name":"n10"}]'
SEL10=$(select_from_json_array "$TEN_JSON" "10" "name")
assert_equals "valid selection 10 returns tenth item" "n10" "$SEL10"
set +e
BAD_010_OUT=$(select_from_json_array "$TEN_JSON" "010" "name" 2>&1)
BAD_010_RC=$?
set -e
TEST_COUNT=$((TEST_COUNT + 1))
if [[ $BAD_010_RC -ne 0 && -z "$BAD_010_OUT" ]]; then
  echo "  [PASS] rejects zero-padded 010 on 10-item array without octal coercion"
else
  echo "  [FAIL] zero-padded 010 returned rc=${BAD_010_RC} out='${BAD_010_OUT}'"
  FAIL_COUNT=$((FAIL_COUNT + 1))
fi

# 3. validate_schema_file_path enforces directory boundary including sibling prefixes.
BASE_WORK="${TMP_TEST_DIR}/work"
SIBLING_WORK="${TMP_TEST_DIR}/work-other"
mkdir -p "${BASE_WORK}/nested" "${SIBLING_WORK}"
printf '{}' > "${BASE_WORK}/schema.json"
printf '{}' > "${BASE_WORK}/nested/schema.json"
printf '{}' > "${SIBLING_WORK}/schema.json"

set +e
validate_schema_file_path "${BASE_WORK}/schema.json" "$BASE_WORK" >/dev/null 2>&1
RC_IN_BASE=$?
validate_schema_file_path "${BASE_WORK}/nested/schema.json" "$BASE_WORK" >/dev/null 2>&1
RC_IN_NESTED=$?
validate_schema_file_path "${SIBLING_WORK}/schema.json" "$BASE_WORK" >/dev/null 2>&1
RC_SIBLING=$?
validate_schema_file_path "${BASE_WORK}/../work/schema.json" "$BASE_WORK" >/dev/null 2>&1
RC_TRAVERSAL=$?
set -e

assert_equals "accepts schema inside base directory" "0" "$RC_IN_BASE"
assert_equals "accepts schema inside nested directory" "0" "$RC_IN_NESTED"
assert_equals "rejects sibling prefix directory" "1" "$RC_SIBLING"
assert_equals "rejects explicit parent traversal" "1" "$RC_TRAVERSAL"

# 4. curl auth header is passed via stdin (-K -) and never in argv.
DIRTY_TOK=$'example-tok\r\n"\\-clean'
SANITIZED_CFG=$(curl_auth_config "$DIRTY_TOK")
assert_equals "curl_auth_config strips CR, LF, backslash, and double quote" \
  'header = "Authorization: Bearer example-tok-clean"' "$SANITIZED_CFG"

STUB_BIN="${TMP_TEST_DIR}/bin"
mkdir -p "$STUB_BIN"
CURL_ARGV_LOG="${TMP_TEST_DIR}/curl_argv.log"
CURL_STDIN_LOG="${TMP_TEST_DIR}/curl_stdin.log"
cat > "${STUB_BIN}/curl" << 'EOF'
#!/bin/bash
printf '%s\n' "$*" > "$CURL_ARGV_LOG"
cat > "$CURL_STDIN_LOG"
printf '{"ok":true}\n200\n'
EOF
cat > "${STUB_BIN}/gcloud" << 'EOF'
#!/bin/bash
if [[ "$*" == *"print-access-token"* ]]; then
  printf 'example-test-bearer-value\r\n"\\-end\n'
fi
exit 0
EOF
chmod +x "${STUB_BIN}/curl" "${STUB_BIN}/gcloud"

# Execute an actual curl snippet extracted from deploy.sh rather than a hardcoded call.
VERTEX_SNIPPET="${TMP_TEST_DIR}/vertex_cache_snippet.sh"
{
  printf 'run_vertex_snippet() {\n'
  sed -n '/# 8\. Implicit Model Data Caching/,/# 9\. Access Policy/p' "$DEPLOY_SH"
  printf '\n}\nrun_vertex_snippet\n'
} > "$VERTEX_SNIPPET"

(
  set +u
  export PATH="${STUB_BIN}:${PATH}"
  export CURL_ARGV_LOG="$CURL_ARGV_LOG"
  export CURL_STDIN_LOG="$CURL_STDIN_LOG"
  export PROJECT_ID="mock-proj-1"
  # shellcheck disable=SC1090
  source "$VERTEX_SNIPPET" >/dev/null
)

ARGV_RECORDED=$(cat "$CURL_ARGV_LOG")
STDIN_RECORDED=$(cat "$CURL_STDIN_LOG")
assert_contains "deploy.sh curl invocation passes -K - flag" "-K -" "$ARGV_RECORDED"
assert_not_contains "deploy.sh curl argv omits bearer token" "example-test-bearer-value" "$ARGV_RECORDED"
assert_equals "deploy.sh curl stdin receives sanitized auth header config" \
  'header = "Authorization: Bearer example-test-bearer-value-end"' "$STDIN_RECORDED"

# Static verification: every curl call in deploy.sh must use -K - and curl_auth_config, never -H Authorization.
CURL_STATIC_REPORT=$(python3 - "$DEPLOY_SH" << 'PY'
import re
import sys

text = open(sys.argv[1], encoding="utf-8").read()
joined = re.sub(r"\\\n\s*", " ", text)
calls = []
for lineno, line in enumerate(joined.splitlines(), 1):
    stripped = line.lstrip()
    if stripped.startswith("#"):
        continue
    if re.search(r"\bcurl\s", stripped):
        calls.append((lineno, stripped))

missing_k = [str(ln) for ln, c in calls if "-K -" not in c or "curl_auth_config" not in c]
print(f"count={len(calls)} missing={','.join(missing_k)}")
PY
)
assert_not_contains "deploy.sh contains curl invocations" "count=0 " "$CURL_STATIC_REPORT"
MISSING_K_LIST="${CURL_STATIC_REPORT#*missing=}"
assert_equals "every curl call in deploy.sh includes -K - and curl_auth_config" "" "$MISSING_K_LIST"

set +e
ARGV_BEARER_HITS=$(grep -nE '(-H|--header)[[:space:]]+"Authorization:[[:space:]]*Bearer' "$DEPLOY_SH" || true)
set -e
assert_equals "deploy.sh contains no Authorization Bearer -H argv flags" "" "$ARGV_BEARER_HITS"

# 5. _is_managed_access_level matches exact resource boundaries.
MANAGED_STATE_SAMPLE="google_access_context_manager_access_level.status[0]"
if _is_managed_access_level "$MANAGED_STATE_SAMPLE" "us"; then
  assert_equals "rejects substring match for access level us" "false" "true"
else
  assert_equals "rejects substring match for access level us" "false" "false"
fi
if _is_managed_access_level "google_access_context_manager_access_level.us[0]" "us"; then
  assert_equals "matches exact resource name us" "true" "true"
else
  assert_equals "matches exact resource name us" "true" "false"
fi

# 6. configure_access_policies honors pre-#674 and post-#674 Stage 0/1 contracts, and configure_gemini_apps invokes post-deploy patches.
PRE674_STAGE0_DIR="${TMP_TEST_DIR}/pre674_stage0"
PRE674_STAGE1_DIR="${TMP_TEST_DIR}/pre674_stage1"
POST674_STAGE0_DIR="${TMP_TEST_DIR}/post674_stage0"
POST674_STAGE1_DIR="${TMP_TEST_DIR}/post674_stage1"
mkdir -p "$PRE674_STAGE0_DIR" "$PRE674_STAGE1_DIR" "$POST674_STAGE0_DIR" "$POST674_STAGE1_DIR"
cat > "${PRE674_STAGE0_DIR}/variables.tf" << 'EOF'
variable "lenient_device_access_levels" {
  type = list(string)
}
EOF
cat > "${PRE674_STAGE1_DIR}/load_balancer.tf" << 'EOF'
# legacy unconditional IAP condition
EOF
cat > "${POST674_STAGE0_DIR}/variables.tf" << 'EOF'
variable "analytics_kms_key_id" {
  type = string
}
variable "strict_device_access_levels" {
  type = list(string)
}
EOF
cat > "${POST674_STAGE1_DIR}/load_balancer.tf" << 'EOF'
locals {
  iap_admin_access_level = try(data.terraform_remote_state.stage_0.outputs.iap_admin_access_level, null)
}
EOF

ACM_GCLOUD_LOG="${TMP_TEST_DIR}/acm_gcloud.log"
cat > "${STUB_BIN}/gcloud" << 'EOF'
#!/bin/bash
printf '%s\n' "$*" >> "$ACM_GCLOUD_LOG"
if [[ "$*" == *"access-context-manager levels list"* ]]; then
  cat << 'LEVELS'
accessPolicies/123456/accessLevels/ip_based_access
accessPolicies/123456/accessLevels/us
accessPolicies/123456/accessLevels/my_team_ip_based_access
accessPolicies/123456/accessLevels/other_team_us
LEVELS
fi
exit 0
EOF
chmod +x "${STUB_BIN}/gcloud"

: > "$ACM_GCLOUD_LOG"
POST674_ACM_OUT=$(
  set +u
  export PATH="${STUB_BIN}:${PATH}"
  export ACM_GCLOUD_LOG="$ACM_GCLOUD_LOG"
  export STAGE_0_DIR="$POST674_STAGE0_DIR"
  export STAGE_1_DIR="$POST674_STAGE1_DIR"
  export PREFIX="my-team"
  export ACCESS_POLICY_NUMBER="123456"
  export MANAGED_ACCESS_LEVELS=""
  configure_access_policies <<< $'\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n'
)
POST674_ACM_CALLS=$(cat "$ACM_GCLOUD_LOG")
assert_contains "post-#674 configure_access_policies describes prefixed my_team_ip_based_access" \
  "access-context-manager levels describe my_team_ip_based_access --policy=123456" "$POST674_ACM_CALLS"
assert_not_contains "post-#674 configure_access_policies ignores bare us and other_team_us" \
  "Access Level 'my_team_us' already exists" "$POST674_ACM_OUT"
assert_contains "post-#674 Stage 1 prints optional-ACM IAP note" \
  "IAP will authorize IAM group members without Access Level restrictions" "$POST674_ACM_OUT"

: > "$ACM_GCLOUD_LOG"
PRE674_ACM_OUT=$(
  set +u
  export PATH="${STUB_BIN}:${PATH}"
  export ACM_GCLOUD_LOG="$ACM_GCLOUD_LOG"
  export STAGE_0_DIR="$PRE674_STAGE0_DIR"
  export STAGE_1_DIR="$PRE674_STAGE1_DIR"
  export PREFIX="my-team"
  export ACCESS_POLICY_NUMBER="123456"
  export MANAGED_ACCESS_LEVELS=""
  configure_access_policies <<< $'\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n'
)
PRE674_ACM_CALLS=$(cat "$ACM_GCLOUD_LOG")
assert_contains "pre-#674 configure_access_policies describes unprefixed ip_based_access" \
  "access-context-manager levels describe ip_based_access --policy=123456" "$PRE674_ACM_CALLS"
assert_contains "pre-#674 configure_access_policies detects unprefixed us" \
  "Access Level 'us' already exists (Unmanaged). Skipping." "$PRE674_ACM_OUT"
assert_not_contains "pre-#674 Stage 1 omits optional-ACM IAP note" \
  "IAP will authorize IAM group members without Access Level restrictions" "$PRE674_ACM_OUT"

DEPLOY_TEXT=$(cat "$DEPLOY_SH")

# Invoke configure_gemini_apps directly to verify it runs apply_gemini_app_post_deploy_patches.
CFG_APPS_PARENT="${TMP_TEST_DIR}/cfg_apps_work"
mkdir -p "${CFG_APPS_PARENT}/gemini-stage-0"
printf 'main_project_id = "mock-proj-1"\n' > "${CFG_APPS_PARENT}/gemini-stage-0/terraform.tfvars"
POST_PATCH_MARKER="${TMP_TEST_DIR}/post_patch_called.out"
cat > "${STUB_BIN}/gcloud" << 'EOF'
#!/bin/bash
if [[ "$*" == *"storage cat"* ]]; then
  printf '{"outputs":{"main_project_id":{"value":"mock-proj-1"},"compliance_regime":{"value":"IL5"}}}\n'
fi
exit 0
EOF
cat > "${STUB_BIN}/terraform" << 'EOF'
#!/bin/bash
exit 0
EOF
chmod +x "${STUB_BIN}/gcloud" "${STUB_BIN}/terraform"

(
  set +u
  cd "$CFG_APPS_PARENT" || exit 1
  export PATH="${STUB_BIN}:${PATH}"
  export BUCKET_NAME="test-bucket"
  prompt_gemini_apps() { APPS_OBJ='{"app1":{"engine_id":"eng-1"}}'; }
  apply_gemini_app_post_deploy_patches() { printf 'patched:%s' "$(basename "$(pwd)")" > "$POST_PATCH_MARKER"; }
  pause() { return 0; }
  configure_gemini_apps >/dev/null
)
assert_equals "configure_gemini_apps invokes apply_gemini_app_post_deploy_patches in gemini-stage-0" \
  "patched:gemini-stage-0" "$(cat "$POST_PATCH_MARKER")"

# 7. GCS_INDEX is populated before IMPORT_GCS conditional, and IL4/IL5 omit certificatemanager.
GCS_IMPORT_BLOCK=$(sed -n '/Does the GCS bucket already exist/,/Added GCS Data Store:/p' "$DEPLOY_SH")
GCS_INDEX_LINE=$(grep -n -m1 'GCS_INDEX=' <<<"$GCS_IMPORT_BLOCK" | cut -d: -f1 || true)
IMPORT_IF_LINE=$(grep -n -m1 'IMPORT_GCS' <<<"$GCS_IMPORT_BLOCK" | cut -d: -f1 || true)
TEST_COUNT=$((TEST_COUNT + 1))
if [[ -n "$GCS_INDEX_LINE" && -n "$IMPORT_IF_LINE" && "$GCS_INDEX_LINE" -lt "$IMPORT_IF_LINE" ]]; then
  echo "  [PASS] GCS_INDEX computed before IMPORT_GCS conditional"
else
  echo "  [FAIL] GCS_INDEX should precede IMPORT_GCS check (${GCS_INDEX_LINE:-none} vs ${IMPORT_IF_LINE:-none})"
  FAIL_COUNT=$((FAIL_COUNT + 1))
fi

assert_not_contains "IL4/IL5 API block omits unconditional certificatemanager" 'gcloud services enable discoveryengine.googleapis.com certificatemanager.googleapis.com' "$DEPLOY_TEXT"
assert_contains "certificatemanager guarded outside IL4 and IL5" 'if [[ "$COMPLIANCE_REGIME" != "IL4" && "$COMPLIANCE_REGIME" != "IL5" ]]; then' "$DEPLOY_TEXT"

# 8. apply_gemini_app_post_deploy_patches reads terraform output first, strips tfvars comments, and patches knowledgeGraphConfig.
STAGE0_MOCK_DIR="${TMP_TEST_DIR}/gemini-stage-0"
mkdir -p "$STAGE0_MOCK_DIR"
cat > "${STAGE0_MOCK_DIR}/terraform.tfvars" << 'EOF'
compliance_regime = "NONE" # overridden by terraform output below
main_project_id   = "mock-proj-1"
EOF
cat > "${STUB_BIN}/terraform" << 'EOF'
#!/bin/bash
case "$*" in
  *"output -raw main_project_id"*) printf 'mock-proj-1\n' ;;
  *"output -raw compliance_regime"*) printf 'IL5\n' ;;
  *"output -json gemini_apps_audit_logs"*) printf '{"eng-1":true}\n' ;;
  *"output -json gemini_apps_model_armor"*) printf '{"eng-1":false}\n' ;;
  *"output -raw model_armor_template_name"*) printf '' ;;
  *) exit 0 ;;
esac
EOF
chmod +x "${STUB_BIN}/terraform"
cat > "${STUB_BIN}/gcloud" << 'EOF'
#!/bin/bash
if [[ "$*" == *"print-access-token"* ]]; then
  printf 'example-test-bearer-value\n'
fi
exit 0
EOF
chmod +x "${STUB_BIN}/gcloud"
CURL_CALLS_LOG="${TMP_TEST_DIR}/curl_calls.log"
cat > "${STUB_BIN}/curl" << 'EOF'
#!/bin/bash
printf '%s\n' "$*" >> "$CURL_CALLS_LOG"
cat >/dev/null
printf '{"observabilityConfig":{"sensitiveLoggingEnabled":true}}\n200\n'
EOF
chmod +x "${STUB_BIN}/curl"

: > "$CURL_CALLS_LOG"
(
  set +u
  cd "$STAGE0_MOCK_DIR" || exit 1
  export PATH="${STUB_BIN}:${PATH}"
  export CURL_CALLS_LOG="$CURL_CALLS_LOG"
  export PROJECT_ID=""
  export COMPLIANCE_REGIME=""
  apply_gemini_app_post_deploy_patches >/dev/null
)
PATCH_CALLS=$(cat "$CURL_CALLS_LOG")
assert_contains "post-deploy patches read compliance_regime from terraform output first" 'WEB_GROUNDING_TYPE_ENTERPRISE_WEB_SEARCH' "$PATCH_CALLS"
assert_contains "post-deploy patches disable location context under IL5" '"disableLocationContext": true' "$PATCH_CALLS"
assert_contains "post-deploy patches disable Knowledge Graph for regulated regimes" 'updateMask=knowledgeGraphConfig' "$PATCH_CALLS"
assert_contains "post-deploy Knowledge Graph payload disables Private Knowledge Graph" '"enablePrivateKnowledgeGraph": false' "$PATCH_CALLS"

# Fallback to terraform.tfvars with inline # comment when terraform output is empty.
cat > "${STAGE0_MOCK_DIR}/terraform.tfvars" << 'EOF'
compliance_regime = "NONE" # inline comment must not misclassify NONE as regulated
main_project_id   = "mock-proj-1"
EOF
cat > "${STUB_BIN}/terraform" << 'EOF'
#!/bin/bash
case "$*" in
  *"output -raw main_project_id"*) printf 'mock-proj-1\n' ;;
  *"output -raw compliance_regime"*) exit 1 ;;
  *"output -json gemini_apps_audit_logs"*) printf '{"eng-1":true}\n' ;;
  *"output -json gemini_apps_model_armor"*) printf '{"eng-1":false}\n' ;;
  *"output -raw model_armor_template_name"*) printf '' ;;
  *) exit 0 ;;
esac
EOF
chmod +x "${STUB_BIN}/terraform"

: > "$CURL_CALLS_LOG"
(
  set +u
  cd "$STAGE0_MOCK_DIR" || exit 1
  export PATH="${STUB_BIN}:${PATH}"
  export CURL_CALLS_LOG="$CURL_CALLS_LOG"
  export PROJECT_ID=""
  export COMPLIANCE_REGIME=""
  apply_gemini_app_post_deploy_patches >/dev/null
)
NONE_PATCH_CALLS=$(cat "$CURL_CALLS_LOG")
assert_contains "tfvars fallback strips # comments so NONE uses GOOGLE_SEARCH" 'WEB_GROUNDING_TYPE_GOOGLE_SEARCH' "$NONE_PATCH_CALLS"
assert_not_contains "NONE regime skips knowledgeGraphConfig PATCH" 'updateMask=knowledgeGraphConfig' "$NONE_PATCH_CALLS"

# 9. connect_analytics_dashboard supports Shared VPC, pgrep -x cloud-run-proxy, and user-writable proxy log.
SSH_GCLOUD_LOG="${TMP_TEST_DIR}/ssh_gcloud.log"
cat > "${STUB_BIN}/gcloud" << 'EOF'
#!/bin/bash
printf '%s\n' "$*" >> "$SSH_GCLOUD_LOG"
exit 0
EOF
chmod +x "${STUB_BIN}/gcloud"

(
  set +u
  export PATH="${STUB_BIN}:${PATH}"
  export SSH_GCLOUD_LOG="$SSH_GCLOUD_LOG"
  hydrate_from_state() {
    export STATE_CONTENT='{
      "outputs": {
        "main_project_id": {"value": "svc-proj-1"},
        "prefix": {"value": "g4g"},
        "region": {"value": "us-east4"},
        "use_shared_vpc": {"value": true},
        "network_project_id": {"value": "net-host-1"},
        "shared_vpc_network_name": {"value": "shared-vpc"},
        "shared_vpc_subnet_name": {"value": "shared-subnet"}
      }
    }'
  }
  connect_analytics_dashboard <<< $'\n\n\n\n\n' >/dev/null
)
SSH_CALLS=$(cat "$SSH_GCLOUD_LOG")
assert_contains "Shared VPC bastion check matches exact cloud-run-proxy binary" 'pgrep -x cloud-run-proxy >/dev/null' "$SSH_CALLS"
assert_contains "Shared VPC bastion check writes proxy log under HOME" '${HOME:-/tmp}/cloud-run-proxy.log' "$SSH_CALLS"
assert_not_contains "Shared VPC bastion SSH avoids root-only /var/log redirect" '> /var/log/cloud-run-proxy.log' "$SSH_CALLS"

CREATE_GCLOUD_LOG="${TMP_TEST_DIR}/create_gcloud.log"
cat > "${STUB_BIN}/gcloud" << 'EOF'
#!/bin/bash
printf '%s\n' "$*" >> "$CREATE_GCLOUD_LOG"
if [[ "$*" == *"compute instances describe"* ]]; then
  exit 1
fi
exit 0
EOF
chmod +x "${STUB_BIN}/gcloud"

(
  set +u
  export PATH="${STUB_BIN}:${PATH}"
  export CREATE_GCLOUD_LOG="$CREATE_GCLOUD_LOG"
  sleep() { return 0; }
  hydrate_from_state() {
    export STATE_CONTENT='{
      "outputs": {
        "main_project_id": {"value": "svc-proj-1"},
        "prefix": {"value": "g4g"},
        "region": {"value": "us-east4"},
        "use_shared_vpc": {"value": true},
        "network_project_id": {"value": "net-host-1"},
        "shared_vpc_network_name": {"value": "shared-vpc"},
        "shared_vpc_subnet_name": {"value": "shared-subnet"}
      }
    }'
  }
  connect_analytics_dashboard <<< $'\n\n\n\n\n' >/dev/null
)
CREATE_CALLS=$(cat "$CREATE_GCLOUD_LOG")
assert_contains "Shared VPC bastion create passes host network path" '--network=projects/net-host-1/global/networks/shared-vpc' "$CREATE_CALLS"
assert_contains "Shared VPC bastion create passes host subnet path" '--subnet=projects/net-host-1/regions/us-east4/subnetworks/shared-subnet' "$CREATE_CALLS"

# 10. deploy_analytics_dashboard supports pre-#674, SA-only, and post-#674 analytics_build_bucket_name outputs.
BUILD_GCLOUD_LOG="${TMP_TEST_DIR}/build_gcloud.log"
cat > "${STUB_BIN}/gcloud" << 'EOF'
#!/bin/bash
printf '%s\n' "$*" >> "$BUILD_GCLOUD_LOG"
exit 0
EOF
chmod +x "${STUB_BIN}/gcloud"

: > "$BUILD_GCLOUD_LOG"
(
  set +u
  export PATH="${STUB_BIN}:${PATH}"
  export BUILD_GCLOUD_LOG="$BUILD_GCLOUD_LOG"
  docker() { return 1; }
  pause() { return 0; }
  hydrate_from_state() {
    export STATE_CONTENT='{
      "outputs": {
        "main_project_id": {"value": "svc-proj-1"},
        "analytics_dataset_id": {"value": "g4g_gemini_analytics"},
        "analytics_sa_email": {"value": "sa@svc-proj-1.iam.gserviceaccount.com"},
        "analytics_repo_name": {"value": "g4g-gemini-analytics"},
        "region": {"value": "us-east4"}
      }
    }'
  }
  deploy_analytics_dashboard </dev/null >/dev/null
)
PRE674_BUILD_CALLS=$(cat "$BUILD_GCLOUD_LOG")
assert_not_contains "pre-#674 deploy_analytics_dashboard omits --service-account on Cloud Build" '--service-account=projects/svc-proj-1/serviceAccounts/' "$PRE674_BUILD_CALLS"
assert_not_contains "pre-#674 deploy_analytics_dashboard omits --gcs-source-staging-dir" '--gcs-source-staging-dir=' "$PRE674_BUILD_CALLS"

: > "$BUILD_GCLOUD_LOG"
(
  set +u
  export PATH="${STUB_BIN}:${PATH}"
  export BUILD_GCLOUD_LOG="$BUILD_GCLOUD_LOG"
  docker() { return 1; }
  pause() { return 0; }
  hydrate_from_state() {
    export STATE_CONTENT='{
      "outputs": {
        "main_project_id": {"value": "svc-proj-1"},
        "analytics_dataset_id": {"value": "g4g_gemini_analytics"},
        "analytics_sa_email": {"value": "sa@svc-proj-1.iam.gserviceaccount.com"},
        "analytics_build_sa_email": {"value": "build@svc-proj-1.iam.gserviceaccount.com"},
        "analytics_build_bucket_name": {"value": "g4g-analytics-build-bkt"},
        "analytics_repo_name": {"value": "g4g-gemini-analytics"},
        "region": {"value": "us-east4"}
      }
    }'
  }
  deploy_analytics_dashboard </dev/null >/dev/null
)
POST674_BUILD_CALLS=$(cat "$BUILD_GCLOUD_LOG")
assert_contains "post-#674 deploy_analytics_dashboard passes custom Cloud Build SA" '--service-account=projects/svc-proj-1/serviceAccounts/build@svc-proj-1.iam.gserviceaccount.com' "$POST674_BUILD_CALLS"
assert_contains "post-#674 deploy_analytics_dashboard passes staging bucket dir" '--gcs-source-staging-dir=gs://g4g-analytics-build-bkt/source' "$POST674_BUILD_CALLS"
assert_contains "post-#674 deploy_analytics_dashboard passes log bucket dir" '--gcs-log-dir=gs://g4g-analytics-build-bkt/logs' "$POST674_BUILD_CALLS"
assert_not_contains "post-#674 deploy_analytics_dashboard omits conflicting default-buckets-behavior" '--default-buckets-behavior=' "$POST674_BUILD_CALLS"

# 11. Greenfield PREFIX default, _get_acm_prefix normalization, and pre/post-#674 tfvars emission.
assert_equals "_get_acm_prefix defaults empty PREFIX to g4g" "g4g" "$(_get_acm_prefix "")"
assert_equals "_get_acm_prefix converts hyphens" "my_team" "$(_get_acm_prefix "my-team")"
assert_equals "_get_acm_prefix prepends p_ for leading digit" "p_1gov" "$(_get_acm_prefix "1gov")"
assert_equals "_get_acm_prefix prepends p_ for leading hyphen" "p__foo" "$(_get_acm_prefix "-foo")"

GREENFIELD_PREFIX=$(
  set +u
  export IS_BROWNFIELD="false"
  export IS_CUSTOM="false"
  PREFIX=""
  PREFIX_BLOCK=$(sed -n '/# 0\. Prefix Discovery/,/^    fi$/p' "$DEPLOY_SH")
  eval "$PREFIX_BLOCK" <<< $'\n' >/dev/null
  printf '%s' "$PREFIX"
)
assert_equals "Greenfield prompt defaults empty PREFIX to g4g" "g4g" "$GREENFIELD_PREFIX"

cat > "${STUB_BIN}/gcloud" << 'EOF'
#!/bin/bash
printf '%s\n' "$*" >> "$ACM_GCLOUD_LOG"
exit 0
EOF
chmod +x "${STUB_BIN}/gcloud"
DIGIT_ACM_OUT=$(
  set +u
  export PATH="${STUB_BIN}:${PATH}"
  export ACM_GCLOUD_LOG="$ACM_GCLOUD_LOG"
  export STAGE_0_DIR="$POST674_STAGE0_DIR"
  export STAGE_1_DIR="$POST674_STAGE1_DIR"
  export PREFIX="1gov"
  export ACCESS_POLICY_NUMBER="123456"
  export MANAGED_ACCESS_LEVELS=""
  configure_access_policies <<< $'\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n'
)
assert_contains "configure_access_policies prefixes digit PREFIX with p_" "prefix: p_1gov" "$DIGIT_ACM_OUT"

TFVARS_SNIPPET=$(sed -n '/# Generate terraform.tfvars/,/Configuration generated in gemini-stage-0/p' "$DEPLOY_SH")
run_tfvars_gen() {
  local target_dir="$1"
  local stage0_contract_dir="$2"
  mkdir -p "${target_dir}/gemini-stage-0"
  (
    set +u
    cd "$target_dir" || exit 1
    export STAGE_0_DIR="$stage0_contract_dir"
    export PROJECT_ID="my-project"
    export ENVIRONMENT="dev"
    export TENANT="ten1"
    export COMPLIANCE_REGIME="FEDRAMP_HIGH"
    export CMEK_US_RESOURCES_KEY="projects/my-project/locations/us/keyRings/kr/cryptoKeys/k"
    export BUCKET_NAME="test-bucket"
    export REGION="us-east4"
    export DOMAIN="example.com"
    export PREFIX="1gov"
    export DEPLOYMENT_TYPE="iap"
    export CERT_MANAGEMENT_CHOICE="self_managed"
    export CUSTOM_DOMAIN=""
    export ACCESS_POLICY_NUMBER="123456"
    export ADMIN_GROUP="admin@example.com"
    export USER_GROUP="users@example.com"
    export ACL_IDP_TYPE="WORKFORCE_IDENTITY"
    export ACL_POOL_NAME="pool"
    export ACL_PROVIDER_ID="provider"
    export USE_SHARED_VPC="false"
    export SHARED_VPC_HOST_PROJECT=""
    export SHARED_VPC_NETWORK=""
    export SHARED_VPC_SUBNET=""
    export SHARED_VPC_PROXY_SUBNET=""
    export CREATE_DS_BOOL="false"
    export ENABLE_ANALYTICS_FLAG="true"
    export CMEK_REGIONAL_ANALYTICS_KEY="projects/my-project/locations/us-east4/keyRings/akr/cryptoKeys/ak"
    export ENABLE_DS_CMEK="true"
    export CREATE_US_ACCESS="true"
    export CREATE_IP_BASED_ACCESS="false"
    export CREATE_TIME_ACCESS="false"
    export CREATE_EXPIRE_ACCESS="false"
    export CREATE_LENIENT_DEVICE_ACCESS="false"
    export CREATE_MODERATE_DEVICE_ACCESS="false"
    export CREATE_STRICT_DEVICE_ACCESS="false"
    export ENABLE_CEP_BOOL="false"
    export ACCESS_START_DAY=""
    export ACCESS_END_DAY=""
    export ACCESS_START_HOUR=""
    export ACCESS_END_HOUR=""
    export ACCESS_TIME_ZONE=""
    export ACCESS_EXPIRATION_TIMESTAMP=""
    export ALLOWED_IPS="[]"
    export APPS_OBJ="{}"
    eval "$TFVARS_SNIPPET" >/dev/null
  )
}

run_tfvars_gen "${TMP_TEST_DIR}/stage0_gen_post674" "$POST674_STAGE0_DIR"
GEN_POST674_TFVARS=$(cat "${TMP_TEST_DIR}/stage0_gen_post674/gemini-stage-0/terraform.tfvars")
assert_contains "post-#674 tfvars persists analytics_kms_key_id" 'analytics_kms_key_id        = "projects/my-project/locations/us-east4/keyRings/akr/cryptoKeys/ak"' "$GEN_POST674_TFVARS"
assert_contains "post-#674 tfvars writes p_1gov_us in lenient_device_access_levels" 'lenient_device_access_levels    = ["accessPolicies/123456/accessLevels/p_1gov_us"]' "$GEN_POST674_TFVARS"
assert_contains "post-#674 tfvars writes p_1gov_us in strict_device_access_levels" 'strict_device_access_levels     = ["accessPolicies/123456/accessLevels/p_1gov_us"]' "$GEN_POST674_TFVARS"

run_tfvars_gen "${TMP_TEST_DIR}/stage0_gen_pre674" "$PRE674_STAGE0_DIR"
GEN_PRE674_TFVARS=$(cat "${TMP_TEST_DIR}/stage0_gen_pre674/gemini-stage-0/terraform.tfvars")
assert_not_contains "pre-#674 tfvars omits undeclared analytics_kms_key_id" 'analytics_kms_key_id' "$GEN_PRE674_TFVARS"
assert_not_contains "pre-#674 tfvars omits undeclared strict_device_access_levels" 'strict_device_access_levels' "$GEN_PRE674_TFVARS"
assert_contains "pre-#674 tfvars writes unprefixed us in lenient_device_access_levels" 'lenient_device_access_levels    = ["accessPolicies/123456/accessLevels/us"]' "$GEN_PRE674_TFVARS"

# 12. Regional keyring fallback loop and ensure_greenfield_kms_key error propagation.
cat > "${STUB_BIN}/gcloud" << 'EOF'
#!/bin/bash
case "$*" in
  *"kms keyrings describe projects/cmek-proj/locations/us-east4/keyRings/prod-us-east4"*) exit 0 ;;
  *"kms keyrings describe projects/cmek-proj/locations/us-east4/keyRings/Prod-g4g-keyring"*) exit 0 ;;
  *"kms keys describe projects/cmek-proj/locations/us-east4/keyRings/Prod-g4g-keyring/cryptoKeys/gcs"*) exit 0 ;;
  *"kms keys describe projects/cmek-proj/locations/us-east4/keyRings/Prod-g4g-keyring/cryptoKeys/analytics"*) exit 0 ;;
  *) exit 1 ;;
esac
EOF
chmod +x "${STUB_BIN}/gcloud"

REG_KR_SNIPPET=$(sed -n '/# 5\. Check State Bucket encryption first/,/^        done$/p' "$DEPLOY_SH")
FALLBACK_KEYS=$(
  set +u
  export PATH="${STUB_BIN}:${PATH}"
  export CMEK_PROJECT_ID="cmek-proj"
  export ENVIRONMENT="prod"
  export CAP_ENV="Prod"
  export TENANT="g4g"
  export REGION="us-east4"
  export STATE_BUCKET=""
  export CMEK_STATE_KEY=""
  export CMEK_REGIONAL_ANALYTICS_KEY=""
  eval "$REG_KR_SNIPPET" >/dev/null
  printf '%s|%s' "$CMEK_STATE_KEY" "$CMEK_REGIONAL_ANALYTICS_KEY"
)
assert_equals "regional keyring loop continues past empty first keyring to fallback keyring" \
  "projects/cmek-proj/locations/us-east4/keyRings/Prod-g4g-keyring/cryptoKeys/gcs|projects/cmek-proj/locations/us-east4/keyRings/Prod-g4g-keyring/cryptoKeys/analytics" \
  "$FALLBACK_KEYS"

cat > "${STUB_BIN}/gcloud" << 'EOF'
#!/bin/bash
if [[ "$*" == *"kms keyrings describe"* ]]; then
  exit 0
fi
exit 1
EOF
chmod +x "${STUB_BIN}/gcloud"

KMS_ERR_OUT=$(
  set +u
  export PATH="${STUB_BIN}:${PATH}"
  if KEY_OUT=$(ensure_greenfield_kms_key "my-project" "us" "kr" "state-key" "FEDRAMP_HIGH" 2>/dev/null); then
    printf 'rc=0:%s' "$KEY_OUT"
  else
    printf 'rc=%s:%s' "$?" "$KEY_OUT"
  fi
)
assert_equals "ensure_greenfield_kms_key propagates key creation failure under disabled set -e" "rc=1:" "$KMS_ERR_OUT"

echo ""
echo "Summary: ${TEST_COUNT} tests run, ${FAIL_COUNT} failed."
if [[ ${FAIL_COUNT} -gt 0 ]]; then
  exit 1
fi
