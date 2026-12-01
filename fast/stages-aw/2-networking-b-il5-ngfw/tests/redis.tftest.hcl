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

mock_provider "google" {}

mock_provider "google" {
  alias = "billing"
}

mock_provider "google-beta" {}

mock_provider "google-beta" {
  alias = "billing"
}

mock_provider "external" {}

mock_provider "local" {}

mock_provider "random" {}

mock_provider "time" {}

mock_provider "tls" {}

override_data {
  target = data.google_compute_zones.available
  values = {
    names = ["us-east4-a", "us-east4-b", "us-east4-c"]
  }
}

override_data {
  target = data.external.openssl
  values = {
    result = {
      hash = "$5$testsalt$testhashvalue"
    }
  }
}

variables {
  alert_email = "admin@example.com"
  automation = {
    outputs_bucket = "test-bucket"
  }
  billing_account = {
    id = "000000-AAAAAA-000000"
  }
  cidrs = {
    healthchecks = ["35.191.0.0/16", "130.211.0.0/22"]
    iap          = ["35.235.240.0/20"]
    internal     = ["10.0.0.0/8"]
  }
  envs_folders = {
    Prod = { admin = "group:prod-admins@example.com" }
    Int  = { admin = "group:int-admins@example.com" }
  }
  folder_ids = {
    networking = "folders/123456789012"
  }
  organization = {
    domain      = "example.com"
    id          = 123456789012
    customer_id = "C00000000"
  }
  prefix = "test"
  proxy_subnets = {
    Prod = "10.1.1.0/24"
    Int  = "10.1.2.0/24"
  }
  regions = {
    primary = "us-east4"
  }
  subnets = {
    landing = [
      { name = "landing-default", ip_cidr_range = "10.64.0.0/24", region = "us-east4" },
    ]
    dmz = [
      { name = "dmz-default", ip_cidr_range = "10.64.128.0/24", region = "us-east4" },
    ]
    mgmt = [
      { name = "mgmt-default", ip_cidr_range = "10.64.129.0/24", region = "us-east4" },
    ]
    prod = [
      { name = "prod-tenant-1-subnet", ip_cidr_range = "10.201.0.0/16", region = "us-east4", tenant = "ten-1" },
    ]
    int = [
      { name = "int-tenant-1-subnet", ip_cidr_range = "10.150.0.0/16", region = "us-east4", tenant = "ten-1" },
    ]
  }
  tenant_accounts = {}
}

run "redis_disabled_default_is_unchanged" {
  command = plan

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
  }

  assert {
    condition = (
      google_storage_bucket_object.init_cfg["primary"].content == "type=dhcp-client\nop-command-modes=mgmt-interface-swap\ndhcp-send-hostname=yes\ndhcp-send-client-id=yes\ndhcp-accept-server-hostname=yes\ndhcp-accept-server-domain=yes" &&
      length(google_redis_instance.ngfw_sessions) == 0 &&
      length(google_service_networking_vpc_service_controls.ngfw_redis) == 0 &&
      !contains(keys(google_compute_region_instance_template.ngfw_template["primary"].metadata), "redis-version") &&
      !contains(keys(google_compute_region_instance_template.ngfw_template["primary"].metadata), "init-cfg-md5") &&
      !contains(keys(module.mgmt-firewall.rules), "allow-ngfw-redis-tls-mgmt") &&
      !contains(module.vdss-host-project.services, "redis.googleapis.com") &&
      !contains(module.vdss-host-project.services, "servicenetworking.googleapis.com")
    )
    error_message = "Default ngfw_redis_config = null must keep init-cfg.txt, metadata, firewall rules, and APIs unchanged."
  }
}

