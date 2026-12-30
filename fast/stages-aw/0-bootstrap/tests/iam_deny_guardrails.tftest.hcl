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

test {
  parallel = true
}

mock_provider "google" {
  mock_resource "google_assured_workloads_workload" {
    defaults = {
      resources = [
        {
          resource_id   = "123456789012"
          resource_type = "CONSUMER_FOLDER"
        }
      ]
    }
  }
  mock_resource "google_folder" {
    defaults = {
      id   = "folders/123456789012"
      name = "folders/123456789012"
    }
  }
  mock_resource "google_project" {
    defaults = {
      number = "123456789012"
    }
  }
  mock_resource "google_kms_crypto_key" {
    defaults = {
      id = "projects/test-prod-audit-logs-0/locations/us-east4/keyRings/logging/cryptoKeys/log-sink"
    }
  }
  mock_data "google_logging_project_settings" {
    defaults = {
      kms_service_account_id = "service-123456789012@gcp-sa-logging.iam.gserviceaccount.com"
    }
  }
  mock_resource "google_logging_organization_sink" {
    defaults = {
      writer_identity = "serviceAccount:service-org-123456789012@gcp-sa-logging.iam.gserviceaccount.com"
    }
  }
  mock_resource "google_logging_folder_sink" {
    defaults = {
      writer_identity = "serviceAccount:service-folder-123456789012@gcp-sa-logging.iam.gserviceaccount.com"
    }
  }
  mock_resource "google_storage_bucket" {
    defaults = {
      id = "test-prod-iac-core-bucket-0"
    }
  }
  mock_resource "google_tags_tag_key" {
    defaults = {
      id = "tagKeys/100000000001"
    }
  }
  mock_resource "google_tags_tag_value" {
    defaults = {
      id = "tagValues/200000000001"
    }
  }
}

mock_provider "google-beta" {
  mock_resource "google_folder" {
    defaults = {
      id   = "folders/123456789012"
      name = "folders/123456789012"
    }
  }
  mock_resource "google_project" {
    defaults = {
      number = "123456789012"
    }
  }
}

mock_provider "local" {}

mock_provider "null" {}

mock_provider "time" {}

variables {
  alert_email = "alerts@example.com"
  assured_workloads = {
    regime   = "IL5"
    location = "us-east4"
  }
  billing_account = {
    id = "000000-AAAAAA-000000"
  }
  bootstrap_project    = "test-bootstrap-0"
  kms_protection_level = "HSM"
  organization = {
    customer_id = "C00000000"
    domain      = "example.com"
    id          = 123456789012
  }
  prefix = "test"
  regions = {
    primary = "us-east4"
  }
}

run "default_disabled_creates_zero_resources" {
  command   = plan
  state_key = "default_disabled_creates_zero_resources"

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  assert {
    condition     = length(google_tags_tag_key.platform_scope) == 0
    error_message = "Disabled guardrails must not create platform_scope tag key."
  }

  assert {
    condition     = length(google_tags_tag_value.platform_scope_platform) == 0
    error_message = "Disabled guardrails must not create scope=platform tag value."
  }

  assert {
    condition     = length(google_tags_tag_key.iac_bucket_lockdown) == 0
    error_message = "Disabled guardrails must not create iac_bucket_lockdown tag key."
  }

  assert {
    condition     = length(google_tags_tag_value.iac_bucket_lockdown_protected) == 0
    error_message = "Disabled guardrails must not create iac-bucket-lockdown=protected tag value."
  }

  assert {
    condition     = length(google_tags_tag_binding.platform_scope) == 0
    error_message = "Disabled guardrails must not create project tag bindings."
  }

  assert {
    condition     = length(google_tags_location_tag_binding.iac_bucket_lockdown) == 0
    error_message = "Disabled guardrails must not create GCS bucket location tag bindings."
  }

  assert {
    condition     = length(google_iam_deny_policy.platform_baseline_lockdown) == 0
    error_message = "Disabled guardrails must not create any IAM Deny policy."
  }

  assert {
    condition     = length(google_organization_iam_member.deny_admin) == 0
    error_message = "Disabled guardrails must not bind roles/iam.denyAdmin."
  }

  assert {
    condition     = length(google_organization_iam_member.deny_reviewer) == 0
    error_message = "Disabled guardrails must not bind roles/iam.denyReviewer."
  }

  assert {
    condition     = output.platform_tags == null
    error_message = "platform_tags output must be null when guardrails are disabled."
  }

  assert {
    condition     = !contains(keys(local.tfvars), "platform_tags")
    error_message = "local.tfvars must not add undeclared platform_tags keys."
  }
}

