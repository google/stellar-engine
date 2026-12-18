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

mock_provider "google" {
  mock_data "google_project" {
    defaults = {
      number     = "123456789012"
      project_id = "my-project"
    }
  }
}

mock_provider "google-beta" {
  mock_resource "google_project_service_identity" {
    defaults = {
      email  = "service-123456789012@gcp-sa-secretmanager.iam.gserviceaccount.com"
      member = "serviceAccount:service-123456789012@gcp-sa-secretmanager.iam.gserviceaccount.com"
    }
  }
}

mock_provider "tls" {
  mock_resource "tls_private_key" {
    defaults = {
      private_key_pem = "MOCK-PRIVATE-KEY"
    }
  }
  mock_resource "tls_self_signed_cert" {
    defaults = {
      cert_pem = "MOCK-CERT-PEM"
    }
  }
}

mock_provider "time" {}

variables {
  gitlab_uri = "https://gitlab.example.com"
  gke_authorized_ranges = {
    internal-vms = "10.202.0.0/16"
  }
  kms_key      = "projects/core-project/locations/us-east4/keyRings/my-kr/cryptoKeys/default"
  net_project  = "test-net-host"
  network      = "projects/test-net-host/global/networks/prod-spoke-0"
  network_name = "prod-spoke-0"
  nodepool_node_count = {
    initial = 1
  }
  project_id             = "my-project"
  proxy_subnetwork_cidrs = ["10.1.1.0/24"]
  region                 = "us-east4"
  sa                     = "gitlab-sa"
  subnetwork             = "projects/test-net-host/regions/us-east4/subnetworks/prod-tenant-1-subnet"
  zone                   = "us-east4-a"
}

run "default_self_signed_https_load_balancer_and_secret_manager" {
  command = apply

  assert {
    condition     = module.application-lb.forwarding_rule.port_range == "443"
    error_message = "Application LB must expose HTTPS on port 443."
  }

  assert {
    condition     = google_compute_region_ssl_policy.default.min_tls_version == "TLS_1_2" && google_compute_region_ssl_policy.default.profile == "RESTRICTED"
    error_message = "Regional SSL policy must enforce TLS 1.2 minimum with RESTRICTED cipher profile."
  }

  assert {
    condition     = google_compute_region_ssl_policy.default.post_quantum_key_exchange == "ENABLED"
    error_message = "Regional SSL policy must set post_quantum_key_exchange to ENABLED so X25519MLKEM768 is never deferred."
  }

  assert {
    condition     = tls_self_signed_cert.default[0].subject[0].common_name == "gitlab.example.com"
    error_message = "Self-signed certificate common_name must be the hostname without scheme."
  }

  assert {
    condition     = tolist(tls_self_signed_cert.default[0].dns_names) == tolist(["gitlab.example.com"])
    error_message = "Self-signed certificate dns_names must include the GitLab hostname."
  }

  assert {
    condition     = output.tls_certificate_pem == "MOCK-CERT-PEM"
    error_message = "Self-signed certificate PEM must be exported via tls_certificate_pem."
  }

  assert {
    condition = (
      can(regex("^[a-z]([-a-z0-9]*[a-z0-9])?$", local.ssl_certificate_create_configs["default"].name)) &&
      length(local.ssl_certificate_create_configs["default"].name) <= 63 &&
      local.ssl_certificate_create_configs["default"].name == "gitlab-load-balancer-${substr(sha256("MOCK-CERT-PEM"), 0, 8)}"
    )
    error_message = "Regional SSL certificate create_configs must derive a valid <=63-char GCE name from certificate content."
  }

  assert {
    condition = (
      length(module.tls-private-key-secret) == 1 &&
      output.tls_private_key_secret_id != null &&
      module.tls-private-key-secret[0].secrets["${var.lb_name}-tls-key"].replication[0].user_managed[0].replicas[0].customer_managed_encryption[0].kms_key_name == var.kms_key
    )
    error_message = "Generated TLS private key must be stored in CMEK-encrypted Secret Manager."
  }

  assert {
    condition = (
      strcontains(module.compute-vm.instance.metadata["startup-script"], "if [ ! -f /etc/gitlab/gitlab.rb ]") &&
      strcontains(module.compute-vm.instance.metadata["startup-script"], "! dpkg -s gitlab-ee") &&
      strcontains(module.compute-vm.instance.metadata["startup-script"], "nginx['listen_https'] = false") &&
      strcontains(module.compute-vm.instance.metadata["startup-script"], "nginx['listen_port'] = 80") &&
      strcontains(module.compute-vm.instance.metadata["startup-script"], "X-Forwarded-Proto")
    )
    error_message = "Startup script must guard first-boot GitLab bootstrap and configure Nginx for HTTP backend behind HTTPS ALB."
  }

  assert {
    condition     = module.gke-node-pool.service_account_email == module.gke-node-sa.email && module.gke-node-sa.email != google_service_account.gitlab_sa.email
    error_message = "GKE node pool must use dedicated least-privilege gke-node-sa."
  }

  assert {
    condition = (
      !contains(tolist(module.net-firewall.rules["gitlab-allow"].source_ranges), "10.1.3.0/24") &&
      contains(tolist(module.net-firewall.rules["gitlab-allow"].source_ranges), "10.1.1.0/24") &&
      !contains(tolist([for b in module.cluster.cluster.master_authorized_networks_config[0].cidr_blocks : b.cidr_block]), "10.203.0.0/16") &&
      contains(tolist([for b in module.cluster.cluster.master_authorized_networks_config[0].cidr_blocks : b.cidr_block]), "10.202.0.0/16")
    )
    error_message = "Stage 2 Test CIDRs must not be hardcoded and required CIDR variables must propagate."
  }
}

