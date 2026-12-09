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
DESTROY="${REPO_ROOT}/scripts/destroy.sh"
RESTORE="${REPO_ROOT}/scripts/restore.sh"
SANDBOX="${REPO_ROOT}/tools/create_e2e_sandbox.sh"
MOCKS="${REPO_ROOT}/generate-mocks.sh"

TEST_COUNT=0
FAIL_COUNT=0

check() {
  local desc="$1"
  shift
  TEST_COUNT=$((TEST_COUNT + 1))
  if "$@"; then
    echo "  [PASS] ${desc}"
  else
    echo "  [FAIL] ${desc}"
    FAIL_COUNT=$((FAIL_COUNT + 1))
  fi
}

check_not() {
  local desc="$1"
  shift
  TEST_COUNT=$((TEST_COUNT + 1))
  if ! "$@"; then
    echo "  [PASS] ${desc}"
  else
    echo "  [FAIL] ${desc}"
    FAIL_COUNT=$((FAIL_COUNT + 1))
  fi
}

check_equals() {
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

echo "==> Running automation script tests"

TMP_TEST_DIR=$(mktemp -d)
trap 'rm -rf "$TMP_TEST_DIR"' EXIT

# 1. destroy.sh assigns variables without eval
check_not "destroy.sh does not call eval" \
  grep -qE '(^|[;&|[:space:]])eval[[:space:]]' "$DESTROY"

# 2. The config prompts of destroy.sh store typed input literally. The block
# between the two anchor lines runs here against the shared functions, with
# one hostile answer per prompt on stdin.
PROMPT_BLOCK="${TMP_TEST_DIR}/prompt_block.sh"
sed -n '/^    gcloud organizations list$/,/^    echo "--- Configuration Summary ---"$/p' "$DESTROY" |
  sed '1d;$d' > "$PROMPT_BLOCK"
PROMPT_COUNT=$(grep -c 'Enter your\|Enter the' "$PROMPT_BLOCK" || true)
check "destroy.sh config prompt block is found" [ "$PROMPT_COUNT" -gt 0 ]

MARKER="${TMP_TEST_DIR}/injected"
QUOTE_ANSWER="x\"; touch ${MARKER}; echo \""
SUBST_ANSWER="\$(touch ${MARKER})"
ANSWERS="${TMP_TEST_DIR}/answers"
{
  printf '%s\n' "$QUOTE_ANSWER" "$SUBST_ANSWER"
  for ((i = 2; i < PROMPT_COUNT; i++)); do
    printf 'value-%s\n' "$i"
  done
} > "$ANSWERS"

VALUES="${TMP_TEST_DIR}/values"
set +e
bash -c 'source "$1"; source "$2"; printf "%s\n" "$BILLING_ACCOUNT" "$BOOTSTRAP_PROJECT_ID" > "$3"' \
  _ "$COMMON_FUNCTIONS" "$PROMPT_BLOCK" "$VALUES" < "$ANSWERS" > /dev/null 2>&1
PROMPT_STATUS=$?
set -e
check_equals "destroy.sh config prompts complete" "0" "$PROMPT_STATUS"
check_not "destroy.sh config prompts do not execute typed input" [ -e "$MARKER" ]
check_equals "destroy.sh config prompts keep double quotes and semicolons" \
  "$QUOTE_ANSWER" "$(sed -n 1p "$VALUES" 2> /dev/null)"
check_equals "destroy.sh config prompts keep command substitutions" \
  "$SUBST_ANSWER" "$(sed -n 2p "$VALUES" 2> /dev/null)"

set +e
bash -c 'source "$1"; source "$2"; exit 0' _ "$COMMON_FUNCTIONS" "$PROMPT_BLOCK" \
  < /dev/null > /dev/null 2>&1
EOF_STATUS=$?
set -e
check_equals "destroy.sh config prompts stop when stdin closes" "1" "$EOF_STATUS"

# 3. mark_stage_complete sets the session flag and persists it
STAGE_FUNCTION="${TMP_TEST_DIR}/mark_stage_complete.sh"
sed -n '/^mark_stage_complete() {$/,/^}$/p' "$DESTROY" > "$STAGE_FUNCTION"
STAGE_FLAG=$(bash -c 'log_info() { :; }; source "$1"; SCRIPT_DIR="$2"; PREFIX=testpx
mark_stage_complete STAGE_2; printf "%s" "${STAGE_2_DESTROYED:-}"' _ "$STAGE_FUNCTION" "$TMP_TEST_DIR")
check_equals "mark_stage_complete sets the stage flag" "true" "$STAGE_FLAG"
check "mark_stage_complete persists the stage flag" \
  grep -qx 'STAGE_2_DESTROYED=true' "${TMP_TEST_DIR}/state/last_operation_testpx.env"

# 4. restore.sh has no import with a placeholder key and no resource ID
check_not "restore.sh has no terraform import with a literal {} key" \
  grep -qF '[\"{}\"]' "$RESTORE"

# 5. create_e2e_sandbox.sh creates main.tf with touch
# shellcheck disable=SC2016  # the pattern is the literal script line
check "create_e2e_sandbox.sh creates main.tf with touch" \
  grep -qxF 'touch "${DEST}/main.tf"' "$SANDBOX"

# 6. generate-mocks.sh only writes into stage directories that exist
STAGE_PATHS=$(grep -oE 'fast/stages-aw/[^/"[:space:]]+' "$MOCKS" | sort -u)
check "generate-mocks.sh references stage directories" [ -n "$STAGE_PATHS" ]
while IFS= read -r stage_path; do
  check "generate-mocks.sh target ${stage_path} exists" [ -d "${REPO_ROOT}/${stage_path}" ]
done <<< "$STAGE_PATHS"

# 7. generate-mocks.sh skips stages that check in versions.tf
MOCK_ROOT="${TMP_TEST_DIR}/mocks"
while IFS= read -r stage_path; do
  mkdir -p "${MOCK_ROOT}/${stage_path}"
done <<< "$STAGE_PATHS"
cp "$MOCKS" "${MOCK_ROOT}/generate-mocks.sh"
VERSIONED_STAGE=$(head -n 1 <<< "$STAGE_PATHS")
touch "${MOCK_ROOT}/${VERSIONED_STAGE}/versions.tf"
echo "stale" > "${MOCK_ROOT}/${VERSIONED_STAGE}/mock-versions.tf"
check "generate-mocks.sh runs against a stage tree" \
  bash "${MOCK_ROOT}/generate-mocks.sh"
check_not "generate-mocks.sh removes mock-versions.tf next to versions.tf" \
  [ -e "${MOCK_ROOT}/${VERSIONED_STAGE}/mock-versions.tf" ]
while IFS= read -r stage_path; do
  [[ "$stage_path" == "$VERSIONED_STAGE" ]] && continue
  check "generate-mocks.sh writes ${stage_path}/mock-versions.tf" \
    [ -f "${MOCK_ROOT}/${stage_path}/mock-versions.tf" ]
done <<< "$STAGE_PATHS"

# 8. destroy.sh scopes AW_REGIONS to configured locations by default and scans
# all 44 documented locations only when SCAN_ALL_AW_REGIONS=true.
AW_REGIONS_FUNC="${TMP_TEST_DIR}/aw_regions_funcs.sh"
sed -n '/^add_aw_region() {$/,/^}$/p;/^populate_aw_regions() {$/,/^}$/p;/^workload_belongs_to_enclave() {$/,/^}$/p;/^list_aw_workload_projects() {$/,/^}$/p;/^invalidate_aw_workload_inventory() {$/,/^}$/p' "$DESTROY" > "$AW_REGIONS_FUNC"
check "destroy.sh AW region and enclave helpers are found" [ -s "$AW_REGIONS_FUNC" ]

AW_SCOPED_OUT=$(bash -c 'source "$1"; SCRIPT_DIR="$2"; AW_REGION="US-EAST5"; REGION="europe-west3"; SCAN_ALL_AW_REGIONS=""
populate_aw_regions; printf "%s\n" "${AW_REGIONS[@]}"' _ "$AW_REGIONS_FUNC" "$TMP_TEST_DIR")
check_equals "default AW_REGIONS places AW_REGION first in lowercase" "us-east5" "$(printf '%s\n' "$AW_SCOPED_OUT" | sed -n 1p)"
check_equals "default AW_REGIONS places REGION second in lowercase" "europe-west3" "$(printf '%s\n' "$AW_SCOPED_OUT" | sed -n 2p)"
check_equals "default AW_REGIONS scans only the 2 configured regions" "2" "$(printf '%s\n' "$AW_SCOPED_OUT" | wc -l | tr -d '[:space:]')"

AW_DEFAULT_OUT=$(bash -c 'source "$1"; SCRIPT_DIR="$2"; AW_REGION=""; REGION=""; SCAN_ALL_AW_REGIONS=""
populate_aw_regions; printf "%s\n" "${AW_REGIONS[@]}"' _ "$AW_REGIONS_FUNC" "$TMP_TEST_DIR")
check_equals "default AW_REGIONS falls back to us-east4 only when unconfigured" "us-east4" "$AW_DEFAULT_OUT"

AW_OUT=$(bash -c 'source "$1"; SCRIPT_DIR="$2"; AW_REGION="US-EAST5"; REGION="europe-west3"; SCAN_ALL_AW_REGIONS="true"
populate_aw_regions; printf "%s\n" "${AW_REGIONS[@]}"' _ "$AW_REGIONS_FUNC" "$TMP_TEST_DIR")

check_equals "SCAN_ALL_AW_REGIONS=true places AW_REGION first in lowercase" "us-east5" "$(printf '%s\n' "$AW_OUT" | sed -n 1p)"
check_equals "SCAN_ALL_AW_REGIONS=true places REGION second in lowercase" "europe-west3" "$(printf '%s\n' "$AW_OUT" | sed -n 2p)"
for expected_loc in us europe ca us-east4 us-east5 us-south1 us-west1 us-west2 us-west3 us-west4 us-central1 us-east1 northamerica-northeast1 europe-west3 australia-southeast1 asia-northeast1 me-central2 africa-south1; do
  check "SCAN_ALL_AW_REGIONS=true includes ${expected_loc}" grep -qx "$expected_loc" <<< "$AW_OUT"
done
check_equals "AW_REGIONS deduplicates configured us-east5" "1" "$(grep -cx 'us-east5' <<< "$AW_OUT")"
check_equals "AW_REGIONS deduplicates configured europe-west3" "1" "$(grep -cx 'europe-west3' <<< "$AW_OUT")"
AW_COUNT=$(printf '%s\n' "$AW_OUT" | wc -l | tr -d '[:space:]')
check "SCAN_ALL_AW_REGIONS=true covers all 44 documented Assured Workloads locations" [ "$AW_COUNT" -ge 44 ]
check_not "destroy.sh has no hardcoded AW_REGION:-us-east4 fallback" \
  grep -q 'AW_REGION:-us-east4' "$DESTROY"

# Test bootstrap location discovery in populate_aw_regions (scoped default)
ISO_AW_SCRIPTS="${TMP_TEST_DIR}/iso_aw/scripts"
ISO_AW_BOOT="${TMP_TEST_DIR}/iso_aw/fast/stages-aw/0-bootstrap"
mkdir -p "$ISO_AW_SCRIPTS" "$ISO_AW_BOOT"
cat > "${ISO_AW_BOOT}/terraform.tfvars" << 'EOF'
assured_workloads = {
  regime   = "EU_DATA_BOUNDARY_AND_SUPPORT"
  location = "europe-west4"
}
EOF
AW_BOOT_OUT=$(bash -c 'source "$1"; SCRIPT_DIR="$2"; AW_REGION=""; REGION=""; SCAN_ALL_AW_REGIONS=""
populate_aw_regions; printf "%s\n" "${AW_REGIONS[@]}"' _ "$AW_REGIONS_FUNC" "$ISO_AW_SCRIPTS")
check_equals "AW_REGIONS prioritizes 0-bootstrap location when env vars unset" \
  "europe-west4" "$(printf '%s\n' "$AW_BOOT_OUT" | sed -n 1p)"
check_equals "AW_REGIONS scopes strictly to discovered 0-bootstrap location by default" \
  "1" "$(printf '%s\n' "$AW_BOOT_OUT" | wc -l | tr -d '[:space:]')"

# Test handle_assured_workloads_deletion deletes ONLY enclave-matching workload,
# skips unrelated org workloads, and pre-cleans numeric CONSUMER_PROJECT IDs.
AW_DELETE_FUNC="${TMP_TEST_DIR}/aw_delete_func.sh"
sed -n '/^        handle_assured_workloads_deletion() {$/,/^        }$/p' "$DESTROY" > "$AW_DELETE_FUNC"
check "destroy.sh handle_assured_workloads_deletion is found" [ -s "$AW_DELETE_FUNC" ]
AW_DEL_LOG="${TMP_TEST_DIR}/aw_del.log"
set +e
TEST_TMP_DIR="$TMP_TEST_DIR" TEST_AW_DEL_LOG="$AW_DEL_LOG" bash -c '
  source "$1"
  source "$2"
  SCRIPT_DIR="$TEST_TMP_DIR"
  ORGANIZATION_ID="123456789012"
  PREFIX="encl1"
  AW_FOLDER_ID=""
  AW_REGION="europe-west3"
  REGION=""
  AW_INVENTORY_LOADED="true"
  AW_WORKLOAD_INVENTORY=("europe-west3	wl-1	555000111")
  log_info() { :; }
  log_warn() { :; }
  log_error() { :; }
  sleep() { :; }
  gcloud_safe() { gcloud "$@"; }
  gcloud() {
    echo "$*" >> "$TEST_AW_DEL_LOG"
    case "$*" in
      *"config list"*) echo "admin@example.com" ;;
      *"get-iam-policy"*) echo "roles/assuredworkloads.admin user:admin@example.com" ;;
      *"workloads list"*"--location=europe-west3"*)
        printf "organizations/123456789012/locations/europe-west3/workloads/wl-foreign\tStellarEngine-other\t222333444\n"
        if [[ ! -f "${TEST_TMP_DIR}/deleted_eu" ]]; then
          printf "organizations/123456789012/locations/europe-west3/workloads/wl-1\tStellarEngine-encl1\t555000111\n"
        fi
        ;;
      *"workloads describe"*"wl-1"*"--flatten=resources[]"*)
        printf "CONSUMER_FOLDER\t555000111\n"
        printf "CONSUMER_PROJECT\t888777666\n"
        ;;
      *"workloads delete"*"wl-1"*"--location=europe-west3"*)
        touch "${TEST_TMP_DIR}/deleted_eu"
        return 0
        ;;
      *) return 0 ;;
    esac
  }
  handle_assured_workloads_deletion
  printf "inv_loaded=%s\n" "$AW_INVENTORY_LOADED" >> "$TEST_AW_DEL_LOG"