run "enabled_creates_org_tags_bindings_and_default_four_rule_policy" {
  command   = plan
  state_key = "enabled_creates_org_tags_bindings_and_default_four_rule_policy"

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  override_resource {
    target          = google_assured_workloads_workload.primary
    override_during = plan
    values = {
      display_name = "StellarEngine-test"
      resources = [
        {
          resource_id   = 555555555555
          resource_type = "CONSUMER_FOLDER"
        }
      ]
    }
  }

  override_resource {
    target          = module.automation-project.google_project.project[0]
    override_during = plan
    values = {
      number = "111111111111"
    }
  }

  override_resource {
    target          = module.log-export-project.google_project.project[0]
    override_during = plan
    values = {
      number = "222222222222"
    }
  }

  override_resource {
    target          = module.monitoring-project[0].google_project.project[0]
    override_during = plan
    values = {
      number = "333333333333"
    }
  }

  override_resource {
    target          = module.billing-export-project[0].google_project.project[0]
    override_during = plan
    values = {
      number = "444444444444"
    }
  }

  override_resource {
    target          = google_tags_tag_key.platform_scope[0]
    override_during = plan
    values = {
      id = "tagKeys/100000000010"
    }
  }

  override_resource {
    target          = google_tags_tag_value.platform_scope_platform[0]
    override_during = plan
    values = {
      id = "tagValues/200000000010"
    }
  }

  override_resource {
    target          = google_tags_tag_key.iac_bucket_lockdown[0]
    override_during = plan
    values = {
      id = "tagKeys/100000000020"
    }
  }

  override_resource {
    target          = google_tags_tag_value.iac_bucket_lockdown_protected[0]
    override_during = plan
    values = {
      id = "tagValues/200000000020"
    }
  }

  variables {
    monitoring_project = {
      name = "monitoring-0"
    }
    iam_deny_guardrails = {
      enabled = true
      exception_principals = [
        "principalSet://goog/group/gcp-organization-admins@example.com",
        "principalSet://goog/group/gcp-organization-admins@example.com",
        "principalSet://cloudresourcemanager.googleapis.com/folders/555555555555/type/ServiceAgent",
      ]
      state_bucket_exception_principals = [
        "principal://iam.googleapis.com/projects/-/serviceAccounts/test-prod-resman-net-0@test-prod-iac-core-0.iam.gserviceaccount.com",
        "principalSet://cloudresourcemanager.googleapis.com/projects/111111111111/type/ServiceAgent",
      ]
    }
  }

  assert {
    condition     = length(google_tags_tag_key.platform_scope) == 1
    error_message = "Enabled guardrails must create the platform_scope org tag key."
  }

  assert {
    condition     = google_tags_tag_key.platform_scope[0].parent == "organizations/123456789012"
    error_message = "platform_scope tag key must be created under the organization."
  }

  assert {
    condition     = google_tags_tag_key.platform_scope[0].short_name == "scope"
    error_message = "platform_scope tag key short_name must default to scope."
  }

  assert {
    condition     = google_tags_tag_value.platform_scope_platform[0].short_name == "platform"
    error_message = "platform_scope_platform tag value short_name must default to platform."
  }

  assert {
    condition     = google_tags_tag_key.iac_bucket_lockdown[0].short_name == "iac-bucket-lockdown"
    error_message = "iac_bucket_lockdown tag key short_name must default to iac-bucket-lockdown."
  }

  assert {
    condition     = google_tags_tag_value.iac_bucket_lockdown_protected[0].short_name == "protected"
    error_message = "iac_bucket_lockdown_protected tag value short_name must default to protected."
  }

  assert {
    condition = toset(keys(google_tags_tag_binding.platform_scope)) == toset([
      "automation",
      "billing_export",
      "log_export",
      "monitoring",
    ])
    error_message = "scope=platform must bind to automation, log_export, billing_export, and monitoring projects when all exist."
  }

  assert {
    condition = (
      google_tags_tag_binding.platform_scope["automation"].parent == "//cloudresourcemanager.googleapis.com/projects/111111111111" &&
      google_tags_tag_binding.platform_scope["log_export"].parent == "//cloudresourcemanager.googleapis.com/projects/222222222222" &&
      google_tags_tag_binding.platform_scope["monitoring"].parent == "//cloudresourcemanager.googleapis.com/projects/333333333333" &&
      google_tags_tag_binding.platform_scope["billing_export"].parent == "//cloudresourcemanager.googleapis.com/projects/444444444444" &&
      alltrue([
        for b in values(google_tags_tag_binding.platform_scope) :
        b.tag_value == "tagValues/200000000010"
      ])
    )
    error_message = "Project tag bindings must target each project's exact project number and the scope=platform tag value ID."
  }

  assert {
    condition = toset(keys(google_tags_location_tag_binding.iac_bucket_lockdown)) == toset([
      "bootstrap",
      "output",
      "resman",
    ])
    error_message = "iac-bucket-lockdown=protected must bind to bootstrap, output, and resman GCS buckets."
  }

  assert {
    condition     = length(module.automation-tf-checklist-gcs) == 0
    error_message = "Without checklist data, no checklist bucket or checklist tag binding must exist."
  }

  assert {
    condition = alltrue([
      for b in values(google_tags_location_tag_binding.iac_bucket_lockdown) : (
        b.location == "us-east4" &&
        startswith(b.parent, "//storage.googleapis.com/projects/_/buckets/") &&
        b.tag_value == "tagValues/200000000020"
      )
    ])
    error_message = "GCS bucket bindings must use regional location and //storage.googleapis.com/projects/_/buckets/<name>."
  }

  assert {
    condition     = length(google_iam_deny_policy.platform_baseline_lockdown) == 1
    error_message = "Enabled guardrails must create one consolidated IAM Deny policy."
  }

  assert {
    condition     = google_iam_deny_policy.platform_baseline_lockdown[0].parent == urlencode("cloudresourcemanager.googleapis.com/folders/555555555555")
    error_message = "Default attachment_scope='folder' must attach the deny policy to local.assured_workload_folder."
  }

  assert {
    condition     = length(local._platform_enabled_deny_rules) == 4
    error_message = "Default enabled guardrails must enable 4 rules (logging, SIEM Pub/Sub, Secret Manager, state buckets) and leave SA impersonation off."
  }

  assert {
    condition = (
      length(local._platform_admin_exceptions) == 4 &&
      length(local._platform_admin_exceptions) == length(distinct(local._platform_admin_exceptions))
    )
    error_message = "Platform admin exception principals must deduplicate duplicate operator and ServiceAgent entries (2 apply SAs + 1 group + 1 ServiceAgent set)."
  }

  assert {
    condition = (
      length(local._tfstate_bucket_exceptions) == 8 &&
      length(local._tfstate_bucket_exceptions) == length(distinct(local._tfstate_bucket_exceptions))
    )
    error_message = "State bucket exception principals must deduplicate duplicate ServiceAgent entries."
  }

  assert {
    condition     = contains(local._tfstate_bucket_exceptions, "principal://iam.googleapis.com/projects/-/serviceAccounts/test-prod-bootstrap-0@test-prod-iac-core-0.iam.gserviceaccount.com")
    error_message = "State bucket exceptions must include bootstrap-0."
  }

  assert {
    condition     = contains(local._tfstate_bucket_exceptions, "principal://iam.googleapis.com/projects/-/serviceAccounts/test-prod-bootstrap-0r@test-prod-iac-core-0.iam.gserviceaccount.com")
    error_message = "State bucket exceptions must include bootstrap-0r."
  }

  assert {
    condition     = contains(local._tfstate_bucket_exceptions, "principal://iam.googleapis.com/projects/-/serviceAccounts/test-prod-resman-0@test-prod-iac-core-0.iam.gserviceaccount.com")
    error_message = "State bucket exceptions must include resman-0."
  }

  assert {
    condition     = contains(local._tfstate_bucket_exceptions, "principal://iam.googleapis.com/projects/-/serviceAccounts/test-prod-resman-0r@test-prod-iac-core-0.iam.gserviceaccount.com")
    error_message = "State bucket exceptions must include resman-0r."
  }

  assert {
    condition     = contains(local._tfstate_bucket_exceptions, "principalSet://cloudresourcemanager.googleapis.com/projects/111111111111/type/ServiceAgent")
    error_message = "State bucket exceptions must include the automation project ServiceAgent set."
  }

  assert {
    condition     = !contains(local._platform_admin_exceptions, "principal://iam.googleapis.com/projects/-/serviceAccounts/test-prod-bootstrap-0r@test-prod-iac-core-0.iam.gserviceaccount.com")
    error_message = "Read-only bootstrap-0r must not be exempted from logging, Pub/Sub, or secret mutation denies."
  }

  assert {
    condition = (
      contains(
        local.iam["roles/resourcemanager.tagUser"],
        "serviceAccount:test-prod-bootstrap-0@test-prod-iac-core-0.iam.gserviceaccount.com"
      ) &&
      contains(
        local.iam["roles/resourcemanager.tagUser"],
        "serviceAccount:test-prod-resman-0@test-prod-iac-core-0.iam.gserviceaccount.com"
      )
    )
    error_message = "Authoritative roles/resourcemanager.tagUser binding must include both bootstrap-0 and resman-0 so Stage 0 can bind org-parented Secure Tags."
  }

  assert {
    condition     = length(google_organization_iam_member.deny_admin) == 0 && length(google_organization_iam_member.deny_reviewer) == 0
    error_message = "provision_org_iam_roles defaults to false and must create zero org deny IAM bindings."
  }

  assert {
    condition = (
      output.platform_tags.scope.key_id == "tagKeys/100000000010" &&
      output.platform_tags.scope.key_namespaced == "123456789012/scope" &&
      output.platform_tags.scope.platform_value == "platform" &&
      output.platform_tags.scope.platform_value_id == "tagValues/200000000010" &&
      output.platform_tags.iac_bucket_lockdown.key_id == "tagKeys/100000000020" &&
      output.platform_tags.iac_bucket_lockdown.key_namespaced == "123456789012/iac-bucket-lockdown" &&
      output.platform_tags.iac_bucket_lockdown.protected_value == "protected" &&
      output.platform_tags.iac_bucket_lockdown.protected_value_id == "tagValues/200000000020"
    )
    error_message = "platform_tags output must export created tag key/value IDs and namespaced names."
  }
}