run "custom_stage2_proxy_and_gke_authorized_cidrs" {
  command = plan

  variables {
    proxy_subnetwork_cidrs = ["10.42.0.0/24"]
    gke_authorized_ranges = {
      prod-spoke = "10.40.0.0/16"
    }
  }

  assert {
    condition     = contains(tolist(module.net-firewall.rules["gitlab-allow"].source_ranges), "10.42.0.0/24") && contains(tolist([for b in module.cluster.cluster.master_authorized_networks_config[0].cidr_blocks : b.cidr_block]), "10.40.0.0/16")
    error_message = "Configured proxy_subnetwork_cidrs and gke_authorized_ranges must propagate to firewall and GKE master authorized networks."
  }
}

run "explicit_empty_proxy_and_gke_authorized_cidrs_allowed" {
  command = plan

  variables {
    proxy_subnetwork_cidrs = []
    gke_authorized_ranges  = {}
  }

  assert {
    condition     = length(tolist(module.net-firewall.rules["gitlab-allow"].source_ranges)) == 4 && length(module.cluster.cluster.master_authorized_networks_config[0].cidr_blocks) == 0
    error_message = "Callers managing network rules externally must be able to pass explicit empty proxy_subnetwork_cidrs and gke_authorized_ranges."
  }
}

run "rejects_invalid_proxy_cidr" {
  command = plan

  variables {
    proxy_subnetwork_cidrs = ["not-a-cidr"]
  }

  expect_failures = [
    var.proxy_subnetwork_cidrs,
  ]
}

run "rejects_ipv6_proxy_cidr" {
  command = plan

  variables {
    proxy_subnetwork_cidrs = ["2001:db8::/32"]
  }

  expect_failures = [
    var.proxy_subnetwork_cidrs,
  ]
}

run "rejects_invalid_gke_authorized_cidr" {
  command = plan

  variables {
    gke_authorized_ranges = {
      invalid = "not-a-cidr"
    }
  }

  expect_failures = [
    var.gke_authorized_ranges,
  ]
}

run "rejects_ipv6_gke_authorized_cidr" {
  command = plan

  variables {
    gke_authorized_ranges = {
      ipv6 = "2001:db8::/32"
    }
  }

  expect_failures = [
    var.gke_authorized_ranges,
  ]
}

