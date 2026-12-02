#!/bin/bash
# Copyright 2025 Google LLC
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


#### This script is in an experimental state, and is designed to help restore an environment where the prefix has not been changed
#### It is currently best used via copy-and-paste of commands as needed (after sourcing config.env)
#### You may still need to change the name of custom org policies in the yaml files for a successful deployment
#### Use this script at your own risk. The author assumes no responsibility for any damages or losses incurred through its use.

set -uo pipefail

SCRIPT_DIR=$( cd -- "$( dirname -- "${BASH_SOURCE[0]}" )" &> /dev/null && pwd )

if [[ -f "${SCRIPT_DIR}/common-functions.sh" ]]; then
  # shellcheck source=scripts/common-functions.sh
  source "${SCRIPT_DIR}/common-functions.sh"
else
  echo "Error: common-functions.sh not found in ${SCRIPT_DIR}." >&2
  exit 1
fi

if [[ -f "${SCRIPT_DIR}/config.env" ]]; then
  if ! load_config "${SCRIPT_DIR}" "PREFIX" "BILLING_ACCOUNT"; then
    exit 1
  fi
elif ! validate_env_vars "PREFIX" "BILLING_ACCOUNT"; then
  log_error "config.env not found in ${SCRIPT_DIR}."
  exit 1
fi