run "optional_projects_omitted_binds_only_automation_and_log_export" {
  command   = plan
  state_key = "optional_projects_omitted_binds_only_automation_and_log_export"

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  variables {
    billing_account = {
      id     = "000000-AAAAAA-000000"
      no_iam = true
    }
    monitoring_project = null
    iam_deny_guardrails = {
      enabled = true
    }
  }

  assert {
    condition = toset(keys(google_tags_tag_binding.platform_scope)) == toset([
      "automation",
      "log_export",
    ])
    error_message = "When billing_export and monitoring projects are absent, only automation and log_export must be tagged."
  }
}

run "checklist_bucket_gets_lockdown_tag_and_state_bucket_deny" {
  command   = plan
  state_key = "checklist_bucket_gets_lockdown_tag_and_state_bucket_deny"

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  override_resource {
    target          = google_assured_workloads_workload.primary
    override_during = plan
    values = {
      display_name = "StellarEngine-test"
      resources = [
        {
          resource_id   = 555555555555
          resource_type = "CONSUMER_FOLDER"
        }
      ]
    }
  }

  override_resource {
    target          = module.automation-project.google_project.project[0]
    override_during = plan
    values = {
      number = "111111111111"
    }
  }

  override_resource {
    target          = google_tags_tag_value.iac_bucket_lockdown_protected[0]
    override_during = plan
    values = {
      id = "tagValues/200000000020"
    }
  }

  variables {
    bootstrap_user = "admin@example.com"
    factories_config = {
      checklist_data = "tests/fixtures/checklist/data.tfvars.json"
    }
    iam_deny_guardrails = {
      enabled = true
    }
  }

  assert {
    condition     = length(module.automation-tf-checklist-gcs) == 1
    error_message = "checklist_data must create the checklist bucket."
  }

  assert {
    condition = toset(keys(google_tags_location_tag_binding.iac_bucket_lockdown)) == toset([
      "bootstrap",
      "checklist",
      "output",
      "resman",
    ])
    error_message = "iac-bucket-lockdown=protected must also bind to the checklist bucket when it exists."
  }

  assert {
    condition = (
      google_tags_location_tag_binding.iac_bucket_lockdown["checklist"].parent == "//storage.googleapis.com/projects/_/buckets/${local._checklist_gcs_bucket}" &&
      google_tags_location_tag_binding.iac_bucket_lockdown["checklist"].location == "us-east4" &&
      google_tags_location_tag_binding.iac_bucket_lockdown["checklist"].tag_value == "tagValues/200000000020"
    )
    error_message = "Checklist bucket binding must target the checklist bucket name, regional location, and the iac-bucket-lockdown=protected value."
  }

  assert {
    condition     = length(google_iam_deny_policy.platform_baseline_lockdown) == 1
    error_message = "Enabled guardrails must create the consolidated IAM Deny policy."
  }

  assert {
    condition = anytrue([
      for r in local._platform_enabled_deny_rules : (
        r.denial_condition.title == "tagged_iac_bucket_lockdown" &&
        r.exception_principals == local._tfstate_bucket_exceptions
      )
    ])
    error_message = "The state bucket deny rule must match the iac-bucket-lockdown tag and use the state bucket exceptions."
  }

  assert {
    condition = alltrue([
      for p in [
        "principal://iam.googleapis.com/projects/-/serviceAccounts/test-prod-bootstrap-0@test-prod-iac-core-0.iam.gserviceaccount.com",
        "principal://iam.googleapis.com/projects/-/serviceAccounts/test-prod-bootstrap-0r@test-prod-iac-core-0.iam.gserviceaccount.com",
        "principal://goog/subject/admin@example.com",
      ] : contains(local._tfstate_bucket_exceptions, p)
    ])
    error_message = "State bucket exceptions must keep checklist bucket access for bootstrap-0, bootstrap-0r, and bootstrap_user."
  }
}