run "custom_certificate_id_skips_self_signed_generation" {
  command = plan

  variables {
    ssl_certificate = {
      certificate_id = "projects/my-project/regions/us-east4/sslCertificates/gitlab-cert"
    }
  }

  assert {
    condition     = length(tls_private_key.default) == 0 && length(tls_self_signed_cert.default) == 0 && length(module.tls-private-key-secret) == 0
    error_message = "Custom certificate_id must skip self-signed TLS generation and Secret Manager storage."
  }

  assert {
    condition     = module.application-lb.forwarding_rule.port_range == "443"
    error_message = "Custom certificate_id deployment must still serve HTTPS."
  }

  assert {
    condition     = output.tls_private_key_secret_id == null && output.tls_certificate_pem == null
    error_message = "Custom certificate_id deployment must output null self-signed secret ID and certificate PEM."
  }
}

run "custom_inline_certificate_skips_self_signed_generation" {
  command = plan

  variables {
    ssl_certificate = {
      certificate = "MOCK-CERT"
      private_key = "MOCK-KEY"
    }
  }

  assert {
    condition     = length(tls_private_key.default) == 0 && length(tls_self_signed_cert.default) == 0 && length(module.tls-private-key-secret) == 0
    error_message = "Custom inline certificate must skip self-signed TLS generation and Secret Manager storage."
  }

  assert {
    condition     = module.application-lb.forwarding_rule.port_range == "443"
    error_message = "Custom inline certificate deployment must serve HTTPS on port 443."
  }

  assert {
    condition     = output.tls_private_key_secret_id == null && output.tls_certificate_pem == null
    error_message = "Custom inline certificate deployment must output null self-signed secret ID and certificate PEM."
  }

  assert {
    condition = (
      local.ssl_certificate_create_configs["default"].name == "gitlab-load-balancer-${substr(sha256("MOCK-CERT"), 0, 8)}" &&
      local.ssl_certificate_create_configs["default"].name != "gitlab-load-balancer-${substr(sha256("MOCK-CERT-PEM"), 0, 8)}"
    )
    error_message = "Custom inline certificate must derive a distinct content-hashed name for create_before_destroy rotation."
  }
}

run "long_lb_name_truncates_cert_and_ssl_policy_names_safely" {
  command = plan

  variables {
    # 63 chars with '-' at indices 51 and 53 to test boundary trimming.
    lb_name = "gitlab-regional-external-https-load-balancer-prefix-x-012345678"
    ssl_certificate = {
      certificate = "MOCK-CERT"
      private_key = "MOCK-KEY"
    }
  }

  assert {
    condition = (
      length(local.ssl_certificate_create_configs["default"].name) <= 63 &&
      can(regex("^[a-z]([-a-z0-9]*[a-z0-9])?$", local.ssl_certificate_create_configs["default"].name)) &&
      length(google_compute_region_ssl_policy.default.name) <= 63 &&
      can(regex("^[a-z]([-a-z0-9]*[a-z0-9])?$", google_compute_region_ssl_policy.default.name))
    )
    error_message = "Truncated SSL certificate and SSL policy names must be <= 63 characters and match GCE RFC1035 regex."
  }
}

run "rejects_http_gitlab_uri" {
  command = plan

  variables {
    gitlab_uri = "http://gitlab.example.com"
  }

  expect_failures = [
    var.gitlab_uri,
  ]
}

run "rejects_incomplete_ssl_certificate" {
  command = plan

  variables {
    ssl_certificate = {
      certificate = "ONLY-CERT"
    }
  }

  expect_failures = [
    var.ssl_certificate,
  ]
}

run "rejects_empty_ssl_certificate_id" {
  command = plan

  variables {
    ssl_certificate = {
      certificate_id = "   "
    }
  }

  expect_failures = [
    var.ssl_certificate,
  ]
}

run "rejects_empty_inline_ssl_certificate" {
  command = plan

  variables {
    ssl_certificate = {
      certificate = ""
      private_key = "MOCK-KEY"
    }
  }

  expect_failures = [
    var.ssl_certificate,
  ]
}
