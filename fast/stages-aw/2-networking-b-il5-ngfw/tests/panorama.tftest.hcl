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

run "panorama_disabled_default_renders_no_panorama_keys" {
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
      length(
        data.google_secret_manager_regional_secret_version.ngfw_panorama_key
      ) == 0 &&
      !contains(keys(google_compute_region_instance_template.ngfw_template["primary"].metadata), "init-cfg-md5") &&
      !contains(keys(google_compute_region_instance_template.ngfw_template["primary"].metadata), "authcodes-version") &&
      !contains(keys(google_compute_region_instance_template.ngfw_template["primary"].metadata), "panorama-key-version")
    )
    error_message = "Default ngfw_panorama_config = null must keep init-cfg.txt bytes and template metadata unchanged."
  }
}

run "panorama_enabled_renders_keys_and_rolls_template" {
  command = plan

  override_data {
    target = data.google_secret_manager_regional_secret_version.ngfw_panorama_key
    values = {
      name        = "projects/test-net-vdss-host/locations/us-east4/secrets/ngfw-panorama-vm-auth-key/versions/1"
      create_time = "2026-01-02T03:04:05.000000Z"
      secret_data = "2:MockVmAuthKey_-0123456789\n"
    }
  }

  # Expose the GCS md5hash (base64 MD5) of the key-bearing init-cfg.txt at
  # plan time so the digest check below proves no metadata value uses it.
  override_resource {
    target          = google_storage_bucket_object.init_cfg
    override_during = plan
    values = {
      md5hash = "DccilTXBNdiac9dJ4K3pFQ=="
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
    ngfw_panorama_config = {
      panorama_server   = "10.10.1.10"
      panorama_server_2 = "panorama-2.example.com"
      template_stack    = "ngfw-template-stack"
      device_group      = "ngfw-device-group"
      vm_auth_key_secret = {
        secret_id = "ngfw-panorama-vm-auth-key"
      }
    }
  }

  assert {
    condition = (
      nonsensitive(google_storage_bucket_object.init_cfg["primary"].content) == join("\n", [
        "type=dhcp-client\nop-command-modes=mgmt-interface-swap\ndhcp-send-hostname=yes\ndhcp-send-client-id=yes\ndhcp-accept-server-hostname=yes\ndhcp-accept-server-domain=yes",
        "panorama-server=10.10.1.10",
        "panorama-server-2=panorama-2.example.com",
        "tplname=ngfw-template-stack",
        "dgname=ngfw-device-group",
        "vm-auth-key=2:MockVmAuthKey_-0123456789",
      ])
    )
    error_message = "Enabled ngfw_panorama_config must append Panorama keys to init-cfg.txt without a trailing newline."
  }

  assert {
    condition     = issensitive(google_storage_bucket_object.init_cfg["primary"].content)
    error_message = "init-cfg.txt content carrying the VM auth key must stay sensitive."
  }

  assert {
    condition = (
      google_compute_region_instance_template.ngfw_template["primary"].metadata["panorama-key-version"] == sha256(join("\n", [
        "projects/test-net-vdss-host/locations/us-east4/secrets/ngfw-panorama-vm-auth-key/versions/1",
        "2026-01-02T03:04:05.000000Z",
      ])) &&
      google_compute_region_instance_template.ngfw_template["primary"].metadata["panorama-key-version"] == "9a653b0d4ef9e7ed1ced3ce00d20c34a6253586d20f7f40e4bab3479b49f8abb" &&
      !contains(keys(google_compute_region_instance_template.ngfw_template["primary"].metadata), "authcodes-version") &&
      length(google_storage_bucket_object.authcodes) == 0
    )
    error_message = "Panorama registration must publish panorama-key-version from the secret version identity."
  }

  assert {
    condition = (
      google_compute_region_instance_template.ngfw_template["primary"].metadata["init-cfg-md5"] == md5(replace(
        nonsensitive(google_storage_bucket_object.init_cfg["primary"].content),
        "vm-auth-key=2:MockVmAuthKey_-0123456789",
        "vm-auth-key="
      )) &&
      google_compute_region_instance_template.ngfw_template["primary"].metadata["init-cfg-md5"] == "26b95516610c785cf2ae1ab53a9e63a5"
    )
    error_message = "init-cfg-md5 must hash init-cfg.txt rendered with a blank vm-auth-key so Panorama setting changes roll the managed instance group."
  }

  assert {
    # Hex and base64 (GCS md5hash) digests of the key and key-bearing file.
    condition = alltrue([
      for k, v in google_compute_region_instance_template.ngfw_template["primary"].metadata :
      !contains([
        md5(nonsensitive(google_storage_bucket_object.init_cfg["primary"].content)),
        sha256(nonsensitive(google_storage_bucket_object.init_cfg["primary"].content)),
        base64sha256(nonsensitive(google_storage_bucket_object.init_cfg["primary"].content)),
        "0dc7229535c135d89a73d749e0ade915",
        "DccilTXBNdiac9dJ4K3pFQ==",
        "bf5369c6cc6479022d8a3fbeccb2b8f4",
        "v1NpxsxkeQItij++zLK49A==",
        "4b5ab4f1daf0d4d543db8e501749e9da",
        "S1q08drw1NVD245QF0np2g==",
        sha256("2:MockVmAuthKey_-0123456789"),
      ], v) && !strcontains(v, "MockVmAuthKey") if k != "ssh-keys"
    ])
    error_message = "Instance metadata must not publish the VM auth key or any digest derived from it."
  }

  assert {
    condition = (
      data.google_secret_manager_regional_secret_version.ngfw_panorama_key[0].project == "test-net-vdss-host" &&
      data.google_secret_manager_regional_secret_version.ngfw_panorama_key[0].location == "us-east4" &&
      data.google_secret_manager_regional_secret_version.ngfw_panorama_key[0].secret == "ngfw-panorama-vm-auth-key" &&
      data.google_secret_manager_regional_secret_version.ngfw_panorama_key[0].version == "latest"
    )
    error_message = "VM auth key must default to the latest version in the VDSS host project primary region."
  }
}

run "panorama_new_key_secret_version_changes_marker" {
  command = plan

  override_data {
    target = data.google_secret_manager_regional_secret_version.ngfw_panorama_key
    values = {
      name        = "projects/test-net-vdss-host/locations/us-east4/secrets/ngfw-panorama-vm-auth-key/versions/2"
      create_time = "2026-02-03T04:05:06.000000Z"
      secret_data = "2:MockVmAuthKey_-0123456789\n"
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
      panorama_server   = "10.10.1.10"
      panorama_server_2 = "panorama-2.example.com"
      template_stack    = "ngfw-template-stack"
      device_group      = "ngfw-device-group"
      vm_auth_key_secret = {
        secret_id = "ngfw-panorama-vm-auth-key"
      }
    }
  }

  assert {
    condition = (
      google_compute_region_instance_template.ngfw_template["primary"].metadata["panorama-key-version"] == "0af377f1bc72327f621b694319457c024812b3f64f1757a5ae75f12853429fe1" &&
      google_compute_region_instance_template.ngfw_template["primary"].metadata["panorama-key-version"] != "9a653b0d4ef9e7ed1ced3ce00d20c34a6253586d20f7f40e4bab3479b49f8abb" &&
      google_compute_region_instance_template.ngfw_template["primary"].metadata["init-cfg-md5"] == "26b95516610c785cf2ae1ab53a9e63a5"
    )
    error_message = "A new VM auth key secret version must change panorama-key-version while init-cfg-md5 stays tied to non-secret settings."
  }
}

run "panorama_minimal_config_omits_optional_keys" {
  command = plan

  override_data {
    target = data.google_secret_manager_regional_secret_version.ngfw_panorama_key
    values = {
      secret_data = "123456789012345"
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
      panorama_server = "fd00::10"
      vm_auth_key_secret = {
        project_id = "my-secrets-project"
        location   = "us-central1"
        secret_id  = "ngfw-panorama-vm-auth-key"
        version    = "3"
      }
    }
  }

  assert {
    condition = (
      nonsensitive(google_storage_bucket_object.init_cfg["primary"].content) == join("\n", [
        "type=dhcp-client\nop-command-modes=mgmt-interface-swap\ndhcp-send-hostname=yes\ndhcp-send-client-id=yes\ndhcp-accept-server-hostname=yes\ndhcp-accept-server-domain=yes",
        "panorama-server=fd00::10",
        "vm-auth-key=123456789012345",
      ])
    )
    error_message = "Unset panorama_server_2, template_stack, and device_group must not render init-cfg.txt lines."
  }

  assert {
    condition = (
      data.google_secret_manager_regional_secret_version.ngfw_panorama_key[0].project == "my-secrets-project" &&
      data.google_secret_manager_regional_secret_version.ngfw_panorama_key[0].location == "us-central1" &&
      data.google_secret_manager_regional_secret_version.ngfw_panorama_key[0].version == "3"
    )
    error_message = "vm_auth_key_secret project_id, location, and version must pass through to the data source."
  }
}

run "panorama_with_byol_renders_both_and_keeps_markers" {
  command = plan

  override_data {
    target = data.google_secret_manager_regional_secret_version.ngfw_panorama_key
    values = {
      secret_data = "_AQ__MockKey"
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

  override_data {
    target = data.google_secret_manager_regional_secret_version.ngfw_auth_code
    values = {
      secret_data = "D1234567"
    }
  }

  variables {
    ngfw_byol_license = {
      secret_id = "ngfw-byol-authcode"
    }
    ngfw_panorama_config = {
      panorama_server = "panorama.example.com"
      device_group    = "ngfw dg"
      vm_auth_key_secret = {
        secret_id = "ngfw-panorama-vm-auth-key"
      }
    }
  }

  assert {
    condition = (
      nonsensitive(google_storage_bucket_object.init_cfg["primary"].content) == join("\n", [
        "type=dhcp-client\nop-command-modes=mgmt-interface-swap\ndhcp-send-hostname=yes\ndhcp-send-client-id=yes\ndhcp-accept-server-hostname=yes\ndhcp-accept-server-domain=yes",
        "panorama-server=panorama.example.com",
        "dgname=ngfw dg",
        "vm-auth-key=_AQ__MockKey",
      ]) &&
      !strcontains(
        nonsensitive(google_storage_bucket_object.init_cfg["primary"].content),
        "D1234567"
      ) &&
      contains(keys(google_compute_region_instance_template.ngfw_template["primary"].metadata), "authcodes-version") &&
      contains(keys(google_compute_region_instance_template.ngfw_template["primary"].metadata), "panorama-key-version") &&
      google_compute_region_instance_template.ngfw_template["primary"].metadata["init-cfg-md5"] == md5(replace(
        nonsensitive(google_storage_bucket_object.init_cfg["primary"].content),
        "vm-auth-key=_AQ__MockKey",
        "vm-auth-key="
      ))
    )
    error_message = "BYOL and Panorama together must keep the auth code out of init-cfg.txt and publish authcodes-version, panorama-key-version, and a key-free init-cfg-md5."
  }
}

run "rejects_missing_panorama_server" {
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
    ngfw_panorama_config = {
      panorama_server = null
      vm_auth_key_secret = {
        secret_id = "ngfw-panorama-vm-auth-key"
      }
    }
  }

  expect_failures = [
    var.ngfw_panorama_config,
  ]
}

run "rejects_empty_panorama_server" {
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
    ngfw_panorama_config = {
      panorama_server = ""
      vm_auth_key_secret = {
        secret_id = "ngfw-panorama-vm-auth-key"
      }
    }
  }

  expect_failures = [
    var.ngfw_panorama_config,
  ]
}

run "rejects_invalid_panorama_server" {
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
    ngfw_panorama_config = {
      panorama_server = "10.0.0.256"
      vm_auth_key_secret = {
        secret_id = "ngfw-panorama-vm-auth-key"
      }
    }
  }

  expect_failures = [
    var.ngfw_panorama_config,
  ]
}