' _ "$AW_REGIONS_FUNC" "$AW_DELETE_FUNC"
AW_DEL_STATUS=$?
set -e
check_equals "handle_assured_workloads_deletion succeeds for europe-west3 enclave workload" "0" "$AW_DEL_STATUS"
check "handle_assured_workloads_deletion deletes enclave workload in europe-west3" \
  grep -q 'assured workloads delete organizations/123456789012/locations/europe-west3/workloads/wl-1 --location=europe-west3' "$AW_DEL_LOG"
check_not "handle_assured_workloads_deletion skips unrelated foreign workload" \
  grep -q 'wl-foreign' "$AW_DEL_LOG"
check "handle_assured_workloads_deletion pre-cleans numeric CONSUMER_PROJECT ID" \
  grep -q 'projects delete 888777666' "$AW_DEL_LOG"
check "handle_assured_workloads_deletion invalidates AW inventory cache after delete" \
  grep -qx 'inv_loaded=false' "$AW_DEL_LOG"

# Test FINAL ASSURED WORKLOADS CLEANUP also skips unrelated org workloads
FINAL_SWEEP_BLOCK="${TMP_TEST_DIR}/final_sweep.sh"
sed -n '/^  # List and handle enclave-scoped workloads across configured regions$/,/^  # Custom Constraint Cleanup$/p' "$DESTROY" |
  sed '$d' > "$FINAL_SWEEP_BLOCK"