run "redis_enabled_renders_session_resiliency_keys" {
  command = plan

  override_resource {
    target          = google_redis_instance.ngfw_sessions
    override_during = plan
    values = {
      id          = "projects/test-net-vdss-host/locations/us-east4/instances/ngfw-session-resiliency"
      create_time = "2026-01-02T03:04:05.000000Z"
      host        = "10.70.0.4"
      port        = 6378
      auth_string = "mock-redis-auth-token"
      server_ca_certs = [
        {
          cert             = "-----BEGIN CERTIFICATE-----\nMIIBmockServerCA0\n-----END CERTIFICATE-----\n"
          serial_number    = "0"
          create_time      = "2026-01-02T03:04:05Z"
          expire_time      = "2036-01-02T03:04:05Z"
          sha1_fingerprint = "mock0"
        }
      ]
    }
  }

  override_resource {
    target          = module.kms.google_kms_crypto_key.default
    override_during = plan
    values = {
      id = "projects/test-net-vdss-host/locations/us-east4/keyRings/vdss-keyring/cryptoKeys/default"
    }
  }

  override_resource {
    target          = google_storage_bucket_object.bootstrap_xml
    override_during = plan
    values = {
      md5hash = "bW9jay1ib290c3RyYXAteG1s"
    }
  }

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
  }

  variables {
    ngfw_redis_config = {
      memory_size_gb = 5
      psa_range      = "10.70.0.0/24"
    }
  }

  assert {
    condition = (
      nonsensitive(google_storage_bucket_object.init_cfg["primary"].content) == join("\n", [
        "type=dhcp-client\nop-command-modes=mgmt-interface-swap\ndhcp-send-hostname=yes\ndhcp-send-client-id=yes\ndhcp-accept-server-hostname=yes\ndhcp-accept-server-domain=yes",
        "plugin-op-commands=set-sess-ress:True",
        "redis-endpoint=10.70.0.4:6378",
        "redis-auth=mock-redis-auth-token",
        "redis-certificate=${base64encode("-----BEGIN CERTIFICATE-----\nMIIBmockServerCA0\n-----END CERTIFICATE-----\n")}",
      ])
    )
    error_message = "Enabled ngfw_redis_config must append session resiliency keys with a base64 server CA and no trailing newline."
  }

  assert {
    condition     = issensitive(google_storage_bucket_object.init_cfg["primary"].content)
    error_message = "init-cfg.txt content carrying the Redis AUTH string must stay sensitive."
  }

  assert {
    condition = (
      google_redis_instance.ngfw_sessions[0].tier == "STANDARD_HA" &&
      google_redis_instance.ngfw_sessions[0].auth_enabled == true &&
      google_redis_instance.ngfw_sessions[0].transit_encryption_mode == "SERVER_AUTHENTICATION" &&
      google_redis_instance.ngfw_sessions[0].connect_mode == "PRIVATE_SERVICE_ACCESS" &&
      google_redis_instance.ngfw_sessions[0].reserved_ip_range == "ngfw-redis" &&
      google_redis_instance.ngfw_sessions[0].redis_version == "REDIS_7_2" &&
      google_redis_instance.ngfw_sessions[0].memory_size_gb == 5 &&
      google_redis_instance.ngfw_sessions[0].region == "us-east4" &&
      google_redis_instance.ngfw_sessions[0].customer_managed_key == "projects/test-net-vdss-host/locations/us-east4/keyRings/vdss-keyring/cryptoKeys/default" &&
      google_redis_instance.ngfw_sessions[0].deletion_protection == true &&
      length(google_redis_instance.ngfw_sessions[0].maintenance_policy) == 0
    )
    error_message = "NGFW Redis must be STANDARD_HA with AUTH, TLS, PSA, and the stage CMEK key."
  }

  assert {
    condition = (
      google_compute_region_instance_template.ngfw_template["primary"].metadata["redis-version"] == sha256(join("\n", [
        "projects/test-net-vdss-host/locations/us-east4/instances/ngfw-session-resiliency",
        "2026-01-02T03:04:05.000000Z",
        "0",
      ])) &&
      google_compute_region_instance_template.ngfw_template["primary"].metadata["init-cfg-md5"] == md5(replace(
        nonsensitive(google_storage_bucket_object.init_cfg["primary"].content),
        "redis-auth=mock-redis-auth-token",
        "redis-auth="
      ))
    )
    error_message = "redis-version must derive from the instance identity and init-cfg-md5 from init-cfg.txt with a blank redis-auth."
  }

  assert {
    condition = alltrue([
      for k, v in google_compute_region_instance_template.ngfw_template["primary"].metadata :
      !contains([
        md5(nonsensitive(google_storage_bucket_object.init_cfg["primary"].content)),
        sha256(nonsensitive(google_storage_bucket_object.init_cfg["primary"].content)),
        base64sha256(nonsensitive(google_storage_bucket_object.init_cfg["primary"].content)),
        md5("mock-redis-auth-token"),
        sha256("mock-redis-auth-token"),
        base64sha256("mock-redis-auth-token"),
      ], v) && !strcontains(v, "mock-redis-auth-token") if k != "ssh-keys"
    ])
    error_message = "Instance metadata must not publish the Redis AUTH string or any digest derived from it."
  }

  assert {
    condition = (
      module.mgmt-firewall.rules["allow-ngfw-redis-tls-mgmt"].direction == "EGRESS" &&
      tolist(module.mgmt-firewall.rules["allow-ngfw-redis-tls-mgmt"].destination_ranges) == tolist(["10.70.0.0/24"]) &&
      length(module.mgmt-firewall.rules["allow-ngfw-redis-tls-mgmt"].allow) == 1 &&
      length(module.mgmt-firewall.rules["allow-ngfw-redis-tls-mgmt"].deny) == 0 &&
      alltrue([
        for a in module.mgmt-firewall.rules["allow-ngfw-redis-tls-mgmt"].allow :
        a.protocol == "tcp" && tolist(a.ports) == tolist(["6378"])
      ]) &&
      module.mgmt-firewall.rules["allow-ngfw-redis-tls-mgmt"].target_tags == null &&
      tolist(module.mgmt-firewall.rules["allow-ngfw-redis-tls-mgmt"].target_service_accounts) == tolist([module.ngfw-service-account.email])
    )
    error_message = "NGFW Redis egress must allow only TCP 6378 to the Redis PSA range from the NGFW service account."
  }

  assert {
    condition = (
      contains(module.vdss-host-project.services, "redis.googleapis.com") &&
      contains(module.vdss-host-project.services, "servicenetworking.googleapis.com") &&
      length(google_service_networking_vpc_service_controls.ngfw_redis) == 0
    )
    error_message = "Enabled ngfw_redis_config must enable Memorystore and Service Networking APIs without PSA VPC-SC by default."
  }
}

