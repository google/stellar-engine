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

#### Use this script at your own risk. The author assumes no responsibility for any damages or losses incurred through its use.

# Enable error handling
# Note: NOT using 'set -e' because it conflicts with interactive prompt functions
# that return non-zero as part of normal operation (e.g., when user says "no")
set -o pipefail

# Global variables
SCRIPT_DIR=$( cd -- "$( dirname -- "${BASH_SOURCE[0]}" )" &> /dev/null && pwd )
cd "${SCRIPT_DIR}" || exit

# Trap to kill background jobs on exit/interrupt
cleanup_background_jobs() {
  local pids
  pids=$(jobs -p)
  if [[ -n "$pids" ]]; then
    echo "Stopping background jobs..."
    kill $pids 2>/dev/null || true
    wait $pids 2>/dev/null || true
  fi
}
trap cleanup_background_jobs EXIT INT TERM

# Source common functions
if [[ -f "${SCRIPT_DIR}/common-functions.sh" ]]; then
    # shellcheck source=experimental/common-functions.sh
    source "${SCRIPT_DIR}/common-functions.sh"
else
    # Fallback logging if common functions not available
    log_info() { echo -e "\033[0;32m[INFO]\033[0m $1"; }
    log_warn() { echo -e "\033[1;33m[WARN]\033[0m $1"; }
    log_error() { echo -e "\033[0;31m[ERROR]\033[0m $1" >&2; }
    # Fallback for gcloud_safe - just run gcloud directly
    gcloud_safe() { gcloud "$@"; }
    safe_delete() { log_warn "safe_delete not available without common-functions.sh"; return 1; }
fi

setup_logging

# Enhanced error handler with cleanup
error_handler() {
    local line_no=$1
    local exit_code=$?
    log_error "Script failed at line $line_no with exit code $exit_code"
    log_info "You may need to run clean.sh to complete cleanup"

    # Attempt to save current state
    if [[ -n "${PREFIX:-}" ]]; then
        local state_dir="${SCRIPT_DIR}/state"
        mkdir -p "$state_dir"
        echo "LAST_FAILED_OPERATION=destroy" >> "${state_dir}/last_operation_${PREFIX}.env" 2>/dev/null || true
        echo "LAST_FAILED_LINE=$line_no" >> "${state_dir}/last_operation_${PREFIX}.env" 2>/dev/null || true
    fi

    cleanup
    exit "$exit_code"
}

# Note: error_handler is already defined above, no need for setup_error_handling
# Note: error_handler is already defined above, no need for setup_error_handling
trap 'error_handler $LINENO' ERR

# Function to mark stage as complete
mark_stage_complete() {
    local stage_id=$1
    log_info "Marking $stage_id as complete..."
    # Update current session variable
    printf -v "${stage_id}_DESTROYED" '%s' true
    # Persist to file
    # Persist to file
    # Persist to file
    if [[ -n "${PREFIX:-}" ]]; then
        local state_dir="${SCRIPT_DIR}/state"
        mkdir -p "$state_dir"
        echo "${stage_id}_DESTROYED=true" >> "${state_dir}/last_operation_${PREFIX}.env"
    fi
}

# Remove Compute Engine project metadata resources from the Terraform state of
# the current stage before terraform destroy. Destroying them rewrites the
# project metadata without enable-oslogin, which compute.requireOsLogin rejects
# with "Error 412: Constraint constraints/compute.requireOsLogin violated". The
# projects that hold this metadata are deleted by the same destroy, so the
# constraint stays enforced. Extra arguments go to terraform state rm.
release_project_metadata_from_state() {
  local state_list address
  local addresses=()
  if ! state_list=$(terraform state list 2>/dev/null); then
    log_warn "Could not list Terraform state, so project metadata resources stay in state"
    return 0
  fi
  while IFS= read -r address; do
    [[ -n "$address" ]] || continue
    log_info "Removing ${address} from state before destroy because its project is deleted by this destroy"
    addresses+=("$address")
  done < <(grep -E '(^|\.)google_compute_project_metadata(_item)?\.' <<< "$state_list")
  if [[ ${#addresses[@]} -eq 0 ]]; then
    log_info "No Compute Engine project metadata resources in state"
    return 0
  fi
  terraform state rm "$@" "${addresses[@]}" || log_warn "Failed to remove project metadata resources from state, so destroy may fail on compute.requireOsLogin"
}

# Load last operation state if available


# Helper function to wait for project deletion
# Helper function to wait for project deletion
# Helper function to wait for project deletion
wait_for_project_deletion() {
  local project_id="$1"
  local max_wait=60  # 5 minutes in 5-second intervals (increased for safety)
  local wait_count=0

  while [[ $wait_count -lt $max_wait ]]; do
    if ! gcloud projects describe "$project_id" >/dev/null 2>&1; then
      log_info "Project $project_id is now deleted (404)"
      return 0
    fi
    # Check status just in case, but we really need it to be gone for folder deletion
    local state
    state=$(gcloud projects describe "$project_id" --format="value(lifecycleState)" 2>/dev/null || echo "DELETED")
    
    if [[ "$state" == "DELETED" ]] || [[ "$state" == "DELETE_REQUESTED" ]]; then
       log_info "Project $project_id is in state $state - proceeding"
       return 0
    fi
    
    log_info "Project $project_id state: $state - waiting..."
    sleep 5
    ((wait_count++))
  done

  log_warn "Project $project_id still exists after waiting"
  return 1
}

# Recursive function to clean up folders
clean_folder_recursive() {
  local folder_id="$1"
  log_info "Cleaning up folder $folder_id..."

  # 1. Delete projects in this folder
  local projects
  projects=$(gcloud projects list --filter="parent.id=$folder_id" --format="value(projectId)" 2>/dev/null || echo "")
  
  if [[ -n "$projects" ]]; then
      log_info "Found projects in folder $folder_id: $(echo "$projects" | tr '\n' ' ')"
      local pids=()
      local log_files=()
      for project in $projects; do
        local log_file
        log_file=$(mktemp)
        log_files+=("$log_file")
        (
          {
            # Remove liens
            gcloud_safe alpha resource-manager liens list --project="$project" --format="value(name)" 2>/dev/null | while read -r lien; do
              if [[ -n "$lien" ]]; then
                log_info "Removing lien $lien from project $project"
                gcloud_safe alpha resource-manager liens delete "$lien" || true
              fi
            done
            # Unlink billing
            gcloud_safe billing projects unlink "$project" 2>/dev/null || true
            # Delete project
            if ! gcloud_safe projects delete "$project" --quiet; then
              log_warn "Failed to delete project $project - checking if already deleted..."
              if gcloud projects describe "$project" >/dev/null 2>&1; then
                  log_error "Project $project still exists and could not be deleted"
              else
                  log_info "Project $project appears to be deleted already"
              fi
            else
                wait_for_project_deletion "$project"
            fi
          } > "$log_file" 2>&1
        ) &
        pids+=($!)
      done
      
      # Wait for all project deletions to complete
      log_info "Waiting for parallel project deletions in $folder_id..."
      for i in "${!pids[@]}"; do
        wait "${pids[$i]}"
        cat "${log_files[$i]}"
        rm -f "${log_files[$i]}"
      done
  else
      log_info "No projects found in folder $folder_id"
  fi

  # 2. Recurse into sub-folders (PARALLEL)
  local subfolders
  subfolders=$(gcloud resource-manager folders list --folder="$folder_id" --format="value(name)" 2>/dev/null || echo "")
  
  if [[ -n "$subfolders" ]]; then
      log_info "Found subfolders in folder $folder_id: $(echo "$subfolders" | tr '\n' ' ')"
      local folder_pids=()
      local folder_log_files=()
      for subfolder in $subfolders; do
        local subfolder_id=${subfolder##*/}
        local log_file
        log_file=$(mktemp)
        folder_log_files+=("$log_file")
        ( clean_folder_recursive "$subfolder_id" > "$log_file" 2>&1 ) &
        folder_pids+=($!)
      done
      
      log_info "Waiting for subfolder cleanups in $folder_id..."
      for i in "${!folder_pids[@]}"; do
        wait "${folder_pids[$i]}"
        cat "${folder_log_files[$i]}"
        rm -f "${folder_log_files[$i]}"
      done
  else
      log_info "No subfolders found in folder $folder_id"
  fi

  # 3. Try to delete the folder itself with retries
  local max_folder_attempts=6
  local folder_attempt=1
  
  while [[ $folder_attempt -le $max_folder_attempts ]]; do
      if gcloud_safe resource-manager folders delete "$folder_id" --quiet 2>/dev/null; then
          log_info "Folder $folder_id deleted successfully"
          break
      else
          log_warn "Attempt $folder_attempt to delete folder $folder_id failed (likely waiting for projects to fully vanish). Retrying in 10s..."
          
          # If this is the last attempt, check what's blocking it
          if [[ $folder_attempt -eq $max_folder_attempts ]]; then
              log_error "Could not delete folder $folder_id after retries."
              # Verify if it's really empty
              if gcloud projects list --filter="parent.id=$folder_id" --format="value(projectId)" --limit=1 2>/dev/null | grep -q .; then
                 log_error "Folder $folder_id is still not empty (projects remain)"
              elif gcloud resource-manager folders list --folder="$folder_id" --format="value(name)" --limit=1 2>/dev/null | grep -q .; then
                 log_error "Folder $folder_id is still not empty (subfolders remain)"
              fi
          else
              sleep 10
          fi
      fi
      ((folder_attempt++))
  done
}


# Improved prompt function with better error handling
promptUser() {
    local prompt="$1"
    shift
    local commands=("$@")

    while true; do
        echo
        log_warn "DESTRUCTIVE OPERATION: $prompt"
        echo "Please choose: [y]es / [n]o / [s]kip"
        read -r choice

        case "$choice" in
            [Yy]|[Yy][Ee][Ss])
                log_info "Executing commands..."
                for cmd in "${commands[@]}"; do
                    log_info "Running: $cmd"
                    if ! bash -c "$cmd"; then
                        log_error "Command failed: $cmd"
                        echo "Continue anyway? [y/N]"
                        read -r continue_choice
                        if [[ ! "$continue_choice" =~ ^[Yy] ]]; then
                            log_error "User chose not to continue. Exiting."
                            exit 1
                        fi
                    fi
                done
                return 0
                ;;
            [Nn]|[Nn][Oo])
                log_warn "Skipping: $prompt"
                return 1
                ;;
            [Ss]|[Ss][Kk][Ii][Pp])
                log_warn "Skipping: $prompt"
                return 255
                ;;
            *)
                log_error "Invalid choice. Please enter y, n, or s."
                ;;
        esac
    done
}