check "destroy.sh FINAL ASSURED WORKLOADS CLEANUP block is found" [ -s "$FINAL_SWEEP_BLOCK" ]
FINAL_SWEEP_LOG="${TMP_TEST_DIR}/final_sweep.log"
set +e
TEST_TMP_DIR="$TMP_TEST_DIR" TEST_FINAL_LOG="$FINAL_SWEEP_LOG" bash -c '
  source "$1"
  ORGANIZATION_ID="123456789012"
  PREFIX="encl1"
  AW_FOLDER_ID="folders/999000111"
  AW_REGIONS=("us-east4")
  log_info() { :; }
  log_warn() { :; }
  log_error() { :; }
  sleep() { :; }
  wait_for_project_deletion() { :; }
  clean_folder_recursive() { :; }
  gcloud_safe() { gcloud "$@"; }
  gcloud() {
    echo "$*" >> "$TEST_FINAL_LOG"
    case "$*" in
      *"workloads list"*"--location=us-east4"*)
        printf "organizations/123456789012/locations/us-east4/workloads/wl-other-org\tStellarEngine-prod-other\t444555666\n"
        if [[ ! -f "${TEST_TMP_DIR}/deleted_final" ]]; then
          printf "organizations/123456789012/locations/us-east4/workloads/wl-folder-match\tCustomName\t999000111\n"
        fi
        ;;
      *"workloads delete"*"wl-folder-match"*"--location=us-east4"*)
        touch "${TEST_TMP_DIR}/deleted_final"
        return 0
        ;;
      *) return 0 ;;
    esac
  }
  source "$2"