run "redis_new_server_ca_changes_marker_and_bundles_cas" {
  command = plan

  override_resource {
    target          = google_redis_instance.ngfw_sessions
    override_during = plan
    values = {
      id          = "projects/test-net-vdss-host/locations/us-east4/instances/ngfw-session-resiliency"
      create_time = "2026-01-02T03:04:05.000000Z"
      host        = "10.70.0.4"
      port        = 6378
      auth_string = "mock-redis-auth-token"
      server_ca_certs = [
        {
          cert             = "-----BEGIN CERTIFICATE-----\nMIIBmockServerCA0\n-----END CERTIFICATE-----\n"
          serial_number    = "0"
          create_time      = "2026-01-02T03:04:05Z"
          expire_time      = "2036-01-02T03:04:05Z"
          sha1_fingerprint = "mock0"
        },
        {
          cert             = "-----BEGIN CERTIFICATE-----\nMIIBmockServerCA1\n-----END CERTIFICATE-----\n"
          serial_number    = "1"
          create_time      = "2026-01-02T03:04:05Z"
          expire_time      = "2036-01-02T03:04:05Z"
          sha1_fingerprint = "mock1"
        }
      ]
    }
  }

  override_resource {
    target          = module.kms.google_kms_crypto_key.default
    override_during = plan
    values = {
      id = "projects/test-net-vdss-host/locations/us-east4/keyRings/vdss-keyring/cryptoKeys/default"
    }
  }

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
  }

  variables {
    ngfw_redis_config = {
      memory_size_gb = 5
      psa_range      = "10.70.0.0/24"
    }
  }

  assert {
    condition = (
      google_compute_region_instance_template.ngfw_template["primary"].metadata["redis-version"] == sha256(join("\n", [
        "projects/test-net-vdss-host/locations/us-east4/instances/ngfw-session-resiliency",
        "2026-01-02T03:04:05.000000Z",
        "0",
        "1",
      ])) &&
      strcontains(
        nonsensitive(google_storage_bucket_object.init_cfg["primary"].content),
        "redis-certificate=${base64encode(join("", ["-----BEGIN CERTIFICATE-----\nMIIBmockServerCA0\n-----END CERTIFICATE-----\n", "-----BEGIN CERTIFICATE-----\nMIIBmockServerCA1\n-----END CERTIFICATE-----\n"]))}"
      )
    )
    error_message = "A rotated server CA must change redis-version and add every CA to redis-certificate."
  }
}