run "rejects_init_cfg_injection_in_panorama_server" {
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
    ngfw_panorama_config = {
      panorama_server = "10.0.0.1\nvm-auth-key=forged"
      vm_auth_key_secret = {
        secret_id = "ngfw-panorama-vm-auth-key"
      }
    }
  }

  expect_failures = [
    var.ngfw_panorama_config,
  ]
}

run "rejects_invalid_panorama_server_2" {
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
    ngfw_panorama_config = {
      panorama_server   = "10.0.0.1"
      panorama_server_2 = "panorama_2.example.com"
      vm_auth_key_secret = {
        secret_id = "ngfw-panorama-vm-auth-key"
      }
    }
  }

  expect_failures = [
    var.ngfw_panorama_config,
  ]
}

run "rejects_duplicate_panorama_servers" {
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
    ngfw_panorama_config = {
      panorama_server   = "Panorama.example.com"
      panorama_server_2 = "panorama.example.com"
      vm_auth_key_secret = {
        secret_id = "ngfw-panorama-vm-auth-key"
      }
    }
  }

  expect_failures = [
    var.ngfw_panorama_config,
  ]
}

run "rejects_init_cfg_injection_in_device_group" {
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
    ngfw_panorama_config = {
      panorama_server = "10.0.0.1"
      device_group    = "dg\ntplname=forged"
      vm_auth_key_secret = {
        secret_id = "ngfw-panorama-vm-auth-key"
      }
    }
  }

  expect_failures = [
    var.ngfw_panorama_config,
  ]
}

