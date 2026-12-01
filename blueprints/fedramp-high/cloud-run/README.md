# Cloud Run

<!-- BEGIN TOC -->
- [Introduction to Google Cloud Run](#introduction-to-google-cloud-run)
- [Cloud Run Blueprint](#cloud-run-blueprint)
- [Disclaimer](#disclaimer)
- [Prerequisites](#prerequisites)
- [Deployment Steps](#deployment-steps)
- [Verification of a successful deployment](#verification-of-a-successful-deployment)
- [Variables](#variables)
- [Outputs](#outputs)
<!-- END TOC -->

## Introduction to Google Cloud Run
Google Cloud Platform's Cloud Run is a fully managed, serverless computing platform that enables developers to deploy and run containerized applications with ease. It abstracts away infrastructure management, automatically scaling applications up and down based on traffic, while only charging for the actual compute time used. Cloud Run supports stateless HTTP-based workloads, allowing applications to be deployed using any language or framework as long as they are packaged in a container. It offers both public and private access options, integrates with Google Cloud’s identity and access management (IAM) for secure access control, and can connect to various Google Cloud services, such as Cloud SQL, Pub/Sub, and Firestore. With built-in features for versioning, traffic splitting, and load balancing, Cloud Run is ideal for modern microservices architectures and applications that require scalability and low-latency response times.

## Cloud Run Blueprint
This blueprint configures and deploys a Cloud Run Service or Job based on your specified container image and settings. Beyond standard Cloud Run deployment, it integrates crucial security controls to meet enterprise or compliance requirements, including:

- Using a Customer-Managed Encryption Key (CMEK) from Cloud Key Management Service (KMS) for encryption.
- Enforcing Binary Authorization to ensure only trusted and verified container images can be deployed.
- Utilizing a dedicated Service Account with least privilege for the Cloud Run instance.
- Granting that Service Account the `roles/run.invoker` role on the deployed Service or Job only, not on the project.

## Disclaimer
- The present GCP Terraform Module in this project is set up and intended to be implemented in a FEDRAMP High environment using the Assured Workloads within the Google Cloud Platform (GCP) organization.

## Prerequisites
Binary Authorization is enabled by default in FedRAMP High. To use a custom organization policy instead of this default, you must create the policy and configure the "policy" setting accordingly. The "policy" name needs to be updated in the binary_authorization_mode field.

## Deployment Steps

You should see this README and Terraform configuration files.
1. Update the variables in `terraform.tfvars` (copied from `terraform.tfvars.sample`):
   - `main_project_id` and `core_project_id`: Workload project ID and core project ID hosting the Cloud KMS key ring.
   - `region`, `name`, and `container_image`: Deployment region, Cloud Run Service or Job name, and container image URI.
   - `kms_keyring_name` and `kms_key_name`: Cloud KMS key ring and key used for CMEK encryption (Terraform grants the Cloud Run service agent key access automatically).
   - `binary_authorization_mode` and `deletion_protection`: Optional Binary Authorization enforcement mode (`default`, `policy`, or `disabled`) and deletion protection flag.
2. Initialize and apply the Terraform configuration from this directory:

```bash
terraform init
terraform plan
terraform apply
```

Because `deletion_protection` defaults to `true`, set `deletion_protection = false` in `terraform.tfvars` and run `terraform apply` before running `terraform destroy`.

## Verification of a successful deployment
Use GCP console to verify if the resources have been created.
https://console.cloud.google.com/run
<!-- BEGIN TFDOC -->
## Variables

| name | description | type | required | default |
|---|---|:---:|:---:|:---:|
| [container_image](variables.tf#L35) | Container image to be hosted on cloud run. | <code>string</code> | ✓ |  |
| [core_project_id](variables.tf#L40) | Core project ID. | <code>string</code> | ✓ |  |
| [kms_key_name](variables.tf#L82) | Short name of the existing KMS crypto key (for example `my-key`), not the full resource path. It is looked up in the key ring named by `kms_keyring_name`. | <code>string</code> | ✓ |  |
| [kms_keyring_name](variables.tf#L87) | KMS Keyring. | <code>string</code> | ✓ |  |
| [main_project_id](variables.tf#L92) | Main Project ID. | <code>string</code> | ✓ |  |
| [name](variables.tf#L103) | Name of the cloud run instance to be created. | <code>string</code> | ✓ |  |
| [region](variables.tf#L114) | Google Cloud Region. | <code>string</code> | ✓ |  |
| [binary_authorization_mode](variables.tf#L15) | Binary Authorization mode for the Cloud Run service. | <code>string</code> |  | <code>&#34;default&#34;</code> |
| [binary_authorization_policy](variables.tf#L25) | The full resource name of the Binary Authorization policy (e.g., 'projects/YOUR_PROJECT_ID/policies/YOUR_POLICY_ID'). | <code>string</code> |  | <code>null</code> |
| [cpu](variables.tf#L45) | Sets the CPU limit. 1000m = 1 vCPU. | <code>string</code> |  | <code>&#34;1000m&#34;</code> |
| [cpu_idle](variables.tf#L51) | Allows the container to scale to zero. | <code>bool</code> |  | <code>true</code> |
| [deletion_protection](variables.tf#L57) | Prevent Terraform from destroying the Cloud Run service or job. | <code>bool</code> |  | <code>true</code> |
| [env_vars](variables.tf#L63) | Environment variables for the Cloud Run service or job. | <code>map&#40;string&#41;</code> |  | <code>&#123;&#125;</code> |
| [ingress](variables.tf#L70) | Ingress settings. | <code>string</code> |  | <code>&#34;INGRESS_TRAFFIC_INTERNAL_LOAD_BALANCER&#34;</code> |
| [is_job](variables.tf#L76) | Set to true to create a job instead of a service. | <code>bool</code> |  | <code>false</code> |
| [memory](variables.tf#L97) | Sets the memory limit. 512Mi = 512MiB. | <code>string</code> |  | <code>&#34;512Mi&#34;</code> |
| [port](variables.tf#L108) | Mapping of port number and port name to open. | <code>number</code> |  | <code>8080</code> |

## Outputs

| name | description | sensitive |
|---|---|:---:|
| [cloud_run](outputs.tf#L15) | Cloud Run Service that was created. |  |
| [service_account](outputs.tf#L20) | Service account that was created to run the Cloud Run Service. |  |
<!-- END TFDOC -->