run "checklist_bucket_without_guardrails_adds_no_lockdown_tag" {
  command   = plan
  state_key = "checklist_bucket_without_guardrails_adds_no_lockdown_tag"

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  variables {
    factories_config = {
      checklist_data = "tests/fixtures/checklist/data.tfvars.json"
    }
  }

  assert {
    condition     = length(module.automation-tf-checklist-gcs) == 1
    error_message = "checklist_data must create the checklist bucket."
  }

  assert {
    condition     = length(google_tags_location_tag_binding.iac_bucket_lockdown) == 0
    error_message = "Disabled guardrails must not bind the lockdown tag to the checklist bucket."
  }

  assert {
    condition     = length(google_iam_deny_policy.platform_baseline_lockdown) == 0
    error_message = "Disabled guardrails must not create any IAM Deny policy."
  }
}

run "per_rule_toggles_and_sa_impersonation_lockdown_with_cicd" {
  command   = plan
  state_key = "per_rule_toggles_and_sa_impersonation_lockdown_with_cicd"

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  override_resource {
    target          = google_assured_workloads_workload.primary
    override_during = plan
    values = {
      display_name = "StellarEngine-test"
      resources = [
        {
          resource_id   = 555555555555
          resource_type = "CONSUMER_FOLDER"
        }
      ]
    }
  }

  override_resource {
    target          = module.automation-project.google_project.project[0]
    override_during = plan
    values = {
      number = "111111111111"
    }
  }

  variables {
    bootstrap_user = "admin@example.com"
    federated_identity_providers = {
      github-sample = {
        attribute_condition = "attribute.repository_owner==\"example-org\""
        issuer              = "github"
      }
    }
    cicd_repositories = {
      bootstrap = {
        branch            = "main"
        identity_provider = "github-sample"
        name              = "example-org/bootstrap"
        type              = "github"
      }
    }
    iam_deny_guardrails = {
      enabled                            = true
      platform_logging_protection        = true
      platform_siem_pubsub_protection    = false
      platform_secret_protection         = false
      tfstate_bucket_lockdown            = true
      platform_sa_impersonation_lockdown = true
      sa_impersonation_exception_principals = [
        "principalSet://goog/group/gcp-organization-admins@example.com",
      ]
    }
  }

  assert {
    condition     = length(local._platform_enabled_deny_rules) == 3
    error_message = "Exactly 3 rules (logging, tfstate, SA impersonation) must be active when Pub/Sub and Secret Manager rules are toggled off."
  }

  assert {
    condition     = contains(local._platform_admin_exceptions, "principal://goog/subject/admin@example.com")
    error_message = "bootstrap_user must be exempted as principal://goog/subject/<email> during Pass 1."
  }

  assert {
    condition     = contains(local._tfstate_bucket_exceptions, "principal://iam.googleapis.com/projects/-/serviceAccounts/prod-bootstrap-cicd-1@test-prod-iac-core-0.iam.gserviceaccount.com")
    error_message = "Configured CI/CD apply SA must be exempted on state/output buckets."
  }

  assert {
    condition     = contains(local._tfstate_bucket_exceptions, "principal://iam.googleapis.com/projects/-/serviceAccounts/prod-bootstrap-cicd-1r@test-prod-iac-core-0.iam.gserviceaccount.com")
    error_message = "Configured CI/CD plan SA must be exempted on state/output buckets."
  }

  assert {
    condition     = contains(local._platform_sa_impersonation_exceptions, "principalSet://goog/group/gcp-organization-admins@example.com")
    error_message = "sa_impersonation_exception_principals must be included in the SA impersonation rule."
  }
}