run "redis_with_panorama_blanks_both_secrets_in_digest" {
  command = plan

  override_resource {
    target          = google_redis_instance.ngfw_sessions
    override_during = plan
    values = {
      id          = "projects/test-net-vdss-host/locations/us-east4/instances/ngfw-session-resiliency"
      create_time = "2026-01-02T03:04:05.000000Z"
      host        = "10.70.0.4"
      port        = 6378
      auth_string = "mock-redis-auth-token"
      server_ca_certs = [
        {
          cert             = "-----BEGIN CERTIFICATE-----\nMIIBmockServerCA0\n-----END CERTIFICATE-----\n"
          serial_number    = "0"
          create_time      = "2026-01-02T03:04:05Z"
          expire_time      = "2036-01-02T03:04:05Z"
          sha1_fingerprint = "mock0"
        }
      ]
    }
  }

  override_resource {
    target          = module.kms.google_kms_crypto_key.default
    override_during = plan
    values = {
      id = "projects/test-net-vdss-host/locations/us-east4/keyRings/vdss-keyring/cryptoKeys/default"
    }
  }

  override_data {
    target = data.google_secret_manager_regional_secret_version.ngfw_panorama_key
    values = {
      name        = "projects/test-net-vdss-host/locations/us-east4/secrets/ngfw-panorama-vm-auth-key/versions/1"
      create_time = "2026-01-02T03:04:05.000000Z"
      secret_data = "2:MockVmAuthKey_-0123456789"
    }
  }

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
  }

  variables {
    ngfw_panorama_config = {
      panorama_server = "10.10.1.10"
      vm_auth_key_secret = {
        secret_id = "ngfw-panorama-vm-auth-key"
      }
    }
    ngfw_redis_config = {
      memory_size_gb = 5
      psa_range      = "10.70.0.0/24"
    }
  }

  assert {
    condition = (
      nonsensitive(google_storage_bucket_object.init_cfg["primary"].content) == join("\n", [
        "type=dhcp-client\nop-command-modes=mgmt-interface-swap\ndhcp-send-hostname=yes\ndhcp-send-client-id=yes\ndhcp-accept-server-hostname=yes\ndhcp-accept-server-domain=yes",
        "panorama-server=10.10.1.10",
        "vm-auth-key=2:MockVmAuthKey_-0123456789",
        "plugin-op-commands=set-sess-ress:True",
        "redis-endpoint=10.70.0.4:6378",
        "redis-auth=mock-redis-auth-token",
        "redis-certificate=${base64encode("-----BEGIN CERTIFICATE-----\nMIIBmockServerCA0\n-----END CERTIFICATE-----\n")}",
      ]) &&
      google_compute_region_instance_template.ngfw_template["primary"].metadata["init-cfg-md5"] == md5(replace(replace(
        nonsensitive(google_storage_bucket_object.init_cfg["primary"].content),
        "redis-auth=mock-redis-auth-token",
        "redis-auth="
      ), "vm-auth-key=2:MockVmAuthKey_-0123456789", "vm-auth-key="))
    )
    error_message = "Panorama and Redis must render together and init-cfg-md5 must blank both secrets."
  }
}