' _ "$AW_REGIONS_FUNC" "$FINAL_SWEEP_BLOCK"
FINAL_SWEEP_STATUS=$?
set -e
check_equals "FINAL ASSURED WORKLOADS CLEANUP completes cleanly" "0" "$FINAL_SWEEP_STATUS"
check "FINAL ASSURED WORKLOADS CLEANUP deletes workload matching AW_FOLDER_ID" \
  grep -q 'assured workloads delete organizations/123456789012/locations/us-east4/workloads/wl-folder-match --location=us-east4' "$FINAL_SWEEP_LOG"
check_not "FINAL ASSURED WORKLOADS CLEANUP skips unrelated org workload" \
  grep -q 'wl-other-org' "$FINAL_SWEEP_LOG"

# 9. Orphaned-project AW lookup caches inventory once per location, matches
# CONSUMER_FOLDER ancestry, and refreshes cleanly after cache invalidation.
AW_INVENTORY_FUNCS="${TMP_TEST_DIR}/aw_inventory_funcs.sh"
sed -n '/^add_aw_region() {$/,/^}$/p;/^populate_aw_regions() {$/,/^}$/p;/^invalidate_aw_workload_inventory() {$/,/^}$/p;/^load_aw_workload_inventory() {$/,/^}$/p;/^find_aw_workload_for_project() {$/,/^}$/p' "$DESTROY" > "$AW_INVENTORY_FUNCS"
check "destroy.sh AW inventory cache helpers are found" [ -s "$AW_INVENTORY_FUNCS" ]

