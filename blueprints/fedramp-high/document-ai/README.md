# Document AI blueprint

<!-- BEGIN TOC -->
- [1 Document AI overview](#1-document-ai-overview)
- [2 Blueprint scope](#2-blueprint-scope)
- [3 Compliance notes](#3-compliance-notes)
- [4 Deployment steps](#4-deployment-steps)
- [5 Deployment verification](#5-deployment-verification)
- [6 Processor demo](#6-processor-demo)
- [Variables](#variables)
- [Outputs](#outputs)
<!-- END TOC -->

## 1 Document AI overview

Document AI extracts structured JSON fields from unstructured documents using pre-trained and custom Vertex AI models so applications and databases can ingest document data without custom machine learning pipelines.

## 2 Blueprint scope

This blueprint enables the Document AI, Cloud Storage, and Workflows APIs, provisions service identities and Cloud KMS IAM grants, creates a Document AI processor in the `us` multi-region with input and output Cloud Storage buckets in `region`, and deploys a Workflows pipeline for batch document processing.

See the [Document AI batch processing guide](https://cloud.google.com/document-ai/docs/send-request#documentai_batch_process_document-python) for client library usage and the [Workflows Terraform guide](https://cloud.google.com/workflows/docs/create-workflow-terraform) for workflow orchestration details.

## 3 Compliance notes

- Deploy this blueprint inside a FedRAMP High Assured Workloads folder within your Google Cloud organization.
- Document AI processors deploy in the `us` multi-region while the Cloud Storage buckets and Workflows pipeline deploy in `region`. Provide a `locations/us-central1` or `locations/us` key in `processor_kms_key_name` and a matching regional key in `regional_kms_key_name`.
- Terraform provisions the Document AI, Cloud Storage, and Workflows service agents and grants `roles/cloudkms.cryptoKeyEncrypterDecrypter` after a 60-second propagation wait before creating the encrypted resources.

## 4 Deployment steps

1. Copy `terraform.tfvars.sample` to `terraform.tfvars` and configure your input values:
   - Set `name` to the Document AI processor display name.
   - Set `main_project_id` to the target Google Cloud project ID.
   - Set `processor_kms_key_name` to the Cloud KMS CryptoKey resource ID in `locations/us-central1` or `locations/us` for processor encryption.
   - Set `regional_kms_key_name` to the Cloud KMS CryptoKey resource ID in `region` for bucket and workflow encryption.
   - Set `region` to the target Google Cloud location.
   - Set `type` to a supported [Document AI processor type](https://cloud.google.com/document-ai/docs/processors-list).
2. Initialize and apply the Terraform configuration from this directory:

```bash
terraform init
terraform plan
terraform apply
```

Run `terraform destroy` if you need to tear down the deployed resources.

## 5 Deployment verification

Open [Document AI](https://console.cloud.google.com/ai/document-ai) in the Google Cloud console and select `My processors` in the navigation menu to confirm your processor appears.

## 6 Processor demo

Test the default `OCR_PROCESSOR` deployment using either single-document upload or batch workflow execution:

1. For manual single-file testing, open the processor details page, select Upload Test Document, upload `samples/Winnie_the_Pooh_3_Pages.pdf`, and inspect the parsed fields.
2. For batch processing, upload the sample PDF to `<main_project_id>-doc-ai-input` in Cloud Storage, open `doc-ai-workflow` in Workflows, select Execute, and inspect the generated JSON output in `<main_project_id>-doc-ai-output`.

<!-- BEGIN TFDOC -->
## Variables

| name | description | type | required | default |
|---|---|:---:|:---:|:---:|
| [main_project_id](variables.tf#L27) | The Google Project ID. | <code>string</code> | ✓ |  |
| [name](variables.tf#L32) | Name of the Document AI processor. | <code>string</code> | ✓ |  |
| [processor_kms_key_name](variables.tf#L37) | Cloud KMS CryptoKey resource ID in locations/us-central1 or locations/us for Document AI processor encryption. | <code>string</code> | ✓ |  |
| [region](variables.tf#L49) | The Google Cloud region. | <code>string</code> | ✓ |  |
| [regional_kms_key_name](variables.tf#L54) | Cloud KMS CryptoKey resource ID in var.region for Cloud Storage bucket and Workflows encryption. | <code>string</code> | ✓ |  |
| [deletion_protection](variables.tf#L15) | Deletion protection. | <code>bool</code> |  | <code>true</code> |
| [file](variables.tf#L21) | File path of the yaml instructions for the workflow. | <code>string</code> |  | <code>&#34;code&#47;example.yaml&#34;</code> |
| [type](variables.tf#L69) | Type of Document AI model. | <code>string</code> |  | <code>&#34;OCR_PROCESSOR&#34;</code> |

## Outputs

| name | description | sensitive |
|---|---|:---:|
| [id](outputs.tf#L15) | Document AI processor id. |  |
| [input_bucket](outputs.tf#L20) | Bucket that takes documents as input. |  |
| [output_bucket](outputs.tf#L25) | Bucket that stores document processor output. |  |
| [processor](outputs.tf#L30) | Document AI processor. |  |
| [workflow](outputs.tf#L35) | Workflow that runs the batch processing. |  |
<!-- END TFDOC -->