# data.google_compute_zones.available depends on module.vdss-host-project, so
# overriding that module lets local.nva_zones resolve at plan time.
run "redis_custom_kms_key_zones_and_maintenance" {
  command = plan

  override_module {
    target = module.vdss-host-project
    outputs = {
      id         = "projects/test-net-vdss-host"
      name       = "test-net-vdss-host"
      number     = "123456789012"
      project_id = "test-net-vdss-host"
      services   = []
      tag_values = {}
      service_agents = {
        cloud-redis = {
          email     = "service-123456789012@cloud-redis.iam.gserviceaccount.com"
          iam_email = "serviceAccount:service-123456789012@cloud-redis.iam.gserviceaccount.com"
        }
        compute = {
          email     = "service-123456789012@compute-system.iam.gserviceaccount.com"
          iam_email = "serviceAccount:service-123456789012@compute-system.iam.gserviceaccount.com"
        }
        secretmanager = {
          email     = "service-123456789012@gcp-sa-secretmanager.iam.gserviceaccount.com"
          iam_email = "serviceAccount:service-123456789012@gcp-sa-secretmanager.iam.gserviceaccount.com"
        }
      }
    }
  }

  override_data {
    target = data.google_compute_zones.available
    values = {
      names = ["us-east4-c", "us-east4-b", "us-east4-a"]
    }
  }

  override_resource {
    target          = google_redis_instance.ngfw_sessions
    override_during = plan
    values = {
      id          = "projects/test-net-vdss-host/locations/us-east4/instances/ngfw-session-resiliency"
      create_time = "2026-01-02T03:04:05.000000Z"
      host        = "10.70.0.4"
      port        = 6378
      auth_string = "mock-redis-auth-token"
      server_ca_certs = [
        {
          cert             = "-----BEGIN CERTIFICATE-----\nMIIBmockServerCA0\n-----END CERTIFICATE-----\n"
          serial_number    = "0"
          create_time      = "2026-01-02T03:04:05Z"
          expire_time      = "2036-01-02T03:04:05Z"
          sha1_fingerprint = "mock0"
        }
      ]
    }
  }

  override_resource {
    target          = module.kms.google_kms_crypto_key.default
    override_during = plan
    values = {
      id = "projects/test-net-vdss-host/locations/us-east4/keyRings/vdss-keyring/cryptoKeys/default"
    }
  }

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
  }

  variables {
    enable_psa_vpc_sc = true
    ngfw_redis_config = {
      memory_size_gb      = 10
      psa_range           = "10.70.0.0/24"
      deletion_protection = false
      kms_key_id          = "projects/my-kms-project/locations/us-east4/keyRings/redis/cryptoKeys/sessions"
      redis_version       = "REDIS_7_0"
      maintenance_window = {
        day        = "SUNDAY"
        start_hour = 6
      }
    }
  }

  assert {
    condition = (
      google_redis_instance.ngfw_sessions[0].customer_managed_key == "projects/my-kms-project/locations/us-east4/keyRings/redis/cryptoKeys/sessions" &&
      google_redis_instance.ngfw_sessions[0].redis_version == "REDIS_7_0" &&
      google_redis_instance.ngfw_sessions[0].deletion_protection == false &&
      google_redis_instance.ngfw_sessions[0].location_id == "us-east4-c" &&
      google_redis_instance.ngfw_sessions[0].alternative_location_id == "us-east4-b" &&
      google_redis_instance.ngfw_sessions[0].maintenance_policy[0].weekly_maintenance_window[0].day == "SUNDAY" &&
      google_redis_instance.ngfw_sessions[0].maintenance_policy[0].weekly_maintenance_window[0].start_time[0].hours == 6 &&
      length(google_service_networking_vpc_service_controls.ngfw_redis) == 1 &&
      google_service_networking_vpc_service_controls.ngfw_redis[0].service == "servicenetworking.googleapis.com"
    )
    error_message = "Custom KMS key, version, maintenance window, nva_zones order, and PSA VPC-SC must pass through."
  }
}

run "rejects_basic_tier" {
  command = plan

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
  }

  variables {
    ngfw_redis_config = {
      memory_size_gb = 5
      psa_range      = "10.70.0.0/24"
      tier           = "BASIC"
    }
  }

  expect_failures = [
    var.ngfw_redis_config,
  ]
}

run "rejects_empty_kms_key" {
  command = plan

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
  }

  variables {
    ngfw_redis_config = {
      memory_size_gb = 5
      psa_range      = "10.70.0.0/24"
      kms_key_id     = ""
    }
  }

  expect_failures = [
    var.ngfw_redis_config,
  ]
}

run "rejects_kms_key_outside_primary_region" {
  command = plan

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
  }

  variables {
    ngfw_redis_config = {
      memory_size_gb = 5
      psa_range      = "10.70.0.0/24"
      kms_key_id     = "projects/my-kms-project/locations/us-central1/keyRings/redis/cryptoKeys/sessions"
    }
  }

  expect_failures = [
    var.ngfw_redis_config,
  ]
}

run "rejects_unsupported_redis_version" {
  command = plan

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
  }

  variables {
    ngfw_redis_config = {
      memory_size_gb = 5
      psa_range      = "10.70.0.0/24"
      redis_version  = "REDIS_3_2"
    }
  }

  expect_failures = [
    var.ngfw_redis_config,
  ]
}

run "rejects_fractional_memory_size" {
  command = plan

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
  }

  variables {
    ngfw_redis_config = {
      memory_size_gb = 1.5
      psa_range      = "10.70.0.0/24"
    }
  }

  expect_failures = [
    var.ngfw_redis_config,
  ]
}

run "rejects_host_bits_in_psa_range" {
  command = plan

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
  }

  variables {
    ngfw_redis_config = {
      memory_size_gb = 5
      psa_range      = "10.70.0.1/24"
    }
  }

  expect_failures = [
    var.ngfw_redis_config,
  ]
}

