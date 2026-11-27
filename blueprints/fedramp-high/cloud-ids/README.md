# Cloud IDS

<!-- BEGIN TOC -->
- [Introduction to Google Cloud IDS](#introduction-to-google-cloud-ids)
- [Cloud IDS Blueprint](#cloud-ids-blueprint)
- [Disclaimer](#disclaimer)
- [Deployment Steps](#deployment-steps)
- [Verification of a successful deployment](#verification-of-a-successful-deployment)
- [Variables](#variables)
- [Outputs](#outputs)
<!-- END TOC -->

## Introduction to Google Cloud IDS
Google Cloud Intrusion Detection System (IDS) is a network security service designed to provide comprehensive threat detection and monitoring for workloads deployed in Google Cloud. It leverages cutting-edge technology to identify malicious activity, unauthorized access, and other potential security threats in real time, enabling organizations to protect their applications and data more effectively.

Google Cloud IDS is an essential tool for organizations aiming to strengthen their security framework in the cloud. By offering robust threat detection and actionable insights, it empowers security teams to mitigate risks effectively and ensure a secure cloud environment.

## Cloud IDS Blueprint

This blueprint demonstrates how to deploy a Cloud IDS service into a network project on Google Cloud. It creates a Cloud IDS endpoint and packet mirroring policy, plus two optional Service Networking resources when `create_service_networking_connection = true`:

<mark>IDS private IP address:</mark> Allocates a private IP range for VPC peering when `create_service_networking_connection = true`.<br />
<mark>Private VPC connection:</mark> Establishes a private VPC connection for Service Networking when `create_service_networking_connection = true`.<br />
<mark>IDS endpoint:</mark> Creates a Cloud IDS endpoint.<br />
<mark>Cloud IDS packet mirroring:</mark> Configures a packet mirroring policy to send traffic to the IDS endpoint for analysis.<br />

For more information, see the Cloud IDS [Overview](https://cloud.google.com/intrusion-detection-system/docs/overview).

## Disclaimer
- This blueprint targets a FedRAMP High Assured Workloads environment.
- Cloud IDS requires an active Private Services Access peering connection to `servicenetworking.googleapis.com` on the target VPC. In `fast/stages-aw/2-networking-a-fedramp`, `psa_ranges` defaults to empty and creates no Private Services Access connection unless configured; either configure `psa_ranges` in Stage 2 first, adding a dedicated IP range in `psa_ranges` if another service already uses Private Services Access on that VPC, and keep `create_service_networking_connection = false`, or set `create_service_networking_connection = true` when no existing `servicenetworking.googleapis.com` connection manages that VPC. See [Private services access](../../../fast/stages-aw/2-networking-a-fedramp/README.md#7-private-services-access). In `fast/stages-aw/2-networking-b-il5-ngfw`, Stage 2 provisions Private Services Access on every spoke VPC automatically.
- Existing deployments upgrading from an earlier release that created blueprint-managed Private Services Access resources must either set `create_service_networking_connection = true` or remove `module.cloud-ids.google_compute_global_address.ids_private_ip[0]` and `module.cloud-ids.google_service_networking_connection.private_vpc_connection[0]` from blueprint state and import them into Stage 2 before moving ownership.

## Deployment Steps

1. Copy `terraform.tfvars.sample` to `terraform.tfvars` with `cp terraform.tfvars.sample terraform.tfvars`.
2. Update `main_project_id`, `network_project_id`, `network_name` such as `prod-spoke-0`, and `subnetwork_name` such as `prod-tenant-1-subnet` in `terraform.tfvars`. Because `subnetwork_list` merges additively with `subnetwork_name`, set `subnetwork_name = null` when mirroring only the subnetworks listed in `subnetwork_list`.
3. Provision the configuration from this directory:

```terraform init```<br />
```terraform plan``` to see the infrastructure plan<br />
```terraform apply``` to apply the infrastructure build<br />
```terraform destroy``` to destroy the built infrastructure<br />

## Verification of a successful deployment

Use GCP console to verify if the resources have been created.

```To verify the creation of Cloud IDS: Go to IDS Endpoints in your landing project``` <br />
```To verify Cloud Packet Mirroring: Go to IDS Endpoints ---> Listed under attached policies``` <br />
```To verify IDS Private IP Address: Go to VPC network ---> Private Service Access``` <br />
```To verify IAM Roles: Go to IAM and search for your project. See if those roles are listed``` <br />
<!-- BEGIN TFDOC -->
## Variables

| name | description | type | required | default |
|---|---|:---:|:---:|:---:|
| [ids_name](variables.tf#L21) | Name for IDS. | <code>string</code> | ✓ |  |
| [main_project_id](variables.tf#L32) | Main project ID. | <code>string</code> | ✓ |  |
| [network_name](variables.tf#L37) | The name of the existing VPC network to use. | <code>string</code> | ✓ |  |
| [network_project_id](variables.tf#L42) | The Landing Project ID. | <code>string</code> | ✓ |  |
| [create_service_networking_connection](variables.tf#L15) | Whether to create a new Service Networking private IP allocation and VPC peering connection for Cloud IDS. Leave false when Stage 2 already configures Private Services Access on the target VPC, such as 2-networking-a-fedramp with psa_ranges configured or 2-networking-b-il5-ngfw, or set true when deploying onto a VPC without an existing servicenetworking.googleapis.com peering connection. | <code>bool</code> |  | <code>false</code> |
| [ids_private_ip_prefix_length](variables.tf#L26) | The length of the IDS Private IP Prefix. | <code>number</code> |  | <code>24</code> |
| [packet_mirroring_policy_name](variables.tf#L47) | Name of packet mirror policy. | <code>string</code> |  | <code>&#34;cnap-packet-mirror&#34;</code> |
| [prefix](variables.tf#L53) | Prefix for naming resources in this blueprint. | <code>string</code> |  | <code>&#34;cnap&#34;</code> |
| [region](variables.tf#L59) | Google Cloud Region. | <code>string</code> |  | <code>&#34;us-east4&#34;</code> |
| [severity](variables.tf#L65) | Impact of an incident on a system. | <code>string</code> |  | <code>&#34;INFORMATIONAL&#34;</code> |
| [subnetwork_list](variables.tf#L71) | Additional subnetworks to monitor with Cloud IDS, merged additively with subnetwork_name. Set subnetwork_name to null when mirroring only subnetwork_list. | <code>list&#40;any&#41;</code> |  | <code>null</code> |
| [subnetwork_name](variables.tf#L77) | Primary subnetwork to mirror within the specified VPC network and region, merged additively with subnetwork_list. Set to null when mirroring only subnetwork_list. | <code>string</code> |  | <code>&#34;prod-tenant-1-subnet&#34;</code> |

## Outputs

| name | description | sensitive |
|---|---|:---:|
| [ids_name](outputs.tf#L15) | The name of the Cloud IDS instance. |  |
| [ids_private_ip_range_name](outputs.tf#L20) | The private IP range name created for the IDS, or null when create_service_networking_connection is false. |  |
| [packet_mirroring_policy_name](outputs.tf#L25) | The name of the packet mirroring policy. |  |
<!-- END TFDOC -->