AW_INV_LOG="${TMP_TEST_DIR}/aw_inv.log"
AW_INV_RES="${TMP_TEST_DIR}/aw_inv.res"
set +e
TEST_TMP_DIR="$TMP_TEST_DIR" TEST_AW_INV_LOG="$AW_INV_LOG" TEST_AW_INV_RES="$AW_INV_RES" bash -c '
  set -uo pipefail
  source "$1"
  SCRIPT_DIR="$TEST_TMP_DIR"
  ORGANIZATION_ID="123456789012"
  AW_REGION="us-east4"
  REGION="europe-west3"
  SCAN_ALL_AW_REGIONS=""
  gcloud() {
    echo "$*" >> "$TEST_AW_INV_LOG"
    case "$*" in
      *"projects get-ancestors pfx-nested-proj"*)
        printf "777888999\n555000111\n"
        ;;
      *"projects get-ancestors"*)
        return 0
        ;;
      *"workloads list"*"--location=us-east4"*)
        if [[ ! -f "${TEST_TMP_DIR}/wl_us_deleted" ]]; then
          printf "organizations/123456789012/locations/us-east4/workloads/wl-us\tprojects/pfx-id-match;555000111\n"
        fi
        ;;
      *"workloads list"*"--location=europe-west3"*)
        printf "organizations/123456789012/locations/europe-west3/workloads/wl-eu\t999888777;projects/pfx-other-2\n"
        ;;
      *) return 0 ;;
    esac
  }

  # 1) Match by project ID
  if find_aw_workload_for_project "pfx-id-match" "111222333"; then
    printf "id_match=%s|%s\n" "$MATCHED_AW_LOCATION" "$MATCHED_AW_WORKLOAD" >> "$TEST_AW_INV_RES"
  else
    printf "id_match=MISS\n" >> "$TEST_AW_INV_RES"
  fi

  # 2) Match by project number
  if find_aw_workload_for_project "pfx-num-proj" "999888777"; then
    printf "num_match=%s|%s\n" "$MATCHED_AW_LOCATION" "$MATCHED_AW_WORKLOAD" >> "$TEST_AW_INV_RES"
  else
    printf "num_match=MISS\n" >> "$TEST_AW_INV_RES"
  fi

  # 3) Match nested project via CONSUMER_FOLDER ancestor ID
  if find_aw_workload_for_project "pfx-nested-proj" "333444555"; then
    printf "folder_match=%s|%s\n" "$MATCHED_AW_LOCATION" "$MATCHED_AW_WORKLOAD" >> "$TEST_AW_INV_RES"
  else
    printf "folder_match=MISS\n" >> "$TEST_AW_INV_RES"
  fi

  # 4) Non-AW project (and prefix substring of existing project/number) must miss
  if find_aw_workload_for_project "pfx-other" "999888"; then
    printf "non_aw=HIT\n" >> "$TEST_AW_INV_RES"
  else
    printf "non_aw=MISS\n" >> "$TEST_AW_INV_RES"
  fi

  # 5) Second non-AW project must also miss without re-listing
  if find_aw_workload_for_project "pfx-orphan-2" ""; then
    printf "non_aw_2=HIT\n" >> "$TEST_AW_INV_RES"
  else
    printf "non_aw_2=MISS\n" >> "$TEST_AW_INV_RES"
  fi

  printf "region_count=%s\n" "${#AW_REGIONS[@]}" >> "$TEST_AW_INV_RES"
  printf "pre_inval_calls=%s\n" "$(grep -c "assured workloads list" "$TEST_AW_INV_LOG" || true)" >> "$TEST_AW_INV_RES"

  # 6) After deleting wl-us and invalidating cache, subsequent lookup must miss
  touch "${TEST_TMP_DIR}/wl_us_deleted"
  invalidate_aw_workload_inventory
  if find_aw_workload_for_project "pfx-nested-proj" "333444555"; then
    printf "post_inval=HIT\n" >> "$TEST_AW_INV_RES"
  else
    printf "post_inval=MISS\n" >> "$TEST_AW_INV_RES"
  fi
