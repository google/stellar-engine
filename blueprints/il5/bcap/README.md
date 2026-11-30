# Boundary Cloud Access Point blueprint

This blueprint provisions Google Cloud Partner Interconnect infrastructure for a redundant Boundary Cloud Access Point connection to providers such as DISA, implementing the [99.99% availability Partner Interconnect topology](https://cloud.google.com/network-connectivity/docs/interconnect/tutorials/partner-creating-9999-availability) described in the Google Cloud BCAP Customer Guide. Reach the Google BCAP team at `trusted-networks@gss.google` for onboarding coordination.

<!-- BEGIN TOC -->
- [1 Architecture](#1-architecture)
- [2 Prerequisites](#2-prerequisites)
- [3 Deployment steps](#3-deployment-steps)
  - [Post-apply activation](#post-apply-activation)
- [4 Deployment verification](#4-deployment-verification)
  - [VPC and subnets](#vpc-and-subnets)
  - [Routers and VLAN attachments](#routers-and-vlan-attachments)
- [5 Compliance scope](#5-compliance-scope)
- [Variables](#variables)
- [Outputs](#outputs)
<!-- END TOC -->

## 1 Architecture

This blueprint provisions four core networking components inside `hub_project_id`, supporting either a standard 2-region 4-attachment topology or a 4-region 8-attachment multi-region topology when `additional_regions` defines two additional region slots:

- A custom-mode VPC network named by `network_name` with `auto_create_subnetworks = false` and `GLOBAL` routing mode when `create_vpc` is `true`, or a lookup of an existing VPC network in `hub_project_id` when `create_vpc` is `false`. An existing VPC reused with `create_vpc = false` should use `GLOBAL` dynamic routing mode so Cloud Router BGP routes propagate across all BCAP regions.
- Regional subnets defined in `subnet_configs` across `region1`, `region2`, and optional `additional_regions` with Private Google Access and VPC Flow Logs at `flow_sampling = 1.0` enabled by default. Subnet CIDRs can be split from a single `/24` in `dod_base_cidr_block` (two `/25` or four `/26` subnets), derived from a flexible `dod_cidr_blocks` list (for example, two `/23` blocks evenly split into four `/24` subnets or one explicit CIDR per region), or set directly via `subnet_configs[*].ip_cidr_range`.
- Regional Cloud Routers defined in `router_configs` across each configured region using ASN `16550` (`router_google_asn`) for Partner Interconnect. By default (`router_advertisement_scope = "ALL"`), every router advertises all BCAP subnets plus any `additional_advertised_ip_ranges`. Set `router_advertisement_scope = "REGIONAL"` so each router advertises only its local regional subnet, or set `router_configs[*].advertised_ip_ranges` to override BGP advertisements per router.
- Four or eight `PARTNER` VLAN attachments defined in `attachment_configs` with MTU `1440`, two availability domains per router, and regions derived from each linked `router_key`.
- Google and the partner assign the 802.1Q VLAN tag on `PARTNER` attachments, so `vlan_id` must remain unset.
- For Layer 2 Partner Interconnect connections requiring explicit BGP peering subnets, set paired `candidate_cloud_router_ip_address` and `candidate_customer_router_ip_address` IPv4 host CIDRs in non-overlapping `/29` or `/30` non-private subnets, using `/29` only within `169.254.0.0/16` and excluding network and broadcast addresses.
- Leave both candidate BGP IP attributes unset for Layer 3 Partner Interconnect or automatic IP allocation.

## 2 Prerequisites

- Review the Google Cloud BCAP Customer Guide.
- Obtain your assigned DoD CIDR allocation (`dod_base_cidr_block`, `dod_cidr_blocks`, or per-subnet `ip_cidr_range` values) from the Department of Defense Network Information Center.
- Complete BCAP onboarding Phases 1 and 2, including Cloud Permission to Connect approvals and official DoD NIC IP allocation.
- Obtain BGP MD5 authentication keys from the mission owner to configure on the Cloud Router BGP sessions after partner activation.
- If setting custom candidate BGP IPs on Layer 2 attachments, enable `networkconnectivity.googleapis.com` in `hub_project_id` and grant `networkconnectivity.internalRanges.create` such as via `roles/compute.networkAdmin`.

## 3 Deployment steps

1. Copy `terraform.tfvars.sample` to `terraform.tfvars` and populate values for your environment. Set `create_vpc = false` when attaching BCAP resources to an existing Stage 2 VPC, and populate `additional_regions` with two additional region entries for a 4-region 8-attachment deployment.
   - In IL4/IL5 deployments using `2-networking-b-il5-ngfw`, keep `create_vpc = true` to create a dedicated `vdss-bcap-0` VPC inside `xxxx-net-vdss-host`, or set `create_vpc = false` and `network_name = "vdss-dmz-0"` to attach BCAP to the existing DMZ VPC in `xxxx-net-vdss-host` on the untrusted side of the VDSS NGFW appliances. Avoid `vdss-landing-0` when mission inspection policies require NGFW inspection because it sits on the trusted side of the VDSS boundary and connects directly to environment spokes, where learned partner prefixes bypass the NGFW unless custom routing is configured outside this blueprint.
   - In FedRAMP High deployments using `2-networking-a-fedramp`, which provisions `hub-0` in `xxxx-net-hub-host` rather than `xxxx-net-vdss-host` VDSS VPCs, set `hub_project_id = "xxxx-net-hub-host"` and either set `network_name = "hub-0"` with `create_vpc = false` or keep `create_vpc = true` for an isolated BCAP VPC.
2. Initialize and apply the Terraform configuration:

```bash
terraform init
terraform plan
terraform apply
```

### Post-apply activation

1. Retrieve the VLAN attachment pairing keys via `terraform output -json pairing_keys` or from each attachment detail page in the Google Cloud console.
2. Deliver the pairing keys to DISA and the Google BCAP team to activate the Partner Interconnect connections.
3. Once the attachments are active, configure BGP peering on each Cloud Router with the partner ASN, such as `64519` for DISA, and the mission-owner MD5 authentication keys.

## 4 Deployment verification

### VPC and subnets

1. Open [VPC networks](https://console.cloud.google.com/networking/networks/list) in `hub_project_id` and select the BCAP VPC network.
2. Open the Subnets tab and confirm that the configured DoD subnets exist in every configured region with the expected CIDR ranges.

### Routers and VLAN attachments

1. Open [Cloud Routers](https://console.cloud.google.com/hybrid/routers/list) in `hub_project_id`.
2. Confirm that one BCAP Cloud Router exists in each configured region, each with two attached Partner Interconnect VLAN attachments.

## 5 Compliance scope

- Deploy this blueprint inside a FedRAMP High, IL4, or IL5 Assured Workloads folder within your Google Cloud organization.
<!-- BEGIN TFDOC -->
## Variables

| name | description | type | required | default |
|---|---|:---:|:---:|:---:|
| [attachment_configs](variables.tf#L75) | Configuration map for the Partner VLAN attachments required for 99.99% availability (4 for 2-region topology or 8 for 4-region topology). The region for each attachment is derived from its associated `router_key`. For Layer 2 Partner Interconnect, optionally specify paired `candidate_cloud_router_ip_address` and `candidate_customer_router_ip_address` IPv4 CIDRs. | <code>map&#40;object&#40;&#123;&#8230;&#125;&#41;&#41;</code> | ✓ |  |
| [hub_project_id](variables.tf#L375) | The GCP project ID where BCAP resources (VPC, Subnets, Routers, Attachments) will be deployed. | <code>string</code> | ✓ |  |
| [network_name](variables.tf#L380) | The name for the Virtual Private Cloud (VPC) network to create when create_vpc is true, or look up when create_vpc is false. | <code>string</code> | ✓ |  |
| [region1](variables.tf#L385) | The primary GCP region for BCAP deployment (hosts router1, subnet1, and their associated VLAN attachments). | <code>string</code> | ✓ |  |
| [region2](variables.tf#L394) | The secondary GCP region for BCAP deployment (hosts router2, subnet2, and their associated VLAN attachments). | <code>string</code> | ✓ |  |
| [router_configs](variables.tf#L414) | Configuration map for the Cloud Routers (2 for 2-region topology or 4 for 4-region topology). Keys must include 'router1' and 'router2'; additional routers match additional_regions keys or set region. Optionally set advertised_ip_ranges per router to override default BGP advertisements. | <code>map&#40;object&#40;&#123;&#8230;&#125;&#41;&#41;</code> | ✓ |  |
| [subnet_configs](variables.tf#L493) | Configuration map for the DoD subnets (2 for 2-region topology or 4 for 4-region topology). IP CIDRs are derived from dod_base_cidr_block or dod_cidr_blocks unless ip_cidr_range is set per subnet. Keys must include 'subnet1' and 'subnet2'; additional subnets match additional_regions keys or set region. | <code>map&#40;object&#40;&#123;&#8230;&#125;&#41;&#41;</code> | ✓ |  |
| [additional_advertised_ip_ranges](variables.tf#L15) | Optional custom CIDR ranges advertised by every router that does not set per-router advertised_ip_ranges. | <code>list&#40;object&#40;&#123;&#8230;&#125;&#41;&#41;</code> |  | <code>&#91;&#93;</code> |
| [additional_regions](variables.tf#L40) | Optional map of 2 additional region slots (for example, { region3 = 'us-west1', region4 = 'us-west2' }) to expand from a 2-region 4-attachment topology to a 4-region 8-attachment topology. | <code>map&#40;string&#41;</code> |  | <code>&#123;&#125;</code> |
| [create_vpc](variables.tf#L264) | Create a new VPC network named by network_name. Set to false to attach BCAP subnets, routers, and VLAN attachments to an existing VPC network in hub_project_id. | <code>bool</code> |  | <code>true</code> |
| [dod_base_cidr_block](variables.tf#L271) | Optional base IPv4 /24 CIDR block assigned by the Department of Defense Network Information Center (DoD NIC), programmatically split into two /25 subnets (2-region) or four /26 subnets (4-region). Leave null when using dod_cidr_blocks or per-subnet ip_cidr_range overrides. | <code>string</code> |  | <code>null</code> |
| [dod_cidr_blocks](variables.tf#L301) | Optional list of IPv4 CIDR blocks assigned by DoD NIC (1 or 2 blocks for 2 regions; 1, 2, or 4 blocks for 4 regions), evenly split across BCAP subnets in ordered subnet_configs key order. | <code>list&#40;string&#41;</code> |  | <code>&#91;&#93;</code> |
| [router_advertisement_scope](variables.tf#L403) | Default BGP advertisement scope for routers without per-router advertised_ip_ranges: ALL advertises every BCAP subnet and REGIONAL advertises only the router's local regional subnet. | <code>string</code> |  | <code>&#34;ALL&#34;</code> |
| [router_google_asn](variables.tf#L487) | Autonomous System Number (ASN) for the Google side of the BGP sessions on Cloud Routers (should be 16550 for Partner Interconnect). | <code>number</code> |  | <code>16550</code> |
| [subnet_enable_flow_logs](variables.tf#L597) | Enable VPC flow logs for the created DoD subnets. | <code>bool</code> |  | <code>true</code> |
| [subnet_private_ip_google_access](variables.tf#L603) | Enable Private Google Access for the created DoD subnets. | <code>bool</code> |  | <code>true</code> |

## Outputs

| name | description | sensitive |
|---|---|:---:|
| [attachment_names](outputs.tf#L15) | Names of the created VLAN attachments. |  |
| [bcap_subnets](outputs.tf#L23) | Details of the created BCAP subnets for DoD IP space keyed by subnet_configs keys. Includes calculated CIDRs. |  |
| [cloud_routers](outputs.tf#L28) | Details of the created Cloud Routers keyed by router_configs keys. |  |
| [dod_split_cidr_blocks](outputs.tf#L33) | Resolved CIDR blocks for the DoD subnets keyed by subnet_configs keys. |  |
| [pairing_keys](outputs.tf#L38) | Pairing keys for each VLAN attachment. Provide these to the BCAP/DISA team. | ✓ |
| [vlan_attachments](outputs.tf#L47) | Details of the created VLAN attachments. | ✓ |
| [vpc_network](outputs.tf#L53) | Details of the created VPC network, or null when create_vpc is false. |  |
| [vpc_network_id](outputs.tf#L58) | Resource ID of the created or existing BCAP VPC network. |  |
| [vpc_network_self_link](outputs.tf#L63) | Self link of the created or existing BCAP VPC network. |  |
<!-- END TFDOC -->