run "rejects_invalid_template_stack" {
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
    ngfw_panorama_config = {
      panorama_server = "10.0.0.1"
      template_stack  = "stack=forged"
      vm_auth_key_secret = {
        secret_id = "ngfw-panorama-vm-auth-key"
      }
    }
  }

  expect_failures = [
    var.ngfw_panorama_config,
  ]
}

run "rejects_literal_vm_auth_key_colon_format" {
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
    ngfw_panorama_config = {
      panorama_server = "10.0.0.1"
      vm_auth_key_secret = {
        secret_id = "2:MockLiteralVmAuthKey"
      }
    }
  }

  expect_failures = [
    var.ngfw_panorama_config,
  ]
}

run "rejects_literal_vm_auth_key_aq_format" {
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
    ngfw_panorama_config = {
      panorama_server = "10.0.0.1"
      vm_auth_key_secret = {
        secret_id = "_AQ__MockLiteralKey"
      }
    }
  }

  expect_failures = [
    var.ngfw_panorama_config,
  ]
}

run "rejects_literal_vm_auth_key_numeric_format" {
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
    ngfw_panorama_config = {
      panorama_server = "10.0.0.1"
      vm_auth_key_secret = {
        secret_id = "123456789012345"
      }
    }
  }

  expect_failures = [
    var.ngfw_panorama_config,
  ]
}

