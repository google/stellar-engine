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
umask 077

# Color definitions
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Ensure script works from any directory
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SAMPLE_PATH="${SCRIPT_DIR}/setIAM.yaml.sample"

# Validate arguments
# Supported forms:
#   Organization mode (default): setIAM.sh <user_email> <organization_id>
#   Folder mode (enclave):       setIAM.sh --folder <folder_id> <user_email>
#                                setIAM.sh <user_email> --folder <folder_id>
usage() {
  printf 'Usage:\n' >&2
  printf '  %s <user_email> <organization_id>\n' "$0" >&2
  printf '  %s --folder <folder_id> <user_email>\n' "$0" >&2
}

SCOPE_MODE="organization"
USER_EMAIL=""
ORG_ID=""
FOLDER_ID=""

if [[ $# -eq 2 ]]; then
  if [[ "$1" == -* || "$2" == -* ]]; then
    printf '%b%s%b\n' "$RED" "Error: Invalid arguments" "$NC" >&2
    usage
    exit 1
  fi
  USER_EMAIL="$1"
  ORG_ID="$2"
elif [[ $# -eq 3 ]]; then
  SCOPE_MODE="folder"
  if [[ "$1" == "--folder" ]]; then
    FOLDER_ID="$2"
    USER_EMAIL="$3"
  elif [[ "$2" == "--folder" ]]; then
    USER_EMAIL="$1"
    FOLDER_ID="$3"
  else
    printf '%b%s%b\n' "$RED" "Error: Unsupported arguments for folder mode" "$NC" >&2
    usage
    exit 1
  fi
else
  printf '%b%s%b\n' "$RED" "Error: Invalid number of arguments" "$NC" >&2
  usage
  exit 1
fi

# Validate user email strictly before running any external commands
EMAIL_REGEX='^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$'
if [[ ! "$USER_EMAIL" =~ $EMAIL_REGEX ]]; then
  printf '%b%s%b\n' "$RED" "Error: Invalid user email address format" "$NC" >&2
  exit 1
fi

# Validate target resource ID strictly before running any external commands
NUMERIC_ID_REGEX='^[0-9]+$'
if [[ "$SCOPE_MODE" == "organization" ]]; then
  if [[ ! "$ORG_ID" =~ $NUMERIC_ID_REGEX ]]; then
    printf '%b%s%b\n' "$RED" "Error: Organization ID should be numeric" "$NC" >&2
    exit 1
  fi
  TARGET_LABEL="organization ${ORG_ID}"
else
  FOLDER_ID="${FOLDER_ID#folders/}"
  if [[ ! "$FOLDER_ID" =~ $NUMERIC_ID_REGEX ]]; then
    printf '%b%s%b\n' "$RED" "Error: Folder ID should be numeric or in folders/<id> format" "$NC" >&2
    exit 1
  fi
  TARGET_LABEL="folder ${FOLDER_ID}"
fi

# Check if sample file exists
if [[ ! -f "$SAMPLE_PATH" ]]; then
  printf '%b%s%b\n' "$RED" "Error: Sample YAML file not found: $SAMPLE_PATH" "$NC" >&2
  exit 1
fi

# Check required CLI dependencies
if ! command -v jq > /dev/null 2>&1; then
  printf '%b%s%b\n' "$RED" "Error: jq is not installed. Please install it first." "$NC" >&2
  exit 1
fi

if ! command -v gcloud > /dev/null 2>&1; then
  printf '%b%s%b\n' "$RED" "Error: gcloud is not installed. Please install it first." "$NC" >&2
  exit 1
fi

MEMBER="user:${USER_EMAIL}"

printf '%b%s%b\n' "$BLUE" "Fetching current IAM policy for ${TARGET_LABEL}" "$NC"

# Get current IAM policy
if [[ "$SCOPE_MODE" == "organization" ]]; then
  if ! CURRENT_POLICY=$(gcloud organizations get-iam-policy "$ORG_ID" --format=json); then
    printf '%b%s%b\n' "$RED" "Error: Failed to get current IAM policy" "$NC" >&2
    exit 1
  fi
else
  if ! CURRENT_POLICY=$(gcloud resource-manager folders get-iam-policy "$FOLDER_ID" --format=json); then
    printf '%b%s%b\n' "$RED" "Error: Failed to get current IAM policy" "$NC" >&2
    exit 1
  fi
fi

printf '%b%s%b\n' "$GREEN" "Current IAM policy fetched successfully" "$NC"

# Parse roles directly from the sample file without shell or sed interpolation
printf '%b%s%b\n' "$BLUE" "Parsing roles from template file" "$NC"
SAMPLE_ROLES_RAW=$(jq -r '(.bindings // [])[].role' "$SAMPLE_PATH")

# Roles that are only valid or meaningful at the organization/billing scope and
# must not be bound on a delegated enclave folder.
is_org_only_bootstrap_role() {
  case "$1" in
    roles/assuredworkloads.admin|\
    roles/axt.admin|\
    roles/billing.admin|\
    roles/iam.organizationRoleAdmin|\
    roles/orgpolicy.policyAdmin|\
    roles/resourcemanager.organizationAdmin)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

ALL_SAMPLE_ROLES=()
while IFS= read -r role; do
  if [[ -n "$role" ]]; then
    if [[ "$SCOPE_MODE" == "folder" ]] && is_org_only_bootstrap_role "$role"; then
      continue
    fi
    ALL_SAMPLE_ROLES+=("$role")
  fi
done <<< "$SAMPLE_ROLES_RAW"

if [[ "$SCOPE_MODE" == "folder" ]]; then
  HAS_FOLDER_ADMIN=false
  for role in "${ALL_SAMPLE_ROLES[@]}"; do
    if [[ "$role" == "roles/resourcemanager.folderAdmin" ]]; then
      HAS_FOLDER_ADMIN=true
      break
    fi
  done
  if [[ "$HAS_FOLDER_ADMIN" == "false" ]]; then
    ALL_SAMPLE_ROLES+=("roles/resourcemanager.folderAdmin")
  fi
fi

# Display current user's exact unconditional role assignments
printf '%b%s%b\n' "$YELLOW" "Current roles for ${USER_EMAIL}:" "$NC"
CURRENT_USER_ROLES_RAW=$(
  jq -r --arg user "$MEMBER" \
    '(.bindings // [])[] | select((.condition == null) and (((.members // []) | index($user)) != null)) | .role' \
    <<< "$CURRENT_POLICY" | sort -u
)
if [[ -n "$CURRENT_USER_ROLES_RAW" ]]; then
  printf '%s\n' "$CURRENT_USER_ROLES_RAW"
fi

# Identify roles that need to be added (not already assigned)
printf '%b%s%b\n' "$YELLOW" "New roles to be added for ${USER_EMAIL}:" "$NC"
NEW_ROLES=()
if [[ ${#ALL_SAMPLE_ROLES[@]} -gt 0 ]]; then
  for role in "${ALL_SAMPLE_ROLES[@]}"; do
    if ! grep -Fxq -- "$role" <<< "$CURRENT_USER_ROLES_RAW"; then
      printf '%s\n' "$role"
      NEW_ROLES+=("$role")
    fi
  done
fi

if [[ ${#NEW_ROLES[@]} -eq 0 ]]; then
  printf '%b%s%b\n' "$GREEN" "No new roles to add. User already has all specified roles." "$NC"
  exit 0
fi

# Create updated policy by merging current policy with new roles
printf '%b%s%b\n' "$BLUE" "Creating updated IAM policy" "$NC"
UPDATED_POLICY="$CURRENT_POLICY"

for ROLE in "${NEW_ROLES[@]}"; do
  if jq -e --arg role "$ROLE" \
    '(.bindings // []) | any(.role == $role and .condition == null)' \
    <<< "$UPDATED_POLICY" > /dev/null; then
    printf '%b%s%b\n' "$BLUE" "Adding user to existing role: ${ROLE}" "$NC"
    UPDATED_POLICY=$(
      jq --arg role "$ROLE" --arg user "$MEMBER" '
        .bindings = [
          (.bindings // [])[] |
          if .role == $role and .condition == null and (((.members // []) | index($user)) == null) then
            .members = ((.members // []) + [$user])
          else
            .
          end
        ]
      ' <<< "$UPDATED_POLICY"
    )
  else
    printf '%b%s%b\n' "$BLUE" "Adding new role binding: ${ROLE}" "$NC"
    UPDATED_POLICY=$(
      jq --arg role "$ROLE" --arg user "$MEMBER" '
        .bindings = ((.bindings // []) + [{ "role": $role, "members": [$user] }])
      ' <<< "$UPDATED_POLICY"
    )
  fi
done

printf '%b%s%b\n' "$BLUE" "Applying updated IAM policy" "$NC"

# Apply the updated policy by passing it via stdin to gcloud
if [[ "$SCOPE_MODE" == "organization" ]]; then
  if gcloud organizations set-iam-policy "$ORG_ID" /dev/stdin --format=json <<< "$UPDATED_POLICY"; then
    printf '%b%s%b\n' "$GREEN" "Successfully updated IAM policy for ${TARGET_LABEL}" "$NC"
  else
    printf '%b%s%b\n' "$RED" "Failed to update IAM policy" "$NC" >&2
    exit 1
  fi
else
  if gcloud resource-manager folders set-iam-policy "$FOLDER_ID" /dev/stdin --format=json <<< "$UPDATED_POLICY"; then
    printf '%b%s%b\n' "$GREEN" "Successfully updated IAM policy for ${TARGET_LABEL}" "$NC"
    printf '%b%s%b\n' "$YELLOW" "Note: Org-only roles were skipped in folder mode. Ensure Layer 0a / out-of-band grants cover billing (roles/billing.user), org policies (roles/orgpolicy.policyAdmin), and Assured Workloads (if not using existing_folder_id). See docs/multi-enclave.md." "$NC"
  else
    printf '%b%s%b\n' "$RED" "Failed to update IAM policy" "$NC" >&2
    exit 1
  fi
fi