append_unique_env() {
  local candidate="${1:-}"
  local existing
  [[ -n "${candidate}" ]] || return 0
  if [[ ${#ENV_KEYS[@]} -gt 0 ]]; then
    for existing in "${ENV_KEYS[@]}"; do
      if [[ "${existing}" == "${candidate}" ]]; then
        return 0
      fi
    done
  fi
  ENV_KEYS+=("${candidate}")
}

_parse_envs_block_awk() {
  local target_file="$1"
  local assign_op="$2"
  [[ -f "${target_file}" ]] || return 0
  awk -v op="${assign_op}" '
  function emit_key(tok) {
    gsub(/^[[:space:]]*"?|"?[[:space:]]*$/, "", tok)
    if (tok != "") print tok
  }
  {
    line = $0
    pending_blk_comment = 0
    if (!in_block) {
      if (op == "=") {
        cleaned = ""
        n = length(line)
        for (i = 1; i <= n; i++) {
          c = substr(line, i, 1)
          nxt = (i < n) ? substr(line, i + 1, 1) : ""
          if (in_blk_comment) {
            if (c == "*" && nxt == "/") {
              in_blk_comment = 0
              i++
            }
            continue
          }
          if (in_str) {
            if (esc) {
              esc = 0
            } else if (c == "\\") {
              esc = 1
            } else if (c == "\"") {
              in_str = 0
            }
            cleaned = cleaned c
            continue
          }
          if (c == "#" || (c == "/" && nxt == "/")) {
            break
          }
          if (c == "/" && nxt == "*") {
            in_blk_comment = 1
            i++
            continue
          }
          if (c == "\"") {
            in_str = 1
          }
          cleaned = cleaned c
        }
        line = cleaned
      }
      pat = (op == ":") ? "\"envs_folders\"[[:space:]]*:[[:space:]]*\\{" : "^[[:space:]]*envs_folders[[:space:]]*=[[:space:]]*\\{"
      if (match(line, pat)) {
        in_block = 1
        print "__ENVS_FOLDERS_FOUND__"
        depth = 0
        val_depth = 0
        tok = ""
        in_str = 0
        esc = 0
        pending_blk_comment = in_blk_comment
        in_blk_comment = 0
        expect_key = 0
        line = substr(line, RSTART + RLENGTH - 1)
      } else {
        next
      }
    } else if (depth == 1 && val_depth == 0 && !in_str && !in_blk_comment && !expect_key) {
      expect_key = 1
      tok = ""
    }
    n = length(line)
    for (i = 1; i <= n; i++) {
      c = substr(line, i, 1)
      nxt = (i < n) ? substr(line, i + 1, 1) : ""
      if (op == "=" && in_blk_comment) {
        if (c == "*" && nxt == "/") {
          in_blk_comment = 0
          i++
        }
        continue
      }
      if (in_str) {
        if (esc) {
          if (depth == 1 && val_depth == 0 && expect_key) tok = tok c
          esc = 0
        } else if (c == "\\") {
          esc = 1
        } else if (c == "\"") {
          in_str = 0
        } else {
          if (depth == 1 && val_depth == 0 && expect_key) tok = tok c
        }
        continue
      }
      if (op == "=" && (c == "#" || (c == "/" && nxt == "/"))) {
        break
      }
      if (op == "=" && c == "/" && nxt == "*") {
        in_blk_comment = 1
        i++
        continue
      }
      if (c == "\"") {
        in_str = 1
        if (depth == 1 && val_depth == 0 && expect_key) tok = ""
        continue
      }
      if (c == "{") {
        depth++
        if (depth == 1) expect_key = 1
        tok = ""
        continue
      }
      if (c == "}") {
        depth--
        tok = ""
        if (depth <= 0) exit
        if (depth == 1 && val_depth == 0) expect_key = 1
        continue
      }
      if (c == "[" || c == "(") {
        if (depth >= 1) val_depth++
        continue
      }
      if (c == "]" || c == ")") {
        if (val_depth > 0) val_depth--
        continue
      }
      if (depth == 1 && val_depth == 0) {
        if (c == ",") {
          tok = ""
          expect_key = 1
        } else if (expect_key && c == op && (op != "=" || nxt != "=")) {
          emit_key(tok)
          tok = ""
          expect_key = 0
        } else if (expect_key) {
          if (c ~ /[A-Za-z0-9_-]/) {
            tok = tok c
          } else if (c !~ /[[:space:]]/) {
            tok = ""
          }
        }
      }
    }
    if (pending_blk_comment) {
      in_blk_comment = 1
    }
  }
  ' "${target_file}" 2>/dev/null || true
}

parse_json_envs_folders() {
  local json_file="$1"
  [[ -f "${json_file}" ]] || return 0
  if command -v jq >/dev/null 2>&1; then
    jq -r 'if (.envs_folders | type) == "object" then "__ENVS_FOLDERS_FOUND__", (.envs_folders | keys_unsorted[]) else empty end' \
      "${json_file}" 2>/dev/null || true
  elif command -v python3 >/dev/null 2>&1; then
    python3 - "${json_file}" 2>/dev/null <<'PY' || true
import json
import sys

with open(sys.argv[1], encoding="utf-8") as fh:
    data = json.load(fh)
envs = data.get("envs_folders")
if isinstance(envs, dict):
    print("__ENVS_FOLDERS_FOUND__")
    for key in envs:
        print(key)
PY
  else
    _parse_envs_block_awk "${json_file}" ":"
  fi
}

parse_hcl_envs_folders() {
  _parse_envs_block_awk "$1" "="
}

parse_hcl_outputs_location() {
  local tfvars_file="$1"
  local raw_loc=""
  local base_dir=""
  local tilde="~"
  [[ -f "${tfvars_file}" ]] || return 0
  raw_loc=$(awk '
    /^[[:space:]]*(#|\/\/)/ { next }
    /^[[:space:]]*outputs_location[[:space:]]*=[[:space:]]*"[^"]*"/ {
      line = $0
      sub(/^[^=]*=[[:space:]]*"/, "", line)
      sub(/".*$/, "", line)
      print line
      exit
    }
  ' "${tfvars_file}" 2>/dev/null || true)
  [[ -n "${raw_loc}" ]] || return 0
  case "${raw_loc}" in
    "${tilde}")
      [[ -n "${HOME:-}" ]] || return 0
      raw_loc="${HOME}"
      ;;
    "${tilde}/"*)
      [[ -n "${HOME:-}" ]] || return 0
      raw_loc="${HOME}/${raw_loc#"${tilde}/"}"
      ;;
    /*)
      ;;
    *)
      base_dir="$(cd "$(dirname "${tfvars_file}")" && pwd)"
      raw_loc="${base_dir}/${raw_loc}"
      ;;
  esac
  printf '%s\n' "${raw_loc%/}"
}

load_envs_from_json() {
  local json_file="$1"
  local key=""
  local found=false
  while IFS= read -r key; do
    if [[ "${key}" == "__ENVS_FOLDERS_FOUND__" ]]; then
      found=true
      continue
    fi
    append_unique_env "${key}"
  done < <(parse_json_envs_folders "${json_file}")
  [[ "${found}" == "true" ]]
}

load_envs_from_hcl() {
  local tfvars_file="$1"
  local key=""
  local found=false
  while IFS= read -r key; do
    if [[ "${key}" == "__ENVS_FOLDERS_FOUND__" ]]; then
      found=true
      continue
    fi
    append_unique_env "${key}"
  done < <(parse_hcl_envs_folders "${tfvars_file}")
  [[ "${found}" == "true" ]]
}

discover_spoke_envs() {
  local stage_dir="$1"
  local repo_root
  local resman_dir
  local bootstrap_dir
  local outputs_dir=""
  local json_file=""
  local tfvars_file=""
  local env_token=""

  ENV_KEYS=()
  repo_root="$(cd "${SCRIPT_DIR}/.." && pwd)"
  resman_dir="${repo_root}/fast/stages-aw/1-resman"
  bootstrap_dir="${repo_root}/fast/stages-aw/0-bootstrap"

  if [[ -n "${RESTORE_ENVS:-}" ]]; then
    while IFS= read -r env_token; do
      append_unique_env "${env_token}"
    done < <(printf '%s\n' "${RESTORE_ENVS}" | tr ',[:space:]' '\n')
    if [[ ${#ENV_KEYS[@]} -gt 0 ]]; then
      return 0
    fi
  fi

  for json_file in \
    "${stage_dir}/1-resman.auto.tfvars.json" \
    "${stage_dir}/terraform.tfvars.json"; do
    if load_envs_from_json "${json_file}"; then
      return 0
    fi
  done

  for json_file in "${stage_dir}"/*.auto.tfvars.json; do
    [[ -f "${json_file}" ]] || continue
    if load_envs_from_json "${json_file}"; then
      return 0
    fi
  done

  for tfvars_file in \
    "${resman_dir}/terraform.tfvars" \
    "${bootstrap_dir}/terraform.tfvars"; do
    outputs_dir=$(parse_hcl_outputs_location "${tfvars_file}")
    if [[ -n "${outputs_dir}" ]] && load_envs_from_json "${outputs_dir}/tfvars/1-resman.auto.tfvars.json"; then
      return 0
    fi
  done

  if load_envs_from_json "${repo_root}/outputs/tfvars/1-resman.auto.tfvars.json"; then
    return 0
  fi

  for json_file in \
    "${resman_dir}/1-resman.auto.tfvars.json" \
    "${resman_dir}/terraform.tfvars.json" \
    "${bootstrap_dir}/1-resman.auto.tfvars.json" \
    "${bootstrap_dir}/terraform.tfvars.json"; do
    if load_envs_from_json "${json_file}"; then
      return 0
    fi
  done

  for tfvars_file in \
    "${stage_dir}/terraform.tfvars" \
    "${resman_dir}/terraform.tfvars" \
    "${bootstrap_dir}/terraform.tfvars"; do
    if load_envs_from_hcl "${tfvars_file}"; then
      return 0
    fi
  done

  ENV_KEYS=("Test" "Int" "Prod")
}

HOST_PROJECT="${PREFIX}-net-hub-host"
HOST_PROJECT_MODULE="module.hub-project"
IS_IL5=false

if promptUser "Stage 2 - Networking"; then
  # Choose networking paradigm
  echo "Please type \"1\", \"2\", or \"3\" below that corresponds to the network paradigm you want: "
  echo "1) IL2"
  echo "2) FedRAMP High/Moderate"
  echo "3) IL4/IL5"
  if ! read -r choice; then
    log_error "No networking paradigm selected."
    exit 1
  fi

  case "$choice" in
    ########### IL2 / FedRAMP High/Moderate ###########
    1|2)
      HOST_PROJECT="${PREFIX}-net-hub-host"
      HOST_PROJECT_MODULE="module.hub-project"
      cd "${SCRIPT_DIR}/../fast/stages-aw/2-networking-a-fedramp" || exit 1
      ;;
    ########### IL4/IL5 ###########
    3)
      if ! validate_env_vars "REGION"; then
        exit 1
      fi
      HOST_PROJECT="${PREFIX}-net-vdss-host"
      HOST_PROJECT_MODULE="module.vdss-host-project"
      IS_IL5=true
      cd "${SCRIPT_DIR}/../fast/stages-aw/2-networking-b-il5-ngfw" || exit 1
      ;;
    *)
      log_error "Invalid choice '${choice}'. Expected 1, 2, or 3."
      exit 1
      ;;
  esac
else
  log_info "Stage 2 restore skipped."
  exit 0
fi

discover_spoke_envs "${PWD}"
if [[ ${#ENV_KEYS[@]} -gt 0 ]]; then
  log_info "Using spoke environments: ${ENV_KEYS[*]}"
else
  log_info "Using spoke environments: (none)"
fi

# Undelete Projects
gcloud projects undelete "${HOST_PROJECT}"
if [[ ${#ENV_KEYS[@]} -gt 0 ]]; then
  for env_key in "${ENV_KEYS[@]}"; do
    env_lower=$(printf '%s' "${env_key}" | tr '[:upper:]' '[:lower:]')
    gcloud projects undelete "${PREFIX}-${env_lower}-net-host"
  done
fi

# Give projects time to be undeleted
sleep 60

# Reenable Billing
gcloud billing projects link "${HOST_PROJECT}" --billing-account "${BILLING_ACCOUNT}"

# Import Projects
terraform import "${HOST_PROJECT_MODULE}.google_project.project[0]" "${HOST_PROJECT}"
if [[ ${#ENV_KEYS[@]} -gt 0 ]]; then
  for env_key in "${ENV_KEYS[@]}"; do
    env_lower=$(printf '%s' "${env_key}" | tr '[:upper:]' '[:lower:]')
    terraform import "module.env-spoke-projects[\"${env_key}\"].google_project.project[0]" "${PREFIX}-${env_lower}-net-host"
  done
fi

# KMS (IL4/IL5 VDSS NGFW stage only)
if [ "$IS_IL5" = true ]; then
  gcloud kms keys versions restore 1 --location="${REGION}" --keyring='vdss-keyring' --key=default --project="${HOST_PROJECT}"
  gcloud kms keys versions enable 1 --location="${REGION}" --keyring=vdss-keyring --key=default --project="${HOST_PROJECT}"
  terraform import 'module.kms.google_kms_key_ring.default[0]' projects/"${HOST_PROJECT}"/locations/"${REGION}"/keyRings/vdss-keyring
  terraform import 'module.kms.google_kms_crypto_key.default["default"]' projects/"${HOST_PROJECT}"/locations/"${REGION}"/keyRings/vdss-keyring/cryptoKeys/default
fi
