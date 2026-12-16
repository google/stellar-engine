# Terraform End-to-End Blueprints for Google Cloud

This repository contains Terraform Blueprints for Google Cloud, designed to accelerate the deployment of various Google Cloud services. The table below provides a comprehensive list of available blueprints, indicating their applicability for FedRAMP High (FRH) and/or Impact Level 5 (IL5) compliance regimes. Each blueprint name links directly to its respective folder containing detailed documentation and Terraform code.

For more information, please see the individual README files in each blueprint's repository.

## Available Blueprints

|  Blueprint                                                                  |  FRH                             |  IL5                             |
|-----------------------------------------------------------------------------|:--------------------------------:|:--------------------------------:|
|  [Access Context Manager](./fedramp-high/access-context-manager/)            |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |  &nbsp; &nbsp; ❌ &nbsp; &nbsp;  |
|  [App Engine](./fedramp-high/app-engine/)                                    |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |  &nbsp; &nbsp; ❌ &nbsp; &nbsp;  |
|  [Artifact Registry](./il5/artifact-registry/)                               |  &nbsp; &nbsp; 🔗 &nbsp; &nbsp;  |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |
|  [Bastion Pattern](./il5/bastion-pattern/)                                   |  &nbsp; &nbsp; 🔗 &nbsp; &nbsp;  |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |
|  [BCAP](./il5/bcap/)                                                         |  &nbsp; &nbsp; 🔗 &nbsp; &nbsp;  |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |
|  [BeyondCorp](./fedramp-high/beyondcorp/)                                    |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |  &nbsp; &nbsp; ❌ &nbsp; &nbsp;  |
|  [BigQuery](./il5/bigquery/)                                                 |  &nbsp; &nbsp; 🔗 &nbsp; &nbsp;  |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |
|  [Bigtable](./fedramp-high/bigtable/)                                        |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |  &nbsp; &nbsp; ❌ &nbsp; &nbsp;  |
|  [BQ Project](./il5/bq-project/)                                             |  &nbsp; &nbsp; 🔗 &nbsp; &nbsp;  |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |
|  [Cloud Armor](./fedramp-high/cloud-armor/)                                  |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |  &nbsp; &nbsp; ❌ &nbsp; &nbsp;  |
|  [Cloud Composer Environment](./fedramp-high/cloud-composer-environment/)    |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |  &nbsp; &nbsp; ❌ &nbsp; &nbsp;  |
|  [Cloud Functions](./fedramp-high/cloud-functions/)                          |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |  &nbsp; &nbsp; ❌ &nbsp; &nbsp;  |
|  [Cloud IDS](./fedramp-high/cloud-ids/)                                      |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |  &nbsp; &nbsp; ❌ &nbsp; &nbsp;  |
|  [Cloud Run](./fedramp-high/cloud-run/)                                      |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |  &nbsp; &nbsp; ❌ &nbsp; &nbsp;  |
|  [Cloud Scheduler Job](./fedramp-high/cloud-scheduler-job/)                  |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |  &nbsp; &nbsp; ❌ &nbsp; &nbsp;  |
|  [Cloud Spanner](./fedramp-high/cloud-spanner/)                              |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |  &nbsp; &nbsp; ❌ &nbsp; &nbsp;  |
|  [Cloud Translation](./fedramp-high/cloud-translation/)                      |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |  &nbsp; &nbsp; ❌ &nbsp; &nbsp;  |
|  [Cloud Workstations](./fedramp-high/cloud-workstations/)                    |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |  &nbsp; &nbsp; ❌ &nbsp; &nbsp;  |
|  [CNAP](./fedramp-high/cnap/)                                                |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |  &nbsp; &nbsp; ❌ &nbsp; &nbsp;  |
|  [Compute Engine](./il5/compute-engine/)                                     |  &nbsp; &nbsp; 🔗 &nbsp; &nbsp;  |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |
|  [Dataflow](./il5/dataflow/)                                                 |  &nbsp; &nbsp; 🔗 &nbsp; &nbsp;  |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |
|  [Datafusion](./fedramp-high/datafusion/)                                    |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |  &nbsp; &nbsp; ❌ &nbsp; &nbsp;  |
|  [Dataproc Cluster](./fedramp-high/dataproc-cluster/)                        |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |  &nbsp; &nbsp; ❌ &nbsp; &nbsp;  |
|  [Datastore](./fedramp-high/datastore/)                                      |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |  &nbsp; &nbsp; ❌ &nbsp; &nbsp;  |
|  [Document AI](./fedramp-high/document-ai/)                                  |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |  &nbsp; &nbsp; ❌ &nbsp; &nbsp;  |
|  [Firestore](./fedramp-high/firestore/)                                      |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |  &nbsp; &nbsp; ❌ &nbsp; &nbsp;  |
|  [GCS Project](./il5/gcs-project/)                                           |  &nbsp; &nbsp; 🔗 &nbsp; &nbsp;  |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |
|  [Gemini Enterprise](./gemini-enterprise/)                                   |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |
|  [GitLab](./fedramp-high/gitlab/)                                            |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |  &nbsp; &nbsp; ❌ &nbsp; &nbsp;  |
|  [GitLab Community Edition](./third-party-solutions/gitlab/)                 |  &nbsp; &nbsp; ❌ &nbsp; &nbsp;  |  &nbsp; &nbsp; ❌ &nbsp; &nbsp;  |
|  [GitLab Runner](./il5/gitlab-runner/)                                       |  &nbsp; &nbsp; 🔗 &nbsp; &nbsp;  |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |
|  [GKE](./il5/gke/)                                                           |  &nbsp; &nbsp; 🔗 &nbsp; &nbsp;  |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |
|  [GKE Hardened](./il5/gke-hardened/)                                         |  &nbsp; &nbsp; 🔗 &nbsp; &nbsp;  |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |
|  [HA VPN Multicloud](./il5/ha-vpn-multicloud/)                               |  &nbsp; &nbsp; 🔗 &nbsp; &nbsp;  |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |
|  [Image Factory](./il5/image-factory/)                                       |  &nbsp; &nbsp; 🔗 &nbsp; &nbsp;  |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |
|  [KMS Project](./il5/kms-project/)                                           |  &nbsp; &nbsp; 🔗 &nbsp; &nbsp;  |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |
|  [Network Connectivity Center](./fedramp-high/network-connectivity-center/)  |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |  &nbsp; &nbsp; ❌ &nbsp; &nbsp;  |
|  [Post-Quantum Envelope](./stand-alone/pqc-kem-envelope/)                    |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |
|  [PostgreSQL](./il5/postgresql/)                                             |  &nbsp; &nbsp; 🔗 &nbsp; &nbsp;  |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |
|  [Private Service Connect](./il5/private-service-connect/)                   |  &nbsp; &nbsp; 🔗 &nbsp; &nbsp;  |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |
|  [Pub Sub Project](./il5/pub-sub-project/)                                   |  &nbsp; &nbsp; 🔗 &nbsp; &nbsp;  |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |
|  [Secret Manager](./fedramp-high/secret-manager/)                            |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |  &nbsp; &nbsp; ❌ &nbsp; &nbsp;  |
|  [Shielded VM Project](./il5/shielded-vm-project/)                           |  &nbsp; &nbsp; 🔗 &nbsp; &nbsp;  |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |
|  [Syslog Collector](./il5/syslog-collector/)                                 |  &nbsp; &nbsp; 🔗 &nbsp; &nbsp;  |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |
|  [Vertex MLOps](./fedramp-high/vertex-mlops/)                                |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |  &nbsp; &nbsp; ❌ &nbsp; &nbsp;  |
|  [VPC Peering Project](./stand-alone/vpc-peering-project/)                   |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |
|  [Workflows](./fedramp-high/workflows/)                                      |  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |  &nbsp; &nbsp; ❌ &nbsp; &nbsp;  |