' _ "$AW_INVENTORY_FUNCS"
AW_INV_STATUS=$?
set -e

check_equals "cached AW inventory lookup completes cleanly under set -uo pipefail" "0" "$AW_INV_STATUS"
check "cached AW inventory matches project by project ID" \
  grep -qx 'id_match=us-east4|organizations/123456789012/locations/us-east4/workloads/wl-us' "$AW_INV_RES"
check "cached AW inventory matches project by project number" \
  grep -qx 'num_match=europe-west3|organizations/123456789012/locations/europe-west3/workloads/wl-eu' "$AW_INV_RES"
check "cached AW inventory matches project nested inside CONSUMER_FOLDER ancestor" \
  grep -qx 'folder_match=us-east4|organizations/123456789012/locations/us-east4/workloads/wl-us' "$AW_INV_RES"
check "cached AW inventory returns miss for non-AW project and substring prefixes" \
  grep -qx 'non_aw=MISS' "$AW_INV_RES"
check "cached AW inventory returns miss for second non-AW project" \
  grep -qx 'non_aw_2=MISS' "$AW_INV_RES"
check "invalidated AW inventory returns miss after workload deletion" \
  grep -qx 'post_inval=MISS' "$AW_INV_RES"

PRE_INVAL_CALLS=$(awk -F= '/^pre_inval_calls=/ { print $2 }' "$AW_INV_RES")
EXPECTED_REGION_COUNT=$(awk -F= '/^region_count=/ { print $2 }' "$AW_INV_RES")
check_equals "cached AW inventory invokes gcloud workloads list exactly once per configured location before invalidation" \
  "$EXPECTED_REGION_COUNT" "$PRE_INVAL_CALLS"