destroy_networking() {
  local bp="${BOOTSTRAP_PREFIX:-${PREFIX}-prod}"
  missing_files=()
  [[ ! -f "0-globals.auto.tfvars.json" ]] && missing_files+=("0-globals.auto.tfvars.json")
  [[ ! -f "2-networking-providers.tf" ]] && missing_files+=("2-networking-providers.tf")

  if [[ ${#missing_files[@]} -gt 0 ]]; then
      log_warn "The following config files are missing: ${missing_files[*]}"
      if promptUser "Attempt to pull from GCS?"; then
          gcloud storage cp "gs://${bp}-iac-core-outputs-0/providers/2-networking-providers.tf" ./ 2>/dev/null || log_warn "Failed to pull providers"
          gcloud storage cp "gs://${bp}-iac-core-outputs-0/tfvars/0-globals.auto.tfvars.json" ./ 2>/dev/null || log_warn "Failed to pull globals"
          gcloud storage cp "gs://${bp}-iac-core-outputs-0/tfvars/0-bootstrap.auto.tfvars.json" ./ 2>/dev/null || log_warn "Failed to pull bootstrap vars"
          gcloud storage cp "gs://${bp}-iac-core-outputs-0/tfvars/1-resman.auto.tfvars.json" ./ 2>/dev/null || log_warn "Failed to pull resman vars"
      fi
  fi

  if promptUser "Would you like to run terraform destroy?"; then
    # Ensure backend is initialized before destroy
    log_info "Initializing Terraform for Stage 2..."
    terraform init -reconfigure
    release_project_metadata_from_state
    destroy_success=false
    max_attempts=3
    attempt=1

    while [[ $attempt -le $max_attempts ]] && [[ "$destroy_success" == "false" ]]; do
      log_info "Terraform destroy attempt $attempt/$max_attempts"

      if terraform destroy -auto-approve; then
        destroy_success=true
        log_info "Terraform destroy completed successfully"
      else
        if [[ $attempt -lt $max_attempts ]]; then
          log_warn "Terraform destroy failed, checking for common issues..."

          # Check for peering errors (common during network destruction)
          if terraform show 2>/dev/null | grep -q "peering\|network" || [[ -f .terraform.tfstate.backup ]]; then
            log_warn "Likely network peering timing issues, waiting for resources to settle..."
            log_info "Waiting 60 seconds for network resource deletion..."; sleep 60
            ((attempt++))
          else
            log_warn "Terraform destroy failed with non-peering error"
            if promptUser "Would you like to retry destroy (attempt $((attempt+1))/$max_attempts)?"; then
              ((attempt++))
            else
              break
            fi
          fi
        else
          log_error "Terraform destroy failed after $max_attempts attempts"
          if promptUser "Would you like to try one more manual attempt?"; then
            terraform destroy -auto-approve && destroy_success=true
          fi
          break
        fi
      fi
    done

    if [[ "$destroy_success" == "false" ]]; then
      log_error "Unable to complete terraform destroy. Manual cleanup may be required."
    fi
  fi

  if promptUser "Would you like to delete your .terraform dir and related files?"; then
    # Comprehensive terraform cleanup for stage 2
    if [[ -d ".terraform" ]]; then
      rm -rf .terraform
      log_info "Deleted .terraform directory"
    else
      log_warn ".terraform directory does not exist"
    fi

    # Remove terraform lock file
    if [[ -f ".terraform.lock.hcl" ]]; then
      rm -f .terraform.lock.hcl
      log_info "Deleted .terraform.lock.hcl"
    else
      log_warn ".terraform.lock.hcl does not exist"
    fi

    # Remove any backup state files
    if [[ -f "terraform.tfstate.backup" ]]; then
      rm -f terraform.tfstate.backup
      log_info "Deleted terraform.tfstate.backup"
    fi
  fi
}

########### DANGER: DESTRUCTIVE OPERATIONS ############
log_warn "=== WARNING: DESTRUCTIVE SCRIPT ==="
log_warn "This script will DELETE your ENTIRE environment!"
log_warn "This includes all projects, resources, and local .terraform directories!"
echo
log_warn "Please ensure you have:"
echo "  • Backed up any important data"
echo "  • Confirmed this is the correct environment to destroy"
echo "  • Run any necessary export/backup scripts"
echo

if ! promptUser "Do you want to proceed with DESTROYING the entire environment?"; then
    log_info "Destruction cancelled by user. Exiting safely."
    exit 0
fi

# Load configuration
# Load configuration
if [ ! -f "$SCRIPT_DIR"/config.env ]; then
    log_warn "config.env file not found."
    if promptUser "Would you like to pull config.env from a previous deployment (requires knowing the prefix)?"; then
        read -r -p "Enter the prefix of the deployment: " INPUT_PREFIX
        if [[ -n "$INPUT_PREFIX" ]]; then
            local_env="${ENCLAVE_ENV:-${ENV:-prod}}"
            # Try to find the bucket
            if gcloud storage ls "gs://${INPUT_PREFIX}-${local_env}-iac-core-outputs-0/config.env" &>/dev/null; then
                gcloud storage cp "gs://${INPUT_PREFIX}-${local_env}-iac-core-outputs-0/config.env" "$SCRIPT_DIR/"
                log_info "Successfully pulled config.env"
            else
                log_error "Could not find config.env in gs://${INPUT_PREFIX}-${local_env}-iac-core-outputs-0/"
            fi
        fi
    fi
fi

if [ ! -f "$SCRIPT_DIR"/config.env ]; then
    log_warn "No config.env found. You will need to enter details manually."
fi

# Interactive Config Setup/Update
if [ ! -f "$SCRIPT_DIR"/config.env ] || promptUser "Would you like to update/overwrite your config.env file?"; then
    # Load existing values if available
    if [ -f "$SCRIPT_DIR"/config.env ]; then
        source "$SCRIPT_DIR"/config.env
    fi

    gcloud organizations list

    prompt_with_default BILLING_ACCOUNT "Enter your billing account" || exit 1
    prompt_with_default BOOTSTRAP_PROJECT_ID "Enter your bootstrap project ID" || exit 1
    prompt_with_default COMPLIANCE_REGIME "Enter the compliance regime" || exit 1
    prompt_with_default DIRECTORY_CUSTOMER_ID "Enter your directory customer ID" || exit 1
    prompt_with_default DEPLOYER_EMAIL_ADDRESS "Enter your deployer email address" || exit 1
    prompt_with_default FULLY_QUALIFIED_DOMAIN_NAME "Enter your fully qualified domain name" || exit 1
    prompt_with_default LOGGING_ALERTS_EMAIL_ADDRESS "Enter your logging alerts email address" || exit 1
    prompt_with_default ORGANIZATION_ID "Enter your organization ID" || exit 1
    prompt_with_default PREFIX "Enter your prefix" || exit 1
    prompt_with_default REGION "Enter your region" || exit 1
    prompt_with_default AW_REGION "Enter your Assured Workload region" || exit 1
    prompt_with_default TENANT_NAME "Enter your tenant name" || exit 1

    echo "--- Configuration Summary ---"
    echo "billing-account: $BILLING_ACCOUNT"
    echo "bootstrap-project-id: $BOOTSTRAP_PROJECT_ID"
    echo "compliance-regime: $COMPLIANCE_REGIME"
    echo "directory-customer-id: $DIRECTORY_CUSTOMER_ID"
    echo "deployer-email-address: $DEPLOYER_EMAIL_ADDRESS"
    echo "fully-qualified-domain-name: $FULLY_QUALIFIED_DOMAIN_NAME"
    echo "logging-alerts-email-address: $LOGGING_ALERTS_EMAIL_ADDRESS"
    echo "organization-id: $ORGANIZATION_ID"
    echo "prefix: $PREFIX"
    echo "region: $REGION"
    echo "aw-region: $AW_REGION"
    echo "tenant-name: $TENANT_NAME"

    {
      echo "BILLING_ACCOUNT=$BILLING_ACCOUNT"
      echo "BOOTSTRAP_PROJECT_ID=$BOOTSTRAP_PROJECT_ID"
      echo "COMPLIANCE_REGIME=$COMPLIANCE_REGIME"
      echo "DIRECTORY_CUSTOMER_ID=$DIRECTORY_CUSTOMER_ID"
      echo "DEPLOYER_EMAIL_ADDRESS=$DEPLOYER_EMAIL_ADDRESS"
      echo "FULLY_QUALIFIED_DOMAIN_NAME=$FULLY_QUALIFIED_DOMAIN_NAME"
      echo "LOGGING_ALERTS_EMAIL_ADDRESS=$LOGGING_ALERTS_EMAIL_ADDRESS"
      echo "ORGANIZATION_ID=$ORGANIZATION_ID"
      echo "PREFIX=$PREFIX"
      echo "REGION=$REGION"
      echo "AW_REGION=$AW_REGION"
      echo "TENANT_NAME=$TENANT_NAME"
    } > "$SCRIPT_DIR"/config.env
else
    # shellcheck source=experimental/config.env.sample
    if ! source "$SCRIPT_DIR"/config.env; then
        log_error "Failed to source config.env file"
        exit 1
    fi

    log_info "Current configuration:"
    echo "------------------------------------------------------------------"
    cat config.env
    echo "------------------------------------------------------------------"

    # Validate critical variables exist
    if [[ -z "${PREFIX:-}" ]] || [[ -z "${ORGANIZATION_ID:-}" ]] || [[ -z "${BILLING_ACCOUNT:-}" ]]; then
        log_error "Missing critical variables in config.env (PREFIX, ORGANIZATION_ID, or BILLING_ACCOUNT)"
        exit 1
    fi
fi

# Discover Stage 0 enclave/folder-mode settings (env, deploy_org_resources,
# existing_folder_id) so destroy guards org-level mutations in enclave mode.
if declare -f load_bootstrap_enclave_settings >/dev/null 2>&1; then
    load_bootstrap_enclave_settings "${SCRIPT_DIR}/../fast/stages-aw/0-bootstrap"
fi
BOOTSTRAP_PREFIX="${BOOTSTRAP_PREFIX:-${PREFIX}-prod}"

# Load previous state if available
state_file="${SCRIPT_DIR}/state/last_operation_${PREFIX}.env"

if [[ -f "$state_file" ]]; then
    if promptUser "Found previous destroy state for prefix '${PREFIX}'. Resume from last successful stage?"; then
        log_info "Resuming from previous state..."
        # shellcheck source=/dev/null # Runtime state file written by this script.
        source "$state_file"
    else
        log_info "Archiving previous state and starting fresh..."
        timestamp=$(date +"%Y%m%d_%H%M%S")
        # Ensure logs directory exists (it should be created by setup_logging, but just in case)
        mkdir -p "${SCRIPT_DIR}/../logs"
        mv "$state_file" "${SCRIPT_DIR}/../logs/last_operation_${PREFIX}_${timestamp}.env"
    fi
fi

# Prefix Safety Check
log_info "Performing safety checks..."
# Check for state files with mismatched prefixes
mismatched_states=$(find . \
  \( -name ".git" -o -name ".terraform" -o -name ".venv" -o -name "venv" -o -name "node_modules" -o -name "__pycache__" \) -prune -o \
  -name "terraform.tfstate" -type f -exec grep -q -- "-iac-core-" {} \; -exec grep -L "${BOOTSTRAP_PREFIX}-iac-core" {} \; 2>/dev/null || echo "")
if [[ -n "$mismatched_states" ]]; then
    log_warn "WARNING: Found terraform state files that do NOT match current prefix '${PREFIX}':"
    echo "$mismatched_states"
    if ! promptUser "Are you SURE you want to proceed? (These states might belong to another deployment)"; then
        log_info "Aborting destruction."
        exit 1
    fi
else
    log_info "Prefix check passed: No mismatched state files found."
fi

if promptUser "Would you like to reauthenticate?"; then
  if [[ -n "${DEPLOYER_EMAIL_ADDRESS:-}" ]]; then
      gcloud auth revoke "${DEPLOYER_EMAIL_ADDRESS}" || log_warn "Failed to revoke auth for ${DEPLOYER_EMAIL_ADDRESS}"
  fi
  gcloud auth login
  gcloud auth application-default login
fi

# Append a normalized Assured Workloads location to AW_REGIONS once.
add_aw_region() {
  local candidate="${1:-}"
  local existing
  candidate=$(printf '%s' "${candidate}" | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')
  [[ "${candidate}" =~ ^[a-z0-9-]+$ ]] || return 0
  if [[ ${#AW_REGIONS[@]} -gt 0 ]]; then
    for existing in "${AW_REGIONS[@]}"; do
      if [[ "${existing}" == "${candidate}" ]]; then
        return 0
      fi
    done
  fi
  AW_REGIONS+=("${candidate}")
}

# Populate AW_REGIONS with configured/discovered regions by default (falling
# back to us-east4 only when no location is configured). When
# SCAN_ALL_AW_REGIONS=true is set, append all 44 documented GCP Assured
# Workloads locations (cloud.google.com/assured-workloads/docs/locations).
populate_aw_regions() {
  local documented_locations=(
    "us"
    "europe"
    "ca"
    "us-east4"
    "us-west1"
    "us-central1"
    "us-east1"
    "us-east5"
    "us-south1"
    "us-west2"
    "us-west3"
    "us-west4"
    "northamerica-northeast1"
    "northamerica-northeast2"
    "southamerica-east1"
    "southamerica-west1"
    "europe-central2"
    "europe-north1"
    "europe-north2"
    "europe-southwest1"
    "europe-west1"
    "europe-west2"
    "europe-west3"
    "europe-west4"
    "europe-west6"
    "europe-west8"
    "europe-west9"
    "europe-west10"
    "europe-west12"
    "asia-east1"
    "asia-east2"
    "asia-northeast1"
    "asia-northeast2"
    "asia-northeast3"
    "asia-south1"
    "asia-south2"
    "asia-southeast1"
    "asia-southeast2"
    "australia-southeast1"
    "australia-southeast2"
    "africa-south1"
    "me-central1"
    "me-central2"
    "me-west1"
  )
  local bootstrap_tfvars="${SCRIPT_DIR}/../fast/stages-aw/0-bootstrap/terraform.tfvars"
  local bootstrap_auto_json="${SCRIPT_DIR}/../fast/stages-aw/0-bootstrap/0-bootstrap.auto.tfvars.json"
  local tf_aw_location=""
  local loc=""

  AW_REGIONS=()
  add_aw_region "${AW_REGION:-}"
  add_aw_region "${REGION:-}"

  if [[ -f "./0-bootstrap.auto.tfvars.json" ]] && command -v jq >/dev/null 2>&1; then
    tf_aw_location=$(jq -r '.assured_workloads.location // empty' "./0-bootstrap.auto.tfvars.json" 2>/dev/null || echo "")
    add_aw_region "${tf_aw_location}"
  fi
  if [[ -f "${bootstrap_auto_json}" ]] && command -v jq >/dev/null 2>&1; then
    tf_aw_location=$(jq -r '.assured_workloads.location // empty' "${bootstrap_auto_json}" 2>/dev/null || echo "")
    add_aw_region "${tf_aw_location}"
  fi
  if [[ -f "${bootstrap_tfvars}" ]]; then
    tf_aw_location=$(awk '
      /^[[:space:]]*(#|\/\/)/ { next }
      /^[[:space:]]*assured_workloads[[:space:]]*=[[:space:]]*\{/ { in_aw=1 }
      in_aw && /location[[:space:]]*=/ {
        line=$0
        sub(/^.*location[[:space:]]*=[[:space:]]*"/, "", line)
        sub(/".*$/, "", line)
        print line
        exit
      }
      in_aw && /\}/ { in_aw=0 }
    ' "${bootstrap_tfvars}" 2>/dev/null || echo "")
    add_aw_region "${tf_aw_location}"
  fi

  if [[ "${SCAN_ALL_AW_REGIONS:-false}" == "true" ]]; then
    for loc in "${documented_locations[@]}"; do
      add_aw_region "${loc}"
    done
  elif [[ ${#AW_REGIONS[@]} -eq 0 ]]; then
    add_aw_region "us-east4"
  fi
}

# Return 0 if an Assured Workload belongs to the current enclave, matching
# either its resources[].resourceId against AW_FOLDER_ID /
# COMMON_SERVICES_FOLDER_ID or its displayName against PREFIX as a delimited
# token (e.g. StellarEngine-<prefix> or <prefix>-*). Fails closed otherwise.
workload_belongs_to_enclave() {
  local display_name="${1:-}"
  local resource_ids="${2:-}"
  local normalized_prefix=""
  local normalized_name=""
  local normalized_ids=""
  local aw_folder_num="${AW_FOLDER_ID:-}"
  local cs_folder_num="${COMMON_SERVICES_FOLDER_ID:-}"
  local candidate_id=""

  aw_folder_num="${aw_folder_num#folders/}"
  cs_folder_num="${cs_folder_num#folders/}"

  if [[ -n "${resource_ids}" ]]; then
    normalized_ids=" ${resource_ids//;/ } "
    normalized_ids="${normalized_ids//,/ }"
    normalized_ids="${normalized_ids//$'\t'/ }"
    for candidate_id in "${aw_folder_num}" "${cs_folder_num}"; do
      [[ -n "${candidate_id}" ]] || continue
      if [[ "${normalized_ids}" == *" ${candidate_id} "* || "${normalized_ids}" == *" folders/${candidate_id} "* ]]; then
        return 0
      fi
    done
  fi

  if [[ -n "${PREFIX:-}" && -n "${display_name}" ]]; then
    normalized_prefix=$(printf '%s' "${PREFIX}" | tr '[:upper:]' '[:lower:]')
    normalized_name=$(printf '%s' "${display_name}" | tr '[:upper:]' '[:lower:]')
    case "${normalized_name}" in
      "${normalized_prefix}"|"${normalized_prefix}"-*|*-"${normalized_prefix}"|*-"${normalized_prefix}"-*|"${normalized_prefix}"_*|*_"${normalized_prefix}"|*_"${normalized_prefix}"_*|"${normalized_prefix}"\ *|*\ "${normalized_prefix}"|*\ "${normalized_prefix}"\ *)
        return 0
        ;;
    esac
  fi

  return 1
}

# Extract project IDs or numeric project numbers directly attached to an
# Assured Workload, handling both CONSUMER_PROJECT numeric IDs and projects/
# prefixed values.
list_aw_workload_projects() {
  local workload="$1"
  local aw_location="$2"
  local raw_resources=""
  local res_type=""
  local res_id=""

  raw_resources=$(gcloud assured workloads describe "${workload}" \
    --location="${aw_location}" \
    --flatten="resources[]" \
    --format="value(resources.resourceType,resources.resourceId)" 2>/dev/null || echo "")

  [[ -n "${raw_resources}" ]] || return 0

  while IFS=$'\t' read -r res_type res_id; do
    if [[ -z "${res_id}" && "${res_type}" == *" "* ]]; then
      res_id="${res_type#* }"
      res_type="${res_type%% *}"
    elif [[ -z "${res_id}" ]]; then
      res_id="${res_type}"
      res_type=""
    fi
    if [[ "${res_type}" == "CONSUMER_PROJECT" ]]; then
      [[ -n "${res_id}" ]] && printf '%s\n' "${res_id#projects/}"
    elif [[ "${res_id}" == projects/* ]]; then
      printf '%s\n' "${res_id#projects/}"
    fi
  done <<< "${raw_resources}"
}

# Invalidate the cached Assured Workloads inventory after a workload deletion
# so subsequent lookups do not retry deleting the same workload.
invalidate_aw_workload_inventory() {
  AW_INVENTORY_LOADED="false"
  AW_WORKLOAD_INVENTORY=()
}

# Cache the organization's Assured Workloads inventory once per run so orphaned
# project checks do not repeat serial gcloud calls across every location.
load_aw_workload_inventory() {
  local aw_location=""
  local location_workloads=""
  local entry=""

  if [[ "${AW_INVENTORY_LOADED:-false}" == "true" ]]; then
    return 0
  fi

  populate_aw_regions
  AW_WORKLOAD_INVENTORY=()

  if [[ ${#AW_REGIONS[@]} -gt 0 ]]; then
    for aw_location in "${AW_REGIONS[@]}"; do
      location_workloads=$(gcloud assured workloads list \
        --organization="${ORGANIZATION_ID}" \
        --location="${aw_location}" \
        --format="value(name,resources[].resourceId)" 2>/dev/null || echo "")
      if [[ -n "${location_workloads}" ]]; then
        while IFS= read -r entry; do
          [[ -n "${entry}" ]] || continue
          AW_WORKLOAD_INVENTORY+=("${aw_location}"$'\t'"${entry}")
        done <<< "${location_workloads}"
      fi
    done
  fi

  AW_INVENTORY_LOADED="true"
}

# Match an orphaned project ID, project number, or ancestor folder ID against
# the cached Assured Workloads inventory. Sets MATCHED_AW_WORKLOAD and
# MATCHED_AW_LOCATION on hit.
find_aw_workload_for_project() {
  local target_project="${1:-}"
  local target_project_number="${2:-}"
  local target_ancestors="${3:-}"
  local entry=""
  local aw_location=""
  local workload_name=""
  local resource_ids=""
  local normalized=""
  local ancestor_id=""
  local normalized_ancestors=""

  MATCHED_AW_WORKLOAD=""
  MATCHED_AW_LOCATION=""

  [[ -n "${target_project}" || -n "${target_project_number}" || -n "${target_ancestors}" ]] || return 1

  if [[ -z "${target_ancestors}" && -n "${target_project}" ]]; then
    target_ancestors=$(gcloud projects get-ancestors "${target_project}" \
      --filter="type=folder" \
      --format="value(id)" 2>/dev/null || echo "")
  fi

  if [[ -n "${target_ancestors}" ]]; then
    normalized_ancestors=$(printf '%s\n' "${target_ancestors}" | tr ',;\t\r\n' '     ')
  fi

  load_aw_workload_inventory
  if [[ ${#AW_WORKLOAD_INVENTORY[@]} -eq 0 ]]; then
    return 1
  fi

  for entry in "${AW_WORKLOAD_INVENTORY[@]}"; do
    IFS=$'\t' read -r aw_location workload_name resource_ids <<< "${entry}"
    [[ -n "${resource_ids}" ]] || continue
    normalized=" ${resource_ids//;/ } "
    normalized="${normalized//,/ }"
    normalized="${normalized//$'\t'/ }"
    if [[ -n "${target_project}" ]] && \
      [[ "${normalized}" == *" ${target_project} "* || "${normalized}" == *" projects/${target_project} "* ]]; then
      MATCHED_AW_WORKLOAD="${workload_name}"
      MATCHED_AW_LOCATION="${aw_location}"
      return 0
    fi
    if [[ -n "${target_project_number}" ]] && \
      [[ "${normalized}" == *" ${target_project_number} "* || "${normalized}" == *" projects/${target_project_number} "* ]]; then
      MATCHED_AW_WORKLOAD="${workload_name}"
      MATCHED_AW_LOCATION="${aw_location}"
      return 0
    fi
    if [[ -n "${normalized_ancestors}" ]]; then
      for ancestor_id in ${normalized_ancestors}; do
        ancestor_id="${ancestor_id#folders/}"
        [[ -n "${ancestor_id}" ]] || continue
        if [[ "${normalized}" == *" ${ancestor_id} "* || "${normalized}" == *" folders/${ancestor_id} "* ]]; then
          MATCHED_AW_WORKLOAD="${workload_name}"
          MATCHED_AW_LOCATION="${aw_location}"
          return 0
        fi
      done
    fi
  done

  return 1
}

# Guard organization-level custom constraint deletion during destroy when
# running in enclave/folder mode.
disable_org_policies_for_destroy() {
  if [[ "${DEPLOY_ORG_POLICY_CUSTOM_CONSTRAINTS:-true}" != "true" ]]; then
    log_info "Skipping organization custom constraint deletion (deploy_org_resources.org_policy_custom_constraints = false)"
    return 0
  fi

  if promptUser "Would you like to disable org policies to allow for deletion?"; then
    safe_delete "custom-constraint" "custom.kmsRotation${PREFIX}" --organization="${ORGANIZATION_ID}" || log_warn "Custom constraint may not exist or already deleted"
    log_info "Waiting 60 seconds for policy changes..."; sleep 60
  fi
}

# Guard organization-level custom constraint cleanup during Stage 0 destroy.
cleanup_org_custom_constraints_after_destroy() {
  if [[ "${DEPLOY_ORG_POLICY_CUSTOM_CONSTRAINTS:-true}" != "true" ]]; then
    log_info "Skipping organization custom constraint cleanup (deploy_org_resources.org_policy_custom_constraints = false)"
    return 0
  fi

  log_info "Checking for remaining custom constraints..."
  local constraints
  constraints=$(gcloud org-policies list-custom-constraints --organization="${ORGANIZATION_ID}" --format="value(name)" 2>/dev/null | grep "custom.*${PREFIX}" || echo "")

  if [[ -n "$constraints" ]]; then
    local formatted_constraints
    formatted_constraints=$(echo "$constraints" | tr '\n' ' ')
    log_warn "Found remaining custom constraints: $formatted_constraints"
    if promptUser "Would you like to delete these custom constraints?"; then
      local constraint
      for constraint in $constraints; do
        log_info "Deleting custom constraint: $constraint"
        gcloud org-policies delete-custom-constraint "$constraint" --organization="${ORGANIZATION_ID}" --quiet
      done
    fi
  else
    log_info "No custom constraints found with prefix ${PREFIX}"
  fi
}

# Restore bootstrap IAM permissions before Stage 0 destroy, honoring
# deploy_org_resources.iam so folder-mode enclaves never mutate org IAM.
restore_destroy_iam_permissions() {
  local setiam_script="${SCRIPT_DIR}/../fast/stages-aw/0-bootstrap/setIAM.sh"
  local iam_output=""
  local current_user=""
  local required_roles=()
  local missing_roles=()
  local role=""

  if [[ ! -f "$setiam_script" ]]; then
    log_error "setIAM.sh script not found at ${setiam_script}"
    log_error "Cannot proceed without proper permissions"
    exit 1
  fi

  if [[ "${DEPLOY_ORG_IAM:-true}" == "true" ]]; then
    log_info "Restoring IAM permissions for destroy operations..."
    if ! iam_output=$("$setiam_script" "${DEPLOYER_EMAIL_ADDRESS}" "${ORGANIZATION_ID}" 2>&1); then
      echo "$iam_output"
      log_error "Failed to restore IAM permissions via setIAM.sh"
      exit 1
    fi
    echo "$iam_output"

    if echo "$iam_output" | grep -q "No new roles to add"; then
      log_info "No new roles added, skipping propagation wait."
    else
      log_info "IAM permissions updated successfully"
      log_info "Waiting 120 seconds for IAM propagation..."; sleep 120
    fi

    log_info "Verifying critical permissions..."
    current_user=$(gcloud config list --format 'value(core.account)')
    required_roles=(
      "roles/resourcemanager.projectDeleter"
      "roles/resourcemanager.organizationAdmin"
      "roles/owner"
      "roles/assuredworkloads.admin"
    )

    for role in "${required_roles[@]}"; do
      if ! gcloud organizations get-iam-policy "${ORGANIZATION_ID}" \
        --flatten="bindings[].members" \
        --filter="bindings.role:$role AND bindings.members:user:$current_user" \
        --format="value(bindings.role)" 2>/dev/null | grep -q "$role"; then
        missing_roles+=("$role")
      fi
    done
  elif [[ -n "${TARGET_ENCLAVE_FOLDER_ID:-}" ]]; then
    local target_folder_num="${TARGET_ENCLAVE_FOLDER_ID#folders/}"
    log_info "Restoring folder-scoped IAM permissions on ${TARGET_ENCLAVE_FOLDER_ID} for destroy operations..."
    if ! iam_output=$("$setiam_script" --folder "${TARGET_ENCLAVE_FOLDER_ID}" "${DEPLOYER_EMAIL_ADDRESS}" 2>&1); then
      echo "$iam_output"
      log_error "Failed to restore folder-scoped IAM permissions via setIAM.sh"
      exit 1
    fi
    echo "$iam_output"

    if echo "$iam_output" | grep -q "No new roles to add"; then
      log_info "No new roles added, skipping propagation wait."
    else
      log_info "Folder IAM permissions updated successfully"
      log_info "Waiting 120 seconds for IAM propagation..."; sleep 120
    fi

    log_info "Verifying critical folder-scoped permissions on ${TARGET_ENCLAVE_FOLDER_ID}..."
    current_user=$(gcloud config list --format 'value(core.account)')
    required_roles=(
      "roles/resourcemanager.projectDeleter"
      "roles/resourcemanager.folderAdmin"
      "roles/owner"
    )

    for role in "${required_roles[@]}"; do
      if ! gcloud resource-manager folders get-iam-policy "${target_folder_num}" \
        --flatten="bindings[].members" \
        --filter="bindings.role:$role AND bindings.members:user:$current_user" \
        --format="value(bindings.role)" 2>/dev/null | grep -q "$role"; then
        missing_roles+=("$role")
      fi
    done
  else
    log_info "Skipping organization-level setIAM.sh (deploy_org_resources.iam = false). Ensure folder destroy roles are granted on the enclave folder."
    return 0
  fi

  if [[ ${#missing_roles[@]} -gt 0 ]]; then
    log_error "Missing critical permissions for destroy operations:"
    printf '%s\n' "${missing_roles[@]}"
    log_error "The destroy operation will likely fail without these permissions"
    if ! promptUser "Do you want to continue anyway?"; then
      exit 1
    fi
  else
    log_info "All critical permissions verified successfully"
  fi
}


########### Stage 3 - Security ############
echo -e "\n#######################################################"
echo "#######################################################"
echo "#######################################################"

if [[ "${STAGE_3_DESTROYED:-}" == "true" ]]; then
  if promptUser "Stage 3 appears to be successfully completed. Skip?"; then
      log_info "Skipping Stage 3 (already destroyed)"
      skip_stage_3=true
  fi
fi

if [[ "${skip_stage_3:-}" != "true" ]] && promptUser "Stage 3 - Security"; then
  cd "${SCRIPT_DIR}"/../fast/stages-aw/3-security || exit

  if promptUser "Would you like to set your default project to ${BOOTSTRAP_PREFIX}-iac-core-0?"; then
    if gcloud config set project "${BOOTSTRAP_PREFIX}-iac-core-0"; then
      log_info "Default project set to ${BOOTSTRAP_PREFIX}-iac-core-0"

      # Set the quota project to match to avoid quota issues
      log_info "Setting Application Default Credentials quota project to match..."
      if gcloud auth application-default set-quota-project "${BOOTSTRAP_PREFIX}-iac-core-0" 2>/dev/null; then
        log_info "Quota project updated successfully"
      else
        log_warn "Could not update quota project - you may encounter quota issues"
      fi
    else
      log_warn "Failed to set default project, but continuing with destruction"
    fi
  fi

  disable_org_policies_for_destroy

  # Pull config if missing
  missing_files=()
  [[ ! -f "0-globals.auto.tfvars.json" ]] && missing_files+=("0-globals.auto.tfvars.json")
  [[ ! -f "3-security-providers.tf" ]] && missing_files+=("3-security-providers.tf")

  if [[ ${#missing_files[@]} -gt 0 ]]; then
      log_warn "The following config files are missing: ${missing_files[*]}"
      if promptUser "Attempt to pull from GCS?"; then
          gcloud storage cp "gs://${BOOTSTRAP_PREFIX}-iac-core-outputs-0/providers/3-security-providers.tf" ./ 2>/dev/null || log_warn "Failed to pull providers"
          gcloud storage cp "gs://${BOOTSTRAP_PREFIX}-iac-core-outputs-0/tfvars/0-globals.auto.tfvars.json" ./ 2>/dev/null || log_warn "Failed to pull globals"
          gcloud storage cp "gs://${BOOTSTRAP_PREFIX}-iac-core-outputs-0/tfvars/0-bootstrap.auto.tfvars.json" ./ 2>/dev/null || log_warn "Failed to pull bootstrap vars"
          gcloud storage cp "gs://${BOOTSTRAP_PREFIX}-iac-core-outputs-0/tfvars/1-resman.auto.tfvars.json" ./ 2>/dev/null || log_warn "Failed to pull resman vars"
      fi
  fi

  if promptUser "Would you like to restore your bootstrap project if it was deleted?"; then
    # Check project state before attempting undelete
    PROJECT_STATE=$(gcloud projects describe "${BOOTSTRAP_PROJECT_ID}" --format="value(lifecycleState)" 2>/dev/null)
    if [[ "$PROJECT_STATE" == "DELETE_REQUESTED" ]]; then
      gcloud projects undelete "${BOOTSTRAP_PROJECT_ID}"
      sleep 60
      gcloud billing projects link "${BOOTSTRAP_PROJECT_ID}" --billing-account="${BILLING_ACCOUNT}"
    elif [[ "$PROJECT_STATE" == "ACTIVE" ]]; then
      log_info "Project ${BOOTSTRAP_PROJECT_ID} is already ACTIVE, skipping undelete."
    else
      log_warn "Project ${BOOTSTRAP_PROJECT_ID} is in state ${PROJECT_STATE}, cannot undelete."
    fi
  fi

  if promptUser "Would you like to reenable disabled Service Accounts?"; then
    if [[ -x "./sa_lockdown.sh" ]]; then
      ./sa_lockdown.sh --enable
      sleep 30
    else
      log_warn "sa_lockdown.sh not found or not executable in $(pwd)"
    fi
  fi
  
  if promptUser "Would you like to run terraform destroy?"; then
    release_project_metadata_from_state
    if ! terraform destroy -auto-approve; then
      log_error "Terraform destroy failed, but continuing with cleanup"
    fi
  fi

  if promptUser "Would you like to delete your .terraform dir and related files?"; then
    # Comprehensive terraform cleanup for stage 3
    if [[ -d ".terraform" ]]; then
      rm -rf .terraform
      log_info "Deleted .terraform directory"
    else
      log_warn ".terraform directory does not exist"
    fi

    # Remove terraform lock file
    if [[ -f ".terraform.lock.hcl" ]]; then
      rm -f .terraform.lock.hcl
      log_info "Deleted .terraform.lock.hcl"
    else
      log_warn ".terraform.lock.hcl does not exist"
    fi

    # Remove any backup state files
    if [[ -f "terraform.tfstate.backup" ]]; then
      rm -f terraform.tfstate.backup
      log_info "Deleted terraform.tfstate.backup"
    fi
  fi

  if promptUser "Would you like to remove billing account admin permissions for ${PREFIX}-security-0@${BOOTSTRAP_PREFIX}-iac-core-0.iam.gserviceaccount.com?"; then
    if ! gcloud_safe billing accounts remove-iam-policy-binding "${BILLING_ACCOUNT}" \
      --member="serviceAccount:${PREFIX}-security-0@${BOOTSTRAP_PREFIX}-iac-core-0.iam.gserviceaccount.com" \
      --role=roles/billing.admin; then
      log_warn "Failed to remove billing permissions, but continuing"
    fi
  fi

  mark_stage_complete "STAGE_3"
fi
########## Stage 2 - Networking ############
echo -e "\n#######################################################"
echo "#######################################################"
echo "#######################################################"

if [[ "${STAGE_2_DESTROYED:-}" == "true" ]]; then
  if promptUser "Stage 2 appears to be successfully completed. Skip?"; then
      log_info "Skipping Stage 2 (already destroyed)"
      skip_stage_2=true
  fi
fi

if [[ "${skip_stage_2:-}" != "true" ]] && promptUser "Stage 2 - Networking"; then
  # Choose networking paradigm
  echo "Please type \"1\", \"2\", or \"3\" below that corresponds to the network paradigm you want: "
  echo "1) IL2"
  echo "2) FedRAMP High/Moderate"
  echo "3) IL4/IL5"
  read -r choice

  ########### IL2 ###########
  if [ "$choice" == 1 ]; then
    echo "This stage is still under development."

  ########### FedRAMP High/Moderate ###########
  elif [ "$choice" == 2 ]; then
    cd "${SCRIPT_DIR}"/../fast/stages-aw/2-networking-a-fedramp || exit
    destroy_networking

  ########### IL4/IL5 ###########
  elif [ "$choice" == 3 ]; then
    cd "${SCRIPT_DIR}"/../fast/stages-aw/2-networking-b-il5-ngfw || exit
    destroy_networking
  fi
  
  if promptUser "Would you like to remove billing account admin permissions for the ${PREFIX}-prod-resman-net-0@${BOOTSTRAP_PREFIX}-iac-core-0.iam.gserviceaccount.com?"; then
    if ! gcloud billing accounts remove-iam-policy-binding "${BILLING_ACCOUNT}" --member=serviceAccount:"${PREFIX}"-prod-resman-net-0@"${BOOTSTRAP_PREFIX}"-iac-core-0.iam.gserviceaccount.com --role=roles/billing.admin; then
        log_warn "Failed to remove billing permissions (likely already removed), continuing..."
    fi
  fi
  mark_stage_complete "STAGE_2"
fi

########### Stage 1 - Resman ############
echo
echo "#######################################################"
echo "#######################################################"
echo "#######################################################"

if [[ "${STAGE_1_DESTROYED:-}" == "true" ]]; then
  if promptUser "Stage 1 appears to be successfully completed. Skip?"; then
      log_info "Skipping Stage 1 (already destroyed)"
      skip_stage_1=true
  fi
fi

if [[ "${skip_stage_1:-}" != "true" ]] && promptUser "Stage 1 - Resource Manager"; then
  cd "${SCRIPT_DIR}"/../fast/stages-aw/1-resman || exit

  # Pull config if missing
  missing_files=()
  [[ ! -f "terraform.tfvars" ]] && missing_files+=("terraform.tfvars")
  [[ ! -f "0-globals.auto.tfvars.json" ]] && missing_files+=("0-globals.auto.tfvars.json")
  [[ ! -f "1-resman-providers.tf" ]] && missing_files+=("1-resman-providers.tf")

  if [[ ${#missing_files[@]} -gt 0 ]]; then
      log_warn "The following config files are missing: ${missing_files[*]}"
      if promptUser "Attempt to pull from GCS?"; then
          gcloud storage cp "gs://${BOOTSTRAP_PREFIX}-iac-core-outputs-0/providers/1-resman-providers.tf" ./ 2>/dev/null || log_warn "Failed to pull providers"
          gcloud storage cp "gs://${BOOTSTRAP_PREFIX}-iac-core-outputs-0/tfvars/0-globals.auto.tfvars.json" ./ 2>/dev/null || log_warn "Failed to pull globals"
          gcloud storage cp "gs://${BOOTSTRAP_PREFIX}-iac-core-outputs-0/tfvars/0-bootstrap.auto.tfvars.json" ./ 2>/dev/null || log_warn "Failed to pull bootstrap vars"
      fi
  fi

    destroy_success=false
    if promptUser "Would you like to run terraform destroy?"; then
        release_project_metadata_from_state -lock=false
        if ! terraform destroy -lock=false -auto-approve; then
             log_warn "Terraform destroy failed (likely due to non-empty buckets). Proceeding to cleanup..."
        else
             destroy_success=true
        fi
    fi

    # Post-destroy bucket cleanup
    log_info "Checking for remaining storage buckets using Terraform state..."
    tenant_buckets=""
    
    # Use terraform state to find buckets (more reliable than gcloud list across projects)
    # We look for google_storage_bucket resources
    if tf_buckets=$(terraform state list 2>/dev/null | grep "google_storage_bucket"); then
        for resource in $tf_buckets; do
            # Extract bucket name from state
            # We look for 'name = "bucket-name"' pattern
            if bucket_name=$(terraform state show -no-color "$resource" 2>/dev/null | grep -E "^\s*name\s+=" | awk -F'=' '{print $2}' | tr -d ' "'); then
                if [[ -n "$bucket_name" ]]; then
                    tenant_buckets+="gs://${bucket_name} "
                fi
            fi
        done
    fi

    buckets_deleted=false
    if [[ -n "$tenant_buckets" ]]; then
        log_warn "Found remaining storage buckets (likely non-empty): $tenant_buckets"
        if promptUser "Would you like to force delete these remaining buckets?"; then
            for bucket in $tenant_buckets; do
                log_info "Removing bucket: $bucket"
                # First, remove all objects inside the bucket (force removal)
                if ! gcloud_safe storage rm -r "${bucket}/**" 2>/dev/null; then
                    log_warn "No objects found in $bucket or removal failed, continuing..."
                fi
                # Then remove the empty bucket
                bucket_name=${bucket#gs://}
                if ! gcloud_safe storage buckets delete "gs://${bucket_name}"; then
                    log_warn "Failed to remove bucket $bucket, continuing..."
                else
                    buckets_deleted=true
                fi
            done
        fi
    else
        log_info "No remaining storage buckets found."
    fi

    if [[ "$buckets_deleted" == "true" ]]; then
        log_info "Buckets were deleted manually. Re-running terraform destroy to clean up state..."
        if terraform destroy -lock=false -auto-approve; then
             destroy_success=true
        else
             log_warn "Second terraform destroy failed, but buckets are gone."
        fi
    fi

    if promptUser "If you received an error for TagValues, would you like to delete all child tags?"; then
      read -r -p "Please enter the TagValue from the above error - numbers only" TAG
      gcloud resource-manager tags values delete tagValues/"${TAG}"
      terraform destroy -auto-approve
    fi

    if promptUser "Would you like to delete your .terraform dir and related files?"; then
      # Comprehensive terraform cleanup for stage 1
      if [[ -d ".terraform" ]]; then
        rm -rf .terraform
        log_info "Deleted .terraform directory"
      else
        log_warn ".terraform directory does not exist"
      fi

      # Remove terraform lock file
      if [[ -f ".terraform.lock.hcl" ]]; then
        rm -f .terraform.lock.hcl
        log_info "Deleted .terraform.lock.hcl"
      else
        log_warn ".terraform.lock.hcl does not exist"
      fi

      # Remove any backup state files
      if [[ -f "terraform.tfstate.backup" ]]; then
        rm -f terraform.tfstate.backup
        log_info "Deleted terraform.tfstate.backup"
      fi
    fi

    # Remove resman billing permissions
    if promptUser "Would you like to remove billing account admin permissions for ${BOOTSTRAP_PREFIX}-resman-0@${BOOTSTRAP_PREFIX}-iac-core-0.iam.gserviceaccount.com?"; then
      if ! gcloud_safe billing accounts remove-iam-policy-binding "${BILLING_ACCOUNT}" \
        --member="serviceAccount:${BOOTSTRAP_PREFIX}-resman-0@${BOOTSTRAP_PREFIX}-iac-core-0.iam.gserviceaccount.com" \
        --role=roles/billing.admin; then
        log_warn "Failed to remove resman billing permissions, but continuing"
      fi
    fi

    if [[ "$destroy_success" == "true" ]]; then
        mark_stage_complete "STAGE_1"
    else
        log_warn "Stage 1 destroy did not complete successfully. Not marking as complete."
    fi
fi

########### Stage 0 - Bootstrap ############
echo -e "\n#######################################################"
echo "#######################################################"
echo "#######################################################"

if promptUser "Stage 0 - Bootstrap"; then
  cd "${SCRIPT_DIR}"/../fast/stages-aw/0-bootstrap || exit

  if promptUser "Would you like to set the bootstrap project as your default project?"; then
    gcloud config set project "${BOOTSTRAP_PROJECT_ID}"
  fi

  # Pull config if missing
  missing_files=()
  [[ ! -f "terraform.tfvars" ]] && missing_files+=("terraform.tfvars")
  [[ ! -f "0-globals.auto.tfvars.json" ]] && missing_files+=("0-globals.auto.tfvars.json")
  [[ ! -f "0-bootstrap-providers.tf" ]] && missing_files+=("0-bootstrap-providers.tf")

  if [[ ${#missing_files[@]} -gt 0 ]]; then
      log_warn "The following config files are missing: ${missing_files[*]}"
      if promptUser "Attempt to pull from GCS?"; then
          gcloud storage cp "gs://${BOOTSTRAP_PREFIX}-iac-core-outputs-0/providers/0-bootstrap-providers.tf" ./ 2>/dev/null || log_warn "Failed to pull providers"
          gcloud storage cp "gs://${BOOTSTRAP_PREFIX}-iac-core-outputs-0/tfvars/0-globals.auto.tfvars.json" ./ 2>/dev/null || log_warn "Failed to pull globals"
          # Bootstrap might not have its own auto.tfvars in outputs, usually it uses terraform.tfvars or 0-bootstrap.auto.tfvars.json
          # But let's try to pull what we can
          gcloud storage cp "gs://${BOOTSTRAP_PREFIX}-iac-core-outputs-0/tfvars/0-bootstrap.auto.tfvars.json" ./ 2>/dev/null || log_warn "Failed to pull bootstrap vars"
      fi
  fi

  if declare -f load_bootstrap_enclave_settings >/dev/null 2>&1; then
      load_bootstrap_enclave_settings "${SCRIPT_DIR}/../fast/stages-aw/0-bootstrap"
      BOOTSTRAP_PREFIX="${BOOTSTRAP_PREFIX:-${PREFIX}-prod}"
  fi

  # Smart Backend Detection
  log_info "Verifying bootstrap state configuration..."
  use_remote_backend=false

  if grep -q "backend.*gcs" 0-bootstrap-providers.tf 2>/dev/null; then
    log_info "Detected remote backend configuration in providers file"
    if promptUser "Attempt to destroy using REMOTE state - GCS?"; then
       if terraform init; then
         log_info "Successfully initialized with remote backend"
         use_remote_backend=true

         # Reverse State Migration Logic
         if promptUser "Would you like to migrate state back to LOCAL before destroy? (Recommended)"; then
            log_info "Migrating state back to local..."
            
            # Backup providers file
            cp 0-bootstrap-providers.tf 0-bootstrap-providers.tf.bak
            
            # Remove backend config
            # Assuming backend block is standard format: backend "gcs" { ... }
            sed -i.bak '/backend "gcs"/,/}/d' 0-bootstrap-providers.tf
            rm -f 0-bootstrap-providers.tf.bak
            
            if terraform init -migrate-state -force-copy; then
                log_info "Successfully migrated state back to local"
                rm -f 0-bootstrap-providers.tf.bak
                use_remote_backend=false
            else
                log_error "Failed to migrate state back to local"
                log_warn "Restoring providers file..."
                mv 0-bootstrap-providers.tf.bak 0-bootstrap-providers.tf
                log_warn "Continuing with remote backend..."
            fi
         fi
       else
         log_warn "Failed to initialize with remote backend"
       fi
    fi
  fi

  if [[ "$use_remote_backend" == "false" ]]; then
      log_info "Falling back to LOCAL state check..."
      if [[ -f "./terraform.tfstate" ]]; then
        log_info "✓ Found local terraform state file"
    # Clean up temporary backup files
    log_info "Cleaning up temporary backup files..."
    rm -f terraform.tfvars.*backup* 2>/dev/null || true

    # Clean up local terraform state

        # Verify providers are configured for local backend
        if grep -q "backend.*gcs" 0-bootstrap-providers.tf 2>/dev/null; then
          log_warn "Providers incorrectly configured for remote backend but using local state - fixing..."
          if [[ -f "providers.tf.tmp" ]]; then
            cp providers.tf.tmp 0-bootstrap-providers.tf
            log_info "Reverted providers to local backend configuration"
            terraform init -reconfigure
          else
            log_error "providers.tf.tmp not found - cannot revert providers"
            log_error "You may need to manually remove backend configuration from 0-bootstrap-providers.tf"
            exit 1
          fi
        else
          log_info "✓ Providers correctly configured for local backend"
        fi
      else
        log_error "❌ Local terraform.tfstate not found in $(pwd)"
        log_error "Bootstrap stage should use local state (if not migrated), but no state file exists"
        
        # Recovery logic for interrupted migration
        if [[ -f "providers.tf.tmp" ]]; then
             log_warn "Found providers.tf.tmp - this might indicate an interrupted migration or initial deployment."
             if promptUser "Would you like to restore providers.tf from providers.tf.tmp (local backend)?"; then
                  cp providers.tf.tmp 0-bootstrap-providers.tf
                  log_info "Restored 0-bootstrap-providers.tf from template"
             fi
        fi

        if promptUser "Do you want to continue anyway and try to destroy without state (or try remote init)?"; then
             log_warn "Attempting init..."
             terraform init -reconfigure
        else
             log_info "Exiting - please locate the terraform.tfstate file or confirm bootstrap was deployed"
             exit 1
        fi
      fi
  fi

  # CRITICAL: Restore permissions before any destroy operations (scoped to
  # organization or enclave folder based on deploy_org_resources.iam).
  restore_destroy_iam_permissions

  if promptUser "Would you like to run terraform destroy?"; then
    # Check if we have sufficient permissions for project deletion
    current_account=$(gcloud config list --format 'value(core.account)')
    log_info "Attempting terraform destroy with account: $current_account"

    # CRITICAL: Strip impersonation from providers.tf since the service account is likely deleted
    if [[ -f "0-bootstrap-providers.tf" ]]; then
        log_info "Removing impersonation from 0-bootstrap-providers.tf to avoid 'Account disabled' errors..."
        sed -i.bak '/impersonate_service_account/d' 0-bootstrap-providers.tf
        rm -f 0-bootstrap-providers.tf.bak

        # NEW: Check for GCS backend and pull state to ensure destruction works even if bucket is deleted
        # NEW: Check for GCS backend and pull state to ensure destruction works even if bucket is deleted
        if grep -q 'backend "gcs"' 0-bootstrap-providers.tf; then
             log_info "Detected GCS backend. Attempting to pull state locally to ensure destruction..."
             if terraform state pull > terraform.tfstate 2>/dev/null; then
                 log_info "State pulled successfully. Switching to local backend..."
                 # Create local backend config
cat > 0-bootstrap-providers.tf <<EOF
terraform {
  backend "local" {}
}
provider "google" {
  user_project_override = true
}
EOF
                 # Re-initialize to apply the backend change
                 log_info "Re-initializing terraform with local backend..."
                 terraform init -reconfigure >/dev/null 2>&1 || log_warn "Failed to re-initialize, destroy might fail"
             else
                 log_warn "Failed to pull state (bucket might be gone). Proceeding with existing config..."
             fi
        else
             # If no GCS backend found in file, but we are here, we might still need to re-init if previous run left it in bad state
             log_info "No GCS backend detected in providers file. Ensuring local backend..."
             
             # Force write local backend to be explicit
             cat > 0-bootstrap-providers.tf <<EOF
terraform {
  backend "local" {}
}
provider "google" {
  user_project_override = true
}
EOF
             log_info "Running terraform init -reconfigure (verbose)..."
             terraform init -reconfigure || log_warn "Init failed"
        fi
    fi


    # CRITICAL: Ensure ADC has a quota project set (required for Org Policy API)
    if [[ -n "${BOOTSTRAP_PROJECT_ID:-}" ]]; then
        log_info "Setting quota project to ${BOOTSTRAP_PROJECT_ID} for ADC to avoid 'SERVICE_DISABLED' errors..."
        gcloud auth application-default set-quota-project "${BOOTSTRAP_PROJECT_ID}" >/dev/null 2>&1 || log_warn "Failed to set quota project, you may need to set it manually if errors occur"
    fi

    release_project_metadata_from_state
    if ! terraform destroy -auto-approve -var bootstrap_user="$current_account"; then
         log_warn "Terraform destroy failed. Proceeding to cleanup..."
    fi

    # Post-destroy bucket cleanup for Stage 0
    log_info "Checking for remaining Stage 0 buckets..."
    # List of Stage 0 buckets
    stage0_buckets=(
        "gs://${BOOTSTRAP_PREFIX}-iac-core-outputs-0"
        "gs://${BOOTSTRAP_PREFIX}-iac-core-bootstrap-0"
        "gs://${BOOTSTRAP_PREFIX}-iac-core-resman-0"
        "gs://${BOOTSTRAP_PREFIX}-audit-logs-0-logs"
    )
    
    buckets_deleted=false
    for bucket in "${stage0_buckets[@]}"; do
        if gcloud storage buckets describe "$bucket" --project="${BOOTSTRAP_PREFIX}-iac-core-0" >/dev/null 2>&1; then
            log_warn "Found remaining bucket: $bucket"
            if promptUser "Would you like to force delete this bucket?"; then
                log_info "Removing bucket: $bucket"
                if ! gcloud_safe storage rm -r "${bucket}/**" 2>/dev/null; then
                     log_warn "No objects found or removal failed, continuing..."
                fi
                if ! gcloud_safe storage buckets delete "$bucket"; then
                     log_warn "Failed to remove bucket $bucket"
                else
                     buckets_deleted=true
                fi
            fi
        fi
    done

    if [[ "$buckets_deleted" == "true" ]]; then
        log_info "Buckets were deleted manually. Re-running terraform destroy..."
        terraform destroy -auto-approve -var bootstrap_user="$current_account" || log_warn "Second destroy failed"
    fi



    if ! terraform destroy -auto-approve -var bootstrap_user="$current_account"; then
      log_warn "Terraform destroy failed even with restored permissions, analyzing issues..."

      # Check for specific error patterns and handle them properly
      destroy_output=$(terraform plan -destroy 2>&1 || true)

      # Handle Backend Initialization Required error
      if echo "$destroy_output" | grep -q "Backend initialization required"; then
        log_warn "Backend initialization required - attempting to reconfigure..."
        if terraform init -reconfigure; then
          log_info "Terraform init -reconfigure successful, retrying destroy..."
          if terraform destroy -auto-approve -var bootstrap_user="$current_account"; then
             log_info "Terraform destroy succeeded after reconfigure"
             return 0
          fi
        else
          log_error "Terraform init -reconfigure failed"
        fi
      fi
    fi

    # Final cleanup of backup files
    log_info "Cleaning up temporary backup files..."
    rm -f terraform.tfvars.*backup* 2>/dev/null || true

    # Manual Folder Deletion (Fallback)
    # If terraform failed or state was lost, the top-level folder might still exist.
    # Never delete an enclave folder that was pre-created out of band.
    if [[ -n "${EXISTING_ENCLAVE_FOLDER_ID:-}" ]]; then
        log_info "Preserving pre-created enclave folder ${EXISTING_ENCLAVE_FOLDER_ID}; skipping manual top-level folder deletion."
    elif [[ -n "${ORGANIZATION_ID}" && -n "${PREFIX}" ]]; then
        log_info "Checking for remaining top-level folder..."
        # Assuming folder display name format "StellarEngine-${PREFIX}" or similar
        # We list folders in the org and filter by display name containing PREFIX
        folder_id=$(gcloud resource-manager folders list --organization="${ORGANIZATION_ID}" --filter="displayName:StellarEngine-${PREFIX} OR displayName:${PREFIX}-bootstrap" --format="value(name)" 2>/dev/null | head -n 1)
        
        if [[ -n "$folder_id" ]]; then
            log_warn "Found remaining top-level folder: $folder_id (StellarEngine-${PREFIX})"
            if promptUser "DESTRUCTIVE: Force delete this folder and ALL its contents (projects, buckets, etc.)?"; then
                # Use the recursive cleanup function
                clean_folder_recursive "$folder_id"
            fi
        fi
    fi
      # Handle Assured Workloads permission issues
      if echo "$destroy_output" | grep -q "assuredworkloads.*permission.*denied\|assuredworkloads.*403"; then
        log_warn "Detected Assured Workloads permission issue - attempting automatic resolution"

        # Function to handle Assured Workloads deletion automatically
        handle_assured_workloads_deletion() {
          if [[ -n "${EXISTING_ENCLAVE_FOLDER_ID:-}" ]]; then
            log_info "Preserving pre-created enclave folder ${EXISTING_ENCLAVE_FOLDER_ID}; skipping Assured Workloads workload deletion."
            return 0
          fi

          local current_account
          current_account=$(gcloud config list --format 'value(core.account)')
          log_info "Current account: $current_account"

          # Check if user already has Assured Workloads admin role
          if gcloud organizations get-iam-policy "${ORGANIZATION_ID}" --flatten="bindings[].members" --format="table(bindings.role,bindings.members)" | grep -q "roles/assuredworkloads.admin.*$current_account"; then
            log_info "User already has Assured Workloads admin role"
          elif [[ "${DEPLOY_ORG_IAM:-true}" == "true" ]]; then
            log_info "Granting Assured Workloads admin role to $current_account"
            if ! gcloud_safe organizations add-iam-policy-binding "${ORGANIZATION_ID}" \
              --member="user:$current_account" \
              --role="roles/assuredworkloads.admin"; then
              log_error "Failed to grant Assured Workloads admin role"
              return 1
            fi

            # Wait for IAM propagation
            log_info "Waiting for IAM propagation..."
            log_info "Waiting 90 seconds for IAM policy changes..."; sleep 90
          else
            log_warn "Skipping organization IAM grant for roles/assuredworkloads.admin (deploy_org_resources.iam = false)."
          fi

          # List and delete enclave-scoped Assured Workloads across configured locations
          populate_aw_regions
          log_info "Listing Assured Workloads in organization ${ORGANIZATION_ID} across locations: ${AW_REGIONS[*]}..."
          local aw_location
          local found_workloads=false
          for aw_location in "${AW_REGIONS[@]}"; do
            local workloads
            workloads=$(gcloud assured workloads list \
              --organization="${ORGANIZATION_ID}" \
              --location="${aw_location}" \
              --format="value(name,displayName,resources[].resourceId)" 2>/dev/null || echo "")

            if [[ -z "$workloads" ]]; then
              continue
            fi

            local matched_in_location=false
            local workload=""
            local workload_display_name=""
            local workload_resource_ids=""
            while IFS=$'\t' read -r workload workload_display_name workload_resource_ids; do
              [[ -n "$workload" ]] || continue

              if ! workload_belongs_to_enclave "${workload_display_name}" "${workload_resource_ids}"; then
                log_info "Skipping unrelated Assured Workload '${workload_display_name:-${workload}}' in ${aw_location} (does not match prefix '${PREFIX:-}' or enclave folder)"
                continue
              fi

              found_workloads=true
              matched_in_location=true
              log_info "Processing enclave Assured Workload: ${workload_display_name:-${workload}} (${workload}) in ${aw_location}"

              # First, get all projects in this workload (handles numeric CONSUMER_PROJECT IDs and projects/ prefixes)
              local workload_projects
              workload_projects=$(list_aw_workload_projects "$workload" "${aw_location}")

              if [[ -n "$workload_projects" ]]; then
                log_info "Found projects in workload that need cleanup:"
                echo "$workload_projects"

                # Delete each project in the workload
                local project
                for project in $workload_projects; do
                  log_info "Attempting to delete project $project from workload"

                  # Remove any deletion liens first
                  gcloud_safe alpha resource-manager liens list --project="$project" --format="value(name)" | while read -r lien; do
                    if [[ -n "$lien" ]]; then
                      log_info "Removing lien: $lien"
                      gcloud_safe alpha resource-manager liens delete "$lien" || log_warn "Failed to remove lien $lien"
                    fi
                  done

                  # Disable billing
                  gcloud_safe billing projects unlink "$project" 2>/dev/null || log_warn "No billing to unlink for $project"

                  # Force delete the project
                  if gcloud_safe projects delete "$project"; then
                    log_info "Successfully deleted project $project"
                  else
                    log_warn "Failed to delete project $project - continuing anyway"
                  fi
                done

                # Wait for project deletions to propagate
                log_info "Waiting for project deletions to propagate..."
                log_info "Waiting 60 seconds for project deletions..."; sleep 60
              fi

              # Now try to delete the empty workload with proper timing
              log_info "Attempting to delete Assured Workload: $workload"
              local max_attempts=5
              local attempt=1

              while [[ $attempt -le $max_attempts ]]; do
                log_info "Attempt $attempt/$max_attempts to delete workload $workload"

                if gcloud_safe assured workloads delete "$workload" --location="${aw_location}"; then
                  log_info "Successfully deleted Assured Workload: $workload"
                  invalidate_aw_workload_inventory
                  break
                else
                  log_warn "Attempt $attempt failed - workload may still contain resources"
                  if [[ $attempt -lt $max_attempts ]]; then
                    # Check what resources are still in the workload
                    log_info "Checking workload contents..."
                    local remaining_resources
                    remaining_resources=$(gcloud assured workloads describe "$workload" \
                      --location="${aw_location}" \
                      --format="value(resources[].resourceId)" 2>/dev/null || echo "")

                    if [[ -n "$remaining_resources" ]]; then
                      log_info "Workload still contains: $remaining_resources"
                      log_info "Waiting for resources to be fully deleted..."

                      # Poll for resource deletion status
                      local wait_count=0
                      local max_wait=24  # 2 minutes in 5-second intervals
                      while [[ $wait_count -lt $max_wait ]]; do
                        local still_exists=false
                        local resource
                        for resource in $remaining_resources; do
                          if [[ "$resource" =~ ^projects/ ]]; then
                            local project_id=${resource#projects/}
                            if gcloud projects describe "$project_id" >/dev/null 2>&1; then
                              still_exists=true
                              break
                            fi
                          elif [[ "$resource" =~ ^[0-9]+$ ]]; then
                            # Folder ID
                            if gcloud resource-manager folders describe "$resource" >/dev/null 2>&1; then
                              still_exists=true
                              break
                            fi
                          fi
                        done

                        if [[ "$still_exists" == "false" ]]; then
                          log_info "All resources are now deleted"
                          break
                        fi

                        sleep 5
                        ((wait_count++))
                      done
                    fi
                  fi
                fi
                ((attempt++))
              done

              if [[ $attempt -gt $max_attempts ]]; then
                log_error "Failed to delete Assured Workload: $workload after $max_attempts attempts"
                log_error "The workload may still contain resources or have dependencies"
                return 1
              fi
            done <<< "$workloads"

            if [[ "$matched_in_location" == "true" ]]; then
              # Verify enclave workloads are actually deleted
              log_info "Verifying enclave Assured Workloads deletion in ${aw_location}..."
              local remaining_workloads_raw
              local remaining_enclave_workloads=""
              local rem_wl=""
              local rem_name=""
              local rem_res=""
              remaining_workloads_raw=$(gcloud assured workloads list \
                --organization="${ORGANIZATION_ID}" \
                --location="${aw_location}" \
                --format="value(name,displayName,resources[].resourceId)" 2>/dev/null || echo "")

              if [[ -n "$remaining_workloads_raw" ]]; then
                while IFS=$'\t' read -r rem_wl rem_name rem_res; do
                  [[ -n "$rem_wl" ]] || continue
                  if workload_belongs_to_enclave "${rem_name}" "${rem_res}"; then
                    remaining_enclave_workloads="${remaining_enclave_workloads}${rem_wl} "
                  fi
                done <<< "$remaining_workloads_raw"
              fi

              if [[ -n "$remaining_enclave_workloads" ]]; then
                log_warn "Some enclave workloads may still exist in ${aw_location}: ${remaining_enclave_workloads}"
                log_warn "This may cause issues with terraform destroy"
              else
                log_info "All enclave Assured Workloads successfully deleted in ${aw_location}"
              fi
            fi
          done

          if [[ "$found_workloads" == "false" ]]; then
            log_info "No Assured Workloads found to delete"
          fi

          return 0
        }

        if handle_assured_workloads_deletion; then
          log_info "Assured Workloads deletion completed successfully"
        else
          log_warn "Automatic Assured Workloads deletion failed - falling back to manual process"
          log_info "Assured Workloads must be deleted through console: https://console.cloud.google.com/assuredworkloads"
          if promptUser "Remove Assured Workloads from terraform state (you'll need to delete manually via console)?"; then
            terraform state rm 'google_assured_workloads_workload.primary[0]' || log_warn "Failed to remove Assured Workloads from state"
          fi
        fi

      # Handle project permission issues by ensuring proper permissions exist
      if echo "$destroy_output" | grep -q "project.*403\|project.*permission.*denied"; then
        log_warn "Project deletion permission issue detected"
        if promptUser "Would you like to switch to organization admin authentication?"; then
          log_info "Please authenticate with an organization admin account when prompted"
          gcloud auth login
          current_account=$(gcloud config list --format 'value(core.account)')
          log_info "Retrying with admin account: $current_account"
        fi
      fi

      # Retry destroy after handling permission issues
      if ! terraform destroy -auto-approve -var bootstrap_user="$current_account"; then
        log_error "Terraform destroy still failing after permission fixes"
        log_error "This indicates either:"
        log_error "  1. Insufficient organization-level permissions"
        log_error "  2. Resources with deletion protection enabled"
        log_error "  3. Dependencies that need manual cleanup"

        if promptUser "Would you like to force cleanup by removing problematic resources from state?"; then
          # This is a last resort - remove from state so they can be cleaned up manually
          log_warn "Removing problematic resources from terraform state (manual cleanup required)"
          terraform state rm 'google_assured_workloads_workload.primary[0]' 2>/dev/null || true
          terraform state rm 'module.automation-project.google_project.project[0]' 2>/dev/null || true

          log_info "Attempting final terraform destroy of remaining resources..."
          terraform destroy -auto-approve -var bootstrap_user="$current_account" || log_warn "Some resources may require manual cleanup"
        fi
      else
        log_info "Terraform destroy succeeded after permission restoration"
      fi
    fi
    fi


  # CRITICAL: Final Assured Workloads cleanup AFTER terraform destroy (AUTOMATIC - NO PROMPT)
  log_info "=========================================="
  log_info "FINAL ASSURED WORKLOADS CLEANUP (AUTOMATIC)"
  log_info "=========================================="
  log_info "Checking configured regions for enclave Assured Workloads..."
  current_account=$(gcloud config list --format 'value(core.account)')

  # Discover configured and documented Assured Workloads locations
  populate_aw_regions

  log_info "Will check regions: ${AW_REGIONS[*]}"
  echo

    # Ensure Assured Workloads admin permissions (only in org-managed AW mode)
    if [[ -n "${EXISTING_ENCLAVE_FOLDER_ID:-}" ]]; then
      log_info "Preserving pre-created enclave folder ${EXISTING_ENCLAVE_FOLDER_ID}; skipping organization roles/assuredworkloads.admin check."
    elif ! gcloud organizations get-iam-policy "${ORGANIZATION_ID}" --flatten="bindings[].members" --format="table(bindings.role,bindings.members)" | grep -q "roles/assuredworkloads.admin.*$current_account"; then
      if [[ "${DEPLOY_ORG_IAM:-true}" == "true" ]]; then
        log_info "Granting Assured Workloads admin role to $current_account"
        if gcloud_safe organizations add-iam-policy-binding "${ORGANIZATION_ID}" \
          --member="user:$current_account" \
          --role="roles/assuredworkloads.admin"; then
          log_info "Successfully granted Assured Workloads admin role"
          sleep 30  # Wait for IAM propagation
        else
          log_warn "Failed to grant Assured Workloads admin role - may encounter issues later"
        fi
      else
        log_warn "Skipping organization IAM grant for roles/assuredworkloads.admin (deploy_org_resources.iam = false)."
      fi
    else
      log_info "User already has Assured Workloads admin role"
    fi

  # List and handle enclave-scoped workloads across configured regions
  total_workloads_found=0
  total_workloads_deleted=0
  total_workloads_retained=0

  if [[ -n "${EXISTING_ENCLAVE_FOLDER_ID:-}" ]]; then
    log_info "Preserving pre-created enclave folder ${EXISTING_ENCLAVE_FOLDER_ID}; skipping Assured Workloads workload deletion."
  else
  for region in "${AW_REGIONS[@]}"; do
    log_info "Checking region: $region..."
    workloads=$(gcloud assured workloads list \
      --organization="${ORGANIZATION_ID}" \
      --location="${region}" \
      --format="value(name,displayName,resources[].resourceId)" 2>/dev/null || echo "")

    if [[ -z "$workloads" ]]; then
      log_info "  No workloads found in $region"
      continue
    fi

    while IFS=$'\t' read -r workload workload_name workload_resource_ids; do
      [[ -n "$workload" ]] || continue

      if [[ -z "$workload_name" ]]; then
        workload_name=$(gcloud assured workloads describe "$workload" --location="${region}" --format="value(displayName)" 2>/dev/null || echo "Unknown")
      fi

      if ! workload_belongs_to_enclave "${workload_name}" "${workload_resource_ids}"; then
        log_info "  Skipping unrelated workload: ${workload_name} (region: $region; does not match prefix '${PREFIX:-}' or enclave folder)"
        continue
      fi

      total_workloads_found=$((total_workloads_found + 1))
      log_info "  Processing enclave workload: $workload_name (region: $region)"

      # Get projects in this workload (handles numeric CONSUMER_PROJECT IDs and projects/ prefixes)
      workload_projects=$(list_aw_workload_projects "$workload" "${region}")

      if [[ -n "$workload_projects" ]]; then
        log_info "Found projects in workload: $workload_projects"

        # Clean up each project
        for project in $workload_projects; do
          log_info "Cleaning up project $project from workload"

          # Remove liens
          gcloud_safe resource-manager liens list --project="$project" --format="value(name)" 2>/dev/null | while read -r lien; do
            if [[ -n "$lien" ]]; then
              log_info "Removing lien: $lien"
              gcloud_safe resource-manager liens delete "$lien" || true
            fi
          done

          # Unlink billing
          gcloud_safe billing projects unlink "$project" 2>/dev/null || true

          # Delete project and wait for completion
          if gcloud_safe projects delete "$project" --quiet; then
            log_info "Project $project deletion initiated, waiting for completion..."
            wait_for_project_deletion "$project"
          else
            log_warn "Failed to delete project $project - will be handled by terraform later"
          fi
        done
      fi

      # Now delete the empty workload with proper retry logic
      log_info "    Attempting to delete workload: $workload_name"
      max_attempts=5
      attempt=1
      workload_deleted=false

      while [[ $attempt -le $max_attempts ]]; do
        log_info "    Attempt $attempt/$max_attempts"

        if gcloud_safe assured workloads delete "$workload" --location="${region}" --quiet; then
          log_info "    ✓ Successfully deleted workload: $workload_name"
          invalidate_aw_workload_inventory
          workload_deleted=true
          ((total_workloads_deleted++)) || true
          break
        else
          log_warn "    Attempt $attempt failed - workload may still contain resources"

          if [[ $attempt -lt $max_attempts ]]; then
            # Check what resources are still in the workload
            log_info "    Checking workload contents..."
            remaining_resources=$(gcloud assured workloads describe "$workload" \
              --location="${region}" \
              --format="value(resources[].resourceId)" 2>/dev/null || echo "")

            if [[ -n "$remaining_resources" ]]; then
              log_info "Workload still contains: $remaining_resources"

              # Aggressively clean up contained resources
              for resource in $remaining_resources; do
                if [[ "$resource" =~ ^[0-9]+$ ]]; then
                   # It's a folder
                   log_info "Found folder $resource in workload - attempting recursive cleanup"
                   clean_folder_recursive "$resource"
                fi
              done

              # Re-check contents after cleanup
              remaining_resources=$(gcloud assured workloads describe "$workload" \
              --location="${region}" \
              --format="value(resources[].resourceId)" 2>/dev/null || echo "")

              # Check if remaining resources are only undeletable Assured Workload folders
              only_aw_folders=true
              for resource in $remaining_resources; do
                if [[ "$resource" =~ ^projects/ ]]; then
                  # It's a project, not just a folder
                  only_aw_folders=false
                  break
                elif [[ "$resource" =~ ^[0-9]+$ ]]; then
                  # Check if it's an Assured Workload folder
                  folder_info=$(gcloud resource-manager folders describe "$resource" --format="value(displayName)" 2>/dev/null || echo "")

                  # Verify if folder is actually empty
                  is_empty=true
                  if gcloud projects list --filter="parent.id=$resource" --format="value(projectId)" --limit=1 2>/dev/null | grep -q .; then
                      is_empty=false
                  elif gcloud resource-manager folders list --folder="$resource" --format="value(name)" --limit=1 2>/dev/null | grep -q .; then
                      is_empty=false
                  fi

                  if [[ "$is_empty" == "false" ]]; then
                      log_warn "Folder $resource ($folder_info) is NOT empty - recursive cleanup might have failed"
                      only_aw_folders=false
                  elif ! echo "$folder_info" | grep -qi "StellarEngine"; then
                    log_warn "Folder $resource ($folder_info) remains - might be retention protected"
                  fi
                fi
              done

              if [[ "$only_aw_folders" == "true" ]]; then
                log_warn "    Workload only contains Assured Workload folders (30-day retention)"
                log_warn "    Cannot delete now - will auto-delete after retention period"
                ((total_workloads_retained++)) || true
                break  # Break out of the attempt loop
              fi

              log_info "Waiting for resources to be fully deleted..."
              # Poll for resource deletion status
              wait_count=0
              max_wait=24  # 2 minutes in 5-second intervals
              while [[ $wait_count -lt $max_wait ]]; do
                still_exists=false
                for resource in $remaining_resources; do
                  if [[ "$resource" =~ ^projects/ ]]; then
                    project_id=${resource#projects/}
                    # Check if project is truly active
                    p_state=$(gcloud projects describe "$project_id" --format="value(lifecycleState)" 2>/dev/null || echo "DELETED")
                    if [[ "$p_state" != "DELETED" ]] && [[ "$p_state" != "DELETE_REQUESTED" ]]; then
                      still_exists=true
                      break
                    fi
                  elif [[ "$resource" =~ ^[0-9]+$ ]]; then
                    # Folder ID - check if it still exists (excluding Assured Workload folders)
                    folder_info=$(gcloud resource-manager folders describe "$resource" --format="value(displayName,lifecycleState)" 2>/dev/null || echo "")
                    if [[ -n "$folder_info" ]] && echo "$folder_info" | grep -q "ACTIVE"; then
                      if ! echo "$folder_info" | grep -qi "StellarEngine"; then
                        # Non-Assured Workload folder still exists
                        still_exists=true
                        break
                      fi
                    fi
                  fi
                done

                if [[ "$still_exists" == "false" ]]; then
                  log_info "All deletable resources are now deleted"
                  break
                fi

                sleep 5
                wait_count=$((wait_count + 1))
              done
            fi
          fi
        fi
        ((attempt++))
      done

      if [[ "$workload_deleted" == "false" ]] && [[ $attempt -gt $max_attempts ]]; then
        log_error "    ✗ Failed to delete workload: $workload_name"
        log_error "    This workload may require manual deletion"
        ((total_workloads_retained++)) || true
      fi
      echo
    done <<< "$workloads"
  done

  # Summary of Assured Workloads cleanup
  echo
  log_info "=========================================="
  log_info "ASSURED WORKLOADS CLEANUP SUMMARY"
  log_info "=========================================="
  log_info "Total enclave workloads found: $total_workloads_found"
  log_info "Successfully deleted: $total_workloads_deleted"
  if [[ $total_workloads_retained -gt 0 ]]; then
    log_warn "Retained (30-day retention): $total_workloads_retained"
    log_warn "These will auto-delete after the retention period expires"
  fi

  # Final verification across checked regions (enclave-scoped)
  log_info "Verifying remaining enclave workloads across checked regions..."
  remaining_count=0
  for region in "${AW_REGIONS[@]}"; do
    remaining_raw=$(gcloud assured workloads list \
      --organization="${ORGANIZATION_ID}" \
      --location="${region}" \
      --format="value(name,displayName,resources[].resourceId)" 2>/dev/null || echo "")
    if [[ -n "$remaining_raw" ]]; then
      region_remaining=""
      region_count=0
      while IFS=$'\t' read -r rem_wl rem_name rem_res; do
        [[ -n "$rem_wl" ]] || continue
        if workload_belongs_to_enclave "${rem_name}" "${rem_res}"; then
          region_count=$((region_count + 1))
          region_remaining="${region_remaining}${rem_name:-${rem_wl}} "
        fi
      done <<< "$remaining_raw"
      if [[ $region_count -gt 0 ]]; then
        remaining_count=$((remaining_count + region_count))
        log_warn "Region $region still has $region_count enclave workload(s): ${region_remaining}"
      fi
    fi
  done

  if [[ $remaining_count -eq 0 ]]; then
    log_info "✓ All Assured Workloads successfully deleted!"
  else
    log_warn "$remaining_count workload(s) remain (likely 30-day folder retention)"
  fi
  fi
  echo

  # Custom Constraint Cleanup
  cleanup_org_custom_constraints_after_destroy
  echo

  # Remove Assured Workloads folders from terraform state since they can't be deleted (30-day retention)
  if promptUser "Would you like to remove Assured Workloads folders from state (they have 30-day retention and can't be immediately deleted)?"; then
    log_info "Removing Assured Workloads folders from terraform state..."
    terraform state rm 'module.branch-common-services-folder.google_folder.folder[0]' 2>/dev/null || log_warn "Common Services folder not in state"
    terraform state rm 'google_assured_workloads_workload.primary[0]' 2>/dev/null || log_warn "Assured Workloads not in state"
    log_info "These folders will be cleaned up automatically after the 30-day retention period"
  fi


  # Clean up any latent storage buckets that terraform couldn't delete
  if promptUser "Would you like to delete any remaining latent storage buckets?"; then
    log_info "Checking for latent storage buckets..."
    latent_buckets=$(gcloud storage buckets list --format="value(name)" 2>/dev/null | grep -E "^${BOOTSTRAP_PREFIX}-iac-core-(resman|outputs|bootstrap)-" | sed 's|^|gs://|' | tr '\n' ' ' || echo "")

    if [[ -n "$latent_buckets" ]]; then
      log_info "Found latent buckets: $latent_buckets"

      for bucket in $latent_buckets; do
        log_info "Removing all objects from bucket: $bucket"
        gcloud_safe storage rm -r "${bucket}/**" 2>/dev/null || log_warn "No objects found in $bucket or removal failed"

        log_info "Removing empty bucket: $bucket"
        bucket_name=${bucket#gs://}
        if ! gcloud_safe storage buckets delete "gs://${bucket_name}"; then
          log_warn "Failed to remove bucket $bucket, continuing..."
        fi
      done
      log_info "Latent bucket cleanup completed"
    else
      log_info "No latent storage buckets found"
    fi
  fi

  # CRITICAL: Delete the automation project (often requires special handling)
  automation_project="${BOOTSTRAP_PREFIX}-iac-core-0"
  if promptUser "Would you like to delete the automation project (${automation_project})?"; then
    log_info "Checking if automation project ${automation_project} exists..."

    # Check project state first
    project_state=$(gcloud projects describe "${automation_project}" --format="value(lifecycleState)" 2>/dev/null || echo "UNKNOWN")
    
    if [[ "$project_state" == "DELETE_REQUESTED" ]]; then
      log_info "Automation project ${automation_project} is already in DELETE_REQUESTED state. Skipping deletion."
    elif [[ "$project_state" != "UNKNOWN" ]]; then
      log_info "Automation project ${automation_project} exists (State: $project_state), preparing for deletion..."

      # Remove all deletion blockers systematically
      log_info "Step 1: Removing project liens..."
      liens=$(gcloud_safe alpha resource-manager liens list --project="${automation_project}" --format="value(name)" 2>/dev/null || echo "")
      if [[ -n "$liens" ]]; then
        while IFS= read -r lien; do
          if [[ -n "$lien" ]]; then
            log_info "  Removing lien: $lien"
            gcloud_safe alpha resource-manager liens delete "$lien" || log_warn "Failed to remove lien $lien"
          fi
        done <<< "$liens"
      else
        log_info "  No liens found"
      fi

      # Unlink billing
      log_info "Step 2: Unlinking billing account..."
      if gcloud_safe billing projects unlink "${automation_project}" 2>/dev/null; then
        log_info "  Billing unlinked successfully"
      else
        log_info "  No billing to unlink or already unlinked"
      fi

      # Disable problematic APIs
      log_info "Step 3: Disabling APIs that might block deletion..."
      apis_to_disable=("cloudresourcemanager.googleapis.com" "serviceusage.googleapis.com")
      for api in "${apis_to_disable[@]}"; do
        gcloud_safe services disable "$api" --project="${automation_project}" --force 2>/dev/null || log_info "  $api not enabled or already disabled"
      done

      # Wait for changes to propagate
      log_info "Step 4: Waiting 30 seconds for changes to propagate..."
      sleep 30

      # Attempt deletion
      log_info "Step 5: Attempting to delete project ${automation_project}..."
      if gcloud_safe projects delete "${automation_project}" --quiet; then
        log_info "Successfully deleted automation project ${automation_project}"
      else
        log_error "Failed to delete automation project ${automation_project}"
        log_error "This may require manual deletion or additional permissions"
        log_error "To delete manually, run: gcloud projects delete ${automation_project}"
        log_error "You may need to grant additional roles at: https://console.cloud.google.com/iam-admin/iam?organizationId=${ORGANIZATION_ID}"
      fi
    else
      log_info "Automation project ${automation_project} does not exist or was already deleted"
    fi
  fi

  if promptUser "Did you receive any errors deleting projects or Assured Workloads resources?"; then
    restore_destroy_iam_permissions
    release_project_metadata_from_state
    terraform destroy -auto-approve
  fi



  if promptUser "Would you like to delete your .terraform dir and related files (local to Stage 0)?"; then
    # Comprehensive terraform cleanup for stage 0
    if [[ -d ".terraform" ]]; then
      rm -rf .terraform
      log_info "Deleted .terraform directory"
    else
      log_warn ".terraform directory does not exist"
    fi

    # Remove terraform lock file
    if [[ -f ".terraform.lock.hcl" ]]; then
      rm -f .terraform.lock.hcl
      log_info "Deleted .terraform.lock.hcl"
    else
      log_warn ".terraform.lock.hcl does not exist"
    fi

    # Remove any backup state files
    if [[ -f "terraform.tfstate.backup" ]]; then
      rm -f terraform.tfstate.backup
      log_info "Deleted terraform.tfstate.backup"
    fi
  fi

  if promptUser "Would you like to delete your local .tfstate file?"; then
    if [[ -f "terraform.tfstate" ]]; then
      rm -f terraform.tfstate
      log_info "Deleted terraform.tfstate"
    else
      log_warn "terraform.tfstate does not exist"
    fi
  fi
  mark_stage_complete "STAGE_0"
fi

########### Final Cleanup - Orphaned Resources ############
echo -e "\n#######################################################"
echo "#######################################################"
echo "#######################################################"

if promptUser "Would you like to check for and clean up any orphaned resources?"; then
  log_info "Scanning for orphaned projects and folders..."

  # Check for orphaned projects in known folders
  orphaned_projects=$(gcloud projects list --filter="parent.id:${AW_FOLDER_ID:-} OR parent.id:${COMMON_SERVICES_FOLDER_ID:-} OR name~'${PREFIX}-'" --format="value(projectId)" 2>/dev/null | grep "^${PREFIX}-" || echo "")

  if [[ -n "$orphaned_projects" ]]; then
    log_warn "Found orphaned projects: $orphaned_projects"
    if promptUser "Would you like to delete these orphaned projects?"; then

      for project in $orphaned_projects; do
        log_info "Deleting orphaned project: $project"

        # Systematic approach to remove all blockers before deletion
        log_info "Checking for and removing project deletion blockers..."

        # 1. Check for liens (common blocker)
        project_number=$(gcloud projects describe "$project" --format="value(projectNumber)" 2>/dev/null || echo "")
        if [[ -n "$project_number" ]]; then
          liens=$(gcloud alpha resource-manager liens list --project="$project_number" --format="value(name)" 2>/dev/null || echo "")
          if [[ -n "$liens" ]]; then
            log_warn "Found project liens blocking deletion: $liens"
            for lien in $liens; do
              log_info "Removing lien: $lien"
              gcloud_safe alpha resource-manager liens delete "$lien" || log_warn "Failed to remove lien $lien"
            done
          fi
        fi

        # 2. Unlink billing (common blocker)
        log_info "Unlinking billing account from project $project"
        gcloud_safe billing projects unlink "$project" || log_warn "Failed to unlink billing or already unlinked"

        # 3. Disable APIs that might have dependencies
        log_info "Disabling problematic APIs that might block deletion"
        apis_to_disable=("compute.googleapis.com" "container.googleapis.com" "sql.googleapis.com" "cloudfunctions.googleapis.com")
        for api in "${apis_to_disable[@]}"; do
          gcloud_safe services disable "$api" --project="$project" --force || log_warn "Failed to disable $api or not enabled"
        done

        # 4. Remove IAM policies that might have external dependencies
        log_info "Clearing project IAM policies"
        gcloud_safe projects set-iam-policy "$project" <(echo '{"bindings":[]}') || log_warn "Failed to clear IAM policies"

        # 5. Wait for changes to propagate
        log_info "Waiting for deletion blockers removal to propagate..."
        sleep 30

        # 6. Try deletion
        if ! gcloud_safe projects delete "$project" --quiet; then
          log_error "Project $project still cannot be deleted after removing blockers"

          # Advanced debugging
          log_info "Performing advanced diagnostics for project $project..."

          # Check project state
          project_state=$(gcloud projects describe "$project" --format="value(lifecycleState)" 2>/dev/null || echo "UNKNOWN")
          log_info "Project lifecycle state: $project_state"

          # Check for organization policies blocking deletion
          org_policies=$(gcloud resource-manager org-policies list --organization="${ORGANIZATION_ID}" --filter="displayName~delete" --format="value(displayName)" 2>/dev/null || echo "")
          if [[ -n "$org_policies" ]]; then
            log_warn "Organization policies that might block deletion: $org_policies"
          fi

          # Last resort: try force delete with specific flags
          log_info "Attempting force deletion with additional flags..."
          if ! gcloud_safe projects delete "$project" --quiet --verbosity=debug; then
            log_error "Force deletion failed for project $project"
            log_error "This project may require manual intervention or have Assured Workloads protection"

            # Extract project creation info for debugging
            creation_time=$(gcloud projects describe "$project" --format="value(createTime)" 2>/dev/null || echo "Unknown")
            log_info "Project creation time: $creation_time"

            # Check if part of Assured Workloads and handle automatically
            containing_workload=""
            containing_location=""
            if find_aw_workload_for_project "${project}" "${project_number:-}"; then
              containing_workload="${MATCHED_AW_WORKLOAD}"
              containing_location="${MATCHED_AW_LOCATION}"
            fi

            if [[ -n "$containing_location" ]]; then
              log_warn "Project $project is part of Assured Workloads in ${containing_location} - attempting automatic cleanup"

              if [[ -n "$containing_workload" ]]; then
                log_info "Found workload containing project: $containing_workload"

                if [[ -n "${EXISTING_ENCLAVE_FOLDER_ID:-}" ]]; then
                  log_warn "Preserving pre-created enclave folder ${EXISTING_ENCLAVE_FOLDER_ID}; skipping Assured Workloads workload deletion for $containing_workload"
                else
                  # Grant Assured Workloads admin if needed and org IAM mutations are allowed
                  current_account=$(gcloud config list --format 'value(core.account)')
                  if ! gcloud organizations get-iam-policy "${ORGANIZATION_ID}" --flatten="bindings[].members" --format="table(bindings.role,bindings.members)" | grep -q "roles/assuredworkloads.admin.*$current_account"; then
                    if [[ "${DEPLOY_ORG_IAM:-true}" == "true" ]]; then
                      log_info "Granting Assured Workloads admin role to $current_account"
                      gcloud_safe organizations add-iam-policy-binding "${ORGANIZATION_ID}" \
                        --member="user:$current_account" \
                        --role="roles/assuredworkloads.admin"
                      sleep 30
                    else
                      log_warn "Skipping organization IAM grant for roles/assuredworkloads.admin (deploy_org_resources.iam = false)."
                    fi
                  fi

                  # Try to delete the entire workload (which should delete projects)
                  log_info "Attempting to delete workload $containing_workload (which will delete project $project)"
                  if gcloud_safe assured workloads delete "$containing_workload" --location="${containing_location}"; then
                    log_info "Successfully deleted workload and project via Assured Workloads"
                    invalidate_aw_workload_inventory
                  else
                    log_error "Failed to delete workload automatically"
                    log_error "Go to: https://console.cloud.google.com/assuredworkloads and delete the workload manually"
                  fi
                fi
              else
                log_error "Could not identify specific workload containing project $project"
                log_error "Go to: https://console.cloud.google.com/assuredworkloads and delete the workload manually"
              fi
            fi
          else
            log_info "Force deletion succeeded for project $project"
          fi
        else
          log_info "Successfully deleted project $project"
        fi
      done
    fi
  else
    log_info "No orphaned projects found"
  fi

  # Check for empty folders to clean up
  if [[ -n "${COMMON_SERVICES_FOLDER_ID:-}" ]]; then
    if promptUser "Would you like to delete the Common Services folder (${COMMON_SERVICES_FOLDER_ID})?"; then
      if ! gcloud_safe resource-manager folders delete "${COMMON_SERVICES_FOLDER_ID}"; then
        log_warn "Failed to delete Common Services folder - it may still contain resources"
      fi
    fi
  fi

  if [[ -n "${AW_FOLDER_ID:-}" ]]; then
    if [[ -n "${EXISTING_ENCLAVE_FOLDER_ID:-}" ]]; then
      log_info "Preserving pre-created enclave folder ${EXISTING_ENCLAVE_FOLDER_ID}; skipping deletion of ${AW_FOLDER_ID}."
    elif promptUser "Would you like to delete the main Assured Workloads folder ${AW_FOLDER_ID}?"; then
      if ! gcloud_safe resource-manager folders delete "${AW_FOLDER_ID}"; then
        log_warn "Failed to delete main folder - it may still contain resources or be managed by Assured Workloads"
      fi
    fi
  fi
fi

if promptUser "Would you like to remove your gcloud configuration?"; then
  gcloud auth revoke "${DEPLOYER_EMAIL_ADDRESS}"
fi

echo "You have deleted your environment. Please run clean.sh if you are still running into issues."

# Final Sweep Cleanup
if promptUser "Would you like to perform a final deep clean of all local Terraform state and config (Recommended for clean redeploy)?"; then
  log_info "Performing final sweep..."
  
  # Define stages to clean
  STAGES=(
    "${SCRIPT_DIR}/../fast/stages-aw/0-bootstrap"
    "${SCRIPT_DIR}/../fast/stages-aw/1-resman"
    "${SCRIPT_DIR}/../fast/stages-aw/2-networking-a-fedramp"
    "${SCRIPT_DIR}/../fast/stages-aw/2-networking-b-il5-ngfw"
    "${SCRIPT_DIR}/../fast/stages-aw/3-security"
  )

  for stage_dir in "${STAGES[@]}"; do
    if [[ -d "$stage_dir" ]]; then
      log_info "Cleaning $stage_dir..."
      rm -f "$stage_dir/terraform.tfstate"
      rm -f "$stage_dir/terraform.tfstate"*backup
      rm -rf "$stage_dir/.terraform"
      rm -f "$stage_dir/"*-providers.tf
      rm -f "$stage_dir/"*.auto.tfvars.json
      # Removing state, providers, and auto.tfvars.json for a complete reset
    fi
  done
  
  # Also clean local state in experimental dir
  rm -f "${SCRIPT_DIR}/terraform.tfstate"
  rm -f "${SCRIPT_DIR}/terraform.tfstate.backup"
  rm -rf "${SCRIPT_DIR}/.terraform"
  
  log_info "Final sweep completed. Your environment should be ready for a fresh deployment."
fi


# TODO - Remove user permissions
# Keep these
# Organization Policy Administrator
# Organization Role Administrator
# Service Account Admin
