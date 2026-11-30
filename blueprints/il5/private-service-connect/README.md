# PSC Blueprint
This blueprint demonstrates how to deploy a Private Service Connection on Google Cloud Platform (GCP). It provides a secure and flexible solution for consumers to access managed services.

<!-- BEGIN TOC -->
- [Introduction to PSC](#introduction-to-psc)
- [Disclaimer](#disclaimer)
- [Stage 2 Networking Considerations](#stage-2-networking-considerations)
- [Deployment Steps](#deployment-steps)
- [Variables](#variables)
- [Outputs](#outputs)
<!-- END TOC -->

## Introduction to PSC
Private Service Connect is a capability of Google Cloud networking that allows consumers to access managed services privately from inside their VPC network. Similarly, it allows managed service producers to host these services in their own separate VPC networks and offer a private connection to their consumers.

## Disclaimer
- The present GCP Terraform Module in this project is set up and intended to be implemented in an IL5 or FEDRAMP High environment using the Assured Workloads within the Google Cloud Platform (GCP) organization.

## Stage 2 Networking Considerations
- In FedRAMP High deployments using `2-networking-a-fedramp`, Stage 2 attaches Google APIs Cloud DNS response policies to `hub-0` (`googleapis`) and optional `egress-0` (`egress-googleapis`), and when `psc_google_apis.enabled = true` also creates per-VPC Private Service Connect endpoints (`pschub0`, `pscegress0`, `psc<env>0`) and spoke response policies (`<env>-googleapis`). Deploying this blueprint onto a Stage 2 VPC fails on forwarding-rule creation when `region` differs from Stage 2's Service Directory region (default `us-central1`), and Stage 2 response policies take precedence over this blueprint's private DNS zones (`googleapis.com.`, `gcr.io.`, `pkg.dev.`). Setting `psc_google_apis.enabled = false` only removes the endpoints and `<env>-googleapis` from spoke VPCs while leaving `hub-0` and `egress-0` response policies attached, so target a spoke VPC with `psc_google_apis.enabled = false` or a separate VPC without a Google APIs response policy (using distinct `ip_name`, `psc_name`, and `dns_code` values if another instance shares the project).
- When deploying into an IL5 environment using `2-networking-b-il5-ngfw` (where `psc.tf` provisions Private Services Access peering and `psc_google_apis.enabled` defaults to `false`), keep `psc_google_apis.enabled = false` so Stage 2 does not attach a competing `<env>-googleapis` response policy or per-VPC PSC endpoint on the spoke VPC, enable `servicedirectory.googleapis.com` on the spoke host project first because Stage 2 enables it on `xxxx-prod-net-host` only when `psc_google_apis.enabled = true`, and set `main_project_id` to `xxxx-prod-net-host` and `network_name` to the spoke VPC self-link (`projects/xxxx-prod-net-host/global/networks/prod-spoke-0`). Avoid targeting the VDSS VPCs (`vdss-landing-0`, `vdss-dmz-0`, `vdss-mgmt-0`), where Stage 2 Google APIs response policies (`module.landing-dns-policy-googleapis` and `module.vdss-mgmt-dmz-dns-policy-googleapis`) override this blueprint's private DNS zones.

## Deployment Steps
1. Run ```cp terraform.tfvars.sample terraform.tfvars``` to copy the sample variables to your own tfvars file.
2. Update the variables as necessary in your tfvars file.
3. The usual terraform commands will do the work. To provision this example, run the following from within this directory:

```terraform init```<br />
```terraform plan``` to see the infrastructure plan<br />
```terraform apply``` to apply the infrastructure build<br />
```terraform destroy``` only if you wish to destroy the built infrastructure<br />

Verification of a successful deployment?
Look at the Private Service Connect tab under Network Services. You should see the newly created PSC under 'Endpoints'. You can also view the newly created DNS zones under the Cloud DNS tab.
<!-- BEGIN TFDOC -->
## Variables

| name | description | type | required | default |
|---|---|:---:|:---:|:---:|
| [main_project_id](variables.tf#L33) | The GCP Project ID where the PSC will be created. | <code>string</code> | ✓ |  |
| [network_name](variables.tf#L38) | The full VPC network self-link or resource path (`projects/<project>/global/networks/<network>`) where the PSC will be created. | <code>string</code> | ✓ |  |
| [region](variables.tf#L49) | The GCP region. | <code>string</code> | ✓ |  |
| [address](variables.tf#L15) | The IP address of the private service connection. | <code>string</code> |  | <code>&#34;10.5.5.5&#34;</code> |
| [dns_code](variables.tf#L21) | Code to identify DNS resources in the form of `{dns_code}-{dns_type}`. | <code>string</code> |  | <code>&#34;dz&#34;</code> |
| [ip_name](variables.tf#L27) | Name of the private IP allocation. | <code>string</code> |  | <code>&#34;psconnect-ip&#34;</code> |
| [psc_name](variables.tf#L43) | Name of the forwarding rule used to create the PSC. | <code>string</code> |  | <code>&#34;pscforwardingrule&#34;</code> |
| [service](variables.tf#L54) | Target resource to receive the matched traffic. Only `all-apis` and `vpc-sc` are valid. | <code>string</code> |  | <code>&#34;vpc-sc&#34;</code> |

## Outputs

| name | description | sensitive |
|---|---|:---:|
| [dns_zone_gcr_name](outputs.tf#L15) | Name for Managed DNS zone for GCR. |  |
| [dns_zone_googleapis_name](outputs.tf#L20) | Name for Managed DNS zone for GoogleAPIs. |  |
| [dns_zone_pkg_dev_name](outputs.tf#L25) | Name for Managed DNS zone for PKG_DEV. |  |
| [global_address_id](outputs.tf#L30) | An identifier for the global address created for the private service connect with format `projects/{{project}}/global/addresses/{{name}}`. |  |
| [private_ip_allocation](outputs.tf#L35) | The IP that was allocated for this service connection. |  |
<!-- END TFDOC -->