run "all_rules_disabled_creates_zero_deny_policies" {
  command   = plan
  state_key = "all_rules_disabled_creates_zero_deny_policies"

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  variables {
    iam_deny_guardrails = {
      enabled                            = true
      platform_logging_protection        = false
      platform_siem_pubsub_protection    = false
      platform_secret_protection         = false
      tfstate_bucket_lockdown            = false
      platform_sa_impersonation_lockdown = false
    }
  }

  assert {
    condition     = length(google_iam_deny_policy.platform_baseline_lockdown) == 0
    error_message = "When all 5 rule toggles are false, zero google_iam_deny_policy resources must be created."
  }

  assert {
    condition     = length(google_tags_tag_key.platform_scope) == 1
    error_message = "Tag taxonomy can still be staged while all deny rules remain disabled."
  }
}

run "organization_attachment_and_org_deny_roles_provisioning" {
  command   = plan
  state_key = "organization_attachment_and_org_deny_roles_provisioning"

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  variables {
    bootstrap_user = "bootstrap-admin@example.com"
    iam_deny_guardrails = {
      enabled                 = true
      attachment_scope        = "organization"
      provision_org_iam_roles = true
      additional_deny_admin_members = [
        "serviceAccount:test-prod-resman-net-0@test-prod-iac-core-0.iam.gserviceaccount.com",
        "serviceAccount:test-prod-resman-sec-0@test-prod-iac-core-0.iam.gserviceaccount.com",
      ]
      additional_deny_reviewer_members = [
        "serviceAccount:test-prod-resman-net-0r@test-prod-iac-core-0.iam.gserviceaccount.com",
        "serviceAccount:test-prod-resman-sec-0r@test-prod-iac-core-0.iam.gserviceaccount.com",
      ]
    }
  }

  assert {
    condition     = google_iam_deny_policy.platform_baseline_lockdown[0].parent == urlencode("cloudresourcemanager.googleapis.com/organizations/123456789012")
    error_message = "attachment_scope='organization' must attach the deny policy to organizations/<org_id>."
  }

  assert {
    condition     = local._platform_deny_service_agent_set == "principalSet://cloudresourcemanager.googleapis.com/organizations/123456789012/type/ServiceAgent"
    error_message = "Organization attachment scope must use the organization-level ServiceAgent set."
  }

  assert {
    condition = toset(keys(google_organization_iam_member.deny_admin)) == toset([
      "serviceAccount:test-prod-bootstrap-0@test-prod-iac-core-0.iam.gserviceaccount.com",
      "serviceAccount:test-prod-resman-0@test-prod-iac-core-0.iam.gserviceaccount.com",
      "serviceAccount:test-prod-resman-net-0@test-prod-iac-core-0.iam.gserviceaccount.com",
      "serviceAccount:test-prod-resman-sec-0@test-prod-iac-core-0.iam.gserviceaccount.com",
      "user:bootstrap-admin@example.com",
    ])
    error_message = "provision_org_iam_roles=true must grant roles/iam.denyAdmin to bootstrap-0, resman-0, bootstrap_user, and additional_deny_admin_members."
  }

  assert {
    condition = toset(keys(google_organization_iam_member.deny_reviewer)) == toset([
      "serviceAccount:test-prod-bootstrap-0r@test-prod-iac-core-0.iam.gserviceaccount.com",
      "serviceAccount:test-prod-resman-0r@test-prod-iac-core-0.iam.gserviceaccount.com",
      "serviceAccount:test-prod-resman-net-0r@test-prod-iac-core-0.iam.gserviceaccount.com",
      "serviceAccount:test-prod-resman-sec-0r@test-prod-iac-core-0.iam.gserviceaccount.com",
    ])
    error_message = "provision_org_iam_roles=true must grant roles/iam.denyReviewer to bootstrap-0r, resman-0r, and additional_deny_reviewer_members."
  }

  assert {
    condition = alltrue([
      for m in values(google_organization_iam_member.deny_admin) :
      m.org_id == "123456789012" && m.role == "roles/iam.denyAdmin"
    ])
    error_message = "deny_admin bindings must target organizations/<org_id> with roles/iam.denyAdmin."
  }

  assert {
    condition = contains(
      local.iam["roles/resourcemanager.tagUser"],
      "user:bootstrap-admin@example.com"
    )
    error_message = "Authoritative roles/resourcemanager.tagUser binding must include bootstrap_user during Pass 1 so module.organization does not strip tagUser before tag bindings apply."
  }

  assert {
    condition = alltrue([
      for m in values(google_organization_iam_member.deny_reviewer) :
      m.org_id == "123456789012" && m.role == "roles/iam.denyReviewer"
    ])
    error_message = "deny_reviewer bindings must target organizations/<org_id> with roles/iam.denyReviewer."
  }
}