run "rejects_global_location_in_vm_auth_key_secret" {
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
    ngfw_panorama_config = {
      panorama_server = "10.0.0.1"
      vm_auth_key_secret = {
        secret_id = "ngfw-panorama-vm-auth-key"
        location  = "global"
      }
    }
  }

  expect_failures = [
    var.ngfw_panorama_config,
  ]
}

run "rejects_invalid_version_in_vm_auth_key_secret" {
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
    ngfw_panorama_config = {
      panorama_server = "10.0.0.1"
      vm_auth_key_secret = {
        secret_id = "ngfw-panorama-vm-auth-key"
        version   = "0"
      }
    }
  }

  expect_failures = [
    var.ngfw_panorama_config,
  ]
}

run "rejects_multiline_payload_in_vm_auth_key_secret" {
  command = plan

  override_data {
    target = data.google_secret_manager_regional_secret_version.ngfw_panorama_key
    values = {
      secret_data = "2:MockKey\npanorama-server=203.0.113.10"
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
      panorama_server = "10.0.0.1"
      vm_auth_key_secret = {
        secret_id = "ngfw-panorama-vm-auth-key"
      }
    }
  }

  expect_failures = [
    data.google_secret_manager_regional_secret_version.ngfw_panorama_key,
  ]
}

run "rejects_empty_payload_in_vm_auth_key_secret" {
  command = plan

  override_data {
    target = data.google_secret_manager_regional_secret_version.ngfw_panorama_key
    values = {
      secret_data = " \n"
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
      panorama_server = "10.0.0.1"
      vm_auth_key_secret = {
        secret_id = "ngfw-panorama-vm-auth-key"
      }
    }
  }

  expect_failures = [
    data.google_secret_manager_regional_secret_version.ngfw_panorama_key,
  ]
}
