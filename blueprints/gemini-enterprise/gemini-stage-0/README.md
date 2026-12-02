# Gemini Enterprise Stage 0 foundation

<!-- BEGIN TOC -->
- [1 Stage scope](#1-stage-scope)
- [2 Deployment steps](#2-deployment-steps)
- [Variables](#variables)
- [Outputs](#outputs)
<!-- END TOC -->

This stage deploys the foundational infrastructure, security controls, data stores, and Discovery Engine applications for Gemini Enterprise across FedRAMP Moderate, FedRAMP High, IL4, and IL5 environments. See the parent [Gemini Enterprise guide](../README.md) for full architecture and `deploy.sh` details.

## 1 Stage scope

This configuration provisions:

- VPC or Shared VPC attachment, load balancer IP reservation, Discovery Engine network endpoint group, regional backend service, HTTP-to-HTTPS redirect load balancer, and optional Certificate Manager DNS authorization.
- Cloud Armor regional security policy, Access Context Manager access levels, and Discovery Engine ACL and CMEK configuration.
- Cloud KMS IAM bindings on an existing KMS key, GCS and BigQuery data stores, Discovery Engine search apps, Model Armor templates, and optional analytics pipelines.

## 2 Deployment steps

1. Configure remote GCS backend settings and `terraform.tfvars` from `terraform.tfvars.sample`.
2. Initialize, plan, and apply this stage before deploying `gemini-stage-1`:

```bash
terraform init -backend-config="bucket=my-state-bucket" -backend-config="prefix=terraform/state/stage-0"
terraform plan
terraform apply
```
<!-- BEGIN TFDOC -->
## Variables

| name | description | type | required | default |
|---|---|:---:|:---:|:---:|
| [access_policy_number](variables.tf#L43) | There can only be one Access Policy per GCP Org. Use gcloud access-context-manager policies list --organization <org-number> to list it. | <code>number</code> | ✓ |  |
| [admin_group](variables.tf#L96) | The email address of the admin user group for Gemini Enterprise. | <code>string</code> | ✓ |  |
| [domain](variables.tf#L232) | FQDN for the load-balancer hosted apps, where the subdomain will be prepended to. | <code>string</code> | ✓ |  |
| [environment](variables.tf#L255) | The environment identifier (e.g. prod, dev, staging). | <code>string</code> | ✓ |  |
| [main_project_id](variables.tf#L326) | The GCP Project name. | <code>string</code> | ✓ |  |
| [region](variables.tf#L349) | GCP Region to deploy into. | <code>string</code> | ✓ |  |
| [tenant](variables.tf#L378) | The tenant identifier (e.g. g4g). | <code>string</code> | ✓ |  |
| [user_groups](variables.tf#L395) | A list of email addresses or principal sets for the Gemini Enterprise users group. | <code>list&#40;string&#41;</code> | ✓ |  |
| [access_end_day](variables.tf#L17) | The day of the week when access ends, evaluated using CEL getDayOfWeek() where 0 is Sunday, 1 is Monday, ..., 6 is Saturday (0-6). | <code>number</code> |  | <code>5</code> |
| [access_end_hour](variables.tf#L27) | The last hour (0-23) in the configured access_time_zone (default America/New_York) during which access is allowed. Inclusive: minutes are ignored, so 17 allows access through 17:59 and closes it at 18:00. | <code>number</code> |  | <code>21</code> |
| [access_expiration_timestamp](variables.tf#L33) | The timestamp when access expires (RFC 3339 format, e.g. 2028-01-01T00:00:00Z). | <code>string</code> |  | <code>&#34;2028-01-01T00:00:00Z&#34;</code> |
| [access_start_day](variables.tf#L48) | The day of the week when access starts, evaluated using CEL getDayOfWeek() where 0 is Sunday, 1 is Monday, ..., 6 is Saturday (0-6). | <code>number</code> |  | <code>1</code> |
| [access_start_hour](variables.tf#L58) | The hour (0-23) in the configured access_time_zone (default America/New_York) when access starts. | <code>number</code> |  | <code>7</code> |
| [access_time_zone](variables.tf#L64) | The timezone for time-based access controls (e.g. America/New_York). | <code>string</code> |  | <code>&#34;America&#47;New_York&#34;</code> |
| [acl_idp_type](variables.tf#L74) | The Identity Provider type for Discovery Engine ACLs. Options: 'GSUITE', 'THIRD_PARTY', 'GOOGLE_CLOUD_IDENTITY'. | <code>string</code> |  | <code>&#34;GOOGLE_CLOUD_IDENTITY&#34;</code> |
| [acl_workforce_pool_name](variables.tf#L84) | The resource name of the Workforce Identity Pool (required if acl_idp_type is 'THIRD_PARTY'). Format: locations/global/workforcePools/<pool_id>. | <code>string</code> |  | <code>&#34;&#34;</code> |
| [acl_workforce_provider_id](variables.tf#L90) | The ID of the Workforce Identity Pool Provider (required if acl_idp_type is 'THIRD_PARTY'). Format: <provider_id> (without acl_workforce_pool_name prefix). | <code>string</code> |  | <code>&#34;&#34;</code> |
| [allowed_ip_ranges](variables.tf#L101) | The IP range to allow traffic from. | <code>list&#40;string&#41;</code> |  | <code>&#91;&#93;</code> |
| [analytics_kms_key_id](variables.tf#L107) | Optional regional Cloud KMS key resource ID in var.region for encrypting the Analytics Artifact Registry repository and Cloud Build staging and logs bucket when enable_analytics is true. | <code>string</code> |  | <code>null</code> |
| [bq_data_store_configs](variables.tf#L113) | A map of configurations for BigQuery Data Stores. If create_dataset is true, it creates the dataset. Schema provides the structure for the data. | <code>map&#40;object&#40;&#123;&#8230;&#125;&#41;&#41;</code> |  | <code>&#123;&#125;</code> |
| [cert_management_choice](variables.tf#L125) | Certificate management choice for external deployments: 'google_managed' or 'self_managed'. | <code>string</code> |  | <code>&#34;self_managed&#34;</code> |
| [cloud_armor_request_body_limit](variables.tf#L135) | Maximum request body size, based on the Content-Length header, allowed through the Cloud Armor policy. Regional policies only inspect the first 8KB of the body with preconfigured WAF rules, so larger requests are denied to prevent WAF bypass via oversized payloads. Uses cloud_armor_waf_preview when set; when cloud_armor_waf_preview is null, runs in preview only if every WAF rule in data/cloudarmor.yaml is in preview. Set to null to disable. | <code>string</code> |  | <code>&#34;8KB&#34;</code> |
| [cloud_armor_waf_preview](variables.tf#L145) | Optional override for Cloud Armor WAF preview mode across OWASP rules and the request body size limit rule. When null, uses per-rule preview values from data/cloudarmor.yaml (false by default). | <code>bool</code> |  | <code>null</code> |
| [compliance_regime](variables.tf#L151) | Compliance regime this environment is deployed in (e.g. FEDRAMP_MODERATE, FEDRAMP_HIGH, IL4, IL5, NONE). | <code>string</code> |  | <code>&#34;NONE&#34;</code> |
| [create_data_stores](variables.tf#L167) | Whether to create example Data Stores (BigQuery, GCS) and associated CMEK config. | <code>bool</code> |  | <code>true</code> |
| [create_expire_access](variables.tf#L173) | Whether to create the Expiration access level. | <code>bool</code> |  | <code>true</code> |
| [create_ip_based_access](variables.tf#L179) | Whether to create the IP-based access level. | <code>bool</code> |  | <code>true</code> |
| [create_lenient_device_access](variables.tf#L185) | Whether to create the Lenient device access level. | <code>bool</code> |  | <code>true</code> |
| [create_moderate_device_access](variables.tf#L191) | Whether to create the Moderate device access level. | <code>bool</code> |  | <code>true</code> |
| [create_strict_device_access](variables.tf#L197) | Whether to create the Strict device access level. | <code>bool</code> |  | <code>true</code> |
| [create_time_access](variables.tf#L203) | Whether to create the Time-based access level. | <code>bool</code> |  | <code>true</code> |
| [create_us_access](variables.tf#L209) | Whether to create the US-only access level. | <code>bool</code> |  | <code>true</code> |
| [custom_domain](variables.tf#L215) | The fully qualified domain name (FQDN) to use for the Google-managed certificate. | <code>string</code> |  | <code>&#34;&#34;</code> |
| [deployment_type](variables.tf#L221) | Type of deployment: 'internal', 'external', or 'none'. | <code>string</code> |  | <code>&#34;external&#34;</code> |
| [enable_analytics](variables.tf#L237) | Enable analytics for Gemini Enterprise via Discovery Engine Audit Logs. | <code>bool</code> |  | <code>false</code> |
| [enable_chrome_enterprise_premium](variables.tf#L243) | Enable Chrome Enterprise Premium features (e.g., Zero Trust). | <code>bool</code> |  | <code>false</code> |
| [enable_data_store_cmek](variables.tf#L249) | Whether to encrypt Data Stores with CMEK. If false, Google-managed keys will be used. | <code>bool</code> |  | <code>true</code> |
| [gcs_data_store_configs](variables.tf#L260) | A map of configurations for Google Cloud Storage (GCS) Data Stores. If create_bucket is true, the script will create the bucket. | <code>map&#40;object&#40;&#123;&#8230;&#125;&#41;&#41;</code> |  | <code>&#123;&#125;</code> |
| [gcs_lifecycle_delete_age_days](variables.tf#L270) | Optional age in days after which objects in Terraform-managed GCS data store buckets are deleted. Null disables object expiration lifecycle rules. | <code>number</code> |  | <code>null</code> |
| [gemini_apps](variables.tf#L280) | A map of Gemini Enterprise Search Application configurations. | <code>map&#40;object&#40;&#123;&#8230;&#125;&#41;&#41;</code> |  | <code>&#123;&#125;</code> |
| [gemini_enterprise_gcs_bucket_name](variables.tf#L296) | The name of the GCS bucket to be used as the data source for the Discovery Engine Data Connector. | <code>string</code> |  | <code>&#34;your-bucket-name-placeholder&#34;</code> |
| [geolocation](variables.tf#L302) | Location for Discovery Engine resources (us, eu, or global). | <code>string</code> |  | <code>&#34;us&#34;</code> |
| [internal_lb_subnet_range](variables.tf#L308) | The IP CIDR range for the internal load balancer subnet. | <code>string</code> |  | <code>&#34;10.10.10.0&#47;24&#34;</code> |
| [kms_key_id](variables.tf#L314) | The full resource name of an existing Cloud KMS key to use for CMEK (e.g. projects/p/locations/l/keyRings/r/cryptoKeys/k). When null or empty, Stage 0 skips CMEK IAM bindings and falls back to Google-managed encryption. | <code>string</code> |  | <code>null</code> |
| [lenient_device_access_levels](variables.tf#L320) | List of Access Levels to include in the Lenient Device Policy. | <code>list&#40;string&#41;</code> |  | <code>&#91;&#93;</code> |
| [moderate_device_access_levels](variables.tf#L331) | List of Access Levels to include in the Moderate Device Policy. | <code>list&#40;string&#41;</code> |  | <code>&#91;&#93;</code> |
| [network_project_id](variables.tf#L337) | The Project ID where the Shared VPC resides (Host Project). Required if use_shared_vpc is true. | <code>string</code> |  | <code>&#34;&#34;</code> |
| [prefix](variables.tf#L343) | Prefix for naming resources in this blueprint. | <code>string</code> |  | <code>&#34;cnap&#34;</code> |
| [shared_vpc_network_name](variables.tf#L354) | The name of the existing Shared VPC network. Required if use_shared_vpc is true. | <code>string</code> |  | <code>&#34;&#34;</code> |
| [shared_vpc_proxy_subnet_name](variables.tf#L360) | The name of the existing proxy-only subnetwork to use. Required if use_shared_vpc is true. | <code>string</code> |  | <code>&#34;&#34;</code> |
| [shared_vpc_subnet_name](variables.tf#L366) | The name of the existing subnetwork to use. Required if use_shared_vpc is true. | <code>string</code> |  | <code>&#34;&#34;</code> |
| [strict_device_access_levels](variables.tf#L372) | List of Access Levels to include in the Strict Device Policy. | <code>list&#40;string&#41;</code> |  | <code>&#91;&#93;</code> |
| [terraform_state_bucket](variables.tf#L383) | Optional name of an existing GCS Terraform state bucket to look up. When null or empty, Stage 0 skips the bucket data lookup and outputs null for tf_state_bucket_name. | <code>string</code> |  | <code>null</code> |
| [use_shared_vpc](variables.tf#L389) | Whether to use an existing Shared VPC instead of creating a new one. | <code>bool</code> |  | <code>false</code> |

## Outputs

| name | description | sensitive |
|---|---|:---:|
| [access_policy_number](outputs.tf#L15) | The Access Policy number. |  |
| [acl_idp_type](outputs.tf#L20) | The Identity Provider type for Discovery Engine ACLs. Options: 'GSUITE', 'THIRD_PARTY'. |  |
| [acl_workforce_pool_name](outputs.tf#L25) | The resource name of the Workforce Identity Pool (required if acl_idp_type is 'THIRD_PARTY'). Format: locations/global/workforcePools/<pool_id>. |  |
| [acl_workforce_provider_id](outputs.tf#L30) | The ID of the Workforce Identity Pool Provider (required if acl_idp_type is 'THIRD_PARTY'). Format: <provider_id> (without acl_workforce_pool_name prefix). |  |
| [admin_group](outputs.tf#L35) | The principal for the Gemini Enterprise administrators group. |  |
| [analytics_build_bucket_name](outputs.tf#L40) | The name of the regional GCS staging and logs bucket for Gemini Analytics Cloud Build. |  |
| [analytics_build_sa_email](outputs.tf#L45) | The email of the Cloud Build service account for Gemini Analytics. |  |
| [analytics_dataset_id](outputs.tf#L50) | The BigQuery dataset ID for Gemini Analytics. |  |
| [analytics_repo_name](outputs.tf#L55) | The name of the Artifact Registry repository for Gemini Analytics. |  |
| [analytics_sa_email](outputs.tf#L60) | The email of the service account for Gemini Analytics. |  |
| [bq_data_stores](outputs.tf#L65) | A mapping of formatted data store keys to their configuration, ID, dataset, and table details. |  |
| [compliance_regime](outputs.tf#L75) | The compliance regime selected during deployment. |  |
| [deployment_type](outputs.tf#L80) | The deployment type of the load balancer (internal or external). |  |
| [dns_auth_records](outputs.tf#L85) | DNS Authorization resource records for Google-managed certificate. |  |
| [enable_chrome_enterprise_premium](outputs.tf#L90) | Whether Chrome Enterprise Premium (Zero Trust) is enabled. |  |
| [gcs_data_stores](outputs.tf#L95) | A mapping of formatted data store keys to their configuration, ID, and bucket details. |  |
| [gemini_apps_audit_logs](outputs.tf#L104) | A map of Engine IDs to their enable_audit_logs configuration. |  |
| [gemini_apps_model_armor](outputs.tf#L109) | A map of Engine IDs to their enable_model_armor configuration. |  |
| [gemini_apps_widget_ids](outputs.tf#L114) | A map of Widget Config IDs for each Gemini Enterprise app. |  |
| [gemini_enterprise_ip](outputs.tf#L119) | The reserved IP address for the load balancer. |  |
| [iap_admin_access_level](outputs.tf#L124) | The resolved Access Context Manager Access Level resource name required for IAP admin access, or an empty string when no access level applies. |  |
| [iap_user_access_level](outputs.tf#L142) | The resolved Access Context Manager Access Level resource name required for IAP user access, or an empty string when no access level applies. |  |
| [main_project_id](outputs.tf#L160) | The GCP Project name. |  |
| [model_armor_template_name](outputs.tf#L165) | The name of the Model Armor template resource. |  |
| [network_project_id](outputs.tf#L170) | The Host Project ID. |  |
| [prefix](outputs.tf#L175) | Prefix for naming resources. |  |
| [region](outputs.tf#L180) | GCP Region. |  |
| [shared_vpc_network_name](outputs.tf#L185) | The Shared VPC Network Name. |  |
| [shared_vpc_proxy_subnet_name](outputs.tf#L190) | The Shared VPC Proxy Subnet Name. |  |
| [shared_vpc_subnet_name](outputs.tf#L195) | The Shared VPC Subnet Name. |  |
| [tf_state_bucket_name](outputs.tf#L200) | The name of the GCS bucket used for Terraform state. |  |
| [use_shared_vpc](outputs.tf#L205) | Whether Shared VPC is used. |  |
| [user_groups](outputs.tf#L210) | The principals for the Gemini Enterprise users groups. |  |
<!-- END TFDOC -->
