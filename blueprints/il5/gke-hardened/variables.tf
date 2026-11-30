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

variable "bastion_vm_zone" {
  description = "Optional GCP zone for the bastion host VM. Defaults to the first available zone in `region` when null."
  type        = string
  default     = null
  validation {
    condition = (
      var.bastion_vm_zone == null ||
      startswith(var.bastion_vm_zone, "${var.region}-")
    )
    error_message = "bastion_vm_zone must be located within region."
  }
}

variable "config_sync_secret_type" {
  description = "The type of secret Config Sync uses to authenticate to the Git repository in source_repo. The cookiefile, githubapp, ssh, and token values need a git-creds Kubernetes Secret that you create out of band in the config-management-system namespace. The gcpserviceaccount value needs config_sync_service_account_email. The none value needs no credentials."
  type        = string
  default     = "none"
  nullable    = false
  # The gcenode type needs Workload Identity disabled, and the cluster in this
  # blueprint always enables it, so the list leaves gcenode out.
  validation {
    condition = contains(
      [
        "cookiefile", "gcpserviceaccount", "githubapp", "none", "ssh", "token"
      ],
      var.config_sync_secret_type
    )
    error_message = "The config_sync_secret_type value must be one of cookiefile, gcpserviceaccount, githubapp, none, ssh, or token."
  }
}

variable "config_sync_service_account_email" {
  description = "The email of the user-managed service account Config Sync uses to authenticate to the Git repository in source_repo. Set it when and only when config_sync_secret_type is gcpserviceaccount. This blueprint creates no IAM binding for the account, so grant roles/iam.workloadIdentityUser on it to the member serviceAccount:MAIN_PROJECT_ID.svc.id.goog[config-management-system/root-reconciler], and grant the account read access to the repository."
  type        = string
  default     = null
  validation {
    condition = (
      (var.config_sync_secret_type == "gcpserviceaccount") ==
      (var.config_sync_service_account_email != null)
    )
    error_message = "Set config_sync_service_account_email when and only when config_sync_secret_type is gcpserviceaccount."
  }
  validation {
    condition = (
      var.config_sync_service_account_email == null ||
      can(regex(
        "^[a-z][a-z0-9-]{4,28}[a-z0-9]@[a-z0-9.-]+\\.iam\\.gserviceaccount\\.com$",
        var.config_sync_service_account_email
      ))
    )
    error_message = "The config_sync_service_account_email value must be a user-managed service account email such as name@my-project.iam.gserviceaccount.com."
  }
}

variable "gatekeeper_sa" {
  description = "The service account Gatekeeper uses to push metrics to GCP."
  type        = string
}

variable "gke_cluster_enable_private_endpoint" {
  description = "The Private Cluster configuration to enable private end point."
  type        = bool
  # default     = false
}

variable "gke_cluster_master_global_access" {
  description = "The Private Cluster configuration to check the master Global Access."
  type        = bool
  # default     = false
}

variable "gke_cluster_name" {
  description = "The GKE Kubernetes Cluster Name."
  type        = string
  # default     = "gke-kubernetes-cls"
}

variable "gke_initial_node_per_zone" {
  description = "The intial number of Node per each zone."
  type        = number
  #default     = 1
}

variable "gke_nodepool_name" {
  description = "The GKE Kubernetes Cluster Name."
  type        = string
  # default     = "gke-nodepool-k8s"
}

variable "gke_vpc_master_ipv4_cidr_block" {
  description = "The CIDR Range for the GKE Master IP CIDR Ranges for the k8s used for VPC configuration."
  type        = string
  # default     = "192.168.0.0/28"
}