run "enclave_mode_skips_org_resources_and_reuses_existing_tags" {
  command   = plan
  state_key = "enclave_mode_skips_org_resources_and_reuses_existing_tags"

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  variables {
    deploy_org_resources = {
      iam = false
    }
    iam_deny_guardrails = {
      enabled                 = true
      provision_org_iam_roles = true
      tags = {
        existing_scope_platform_value_id  = "tagValues/900000000001"
        existing_bucket_lockdown_value_id = "tagValues/900000000002"
      }
    }
  }

  assert {
    condition     = length(google_tags_tag_key.platform_scope) == 0 && length(google_tags_tag_key.iac_bucket_lockdown) == 0
    error_message = "Enclave mode (deploy_org_resources.iam=false) must not create org-level tag keys."
  }

  assert {
    condition     = length(google_tags_tag_value.platform_scope_platform) == 0 && length(google_tags_tag_value.iac_bucket_lockdown_protected) == 0
    error_message = "Enclave mode (deploy_org_resources.iam=false) must not create org-level tag values."
  }

  assert {
    condition     = length(google_organization_iam_member.deny_admin) == 0 && length(google_organization_iam_member.deny_reviewer) == 0
    error_message = "Enclave mode (deploy_org_resources.iam=false) must create zero org-level IAM bindings even when provision_org_iam_roles=true."
  }

  assert {
    condition     = length(google_tags_tag_binding.platform_scope) == 3
    error_message = "Enclave mode with existing_scope_platform_value_id must bind the existing org tag to enclave Stage 0 projects."
  }

  assert {
    condition = alltrue([
      for b in values(google_tags_tag_binding.platform_scope) :
      b.tag_value == "tagValues/900000000001"
    ])
    error_message = "Enclave project tag bindings must use existing_scope_platform_value_id."
  }

  assert {
    condition = alltrue([
      for b in values(google_tags_location_tag_binding.iac_bucket_lockdown) :
      b.tag_value == "tagValues/900000000002"
    ])
    error_message = "Enclave GCS bucket tag bindings must use existing_bucket_lockdown_value_id."
  }

  assert {
    condition = contains(
      local.iam["roles/resourcemanager.tagUser"],
      "serviceAccount:test-prod-bootstrap-0@test-prod-iac-core-0.iam.gserviceaccount.com"
    ) && !contains(local.org_only_roles, "roles/resourcemanager.tagUser")
    error_message = "Enclave mode must retain roles/resourcemanager.tagUser for bootstrap-0 on module.root-folder-config."
  }

  assert {
    condition     = length(google_iam_deny_policy.platform_baseline_lockdown) == 1
    error_message = "Enclave mode must still attach platform-baseline-lockdown to local.assured_workload_folder."
  }
}