# 10. destroy.sh prunes VCS/cache/venv directories when scanning for mismatched tfstate files
check "destroy.sh tfstate find prunes .git/.terraform/.venv/venv/node_modules/__pycache__" \
  grep -q '\-name "\.terraform".*\-name "\.venv".*\-name "venv".*\-name "node_modules".*\-name "__pycache__".*\-prune' "$DESTROY"

# 11. destroy.sh keeps compute.requireOsLogin enforced and instead removes the
# project metadata resources from state before each stage destroy.
check_not "destroy.sh does not change compute.requireOsLogin enforcement" \
  grep -qE 'org-policies.*compute\.requireOsLogin' "$DESTROY"

RELEASE_FUNC="${TMP_TEST_DIR}/release_metadata.sh"
sed -n '/^release_project_metadata_from_state() {$/,/^}$/p' "$DESTROY" > "$RELEASE_FUNC"
check "destroy.sh release_project_metadata_from_state is found" [ -s "$RELEASE_FUNC" ]

RELEASE_LOG="${TMP_TEST_DIR}/release.log"
RELEASE_STATE='google_compute_project_metadata.metadata_automation
google_compute_project_metadata.metadata_billing[0]
google_compute_project_metadata.metadata_log_export
google_compute_project_metadata_item.oslogin["hub"]
module.env-spoke-projects["Prod"].google_compute_project_metadata_item.default["block-project-ssh-keys"]
module.log-export-project.google_project.project[0]
module.organization.google_org_policy_policy.default["compute.requireOsLogin"]'
set +e
TEST_RELEASE_LOG="$RELEASE_LOG" TEST_RELEASE_STATE="$RELEASE_STATE" bash -c '
  source "$1"
  log_info() { echo "INFO $*" >> "$TEST_RELEASE_LOG"; }
  log_warn() { echo "WARN $*" >> "$TEST_RELEASE_LOG"; }
  terraform() {
    echo "terraform $*" >> "$TEST_RELEASE_LOG"
    if [[ "$1 $2" == "state list" ]]; then
      printf "%s\n" "$TEST_RELEASE_STATE"
    fi
  }
  release_project_metadata_from_state -lock=false
' _ "$RELEASE_FUNC"
RELEASE_STATUS=$?
set -e
check_equals "release_project_metadata_from_state succeeds" "0" "$RELEASE_STATUS"
check_equals "release_project_metadata_from_state removes every metadata address in one state rm" \
  'terraform state rm -lock=false google_compute_project_metadata.metadata_automation google_compute_project_metadata.metadata_billing[0] google_compute_project_metadata.metadata_log_export google_compute_project_metadata_item.oslogin["hub"] module.env-spoke-projects["Prod"].google_compute_project_metadata_item.default["block-project-ssh-keys"]' \
  "$(grep '^terraform state rm' "$RELEASE_LOG")"