run "rejects_too_small_psa_range" {
  command = plan

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
  }

  variables {
    ngfw_redis_config = {
      memory_size_gb = 5
      psa_range      = "10.70.0.0/30"
    }
  }

  expect_failures = [
    var.ngfw_redis_config,
  ]
}

run "rejects_invalid_maintenance_window" {
  command = plan

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
  }

  variables {
    ngfw_redis_config = {
      memory_size_gb     = 5
      psa_range          = "10.70.0.0/24"
      maintenance_window = { day = "FUNDAY", start_hour = 24 }
    }
  }

  expect_failures = [
    var.ngfw_redis_config,
  ]
}

run "rejects_blank_server_ca" {
  command = plan

  override_resource {
    target          = google_redis_instance.ngfw_sessions
    override_during = plan
    values = {
      id              = "projects/test-net-vdss-host/locations/us-east4/instances/ngfw-session-resiliency"
      create_time     = "2026-01-02T03:04:05.000000Z"
      host            = "10.70.0.4"
      port            = 6378
      auth_string     = "mock-redis-auth-token"
      server_ca_certs = []
    }
  }

  override_resource {
    target          = module.kms.google_kms_crypto_key.default
    override_during = plan
    values = {
      id = "projects/test-net-vdss-host/locations/us-east4/keyRings/vdss-keyring/cryptoKeys/default"
    }
  }

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
  }

  variables {
    ngfw_redis_config = {
      memory_size_gb = 5
      psa_range      = "10.70.0.0/24"
    }
  }

  expect_failures = [
    google_redis_instance.ngfw_sessions,
  ]
}

run "rejects_non_tls_redis_port" {
  command = plan

  override_resource {
    target          = google_redis_instance.ngfw_sessions
    override_during = plan
    values = {
      id          = "projects/test-net-vdss-host/locations/us-east4/instances/ngfw-session-resiliency"
      create_time = "2026-01-02T03:04:05.000000Z"
      host        = "10.70.0.4"
      port        = 6379
      auth_string = "mock-redis-auth-token"
      server_ca_certs = [
        {
          cert             = "-----BEGIN CERTIFICATE-----\nMIIBmockServerCA0\n-----END CERTIFICATE-----\n"
          serial_number    = "0"
          create_time      = "2026-01-02T03:04:05Z"
          expire_time      = "2036-01-02T03:04:05Z"
          sha1_fingerprint = "mock0"
        }
      ]
    }
  }

  override_resource {
    target          = module.kms.google_kms_crypto_key.default
    override_during = plan
    values = {
      id = "projects/test-net-vdss-host/locations/us-east4/keyRings/vdss-keyring/cryptoKeys/default"
    }
  }

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
  }

  variables {
    ngfw_redis_config = {
      memory_size_gb = 5
      psa_range      = "10.70.0.0/24"
    }
  }

  expect_failures = [
    google_redis_instance.ngfw_sessions,
  ]
}

run "rejects_multiline_redis_auth_string" {
  command = plan

  override_resource {
    target          = google_redis_instance.ngfw_sessions
    override_during = plan
    values = {
      id          = "projects/test-net-vdss-host/locations/us-east4/instances/ngfw-session-resiliency"
      create_time = "2026-01-02T03:04:05.000000Z"
      host        = "10.70.0.4"
      port        = 6378
      auth_string = "bad\nplugin-op-commands=x"
      server_ca_certs = [
        {
          cert             = "-----BEGIN CERTIFICATE-----\nMIIBmockServerCA0\n-----END CERTIFICATE-----\n"
          serial_number    = "0"
          create_time      = "2026-01-02T03:04:05Z"
          expire_time      = "2036-01-02T03:04:05Z"
          sha1_fingerprint = "mock0"
        }
      ]
    }
  }

  override_resource {
    target          = module.kms.google_kms_crypto_key.default
    override_during = plan
    values = {
      id = "projects/test-net-vdss-host/locations/us-east4/keyRings/vdss-keyring/cryptoKeys/default"
    }
  }

  providers = {
    google              = google
    google.billing      = google.billing
    google-beta         = google-beta
    google-beta.billing = google-beta.billing
    external            = external
    local               = local
    random              = random
    time                = time
    tls                 = tls
  }

  variables {
    ngfw_redis_config = {
      memory_size_gb = 5
      psa_range      = "10.70.0.0/24"
    }
  }

  expect_failures = [
    google_redis_instance.ngfw_sessions,
  ]
}