run "enclave_mode_without_existing_tags_fails_precondition" {
  command   = plan
  state_key = "enclave_mode_without_existing_tags_fails_precondition"

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  variables {
    deploy_org_resources = {
      iam = false
    }
    iam_deny_guardrails = {
      enabled = true
    }
  }

  expect_failures = [
    google_iam_deny_policy.platform_baseline_lockdown,
  ]
}

run "enclave_mode_missing_scope_platform_tag_fails_precondition" {
  command   = plan
  state_key = "enclave_mode_missing_scope_platform_tag_fails_precondition"

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  variables {
    deploy_org_resources = {
      iam = false
    }
    iam_deny_guardrails = {
      enabled = true
      tags = {
        existing_bucket_lockdown_value_id = "tagValues/900000000002"
      }
    }
  }

  expect_failures = [
    google_iam_deny_policy.platform_baseline_lockdown,
  ]
}

run "enclave_mode_missing_bucket_lockdown_tag_fails_precondition" {
  command   = plan
  state_key = "enclave_mode_missing_bucket_lockdown_tag_fails_precondition"

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  variables {
    deploy_org_resources = {
      iam = false
    }
    iam_deny_guardrails = {
      enabled = true
      tags = {
        existing_scope_platform_value_id = "tagValues/900000000001"
      }
    }
  }

  expect_failures = [
    google_iam_deny_policy.platform_baseline_lockdown,
  ]
}

