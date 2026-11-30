/**
 * Copyright 2023 Google LLC
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

locals {
  required_apis = toset([
    "anthosconfigmanagement.googleapis.com",
    "binaryauthorization.googleapis.com",
    "cloudkms.googleapis.com",
    "cloudresourcemanager.googleapis.com",
    "compute.googleapis.com",
    "container.googleapis.com",
    "dns.googleapis.com",
    "gkehub.googleapis.com",
    "iam.googleapis.com",
    "logging.googleapis.com",
    "monitoring.googleapis.com",
    "storage.googleapis.com",
  ])
  kms_encrypter_members = [
    google_service_account.gke.member,
    data.google_storage_project_service_account.gcs_sa.member,
    "serviceAccount:service-${data.google_project.current.number}@compute-system.iam.gserviceaccount.com",
    google_project_service_identity.container_engine_robot.member,
  ]
}

data "google_project" "current" {
  project_id = var.main_project_id
}

# Only uncomment if no organization policies enforce the below
# resource "google_compute_project_metadata" "default" {
#   metadata = {
# enable-oslogin = "TRUE" # CIS Compliance Benchmark 4.4 - applies to all VMs in project
# enable-osconfig = "TRUE" # CIS Compliance Benchmark 4.12 - applies to all VMs in project
#   }
# }

resource "google_service_account" "gke" {
  # The account_id value allows at most 30 characters and no trailing hyphen.
  account_id = replace(substr("gke-${var.main_project_id}", 0, 30), "/-+$/", "")
  project    = var.main_project_id
  depends_on = [google_project_service.required_apis]
}

resource "google_service_account" "gatekeeper_sa" {
  project      = var.main_project_id
  account_id   = var.gatekeeper_sa
  display_name = "GSA for GKE Policy Controller/Gatekeeper"
  depends_on   = [google_project_service.required_apis]
}

resource "google_project_iam_member" "gatekeeper_monitoring_writer" {
  project = var.main_project_id
  role    = "roles/monitoring.metricWriter"
  member  = "serviceAccount:${google_service_account.gatekeeper_sa.email}"
}

resource "google_service_account_iam_member" "gatekeeper_wi_binding" {
  service_account_id = google_service_account.gatekeeper_sa.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "serviceAccount:${var.main_project_id}.svc.id.goog[gatekeeper-system/gatekeeper-admin]"
  depends_on         = [google_service_account.gatekeeper_sa]
}

resource "google_project_service" "required_apis" {
  for_each           = local.required_apis
  project            = var.main_project_id
  service            = each.value
  disable_on_destroy = false
}

resource "google_project_service" "storagetransfer_api" {
  project            = var.main_project_id
  service            = "storagetransfer.googleapis.com"
  disable_on_destroy = false
}

resource "google_project_service_identity" "container_engine_robot" {
  provider   = google-beta
  project    = var.main_project_id
  service    = "container.googleapis.com"
  depends_on = [google_project_service.required_apis]
}

data "google_storage_project_service_account" "gcs_sa" {
  project    = var.main_project_id
  depends_on = [google_project_service.required_apis]
}

resource "google_gke_hub_feature" "configmanagement_feature" {
  project    = var.main_project_id
  name       = "configmanagement"
  location   = "global"
  depends_on = [google_project_service.required_apis]
}

resource "google_gke_hub_feature_membership" "configmanagement_feature_member" {
  project  = var.main_project_id
  location = "global"

  feature             = google_gke_hub_feature.configmanagement_feature.name
  membership          = module.cluster.fleet[0].membership_id
  membership_location = module.cluster.fleet[0].membership_location

  configmanagement {
    version = "1.20.3"

    policy_controller {
      enabled                    = true
      referential_rules_enabled  = true
      audit_interval_seconds     = "60"
      template_library_installed = false
      exemptable_namespaces      = var.policy_controller_exemptable_namespaces
    }
    config_sync {
      source_format = "unstructured"
      enabled       = true
      git {
        gcp_service_account_email = var.config_sync_service_account_email
        sync_repo                 = var.source_repo
        secret_type               = var.config_sync_secret_type
        sync_branch               = var.source_branch
        policy_dir                = var.source_dir
      }
    }
  }
}

module "kms" {
  source     = "../../../modules/kms"
  project_id = var.main_project_id
  keys       = var.kms_key_names
  keyring    = var.kms_keyring_name
  iam = {
    "roles/cloudkms.cryptoKeyEncrypterDecrypter" = local.kms_encrypter_members
  }
  depends_on = [
    google_project_service.required_apis,
    google_project_service_identity.container_engine_robot,
  ]
}

module "vpc" {
  source                  = "../../../modules/net-vpc"
  project_id              = var.main_project_id
  name                    = var.network_name
  auto_create_subnetworks = false
  subnets = [
    {
      ip_cidr_range = var.subnetwork_ip_cidr_range_1
      name          = var.subnetwork_name
      region        = var.region
      secondary_ip_ranges = {
        pods = {
          ip_cidr_range = var.subnetwork_secondary_ip_range_pods_1
        }
        services = {
          ip_cidr_range = var.subnetwork_secondary_ip_range_services_1
        }
      }
      # CIS Compliance Benchmark 3.8
      flow_logs_config = {
        aggregation_interval = "INTERVAL_5_SEC"
        flow_sampling        = 1.0
        metadata             = "INCLUDE_ALL_METADATA"
        filter_expression    = "true"
      }
    }
  ]
  dns_policy = {
    logging = true # CIS Compliance Benchmark 2.12
  }
  # Fabric v59 adds a DirectPath route by default; keep the previous routes.
  create_googleapis_routes = {
    directpath = false
  }
  depends_on = [google_project_service.required_apis]
}

module "cluster" {
  source              = "../../../modules/gke-cluster-standard-se"
  project_id          = var.main_project_id
  name                = var.gke_cluster_name
  location            = var.region
  deletion_protection = false
  access_config = {
    dns_access = {
      allow_external_traffic = false
    }
    ip_access = {
      authorized_ranges = {
        internal-vms = var.master_authorized_ranges_ip_ranges
      }
      disable_public_endpoint = var.gke_cluster_enable_private_endpoint
      private_endpoint_config = {
        global_access = var.gke_cluster_master_global_access
      }
    }
    master_ipv4_cidr_block = var.gke_vpc_master_ipv4_cidr_block
    private_nodes          = true
  }
  vpc_config = {
    network    = module.vpc.self_link
    subnetwork = module.vpc.subnet_self_links["${var.region}/${var.subnetwork_name}"]
  }
  default_nodepool = {
    initial_node_count = var.gke_initial_node_per_zone
    remove_pool        = var.remove_default_node_pool
  }
  node_config = {
    boot_disk_kms_key = module.kms.keys.default.id

    # CIS Compliance Benchmark 4.1/ 4.2
    service_account = google_service_account.gke.email

    tags = var.node_config_tags
  }
  # The previous module defaults, kept so the existing cluster does not change.
  enable_addons = {
    dns_cache                      = false
    gce_persistent_disk_csi_driver = false
    gcp_filestore_csi_driver       = false
    gcs_fuse_csi_driver            = false
  }
  enable_features = {
    binary_authorization = true
    cost_management      = false
    dataplane_v2         = true
    fqdn_network_policy  = false
    shielded_nodes       = true
    database_encryption = {
      state    = "ENCRYPTED"
      key_name = module.kms.keys.default.id
    }
  }
  depends_on = [module.vpc, module.kms]
}

moved {
  from = module.cluster_nodepool
  to   = module.cluster-nodepool
}

module "cluster-nodepool" {
  source       = "../../../modules/gke-nodepool"
  project_id   = var.main_project_id
  cluster_name = var.gke_cluster_name
  location     = var.region
  name         = var.gke_nodepool_name
  node_count   = var.nodepool_node_count

  # CIS Compliance Benchmark 4.1/4.2
  service_account = {
    email = google_service_account.gke.email
  }
  node_config = {
    boot_disk_kms_key = module.kms.keys.default.id
    disk_size_gb      = var.node_disk_size_gb
    machine_type      = var.node_machine_type
    # CIS Compliance Benchmark 4.11, needs a confidential machine type
    confidential_nodes = true
    # CIS Compliance Benchmark 4.3
    metadata = {
      block-project-ssh-keys = "true"
    }
    shielded_instance_config = {
      enable_secure_boot          = true
      enable_integrity_monitoring = true
    }
  }
  depends_on = [module.cluster]
}

data "google_compute_zones" "available" {
  count      = var.bastion_vm_zone == null ? 1 : 0
  project    = var.main_project_id
  region     = var.region
  status     = "UP"
  depends_on = [google_project_service.required_apis]
}

module "compute-vm" {
  source       = "../../../modules/compute-vm"
  name         = "bastion-vm"
  project_id   = var.main_project_id
  zone         = var.bastion_vm_zone != null ? var.bastion_vm_zone : sort(data.google_compute_zones.available[0].names)[0]
  machine_type = "e2-medium"
  service_account = {
    scopes = ["cloud-platform"]
  }
  snapshot_schedules = {
    daily-backup = {
      schedule = {
        daily = {
          days_in_cycle = 1
          start_time    = "04:00"
        }
      }
      retention_policy = {
        max_retention_days = var.snapshot_max_retention_days
      }
    }
  }

  boot_disk = {
    snapshot_schedule = ["daily-backup"]
    source = {
      image = "projects/cos-cloud/global/images/family/cos-stable"
    }
  }
  network_interfaces = [
    {
      network    = "projects/${var.main_project_id}/global/networks/${var.network_name}"
      subnetwork = "projects/${var.main_project_id}/regions/${var.region}/subnetworks/${var.subnetwork_name}"
    }
  ]
  tags = ["allow-iap", "allow-local-connect"]
  encryption = {
    kms_key_self_link = module.kms.keys.default.id
  }
  depends_on = [module.cluster]
}

moved {
  from = google_compute_firewall.allow-iap
  to   = google_compute_firewall.allow_iap
}

resource "google_compute_firewall" "allow_iap" {
  name          = "${var.network_name}-allow-iap"
  description   = "Allow IAP for connecting to GKE from bastion host."
  network       = var.network_name
  project       = var.main_project_id
  source_ranges = ["35.235.240.0/20"]
  allow {
    protocol = "TCP"
    ports    = ["22"]
  }
  log_config {
    metadata = "INCLUDE_ALL_METADATA"
  }
  target_tags = ["allow-iap"]
  depends_on  = [module.vpc]
}

moved {
  from = google_compute_firewall.allow-local-connect
  to   = google_compute_firewall.allow_local_connect
}

resource "google_compute_firewall" "allow_local_connect" {
  count         = 1
  name          = "${var.network_name}-allow-local-connect"
  description   = "Allow for connecting to bastion host from local system."
  network       = var.network_name
  project       = var.main_project_id
  source_ranges = var.local_admin_external_ip
  allow {
    protocol = "TCP"
    ports    = ["22"]
  }
  log_config {
    metadata = "INCLUDE_ALL_METADATA"
  }
  target_tags = ["allow-local-connect"]
  depends_on  = [module.vpc]
}

resource "google_compute_router" "router" {
  project    = var.main_project_id
  name       = var.nat_router_name
  network    = var.network_name
  region     = var.region
  depends_on = [module.vpc]
}

resource "google_compute_router_nat" "nat" {
  project                            = var.main_project_id
  name                               = var.nat_gateway_name
  router                             = google_compute_router.router.name
  region                             = var.region
  nat_ip_allocate_option             = "AUTO_ONLY"
  source_subnetwork_ip_ranges_to_nat = "ALL_SUBNETWORKS_ALL_IP_RANGES"

  log_config {
    enable = true
    filter = "ALL"
  }
  depends_on = [module.vpc]
}