check "release_project_metadata_from_state logs each removed address" \
  grep -qF 'INFO Removing google_compute_project_metadata.metadata_log_export from state before destroy' "$RELEASE_LOG"
check_equals "release_project_metadata_from_state logs one line per metadata address" \
  "5" "$(grep -c '^INFO Removing ' "$RELEASE_LOG")"
check_not "release_project_metadata_from_state keeps projects and org policies in state" \
  grep -qE '^terraform state rm.*(google_project\.project|google_org_policy_policy)' "$RELEASE_LOG"
check_not "release_project_metadata_from_state does not run terraform destroy" \
  grep -q '^terraform destroy' "$RELEASE_LOG"

RELEASE_EMPTY_LOG="${TMP_TEST_DIR}/release_empty.log"
set +e
TEST_RELEASE_LOG="$RELEASE_EMPTY_LOG" bash -c '
  source "$1"
  log_info() { echo "INFO $*" >> "$TEST_RELEASE_LOG"; }
  log_warn() { echo "WARN $*" >> "$TEST_RELEASE_LOG"; }
  terraform() {
    echo "terraform $*" >> "$TEST_RELEASE_LOG"
    if [[ "$1 $2" == "state list" ]]; then
      echo "module.automation-project.google_project.project[0]"
    fi
  }
  release_project_metadata_from_state
  terraform() { echo "terraform $*" >> "$TEST_RELEASE_LOG"; return 1; }
  release_project_metadata_from_state
' _ "$RELEASE_FUNC"
RELEASE_EMPTY_STATUS=$?
set -e
check_equals "release_project_metadata_from_state succeeds without metadata or state" "0" "$RELEASE_EMPTY_STATUS"
check_not "release_project_metadata_from_state skips state rm without metadata or state" \
  grep -q '^terraform state rm' "$RELEASE_EMPTY_LOG"

# Each stage releases the metadata before its first terraform destroy.
first_line() {
  { grep -nE "$1" || true; } | { grep -vE '^[0-9]+:[[:space:]]*(#|log_|echo|if promptUser)' || true; } |
    awk -F: 'NR == 1 { print $1 }'
}
STAGE_BLOCKS="${TMP_TEST_DIR}/stage_blocks"
mkdir -p "$STAGE_BLOCKS"
sed -n '/^########### Stage 3 - Security/,/^########## Stage 2 - Networking/p' "$DESTROY" > "${STAGE_BLOCKS}/3-security"
sed -n '/^destroy_networking() {$/,/^}$/p' "$DESTROY" > "${STAGE_BLOCKS}/2-networking"
sed -n '/^########### Stage 1 - Resman/,/^########### Stage 0 - Bootstrap/p' "$DESTROY" > "${STAGE_BLOCKS}/1-resman"
sed -n '/^########### Stage 0 - Bootstrap/,$p' "$DESTROY" > "${STAGE_BLOCKS}/0-bootstrap"
for stage in 3-security 2-networking 1-resman 0-bootstrap; do
  release_line=$(first_line 'release_project_metadata_from_state' < "${STAGE_BLOCKS}/${stage}")
  destroy_line=$(first_line 'terraform destroy ' < "${STAGE_BLOCKS}/${stage}")
  ordered=false
  if [[ -n "$release_line" && -n "$destroy_line" && "$release_line" -lt "$destroy_line" ]]; then
    ordered=true
  fi
  check_equals "destroy.sh ${stage} releases project metadata before terraform destroy" "true" "$ordered"
done

echo ""
echo "Summary: ${TEST_COUNT} shell unit tests run, ${FAIL_COUNT} failures."

if [[ ${FAIL_COUNT} -gt 0 ]]; then
  exit 1
fi
exit 0