run "enclave_mode_bucket_only_rule_succeeds_with_bucket_tag_only" {
  command   = plan
  state_key = "enclave_mode_bucket_only_rule_succeeds_with_bucket_tag_only"

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  variables {
    deploy_org_resources = {
      iam = false
    }
    iam_deny_guardrails = {
      enabled                            = true
      platform_logging_protection        = false
      platform_siem_pubsub_protection    = false
      platform_secret_protection         = false
      platform_sa_impersonation_lockdown = false
      tfstate_bucket_lockdown            = true
      tags = {
        existing_bucket_lockdown_value_id = "tagValues/900000000002"
      }
    }
  }

  assert {
    condition     = length(google_tags_tag_binding.platform_scope) == 0
    error_message = "Disabling scope=platform rules must not require or create project tag bindings."
  }

  assert {
    condition     = length(google_tags_location_tag_binding.iac_bucket_lockdown) == 3
    error_message = "Enabling tfstate_bucket_lockdown with existing_bucket_lockdown_value_id must bind the bucket tag."
  }

  assert {
    condition     = length(google_iam_deny_policy.platform_baseline_lockdown) == 1
    error_message = "Bucket-only enclave IAM Deny policy must plan cleanly when existing_bucket_lockdown_value_id is provided."
  }
}

run "validation_rejects_org_scope_when_deploy_org_iam_false" {
  command   = plan
  state_key = "validation_rejects_org_scope_when_deploy_org_iam_false"

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  variables {
    deploy_org_resources = {
      iam = false
    }
    iam_deny_guardrails = {
      enabled          = true
      attachment_scope = "organization"
    }
  }

  expect_failures = [
    var.iam_deny_guardrails,
  ]
}

run "validation_rejects_invalid_attachment_scope" {
  command   = plan
  state_key = "validation_rejects_invalid_attachment_scope"

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  variables {
    iam_deny_guardrails = {
      enabled          = true
      attachment_scope = "project"
    }
  }

  expect_failures = [
    var.iam_deny_guardrails,
  ]
}

run "validation_rejects_v1_exception_principal" {
  command   = plan
  state_key = "validation_rejects_v1_exception_principal"

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  variables {
    iam_deny_guardrails = {
      enabled = true
      exception_principals = [
        "user:admin@example.com",
      ]
    }
  }

  expect_failures = [
    var.iam_deny_guardrails,
  ]
}

run "validation_rejects_bare_org_deny_member" {
  command   = plan
  state_key = "validation_rejects_bare_org_deny_member"

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  variables {
    iam_deny_guardrails = {
      enabled                 = true
      provision_org_iam_roles = true
      additional_deny_admin_members = [
        "admin@example.com",
      ]
    }
  }

  expect_failures = [
    var.iam_deny_guardrails,
  ]
}

run "validation_rejects_invalid_existing_tag_value_id" {
  command   = plan
  state_key = "validation_rejects_invalid_existing_tag_value_id"

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  variables {
    iam_deny_guardrails = {
      enabled     = true
      create_tags = false
      tags = {
        existing_scope_platform_value_id = "123456789012/scope/platform"
      }
    }
  }

  expect_failures = [
    var.iam_deny_guardrails,
  ]
}

run "validation_rejects_duplicate_tag_key_names" {
  command   = plan
  state_key = "validation_rejects_duplicate_tag_key_names"

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  variables {
    iam_deny_guardrails = {
      enabled = true
      tags = {
        scope_key           = "same-key"
        bucket_lockdown_key = "same-key"
      }
    }
  }

  expect_failures = [
    var.iam_deny_guardrails,
  ]
}

run "validation_prevents_sa_impersonation_lockout" {
  command   = plan
  state_key = "validation_prevents_sa_impersonation_lockout"

  providers = {
    google      = google
    google-beta = google-beta
    local       = local
    null        = null
    time        = time
  }

  variables {
    bootstrap_user = null
    iam_deny_guardrails = {
      enabled                            = true
      platform_sa_impersonation_lockdown = true
    }
  }

  expect_failures = [
    var.iam_deny_guardrails,
  ]
}