Note: do not deploy [VPC Peering Project](./stand-alone/vpc-peering-project/) inside a landing zone already managed by Stellar Engine Stage 2 networking.

Note: [Post-Quantum Envelope](./stand-alone/pqc-kem-envelope/) creates a `SOFTWARE` Cloud KMS key, so its project needs an exception to the HSM-only `cloudkms.allowedProtectionLevels` policy in the `compute-data-managed` policy pack. In an IL5 Assured Workloads folder, also set its `storage_encryption_key` variable, because Cloud Storage buckets there need a default CMEK.

<br>

**Legend**

|  Symbol                          |  Availability      |  Description                                                                                              |
|:--------------------------------:|:-------------------|:----------------------------------------------------------------------------------------------------------|
|  &nbsp; &nbsp; ✅ &nbsp; &nbsp;  |  Available         |  The blueprint **is** directly developed for the respective compliance regime                             |
|  &nbsp; &nbsp; ❌ &nbsp; &nbsp;  |  Not Available     |  The blueprint **is not** developed for the respective compliance regime.                                 |
|  &nbsp; &nbsp; 🔗 &nbsp; &nbsp;  |  Linked Blueprint  |  Indicates availability in the respective compliance regime via a symbolic link to its primary location.  |

## Additional compliance and scope notes

- [Gemini Enterprise](./gemini-enterprise/) supports FedRAMP Moderate (`FEDRAMP_MODERATE`) and DoD IL4 (`IL4`) in addition to FedRAMP High and DoD IL5.
- [BigQuery](./il5/bigquery/) provisions a dataset encrypted with an existing Cloud KMS key in `core_project_id`, whereas [BQ Project](./il5/bq-project/) provisions its own Cloud KMS key ring and keys in `main_project_id` alongside the dataset.
- [GitLab Community Edition](./third-party-solutions/gitlab/) targets general Google Cloud environments without Assured Workloads controls, whereas [GitLab](./fedramp-high/gitlab/) targets FedRAMP High environments.