variable "kms_key_names" {
  description = "Key names and base attributes, which must include a `default` entry referenced by the cluster, node pool, and bastion VM. Set attributes to null if not needed."
  type = map(object({
    destroy_scheduled_duration = optional(string)
    # CIS Compliance Benchmark 1.10.
    rotation_period               = optional(string, "7776000s")
    labels                        = optional(map(string))
    purpose                       = optional(string, "ENCRYPT_DECRYPT")
    skip_initial_version_creation = optional(bool, false)
    version_template = optional(object({
      algorithm        = string
      protection_level = optional(string, "HSM")
    }))
    iam = optional(map(list(string)), {})
    iam_bindings = optional(map(object({
      members = list(string)
      role    = string
      condition = optional(object({
        expression  = string
        title       = string
        description = optional(string)
      }))
    })), {})
    iam_bindings_additive = optional(map(object({
      member = string
      role   = string
      condition = optional(object({
        expression  = string
        title       = string
        description = optional(string)
      }))
    })), {})
  }))
  default = {
    "default" = {
      rotation_period            = "7776000s"
      destroy_scheduled_duration = "2592000s"
      labels = {
        team = "gke-team"
      }
      version_template = {
        algorithm        = "GOOGLE_SYMMETRIC_ENCRYPTION"
        protection_level = "HSM"
      }
    }
  }
  nullable = false
  validation {
    condition     = contains(keys(var.kms_key_names), "default")
    error_message = "kms_key_names must include a key named \"default\" because main.tf references module.kms.keys.default.id."
  }
}

variable "kms_keyring_name" {
  description = "Keyring attributes."
  type = object({
    location = string
    name     = string
  })
}

variable "local_admin_external_ip" {
  description = "local admin workstation external ip to ssh into bastion vm."
  type        = list(string)
}

variable "main_project_id" {
  description = "The ID of the project in which to create the GKE cluster."
  type        = string
}

variable "master_authorized_ranges_ip_ranges" {
  description = "The CIDR Range for the GKE Nodes Pool when enabled Private End Point with master aurhotized ranges of CIDR."
  type        = string
}

variable "nat_gateway_name" {
  description = "The nat gateway for outboud routing from the cluster."
  type        = string
}

variable "nat_router_name" {
  description = "The nat router for outboud routing from the cluster."
  type        = string
}

variable "network_name" {
  description = "The VPC Name."
  type        = string
  # default     = "vpc-gke-kubernetes"
}

variable "node_config_tags" {
  description = "The Tags on the Node Configuration."
  type        = list(string)
  nullable    = false
}

variable "node_disk_size_gb" {
  description = "The disk size in GB to be given to each node."
  type        = number
}

variable "node_machine_type" {
  description = "The node machine type, which must support Confidential GKE Nodes, such as the N2D, C2D or C3D series."
  type        = string
  default     = "n2d-standard-2"
}

variable "nodepool_node_count" {
  description = "Number of node per zone in the Nodepool."
  type = object({
    current = optional(number)
    initial = number
  })
  nullable = false
}

variable "policy_controller_exemptable_namespaces" {
  description = "The exemted namespaces for policy controller."
  type        = list(any)
  default     = []
}

variable "region" {
  description = "The GCP region to use for the resources."
  type        = string
}

variable "remove_default_node_pool" {
  description = "Remove the default node pool, which runs without the hardened node settings of the cluster node pool."
  type        = bool
  default     = true
  nullable    = false
}

variable "snapshot_max_retention_days" {
  description = "The maximum number of days to retain snapshots."
  type        = number
  default     = 14
}

variable "source_branch" {
  description = "The branch of the repository used for config sync gitops."
  type        = string
  default     = "main"
}

variable "source_dir" {
  description = "The directory in the repository containing policies."
  type        = string
}

variable "source_repo" {
  description = "The repository used for config sync gitops."
  type        = string
}

variable "subnetwork_ip_cidr_range_1" {
  description = "The CIDR Range for the VPC Subnet."
  type        = string
  # default     = "10.0.4.0/22"
}

variable "subnetwork_name" {
  description = "The Subnet Name."
  type        = string
  # default     = "subnet-gke-kubernetes"
}

variable "subnetwork_secondary_ip_range_pods_1" {
  description = "The CIDR Range for the secondary IP CIDR Ranges for the k8s pods."
  type        = string
  # default     = "10.4.0.0/14"
}

variable "subnetwork_secondary_ip_range_services_1" {
  description = "The CIDR Range for the secondary IP CIDR Ranges for the k8s services."
  type        = string
  # default     = "10.0.32.0/20"
}
