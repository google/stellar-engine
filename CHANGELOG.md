# Changelog


## [8.1.0](https://github.com/google/stellar-engine/compare/v8.0.1...v8.1.0) (2026-12-22)


### Features

* **blueprints:** post-quantum envelope encryption with ML-KEM-1024 ([#809](https://github.com/google/stellar-engine/issues/809)) ([6017bd9](https://github.com/google/stellar-engine/commit/6017bd98700f1734ddfa16dcf8950f29a8883bc3))
  * Adds a post-quantum envelope encryption blueprint and reference client, enabling deployments to protect Cloud Storage objects using ML-KEM-1024 key encapsulation through Cloud KMS in compliance with CNSA 2.0 requirements ([#809](https://github.com/google/stellar-engine/issues/809)).
* post-quantum cryptography support with CNSA 2.0 algorithms ([#808](https://github.com/google/stellar-engine/issues/808)) ([746557d](https://github.com/google/stellar-engine/commit/746557d2af32172aa651d1815e4311995b713730))
  * Adds post-quantum cryptography support across Cloud KMS settings, organization policy packs, and load balancer SSL policies to enable deployments to adopt CNSA 2.0 signing algorithms and hybrid post-quantum TLS key exchange in [#808](https://github.com/google/stellar-engine/issues/808).


### Bug Fixes

* **blueprints:** enforce TLS on Cloud SQL instances in postgresql and gitlab ([#818](https://github.com/google/stellar-engine/issues/818)) ([792933b](https://github.com/google/stellar-engine/commit/792933baf650e9f1f3731bbe4ef40f8efa89f51f))
  * Enforces TLS encryption on Cloud SQL instances in the PostgreSQL and GitLab blueprints and configures GitLab Rails to require SSL connections, rejecting unencrypted database traffic across deployments in [#818](https://github.com/google/stellar-engine/issues/818).
* **docs:** update artifact template headers and clean up reference files ([#820](https://github.com/google/stellar-engine/issues/820)) ([18269c0](https://github.com/google/stellar-engine/commit/18269c06227c57ea9356fbeb6117865cf3b9508a))
  * Updates compliance artifact spreadsheet templates with neutral classification headers and removes obsolete metadata while preserving eMASS ingestion row offsets for FedRAMP High and DoD IL5 deployments ([#820](https://github.com/google/stellar-engine/issues/820)).
* **scripts:** guard org-level mutations and support enclave mode in deploy.sh, destroy.sh, and setIAM.sh ([#802](https://github.com/google/stellar-engine/issues/802)) ([67b9a2e](https://github.com/google/stellar-engine/commit/67b9a2ecf768a26015f6eeaff2f447dece9b10a7))
  * Guards organization-level mutations and enables folder-scoped IAM assignment across deployment scripts to prevent unintended organization changes and folder deletions during multi-enclave deployments [#802](https://github.com/google/stellar-engine/issues/802)].
* **stages-aw:** pin GitHub Actions to commit SHAs in FAST workflow templates ([#817](https://github.com/google/stellar-engine/issues/817)) ([f7c8c33](https://github.com/google/stellar-engine/commit/f7c8c33b5fbdb610425e1fdfe6f6fc124b6341e5))
  * Pins GitHub Actions references to immutable commit SHAs in FAST workflow templates to protect generated CI/CD deployment pipelines from upstream tag-retargeting supply-chain risks ([#817](https://github.com/google/stellar-engine/issues/817)).

## [8.0.1](https://github.com/google/stellar-engine/compare/v8.0.0...v8.0.1) (2026-12-09)


### Bug Fixes

* deploy and destroy defects found in end-to-end testing ([#807](https://github.com/google/stellar-engine/issues/807)) ([1b503e2](https://github.com/google/stellar-engine/commit/1b503e27674be4fd59d78ee4055731091a2dd985))
  * Fixes deployment and teardown automation defects in Stages 0 and 1, preventing unintended organization policy deletions during deployment and eliminating permission failures during destroy in [#807](https://github.com/google/stellar-engine/issues/807).

## [8.0.0](https://github.com/google/stellar-engine/compare/v7.0.0...v8.0.0) (2026-12-07)


### Breaking Changes

* **0-bootstrap:** load Assured Workloads managed org policies per regime ([#800](https://github.com/google/stellar-engine/issues/800)) ([c79210d](https://github.com/google/stellar-engine/commit/c79210d8f9099664566dcd02282feff4e4ccd5d2))
  * Loads Assured Workloads managed organization policies per compliance regime rather than using a static IL5 list in Stage 0, requiring existing folder-scoped non-IL5 deployments to release regime-managed policies such as `compute.requireOsLogin` and import newly managed baseline constraints in [#800](https://github.com/google/stellar-engine/issues/800).
* **stages-aw:** derive Stage 3/4 regions from regions.primary and fix Stage 4 depends_on ([#779](https://github.com/google/stellar-engine/issues/779)) ([3342aa1](https://github.com/google/stellar-engine/commit/3342aa14a990a85bc98810022408e7cf92d7c143))
  * Updates Stage 3 KMS key locations and Stage 4 storage and logging defaults to derive from var.regions.primary instead of hardcoded regional values, requiring existing deployments that omitted explicit locations to pin them to prevent unwanted resource recreation ([#779](https://github.com/google/stellar-engine/issues/779)).
* **blueprints:** gate IL5 container scanning and fix runner shutdown-details endpoint ([#773](https://github.com/google/stellar-engine/issues/773)) ([a672f79](https://github.com/google/stellar-engine/commit/a672f79daa87ab09e61b8dbce048e3c7da1b1c98))
  * Gates container scanning behind a new `enable_container_scanning` variable defaulting to `false` in the IL5 and FedRAMP High artifact-registry and image-factory blueprints, requiring deployments that rely on container vulnerability scanning to explicitly set `enable_container_scanning = true` ([#773](https://github.com/google/stellar-engine/issues/773)).
* **stages-aw:** consolidate Stage 2 NGFW hardening, MIG policy, metadata markers, and portability fixes ([#781](https://github.com/google/stellar-engine/issues/781)) ([64ab25b](https://github.com/google/stellar-engine/commit/64ab25bb87ee737c86acc6e70f150e1ad0a7ebdc))
  * Updates Stage 2 networking configurations in [#781](https://github.com/google/stellar-engine/issues/781) by defaulting Private Service Connect Service Directory registration regions to the primary region, which triggers a one-time recreation of existing PSC consumer forwarding rules, and splitting NGFW VM-Series image lookups into separate family and image name variables.
* **stages-aw:** replace Cloud Source Repositories with Secure Source Manager ([#227](https://github.com/google/stellar-engine/issues/227)) ([a1eaefd](https://github.com/google/stellar-engine/commit/a1eaefd035ce9184324b4533d33f94b8a268eb2a))
  * Replaces Cloud Source Repositories with Secure Source Manager in Assured Workloads stages, requiring deployments using sourcerepo CI/CD repositories to migrate configurations to SSM, GitHub, or GitLab and re-seed stage repositories before applying Stage 0 and Stage 1 ([#227](https://github.com/google/stellar-engine/issues/227)).
* **gemini-enterprise:** fix Stage 0/1 ACM, analytics CMEK, buckets, and null guards ([#674](https://github.com/google/stellar-engine/issues/674)) ([131a350](https://github.com/google/stellar-engine/commit/131a3509ca956d8a5cda9c82a7c86bdee1282deb))
  * Prefixes Stage 0 Access Context Manager access levels with the deployment prefix, which replaces existing unprefixed access level resources and requires applying Stage 0 before deploying Stage 1 in [#674](https://github.com/google/stellar-engine/issues/674).
* **blueprints/cloud-functions:** migrate to cloud-function-v2 and wire CMEK service agents ([#675](https://github.com/google/stellar-engine/issues/675)) ([73f90e4](https://github.com/google/stellar-engine/commit/73f90e4e55a2ab582214a88c5bacd76a7719526d))
  * Migrates blueprints/fedramp-high/cloud-functions from a null_resource deployment workaround to modules/cloud-function-v2 and updates KMS IAM member keys to static identifiers, requiring existing deployments to migrate Terraform state for KMS bindings and remove legacy resources before running terraform apply in [#675](https://github.com/google/stellar-engine/issues/675).
* **gemini-enterprise:** enforce Cloud Armor WAF blocking and remove US geo-allow bypass ([#673](https://github.com/google/stellar-engine/issues/673)) ([be85180](https://github.com/google/stellar-engine/commit/be85180fe687f106563971e8f2b7e49e4ad92cf5))
  * Enforces Cloud Armor WAF blocking by default and disables the US geo-allow bypass when IP allowlists are configured in `blueprints/gemini-enterprise/gemini-stage-0`, requiring deployments with non-allowlisted US traffic or request bodies over 8KB to update CIDR ranges or set `cloud_armor_waf_preview = true` to prevent unexpected 403 rejections in [#673](https://github.com/google/stellar-engine/issues/673).
* **il5/gcs-project:** wire autoclass and use GCS service agent data source ([#678](https://github.com/google/stellar-engine/issues/678)) ([8fc9f0b](https://github.com/google/stellar-engine/commit/8fc9f0baab0b2027f4869216216afa99c6b4f947))
  * Wires `var.autoclass` to `module.gcs` and enforces a standard storage class when enabled in `blueprints/il5/gcs-project`, which causes existing non-Standard bucket configurations to fail plan validation and enables Autoclass in place on Standard buckets unless `autoclass = false` is explicitly set ([#678](https://github.com/google/stellar-engine/issues/678)).
* **modules/private-service-connect:** migrate cloud-dns dependency to modules/dns for google v8 ([#653](https://github.com/google/stellar-engine/issues/653)) ([fbff678](https://github.com/google/stellar-engine/commit/fbff678b680b6b4690d8a2df2bf3a166b4ffd23e))
  * Migrates `modules/private-service-connect` Cloud DNS dependencies to `modules/dns` for Google provider v8 compatibility, requiring existing deployments to upgrade Terraform to `>= 1.12.2`, update `hashicorp/google` to `>= 8.10.0`, and perform manual `terraform state mv` commands for Cloud DNS managed zones and record sets before applying in [#653](https://github.com/google/stellar-engine/issues/653).
* **blueprints/cnap:** replace plural access levels and align ALB, KMS, and Stage 2 defaults ([#647](https://github.com/google/stellar-engine/issues/647)) ([8a608e7](https://github.com/google/stellar-engine/commit/8a608e732d6a34a1bd58d443119aef0b0195f991))
  * Replaces authoritative Access Context Manager access levels with individual additive resources and defaults Shared VPC host registration and Cloud IDS service networking connections to disabled in the CNAP blueprint, requiring existing deployments to migrate Terraform state and verify networking enablement flags in [#647](https://github.com/google/stellar-engine/issues/647).
* **gemini-enterprise:** fix deploy.sh ACM, Shared VPC, compliance, and analytics app ([#664](https://github.com/google/stellar-engine/issues/664)) ([d914471](https://github.com/google/stellar-engine/commit/d9144718952603c21f046c5fb8883d9e0c2705ea))
  * Updates `deploy.sh` to prefix organization-level Access Context Manager access levels with the sanitized deployment prefix, requiring existing deployments using Stage 0 updates from [#674](https://github.com/google/stellar-engine/issues/674) to rename device access level references in `gemini-stage-0/terraform.tfvars` to include the prefix before re-running deployment or applying Terraform.
* **blueprints/third-party-gitlab:** migrate shared VPC config for CFF v60 modules/project ([#665](https://github.com/google/stellar-engine/issues/665)) ([77ff3c0](https://github.com/google/stellar-engine/commit/77ff3c011b4348d4df2c3820593f514fb1fe98da))
  * Updates the GitLab blueprint Shared VPC service project configuration to match Cloud Foundation Fabric v60 schema in [#665](https://github.com/google/stellar-engine/issues/665), which creates compute network user IAM bindings for the compute and cloudservices service agents in the host project on the next apply.
* **blueprints/gitlab:** parameterize Stage 2 proxy and GKE authorized CIDRs ([#648](https://github.com/google/stellar-engine/issues/648)) ([174a936](https://github.com/google/stellar-engine/commit/174a936e8d545e77766627a1b46b6899d8548f7d))
  * Replaces hardcoded proxy and GKE authorized CIDR ranges in the FedRAMP High GitLab blueprint with required `proxy_subnetwork_cidrs` and `gke_authorized_ranges` input variables, requiring deployments to specify these values or pass explicit empty collections in `terraform.tfvars` before applying in [#648](https://github.com/google/stellar-engine/issues/648).
* **il5:** default bastion access_mode to bcap and document IL5 AW operations scope ([#719](https://github.com/google/stellar-engine/issues/719)) ([390c2a4](https://github.com/google/stellar-engine/commit/390c2a46c5fda3e67257f3d9236fbaf8e2db033d))
  * Updates the default `access_mode` in the bastion pattern from `iap` to `bcap`, requiring FedRAMP Moderate and FedRAMP High deployments relying on IAP TCP forwarding without an explicit access mode configuration to explicitly set `access_mode = "iap"` ([#719](https://github.com/google/stellar-engine/issues/719)).
* **2-networking-b-il5-ngfw:** honor kms_protection_level, support all envs in psa_ranges, and update README ([#650](https://github.com/google/stellar-engine/issues/650)) ([b5a0fea](https://github.com/google/stellar-engine/commit/b5a0fea3191ec8951b3a14b05d217a05fa958fa0))
  * Honors `var.kms_protection_level` in `fast/stages-aw/2-networking-b-il5-ngfw` instead of hardcoding HSM, which causes Terraform to attempt a destructive recreation of the default Cloud KMS key for existing deployments configured with software protection unless explicitly pinned to HSM ([#650](https://github.com/google/stellar-engine/issues/650)).
* **blueprints/datastore:** migrate from cloud-datastore module to modules/firestore ([#644](https://github.com/google/stellar-engine/issues/644)) ([cf5968c](https://github.com/google/stellar-engine/commit/cf5968cbeb6ca4ca508ef71eb274d240fcb49dbd))
  * Migrates the FedRAMP High Datastore blueprint from the external `cloud-datastore` module to `modules/firestore` and native `google_firestore_index` resources in [#644](https://github.com/google/stellar-engine/issues/644), requiring existing deployments to import Datastore mode databases and composite indexes into Terraform state to prevent recreation.
* **blueprints/third-party-gitlab:** default GCS bucket location to region and wire data_disk.type ([#642](https://github.com/google/stellar-engine/issues/642)) ([29e378e](https://github.com/google/stellar-engine/commit/29e378e6bcdff181314fe5174c914ea14735a3fd))
  * Updates the GitLab blueprint to default `gcs_config.location` to `var.region` instead of `EU` and wires `gitlab_instance_config.data_disk.type`, which replaces all object storage buckets during upgrades unless `gcs_config.location` is explicitly set to `EU` in existing deployments ([#642](https://github.com/google/stellar-engine/issues/642)).
* **blueprints/gitlab:** serve GitLab over HTTPS at application load balancer ([#622](https://github.com/google/stellar-engine/issues/622)) ([cabece9](https://github.com/google/stellar-engine/commit/cabece91291b9ab52609e53f6ba775ece36cad0d))
  * Switches the FedRAMP High GitLab blueprint application load balancer from HTTP to HTTPS and enforces an `https://` prefix on `var.gitlab_uri`, requiring existing deployments to update their configured GitLab URI to HTTPS and send client traffic over port 443 in [#622](https://github.com/google/stellar-engine/issues/622).
* **gke:** restore private control plane default and drop ignored node metadata ([#663](https://github.com/google/stellar-engine/issues/663)) ([ecad743](https://github.com/google/stellar-engine/commit/ecad743de971977b36de629321d26877d2467a1b))
  * Restores the private control plane default in `modules/gke-cluster-standard-se` when `access_config.ip_access` is set, requiring deployments that need public endpoint access to explicitly configure `disable_public_endpoint = false` ([#663](https://github.com/google/stellar-engine/issues/663)).
* **il5/artifact-registry:** require non-empty vpc_network_name ([#636](https://github.com/google/stellar-engine/issues/636)) ([575a3d2](https://github.com/google/stellar-engine/commit/575a3d2dfdc021048319020553026b1547ec25ca))
  * Removes the default empty string value from `vpc_network_name` in `blueprints/il5/artifact-registry`, requiring deployments that previously omitted the variable to explicitly define a non-empty Shared VPC network name in their configurations ([#636](https://github.com/google/stellar-engine/issues/636)).
* **il5/gke-hardened:** align KMS key default, API setup, bastion config, and docs ([#633](https://github.com/google/stellar-engine/issues/633)) ([52c9864](https://github.com/google/stellar-engine/commit/52c98646fb3a5a69b1160d8a67ea00c6fd0c544a))
  * Updates `blueprints/il5/gke-hardened` to switch the bastion VM image to `cos-stable`, derive bastion zones dynamically, and require a `default` entry in `var.kms_key_names`, which triggers a replacement of the bastion VM boot disk on existing deployments and requires custom KMS key maps to define the `default` key ([#633](https://github.com/google/stellar-engine/issues/633)).
* **blueprints/cloud-ids:** fix project targeting, Stage 2 PSA default, and multi-subnet mirroring ([#631](https://github.com/google/stellar-engine/issues/631)) ([5504d1f](https://github.com/google/stellar-engine/commit/5504d1fa8e4f62d9ec20923001a86503e7ac211e))
  * Updates `blueprints/fedramp-high/cloud-ids` to default `create_service_networking_connection` to `false`, requiring existing deployments without pre-configured Stage 2 Private Services Access to set this flag to `true` to prevent Terraform from deleting the existing peering connection and IP allocation in [#631](https://github.com/google/stellar-engine/issues/631).
* **blueprints/document-ai:** split processor and regional CMEK keys and wire service-agent grants ([#618](https://github.com/google/stellar-engine/issues/618)) ([72901b7](https://github.com/google/stellar-engine/commit/72901b73e17247f4799ff6647e481c25c635dd73))
  * Replaces `kms_key_name` in `blueprints/fedramp-high/document-ai` with separate required `processor_kms_key_name` and `regional_kms_key_name` variables in [#618](https://github.com/google/stellar-engine/issues/618), requiring deployments to supply both key inputs in their configuration files before applying.
* **blueprints/cloud-armor:** prevent catch-all throttling from shadowing WAF and default deny rules ([#609](https://github.com/google/stellar-engine/issues/609)) ([dc2ba62](https://github.com/google/stellar-engine/commit/dc2ba62c13c480c5ba15ba47d2e13ef9e7056a8b))
  * Updates Cloud Armor rule priority indexing and adds validation preconditions in [#609](https://github.com/google/stellar-engine/issues/609), which recreates existing security policy rules, rejects configurations with shadowing catch-all rules, and enforces default-deny behavior that blocks client traffic outside configured CIDR ranges.
* **0-bootstrap:** exclude AW-managed org policies on folder-scoped root config ([#565](https://github.com/google/stellar-engine/issues/565)) ([18cd457](https://github.com/google/stellar-engine/commit/18cd45738121334cdcd72c9d756f852304451ca1))
  * Excludes Assured Workloads baseline organization policy constraints from folder-scoped root configurations in `0-bootstrap`, requiring operators of folder-scoped compliance deployments to release any previously imported constraints from Terraform state without destroying them ([#565](https://github.com/google/stellar-engine/issues/565)).

### Features

* **0-bootstrap:** add billing export CMEK, enclave custom role passthrough, parent folder, and monitoring/SIEM outputs ([#727](https://github.com/google/stellar-engine/issues/727)) ([8b7e533](https://github.com/google/stellar-engine/commit/8b7e533d80a71b5f5275798bdda4c3d02e91ab28))
  * Adds CMEK support for billing export datasets, existing custom role passthrough, delegated parent folders for Assured Workloads, and monitoring and SIEM outputs to the bootstrap stage to improve compliance and multi-enclave deployment flexibility in [#727](https://github.com/google/stellar-engine/issues/727).
* **0-bootstrap:** add opt-in monitoring project and SIEM Pub/Sub sink extensions ([#698](https://github.com/google/stellar-engine/issues/698)) ([ad885c2](https://github.com/google/stellar-engine/commit/ad885c219e150586a6c569fcab64ebf2b38dcfd8))
  * Adds an opt-in Cloud Monitoring scoping project and tiered SIEM Pub/Sub log export sinks to Stage 0 bootstrap while making Cloud Monitoring a core required API for automation in [#698](https://github.com/google/stellar-engine/issues/698).
* **0-bootstrap:** add opt-in platform Secure Tags, IAM Deny guardrails, and org deny roles ([#729](https://github.com/google/stellar-engine/issues/729)) ([054e40b](https://github.com/google/stellar-engine/commit/054e40bdc0f16cb5b64a2cb6704e06c17639604d))
  * Adds opt-in platform Secure Tags, IAM v2 Deny guardrails, and organization deny roles to the Stage 0 bootstrap, enabling deployments to enforce baseline protections across platform resources and state buckets without altering existing environments by default ([#729](https://github.com/google/stellar-engine/issues/729)).
* **0-bootstrap:** add opt-in separation-of-duties tenant custom IAM roles ([#603](https://github.com/google/stellar-engine/issues/603)) ([2ddb741](https://github.com/google/stellar-engine/commit/2ddb741effa4d8a232a0caa72eebf8e3ee9c73c2))
  * Adds four opt-in separation-of-duties organization custom IAM roles to the bootstrap stage and updates CLI preflight validation, enabling deployments to enforce granular tenant access controls without raising preflight check warnings ([#603](https://github.com/google/stellar-engine/issues/603)).
* **0-bootstrap:** decouple custom org policy constraints from deploy_org_resources.org_policies ([#742](https://github.com/google/stellar-engine/issues/742)) ([372a687](https://github.com/google/stellar-engine/commit/372a6876d9c19e6a727d095162ae60dedf937862))
  * Decouples custom organization policy constraint creation from organization-wide policy deployment in bootstrap, enabling folder-scoped enclaves to enforce custom constraints without imposing policies across the entire organization ([#742](https://github.com/google/stellar-engine/issues/742)).
* **0-bootstrap:** support adopting an existing enclave folder via assured_workloads.existing_folder_id ([#741](https://github.com/google/stellar-engine/issues/741)) ([7a58e9c](https://github.com/google/stellar-engine/commit/7a58e9c0428ee15dc83dc62a009a8417c42434a7))
  * Adds support for adopting an existing enclave folder via `assured_workloads.existing_folder_id` in Stage 0 bootstrap, enabling deployments to use pre-created folders without requiring organization-level Assured Workloads administrator roles ([#741](https://github.com/google/stellar-engine/issues/741)).
* **1-resman:** add opt-in org policy factories for environment and tenant folders ([#756](https://github.com/google/stellar-engine/issues/756)) ([d4a950b](https://github.com/google/stellar-engine/commit/d4a950b72a61aa4e82c65eeff45e83820c5070a6))
  * Adds opt-in organization policy factories and inline configurations for environment and tenant folders in Stage 1, enabling deployments to apply folder-scoped guardrails directly without maintaining separate Terraform states ([#756](https://github.com/google/stellar-engine/issues/756)).
* **1-resman:** add opt-in tenant platform-boundary IAM Deny guardrail ([#731](https://github.com/google/stellar-engine/issues/731)) ([4d4d7c5](https://github.com/google/stellar-engine/commit/4d4d7c5615df37f1085763209e02e5343f05e8ce))
  * Adds an opt-in tenant platform-boundary IAM Deny guardrail to the Resource Manager stage to restrict unauthorized tenant project lifecycle, billing assignment, and policy modifications while maintaining existing configurations by default in [#731](https://github.com/google/stellar-engine/issues/731).
* **2-networking-b-il5-ngfw:** add opt-in NCC transit, per-VPC PSC, DNS forwarding, and NGFW hardening ([#604](https://github.com/google/stellar-engine/issues/604)) ([faa41ae](https://github.com/google/stellar-engine/commit/faa41ae74ae070498222ca0efca472eba5ba4e8e))
  * Adds opt-in Network Connectivity Center transit routing, per-VPC Private Service Connect endpoints, Cloud DNS policies, and next-generation firewall hardening profiles to the IL5 networking stage, enabling centralized hub-and-spoke traffic inspection and private API access while preserving default configuration parity for existing deployments in [#604](https://github.com/google/stellar-engine/issues/604).
* **2-networking-b-il5-ngfw:** add opt-in TLS syslog forwarding, BYOL licensing, and STIG lockout ([#709](https://github.com/google/stellar-engine/issues/709)) ([afff0c2](https://github.com/google/stellar-engine/commit/afff0c2da0094a986ee1bada48b15fe2cf57a25e))
  * Adds opt-in TLS syslog forwarding, BYOL bootstrap licensing, STIG administrative lockout, and configurable machine types to the IL5 NGFW stage in [#709](https://github.com/google/stellar-engine/issues/709), allowing deployments to harden security and automate licensing without changing default plans.
* **3-security:** expose vpc_accessible_services on default perimeter and dry_run_spec ([#571](https://github.com/google/stellar-engine/issues/571)) ([6f5f47b](https://github.com/google/stellar-engine/commit/6f5f47b436fe1bea90748c34626d25b18c668f18))
  * Adds optional VPC-accessible services configuration to default and dry-run security perimeters in stage 3-security, allowing deployments to restrict and test reachable APIs without impacting existing perimeters ([#571](https://github.com/google/stellar-engine/issues/571)).
* **3-security:** support access_policy reuse, discovery scope, and project_id_search_scope ([#567](https://github.com/google/stellar-engine/issues/567)) ([509067b](https://github.com/google/stellar-engine/commit/509067bd760020dc8f404ab65d661f4ea1f64fa6))
  * Adds options to reuse existing access policies and configure resource discovery and project search scopes in Stage 3 VPC Service Controls, enabling deployments in brownfield environments and folder-scoped enclaves ([#567](https://github.com/google/stellar-engine/issues/567)).
* **4-tenant-factory:** add decoupled multi-project tenant factory stage on modules/project-factory ([#605](https://github.com/google/stellar-engine/issues/605)) ([26fcce7](https://github.com/google/stellar-engine/commit/26fcce73783d7f1d14a9948d189a3be7493d92ea))
  * Adds a decoupled YAML-driven tenant factory stage built on `modules/project-factory` to allow deployments to provision and update multi-project tenants through self-contained YAML files without modifying Resource Manager stage configurations ([#605](https://github.com/google/stellar-engine/issues/605)).
* **4-tenant-factory:** add opt-in tenant baseline and platform-boundary IAM Deny guardrails ([#735](https://github.com/google/stellar-engine/issues/735)) ([f5ef0c5](https://github.com/google/stellar-engine/commit/f5ef0c5ae45848e3366ec2627be44e35fc6733c1))
  * Adds opt-in baseline and platform-boundary IAM Deny guardrails to the Stage 4 tenant factory in [#735](https://github.com/google/stellar-engine/issues/735), enabling deployments to enforce folder-level security restrictions across tenant workloads for KMS keys, service account impersonation, and platform boundaries.
* **4-tenant-factory:** add WIF impersonation, external_gate shell, Vertex skip_iam, delegated IAM, and tenant logging ([#723](https://github.com/google/stellar-engine/issues/723)) ([ab9b230](https://github.com/google/stellar-engine/commit/ab9b2300e47b52d7a5427a1123f20fe4f7370f73))
  * Adds opt-in operational and security enhancements to the tenant factory stage, introducing Workload Identity Federation impersonation, billing-decoupled project shells, delegated project IAM administration, and per-tenant logging to secure automation and support out-of-band billing linkage in [#723](https://github.com/google/stellar-engine/issues/723).
* **blueprints/bcap:** support candidate BGP IPs and reject vlan_id on partner attachments ([#569](https://github.com/google/stellar-engine/issues/569)) ([26f9de4](https://github.com/google/stellar-engine/commit/26f9de4fe4c7ecac35d9dd74028f16d502aebd61))
  * Adds candidate BGP IP support for Layer 2 Partner Interconnects and rejects VLAN IDs on Partner attachments in the BCAP blueprint, preventing invalid interconnect configurations at plan time in [#569](https://github.com/google/stellar-engine/issues/569).
* **blueprints/gitlab-runner:** add hardened private GitLab runner blueprint ([#608](https://github.com/google/stellar-engine/issues/608)) ([4963ce7](https://github.com/google/stellar-engine/commit/4963ce7d3d7a48e83e908d962d6feb6586282c93))
  * Adds a hardened private GitLab runner blueprint for FedRAMP High and DoD IL5 environments, allowing deployments to provision CMEK-encrypted Confidential VM build runners with Secret Manager registration and no external IP addresses in [#608](https://github.com/google/stellar-engine/issues/608) (fixing [#602](https://github.com/google/stellar-engine/issues/602)).
* **blueprints/ha-vpn-multicloud:** add CNSA multi-cloud HA VPN blueprint on modules/net-vpn-ha ([#595](https://github.com/google/stellar-engine/issues/595)) ([37e07dd](https://github.com/google/stellar-engine/commit/37e07dd57185da4bb8293e865daee06b194da8ef))
  * Adds a multi-cloud HA VPN blueprint for FedRAMP High and DoD IL5 deployments with CNSA-compliant IKEv2 encryption defaults and Secret Manager-backed pre-shared key retrieval to establish secure cross-boundary network connectivity ([#595](https://github.com/google/stellar-engine/issues/595)).
* **blueprints/image-factory:** add private Cloud Build golden image factory blueprint ([#606](https://github.com/google/stellar-engine/issues/606)) ([9ce2445](https://github.com/google/stellar-engine/commit/9ce24456411d2676a8be951ad268b9d9387270c4))
  * Adds a private Cloud Build golden image factory blueprint for FedRAMP High and DoD IL5 environments to automate hardened virtual machine builds in isolated VPC networks with CMEK encryption and ephemeral Confidential Compute builders ([#606](https://github.com/google/stellar-engine/issues/606)).
* **blueprints/syslog-collector:** add HA mTLS Fluent Bit syslog collector blueprint ([#607](https://github.com/google/stellar-engine/issues/607)) ([0a90ed5](https://github.com/google/stellar-engine/commit/0a90ed5f5834e834be21b36aa0c1492b5bb3a2d3))
  * Adds a high-availability RFC 5425 mTLS Fluent Bit syslog collector blueprint for FedRAMP High and DoD IL5 environments, allowing deployments to securely ingest appliance and network logs through internal passthrough load balancers into Cloud Logging ([#607](https://github.com/google/stellar-engine/issues/607)).
* **blueprints:** add multi-bastion and existing-VPC multi-region BCAP support ([#596](https://github.com/google/stellar-engine/issues/596)) ([fad47e2](https://github.com/google/stellar-engine/commit/fad47e253069eaaa8cfdbef766108edd787b6489))
  * Adds multi-bastion configurations, BCAP access mode, and observability IAM roles to the IL5 bastion blueprint, and expands the IL5 BCAP blueprint to support existing VPCs and multi-region topologies in [#596](https://github.com/google/stellar-engine/issues/596).
* **blueprints:** add opt-in egress controls, image imports, and flexible BCAP CIDRs ([#713](https://github.com/google/stellar-engine/issues/713)) ([7c3a376](https://github.com/google/stellar-engine/commit/7c3a3769fd95b836ceb04f52bfa210bebb0a998b))
  * Adds opt-in VPC egress firewall controls for GitLab runners, cross-project sharing and raw disk image imports for Image Factory, and flexible subnet CIDR blocks and BGP advertisement configurations for BCAP deployments ([#713](https://github.com/google/stellar-engine/issues/713)).
* **cli:** add read-only stellar audit Day-2 posture collector ([#766](https://github.com/google/stellar-engine/issues/766)) ([ebef913](https://github.com/google/stellar-engine/commit/ebef9130e7aea9d9052c496f984afb2ed9212b76))
  * Adds the read-only `stellar audit` CLI command to inspect Day-2 environment posture across Assured Workloads, organization policies, IAM deny rules, VPC Service Controls, and build triggers for post-deployment verification and drift detection ([#766](https://github.com/google/stellar-engine/issues/766)).
* **cli:** add REST transport, proxy CA support, and custom IAM role preflight ([#592](https://github.com/google/stellar-engine/issues/592)) ([14fa225](https://github.com/google/stellar-engine/commit/14fa225bbf84a141efc9b05200463ee8f1edd27a))
  * Adds REST transport configuration, corporate proxy and custom CA bundle support, and Stage 0 custom IAM role preflight validation to the CLI, enabling deployments through TLS-inspected proxies and catching unsupported IAM permissions before apply in [#592](https://github.com/google/stellar-engine/issues/592).
* **docs:** add opt-in org policy guardrail packs and Day-2 ATO operations guides ([#594](https://github.com/google/stellar-engine/issues/594)) ([6dd44f7](https://github.com/google/stellar-engine/commit/6dd44f7f207e854ae4daeadf32526ae4ccb5e68f))
  * Adds opt-in Organization Policy guardrail packs and Day-2 operations guides, allowing operators to drop vendor-verified managed and dry-run custom constraints directly into Stage 0 deployments without file collisions ([#594](https://github.com/google/stellar-engine/issues/594)).
* **org-policy-packs:** extend opt-in guardrail packs, fix iam_policy typo, and add policy lint suite ([#711](https://github.com/google/stellar-engine/issues/711)) ([b1fb8ab](https://github.com/google/stellar-engine/commit/b1fb8abd53e6b682f44720a59f9f1bd21a78d47f))
  * Extends opt-in organization policy guardrail packs with new custom constraints and policies for Vertex AI, AlloyDB, and tenant workload identity, enabling deployments to adopt stricter governance controls while adding policy lint tests and fixing Stage 0 syntax in [#711](https://github.com/google/stellar-engine/issues/711).
* **stages-aw:** add IL5 VPC-SC services, additive dry-run, and PSA egress controls ([#721](https://github.com/google/stellar-engine/issues/721)) ([36db384](https://github.com/google/stellar-engine/commit/36db384acd6a758e5abba8f6cc194f5908476aa9))
  * Adds six IL5 services to VPC Service Controls, additive dry-run testing, and opt-in Private Services Access perimeter controls across Assured Workloads stages, enabling deployments to safely evaluate candidate APIs and enforce perimeter security on PSA peerings in [#721](https://github.com/google/stellar-engine/issues/721).
* **stages-aw:** add opt-in IAM Deny guardrails to Stages 1, 2b, and 3 ([#696](https://github.com/google/stellar-engine/issues/696)) ([fc1e118](https://github.com/google/stellar-engine/commit/fc1e118060066e07f15145bdf52648f68f6c76c3))
  * Adds opt-in IAM Deny guardrails to Stages 1, 2b, and 3 in [#696](https://github.com/google/stellar-engine/issues/696), allowing deployments to protect tenant resources, firewall bootstrap buckets, and Access Context Manager policies without modifying existing infrastructure plans when disabled.
* **stages-aw:** parameterize Stage 0 env for multi-enclave single-organization topology ([#703](https://github.com/google/stellar-engine/issues/703)) ([f7076c3](https://github.com/google/stellar-engine/commit/f7076c3317904a85f75639a93c567e9ebd23e912))
  * Adds an environment variable to Stage 0 bootstrap and filters organization-level roles from Stage 1 folder IAM bindings, enabling multiple isolated enclaves to share a single Google Cloud organization without resource naming conflicts or invalid folder permissions in [#703](https://github.com/google/stellar-engine/issues/703).
* **stages-aw:** replace Cloud Source Repositories with Secure Source Manager ([#227](https://github.com/google/stellar-engine/issues/227)) ([a1eaefd](https://github.com/google/stellar-engine/commit/a1eaefd035ce9184324b4533d33f94b8a268eb2a))
  * Replaces deprecated Cloud Source Repositories with Secure Source Manager across FAST Assured Workloads stages 0 and 1, requiring existing deployments using Cloud Source Repositories to migrate their repository configurations to Secure Source Manager, GitHub, or GitLab before applying updates ([#227](https://github.com/google/stellar-engine/issues/227)).
* **tools:** add Terraform plan service allowlist gate ([#715](https://github.com/google/stellar-engine/issues/715)) ([47d358a](https://github.com/google/stellar-engine/commit/47d358aea06f1921275cd0c878b95c407af90320))
  * Adds a Terraform plan service allowlist validation tool to check planned Google Cloud API enablements before applying changes, preventing Assured Workloads service usage policy violations during deployment ([#715](https://github.com/google/stellar-engine/issues/715)).


### Bug Fixes

* **0-bootstrap:** add default = null and validation to kms_protection_level ([#515](https://github.com/google/stellar-engine/issues/515)) ([#623](https://github.com/google/stellar-engine/issues/623)) ([b9157d2](https://github.com/google/stellar-engine/commit/b9157d2345ef3ec061f1172290e45b1a0c6365bf))
  * Adds a null default and input validation to the kms_protection_level variable in the bootstrap stage, allowing deployments to leave it unset and automatically apply regime-aware Cloud KMS protection level defaults ([#515](https://github.com/google/stellar-engine/issues/515), [#623](https://github.com/google/stellar-engine/issues/623)).
* **0-bootstrap:** exclude AW-managed org policies on folder-scoped root config ([#565](https://github.com/google/stellar-engine/issues/565)) ([18cd457](https://github.com/google/stellar-engine/commit/18cd45738121334cdcd72c9d756f852304451ca1))
  * Excludes Assured Workloads baseline organization policies from folder-scoped bootstrap root configurations to prevent overwriting enclave folder constraints ([#565](https://github.com/google/stellar-engine/issues/565)).
* **0-bootstrap:** fix WIF provider merge, custom jwks_json, and fail-closed branch binding ([#568](https://github.com/google/stellar-engine/issues/568)) ([c0d458f](https://github.com/google/stellar-engine/commit/c0d458fe843e7802e2e332d90a0ccef6b2465edb))
  * Fixes Workload Identity Federation and workforce identity pool configurations in stage 0 bootstrap to support custom OIDC settings, prevent Google Cloud display name limit errors, and enforce fail-closed branch bindings for CI/CD service accounts ([#568](https://github.com/google/stellar-engine/issues/568)).
* **0-bootstrap:** grant roles/resourcemanager.tagUser to Stage 0 deployers ([#799](https://github.com/google/stellar-engine/issues/799)) ([9fc75ac](https://github.com/google/stellar-engine/commit/9fc75ac7903e7ba2fe62aad412edd69ca9e476a7))
  * Grants the Tag User role to Stage 0 bootstrap identities and adds dependencies to tag bindings, preventing permission-denied errors during deployments that have IAM deny guardrails enabled ([#799](https://github.com/google/stellar-engine/issues/799)).
* **0-bootstrap:** load Assured Workloads managed org policies per regime ([#800](https://github.com/google/stellar-engine/issues/800)) ([c79210d](https://github.com/google/stellar-engine/commit/c79210d8f9099664566dcd02282feff4e4ccd5d2))
  * Loads Assured Workloads managed organization policies per compliance regime in Stage 0 bootstrap, preventing resource collision errors on folder-scoped deployments and enforcing missing built-in policy constraints across non-IL5 regimes ([#800](https://github.com/google/stellar-engine/issues/800)).
* **0-bootstrap:** omit bigquerydatatransfer API from IL4 and IL5 billing export ([#566](https://github.com/google/stellar-engine/issues/566)) ([bf112b6](https://github.com/google/stellar-engine/commit/bf112b63ed26e89fd5f837bc09cee757b356e5f9))
  * Omits the BigQuery Data Transfer API from Stage 0 billing export projects in IL4 and IL5 Assured Workloads regimes to minimize API surface and avoid connector compliance restrictions without impacting standard cost exports or existing deployments ([#566](https://github.com/google/stellar-engine/issues/566)).
* **0-bootstrap:** retire allow_bq.sh, close KMS rotation CEL bypass, and align WIF doc ([#705](https://github.com/google/stellar-engine/issues/705)) ([beea4eb](https://github.com/google/stellar-engine/commit/beea4eb7dd21d60b0e3d9b35603e643f1998caa4))
  * Removes out-of-band BigQuery policy mutations from deployment scripts and enforces rotation periods on newly created symmetric Cloud KMS keys in [#705](https://github.com/google/stellar-engine/issues/705).
* **0-bootstrap:** skip org-only workspace-audit-logs sink in folder logging mode ([#743](https://github.com/google/stellar-engine/issues/743)) ([6afa26f](https://github.com/google/stellar-engine/commit/6afa26f7d70f6a11d1e504e7f73f16d070ed66bd))
  * Skips creating unused Google Workspace audit log sinks and Cloud Logging buckets in bootstrap enclaves when folder-level logging mode is enabled in [#743](https://github.com/google/stellar-engine/issues/743).
* **0-bootstrap:** support Bash 3.2 and folder-mode org-policy imports ([#519](https://github.com/google/stellar-engine/issues/519)) ([#649](https://github.com/google/stellar-engine/issues/649)) ([9bd5354](https://github.com/google/stellar-engine/commit/9bd5354e1753a0bc0d1b860b2e4d24b368696bdb))
  * Updates the bootstrap import script to support Bash 3.2 and folder-level organization policies, allowing macOS environments and folder-scoped Assured Workloads deployments to reliably import existing policy resources without failure in [#649](https://github.com/google/stellar-engine/issues/649).
* **1-resman:** align README examples, security output doc, and optional envs_folders.admin ([#523](https://github.com/google/stellar-engine/issues/523)) ([#627](https://github.com/google/stellar-engine/issues/627)) ([7ab2e77](https://github.com/google/stellar-engine/commit/7ab2e7777259450117cb59db78e39e4353405344))
  * Updates Assured Workloads variable definitions across Stage 1 and downstream stages to make the envs_folders admin attribute optional, preventing cross-stage type mismatches when omitted while aligning Stage 1 tenant and team folder documentation in [#627](https://github.com/google/stellar-engine/issues/627).
* **2-networking-b-il5-ngfw:** align secret version data and subnet secondary_ip_ranges with v60 modules ([#558](https://github.com/google/stellar-engine/issues/558)) ([3f2d93a](https://github.com/google/stellar-engine/commit/3f2d93a474e198b8156f2ee12fabcead4724ea2a))
  * Updates Stage 2b IL5 NGFW secret version configurations and subnet secondary IP range variable definitions to align with Cloud Foundation Fabric v60 modules so Terraform plans succeed without manual HCL workarounds, resolving [#512](https://github.com/google/stellar-engine/issues/512) and [#513](https://github.com/google/stellar-engine/issues/513) in [#558](https://github.com/google/stellar-engine/issues/558).
* **2-networking-b-il5-ngfw:** honor kms_protection_level, support all envs in psa_ranges, and update README ([#650](https://github.com/google/stellar-engine/issues/650)) ([b5a0fea](https://github.com/google/stellar-engine/commit/b5a0fea3191ec8951b3a14b05d217a05fa958fa0))
  * Updates the Stage 2 IL5 NGFW networking stage to honor `var.kms_protection_level` and support all environment keys in `var.psa_ranges`, requiring existing deployments using software KMS keys to explicitly pin `HSM` to avoid destructive CryptoKey recreation failures ([#650](https://github.com/google/stellar-engine/issues/650)).
* **2-networking-b-il5-ngfw:** remove legacy GlobalProtect crypto profile from PAN-OS bootstrap ([#591](https://github.com/google/stellar-engine/issues/591)) ([0821e5e](https://github.com/google/stellar-engine/commit/0821e5ed6fce646a329064c5fc0e7b51bb6b2549))
  * Removes the unused default GlobalProtect crypto profile from the Stage 2b PAN-OS bootstrap XML template to eliminate legacy CBC and SHA-1 algorithms in DoD IL4 and IL5 NGFW deployments ([#591](https://github.com/google/stellar-engine/issues/591)).
* **3-security:** avoid post-delete projectDeleter role revocation failure ([#520](https://github.com/google/stellar-engine/issues/520)) ([#626](https://github.com/google/stellar-engine/issues/626)) ([a565490](https://github.com/google/stellar-engine/commit/a565490f71c697d0208101442778d97a344d3a42))
  * Prevents project teardown failures in stage 3-security by skipping Project Deleter role revocation after project deletion succeeds in [#626](https://github.com/google/stellar-engine/issues/626).
* **3-security:** inherit Stage 0 kms_protection_level in terraform.tfvars.sample ([#517](https://github.com/google/stellar-engine/issues/517)) ([#624](https://github.com/google/stellar-engine/issues/624)) ([f4edc22](https://github.com/google/stellar-engine/commit/f4edc22723646eb82e10017190d08a174a2fd7d3))
  * Updates the Stage 3 sample variable definitions to omit explicit key version templates by default, allowing Cloud KMS keys to inherit the protection level configured in Stage 0 and avoiding unintended HSM key creation on FedRAMP Moderate deployments ([#517](https://github.com/google/stellar-engine/issues/517), [#624](https://github.com/google/stellar-engine/issues/624)).
* **blueprints/access-context-manager:** fix optional device_policy, legacy vars, and sample config ([#638](https://github.com/google/stellar-engine/issues/638)) ([fe9ccc1](https://github.com/google/stellar-engine/commit/fe9ccc12996b964c248218b5313e2508621256e9))
  * Updates the FedRAMP High Access Context Manager blueprint to make condition device policies optional, default unused legacy variables to null, and correct sample configurations so deployments no longer require unnecessary inputs ([#638](https://github.com/google/stellar-engine/issues/638)).
* **blueprints/beyondcorp:** enable compute API, remove unused tls provider, and fix README/sample ([#639](https://github.com/google/stellar-engine/issues/639)) ([e64a6e6](https://github.com/google/stellar-engine/commit/e64a6e64c732e69bcec35db283ff1983ad194f9e))
  * Enables the Compute Engine API in the BeyondCorp module to prevent provisioning failures on IAP backend services, removes the unused TLS provider, and fixes blueprint configuration samples in [#639](https://github.com/google/stellar-engine/issues/639).
* **blueprints/cloud-armor:** prevent catch-all throttling from shadowing WAF and default deny rules ([#609](https://github.com/google/stellar-engine/issues/609)) ([dc2ba62](https://github.com/google/stellar-engine/commit/dc2ba62c13c480c5ba15ba47d2e13ef9e7056a8b))
  * Updates the FedRAMP High Cloud Armor blueprint to index rule priorities per policy and prevent catch-all rule shadowing, which recreates security policy rules upon apply and enforces default deny rules against traffic outside authorized client CIDR ranges ([#609](https://github.com/google/stellar-engine/issues/609)).
* **blueprints/cloud-functions:** migrate to cloud-function-v2 and wire CMEK service agents ([#675](https://github.com/google/stellar-engine/issues/675)) ([73f90e4](https://github.com/google/stellar-engine/commit/73f90e4e55a2ab582214a88c5bacd76a7719526d))
  * Migrates the FedRAMP High Cloud Functions blueprint to the native Cloud Functions v2 module with managed CMEK service agent identities, removing the gcloud CLI workaround and requiring Terraform state migration for existing KMS IAM members ([#675](https://github.com/google/stellar-engine/issues/675)).
* **blueprints/cloud-ids:** fix project targeting, Stage 2 PSA default, and multi-subnet mirroring ([#631](https://github.com/google/stellar-engine/issues/631)) ([5504d1f](https://github.com/google/stellar-engine/commit/5504d1fa8e4f62d9ec20923001a86503e7ac211e))
  * Updates the FedRAMP High Cloud IDS blueprint and intrusion detection system module to resolve network project targeting, normalize subnet self-links for packet mirroring, and default `create_service_networking_connection` to false to prevent Private Services Access peering collisions in [#631](https://github.com/google/stellar-engine/issues/631).
* **blueprints/cloud-scheduler-job:** guard null payload and retry config and grant scheduler IAM ([#641](https://github.com/google/stellar-engine/issues/641)) ([819c463](https://github.com/google/stellar-engine/commit/819c463d91a8b765594471553cdbac0758b6b4f2))
  * Fixes deployment failures in the FedRAMP High Cloud Scheduler job blueprint by properly handling null payload and retry configurations, and automatically provisions required Pub/Sub publisher IAM permissions for the Cloud Scheduler service agent in [#641](https://github.com/google/stellar-engine/issues/641).
* **blueprints/cloud-translation:** parameterize region and add CMEK service-agent grants ([#617](https://github.com/google/stellar-engine/issues/617)) ([9c21a47](https://github.com/google/stellar-engine/commit/9c21a47c332bb188666ea67be05dbd9e24e4a7c8))
  * Updates the FedRAMP High Cloud Translation blueprint to parameterize the Workflows execution location and add optional regional CMEK encryption with automated service-agent KMS grants, enabling deployments across supported regions with customer-managed encryption keys in [#617](https://github.com/google/stellar-engine/issues/617).
* **blueprints/cnap:** add missing sqli-v33-stable Cloud Armor rule ([#620](https://github.com/google/stellar-engine/issues/620)) ([4f5258f](https://github.com/google/stellar-engine/commit/4f5258f0c7cc14e575f0cd361b044b3f03b814a1))
  * Adds the missing SQL injection Cloud Armor WAF rule with explicit rule priorities to the FedRAMP High CNAP blueprint, ensuring SQLi protection without triggering rule replacement conflicts during Terraform deployments ([#620](https://github.com/google/stellar-engine/issues/620)).
* **blueprints/cnap:** replace plural access levels and align ALB, KMS, and Stage 2 defaults ([#647](https://github.com/google/stellar-engine/issues/647)) ([8a608e7](https://github.com/google/stellar-engine/commit/8a608e732d6a34a1bd58d443119aef0b0195f991))
  * Updates the FedRAMP High CNAP blueprint to use additive Access Context Manager access levels, enforce Cloud Run customer-managed encryption keys, and align load balancer and Shared VPC defaults with Stage 2 networking to prevent policy overwrites and deployment errors in [#647](https://github.com/google/stellar-engine/issues/647).
* **blueprints/datastore:** migrate from cloud-datastore module to modules/firestore ([#644](https://github.com/google/stellar-engine/issues/644)) ([cf5968c](https://github.com/google/stellar-engine/commit/cf5968cbeb6ca4ca508ef71eb274d240fcb49dbd))
  * Migrates the FedRAMP High Datastore blueprint from the external cloud-datastore module to the local Firestore module in Datastore mode, requiring existing deployments to manually import database and composite index state into Terraform-managed Firestore resources ([#644](https://github.com/google/stellar-engine/issues/644)).
* **blueprints/document-ai:** split processor and regional CMEK keys and wire service-agent grants ([#618](https://github.com/google/stellar-engine/issues/618)) ([72901b7](https://github.com/google/stellar-engine/commit/72901b73e17247f4799ff6647e481c25c635dd73))
  * Replaces the single CMEK key variable in the FedRAMP High Document AI blueprint with dedicated processor and regional key inputs and automates service-agent IAM grants, requiring deployments to update their configuration files with both key names in [#618](https://github.com/google/stellar-engine/issues/618).
* **blueprints/gitlab:** parameterize Stage 2 proxy and GKE authorized CIDRs ([#648](https://github.com/google/stellar-engine/issues/648)) ([174a936](https://github.com/google/stellar-engine/commit/174a936e8d545e77766627a1b46b6899d8548f7d))
  * Replaces hardcoded proxy and GKE authorized CIDRs with required input variables in the FedRAMP High GitLab blueprint, requiring deployments to explicitly configure `proxy_subnetwork_cidrs` and `gke_authorized_ranges` ([#648](https://github.com/google/stellar-engine/issues/648)).
* **blueprints/gitlab:** serve GitLab over HTTPS at application load balancer ([#622](https://github.com/google/stellar-engine/issues/622)) ([cabece9](https://github.com/google/stellar-engine/commit/cabece91291b9ab52609e53f6ba775ece36cad0d))
  * Configures the FedRAMP High GitLab application load balancer to terminate traffic over HTTPS with TLS 1.2+, requiring deployments to specify an https:// prefix for var.gitlab_uri in [#622](https://github.com/google/stellar-engine/issues/622).
* **blueprints/network-connectivity-center:** wire auto_accept_projects and document Stage 2 NCC hub ([#632](https://github.com/google/stellar-engine/issues/632)) ([f5f5b2f](https://github.com/google/stellar-engine/commit/f5f5b2fee394698ce34e119ecc014a7af3ca1fa7))
  * Configures automatic project acceptance for Network Connectivity Center hub groups in the FedRAMP High blueprint to enable cross-project spoke attachment and clarifies Stage 2 hub coexistence guidance ([#632](https://github.com/google/stellar-engine/issues/632)).
* **blueprints/secret-manager:** make core_project_id optional and wait for service agent ([#679](https://github.com/google/stellar-engine/issues/679)) ([06893c0](https://github.com/google/stellar-engine/commit/06893c076aa1060260171ab0da8655e162f02bb9))
  * Updates the FedRAMP High Secret Manager blueprint to make core_project_id optional and add a 60-second service agent propagation delay before granting KMS permissions, preventing deployment failures from IAM race conditions in [#679](https://github.com/google/stellar-engine/issues/679).
* **blueprints/shielded-vm-project:** default SEV machine type and add CMEK dependency ([#635](https://github.com/google/stellar-engine/issues/635)) ([a34f03e](https://github.com/google/stellar-engine/commit/a34f03e1ff8600f3363766c7a69f8aec11c7df8a))
  * Updates the IL5 shielded VM blueprint to default the machine type to n2d-standard-2 and enforce a CMEK IAM dependency, allowing Confidential Compute SEV to deploy with default inputs and preventing disk creation permission errors in [#635](https://github.com/google/stellar-engine/issues/635).
* **blueprints/syslog-collector:** disable unhealthy TCP persistence and add RFC 3164 parser option ([#707](https://github.com/google/stellar-engine/issues/707)) ([07fd909](https://github.com/google/stellar-engine/commit/07fd909e405590cdc17bcc1ed053631494ea9a34))
  * Updates the syslog collector blueprint to drop TCP connections on unhealthy backends immediately and add an optional RFC 3164 syslog parser, ensuring faster failover to healthy collector instances and expanding device format compatibility ([#706](https://github.com/google/stellar-engine/issues/706), [#707](https://github.com/google/stellar-engine/issues/707)).
* **blueprints/third-party-gitlab:** default GCS bucket location to region and wire data_disk.type ([#642](https://github.com/google/stellar-engine/issues/642)) ([29e378e](https://github.com/google/stellar-engine/commit/29e378e6bcdff181314fe5174c914ea14735a3fd))
  * Defaults GitLab blueprint Cloud Storage bucket locations to the deployment region and wires instance data disk settings, replacing existing buckets that omitted an explicit location unless pinned to EU ([#642](https://github.com/google/stellar-engine/issues/642)).
* **blueprints/third-party-gitlab:** migrate shared VPC config for CFF v60 modules/project ([#665](https://github.com/google/stellar-engine/issues/665)) ([77ff3c0](https://github.com/google/stellar-engine/commit/77ff3c011b4348d4df2c3820593f514fb1fe98da))
  * Updates the GitLab blueprint Shared VPC configuration for Cloud Foundation Fabric v60 compatibility, causing subsequent deployments to provision missing Compute Network User permissions for project service agents in the host project ([#665](https://github.com/google/stellar-engine/issues/665)).
* **blueprints/vertex-mlops:** align with CFF v60, support pre-attached Shared VPC, and fix container image ([#640](https://github.com/google/stellar-engine/issues/640)) ([3cc1cf5](https://github.com/google/stellar-engine/commit/3cc1cf5f97a366d51001f40651c084145e3fb1d0))
  * Updates the FedRAMP High Vertex AI MLOps blueprint to Cloud Foundation Fabric v60, supporting pre-attached Shared VPC service projects, preserving existing IAM bindings on reused projects, and updating the Workbench container image to Artifact Registry in [#640](https://github.com/google/stellar-engine/issues/640).
* **blueprints/vertex-mlops:** skip lazy Vertex AI JIT service agents in project IAM ([#737](https://github.com/google/stellar-engine/issues/737)) ([b139aab](https://github.com/google/stellar-engine/commit/b139aab11c6e28b4d8b7cfefa1b8a19cda0eca5e))
  * Updates the FedRAMP High Vertex MLOps blueprint to skip lazy Vertex AI just-in-time service agents from default project IAM bindings by default in [#737](https://github.com/google/stellar-engine/issues/737), preventing deployment failures from uncreated identities while preserving primary service agent and CMEK roles.
* **blueprints/vpc-peering-project:** pass object-typed secondary_ip_ranges to net-vpc ([#585](https://github.com/google/stellar-engine/issues/585)) ([9f9f168](https://github.com/google/stellar-engine/commit/9f9f168ebf1edd366edc5570b280492805e0b444))
  * Fixes Terraform plan failures in the VPC peering project blueprint by passing object-typed secondary IP ranges to the underlying VPC network module ([#585](https://github.com/google/stellar-engine/issues/585)).
* **blueprints:** align remaining legacy tfvars samples with Stage 2 spoke naming ([#656](https://github.com/google/stellar-engine/issues/656)) ([ddb6f44](https://github.com/google/stellar-engine/commit/ddb6f4488085d0b223e2142096fb25bbb0da7f9a))
  * Updates placeholder network host project, spoke VPC, and subnetwork values across FedRAMP High and DoD IL5 blueprint sample variable files to match Stage 2 networking conventions for new deployments ([#656](https://github.com/google/stellar-engine/issues/656)).
* **blueprints:** fix datafusion service_endpoint, PSC config, and cloud-spanner docs ([#676](https://github.com/google/stellar-engine/issues/676)) ([14b0f19](https://github.com/google/stellar-engine/commit/14b0f19f1c5325c8bd3223a81a00c28045826f94))
  * Fixes the FedRAMP High Data Fusion blueprint by correcting the service endpoint output, adding Private Service Connect and Shared VPC networking support, ensuring Cloud Storage API activation before service account resolution, and updating deployment documentation for Data Fusion and Cloud Spanner in [#676](https://github.com/google/stellar-engine/issues/676).
* **blueprints:** gate IL5 container scanning and fix runner shutdown-details endpoint ([#773](https://github.com/google/stellar-engine/issues/773)) ([a672f79](https://github.com/google/stellar-engine/commit/a672f79daa87ab09e61b8dbce048e3c7da1b1c98))
  * Gates container scanning behind an opt-in variable in DoD IL5 and FedRAMP High registry blueprints to prevent service allowlist violations, and updates the GitLab Runner shutdown watcher to reliably drain terminating VMs in [#773](https://github.com/google/stellar-engine/issues/773).
* **blueprints:** wire CMEK service-agent identities, propagation waits, and sample configs ([#677](https://github.com/google/stellar-engine/issues/677)) ([45536bc](https://github.com/google/stellar-engine/commit/45536bcdfc03226acd9b945ea69f4e18e029e922))
  * Wires CMEK service-agent identities, IAM propagation delays, and explicit resource dependencies across FedRAMP High blueprints to prevent permission race conditions during deployment in [#677](https://github.com/google/stellar-engine/issues/677).
* **ci:** enforce blocking shellcheck across repository shell scripts ([#754](https://github.com/google/stellar-engine/issues/754)) ([6b8d2f0](https://github.com/google/stellar-engine/commit/6b8d2f036b1bf0ef57347ca87c3018861569366f))
  * Enforces blocking ShellCheck validation in CI and corrects lint findings across repository deployment and teardown scripts to prevent runtime execution errors during deployments in [#754](https://github.com/google/stellar-engine/issues/754).
* **ci:** parallelize offline Terraform tests and raise Repository Tests timeout ([#740](https://github.com/google/stellar-engine/issues/740)) ([fc07572](https://github.com/google/stellar-engine/commit/fc07572dd42134bb048e1b15b01420c022d42b30))
  * Parallelizes offline Terraform test execution and increases the repository test workflow timeout to 30 minutes, preventing CI validation timeouts during deployment pipeline checks in [#740](https://github.com/google/stellar-engine/issues/740).
* **cli:** honor CLOUDSDK_CORE_CUSTOM_CA_CERTS_FILE and handle ADC CloudError in preflight ([#700](https://github.com/google/stellar-engine/issues/700)) ([da80045](https://github.com/google/stellar-engine/commit/da80045e7c4ec12d9a285124df95ba9a060ea1a0))
  * Honors `CLOUDSDK_CORE_CUSTOM_CA_CERTS_FILE` in CLI network configuration detection and catches Application Default Credentials cloud errors during preflight checks, enabling deployments behind enterprise proxies to validate custom CA bundles without requiring `gcloud` ([#700](https://github.com/google/stellar-engine/issues/700)).
* **gem4gov-cli:** disable Private Knowledge Graph for FedRAMP High, IL4, and IL5 ([#619](https://github.com/google/stellar-engine/issues/619)) ([770f2ef](https://github.com/google/stellar-engine/commit/770f2ef2095acfa6525aacc22f44ae2064e59c4e))
  * Disables Private Knowledge Graph and Cloud Knowledge Graph in the gem4gov CLI during Gemini Enterprise engine creation and updates to ensure compliance in FedRAMP High, DoD IL4, and DoD IL5 deployments ([#619](https://github.com/google/stellar-engine/issues/619)).
* **gem4gov-cli:** resolve project number when assigning bare license config IDs ([#646](https://github.com/google/stellar-engine/issues/646)) ([941cc34](https://github.com/google/stellar-engine/commit/941cc3485c402bff70615a8444995ec6ba44f742))
  * Resolves GCP project numbers automatically when expanding bare license configuration IDs in the `gem4gov` CLI to prevent user license assignment failures and ensure reliable provisioning ([#646](https://github.com/google/stellar-engine/issues/646)).
* **gem4gov-cli:** tighten defaults, KMS check, BQ schema patch, and packaging ([#652](https://github.com/google/stellar-engine/issues/652)) ([4e8e4f0](https://github.com/google/stellar-engine/commit/4e8e4f07ed22a2608fa190e5e6a06c28f07309bb))
  * Updates `gem4gov-cli` to disable agent sharing by default, enforce strict US KMS key paths, and wait for BigQuery schema updates to complete before document imports, preventing deployment race conditions and hardening compliance in [#652](https://github.com/google/stellar-engine/issues/652).
* **gemini-enterprise:** enforce Cloud Armor WAF blocking and remove US geo-allow bypass ([#673](https://github.com/google/stellar-engine/issues/673)) ([be85180](https://github.com/google/stellar-engine/commit/be85180fe687f106563971e8f2b7e49e4ad92cf5))
  * Enforces Cloud Armor preconfigured WAF rules and request-body limits by default while disabling the US geo-allow bypass when IP allowlists are configured in Gemini Enterprise stage 0, causing non-allowlisted traffic and WAF signature violations to be blocked with 403 responses ([#673](https://github.com/google/stellar-engine/issues/673)).
* **gemini-enterprise:** fix deploy.sh ACM, Shared VPC, compliance, and analytics app ([#664](https://github.com/google/stellar-engine/issues/664)) ([d914471](https://github.com/google/stellar-engine/commit/d9144718952603c21f046c5fb8883d9e0c2705ea))
  * Updates the Gemini Enterprise deployment script and analytics application to prefix Access Context Manager access levels with deployment identifiers, resolve Shared VPC network paths, improve regional encryption key discovery, and prevent dashboard error caching in [#664](https://github.com/google/stellar-engine/issues/664).
* **gemini-enterprise:** fix Stage 0/1 ACM, analytics CMEK, buckets, and null guards ([#674](https://github.com/google/stellar-engine/issues/674)) ([131a350](https://github.com/google/stellar-engine/commit/131a3509ca956d8a5cda9c82a7c86bdee1282deb))
  * Updates Gemini Enterprise Stage 0 and Stage 1 Terraform configurations by prefixing Access Context Manager levels, configuring analytics CMEK controls, and making bucket deletion rules opt-in to improve security and prevent accidental data loss during deployment in [#674](https://github.com/google/stellar-engine/issues/674).
* **gemini-enterprise:** harden deploy.sh input handling and curl auth ([#621](https://github.com/google/stellar-engine/issues/621)) ([60b3fda](https://github.com/google/stellar-engine/commit/60b3fda7186200141cfb72e7add6f6eba736f730))
  * Hardens input validation, template escaping, and credential handling in the Gemini Enterprise deployment script to prevent OAuth token exposure in process tables and mitigate injection risks during deployment ([#621](https://github.com/google/stellar-engine/issues/621)).
* **gke:** restore private control plane default and drop ignored node metadata ([#663](https://github.com/google/stellar-engine/issues/663)) ([ecad743](https://github.com/google/stellar-engine/commit/ecad743de971977b36de629321d26877d2467a1b))
  * Restores the default private control plane endpoint setting in the standard SE GKE cluster module and removes ignored node metadata from the IL5 GKE blueprint in [#663](https://github.com/google/stellar-engine/issues/663), ensuring deployments that configure IP access without an explicit override disable public endpoint access by default.
* **il5/artifact-registry:** require non-empty vpc_network_name ([#636](https://github.com/google/stellar-engine/issues/636)) ([575a3d2](https://github.com/google/stellar-engine/commit/575a3d2dfdc021048319020553026b1547ec25ca))
  * Updates the IL5 Artifact Registry blueprint to require a non-empty `vpc_network_name` input by removing its empty default value, requiring configurations that previously omitted this variable to explicitly define the Shared VPC network name to avoid plan-time validation failures ([#636](https://github.com/google/stellar-engine/issues/636)).
* **il5/bigquery:** enable BigQuery API, fix tables schema, and align READMEs ([#680](https://github.com/google/stellar-engine/issues/680)) ([2a39e0f](https://github.com/google/stellar-engine/commit/2a39e0f50d8105f4a49a6735c4bce96de8b410be))
  * Enables the BigQuery API prior to service account data lookups and corrects the tables variable schema in the IL5 BigQuery project blueprint to avoid deployment failures in [#680](https://github.com/google/stellar-engine/issues/680).
* **il5/gcs-project:** wire autoclass and use GCS service agent data source ([#678](https://github.com/google/stellar-engine/issues/678)) ([8fc9f0b](https://github.com/google/stellar-engine/commit/8fc9f0baab0b2027f4869216216afa99c6b4f947))
  * Wires the Autoclass setting to the Cloud Storage module and materializes the storage service agent before granting CMEK permissions in `blueprints/il5/gcs-project`, enabling Autoclass by default on standard storage deployments while preventing destructive KMS IAM replacements ([#678](https://github.com/google/stellar-engine/issues/678)).
* **il5/gke-hardened:** align KMS key default, API setup, bastion config, and docs ([#633](https://github.com/google/stellar-engine/issues/633)) ([52c9864](https://github.com/google/stellar-engine/commit/52c98646fb3a5a69b1160d8a67ea00c6fd0c544a))
  * Updates the IL5 hardened GKE blueprint by enabling required APIs and service agent KMS access, enforcing a default KMS key name, and transitioning the bastion VM to dynamic zoning and the cos-stable image, which replaces the bastion boot disk on existing deployments ([#633](https://github.com/google/stellar-engine/issues/633)).
* **il5:** default bastion access_mode to bcap and document IL5 AW operations scope ([#719](https://github.com/google/stellar-engine/issues/719)) ([390c2a4](https://github.com/google/stellar-engine/commit/390c2a46c5fda3e67257f3d9236fbaf8e2db033d))
  * Defaults the IL5 bastion blueprint access mode to BCAP rather than IAP to align with DoD IL5 boundaries, requiring existing FedRAMP deployments that rely on IAP TCP forwarding to explicitly set access_mode to iap ([#719](https://github.com/google/stellar-engine/issues/719)).
* **modules/cis-log:** add Terraform and google provider constraints in versions.tf ([#658](https://github.com/google/stellar-engine/issues/658)) ([1094007](https://github.com/google/stellar-engine/commit/10940077c20777c369f847d2e21da7a5763bf7a9))
  * Adds Terraform and Google provider version constraints to the CIS log alert and metric modules to enforce compatible baseline versions during deployments in [#658](https://github.com/google/stellar-engine/issues/658).
* **modules/private-service-connect:** migrate cloud-dns dependency to modules/dns for google v8 ([#653](https://github.com/google/stellar-engine/issues/653)) ([fbff678](https://github.com/google/stellar-engine/commit/fbff678b680b6b4690d8a2df2bf3a166b4ffd23e))
  * Migrates the Private Service Connect module to use the local DNS module and Google provider 8.x, which requires upgrading to Terraform 1.12.2 or later and running manual state migrations for existing Cloud DNS resources in [#653](https://github.com/google/stellar-engine/issues/653).
* **scripts:** discover spoke envs in restore.sh and expand AW regions in destroy.sh ([#777](https://github.com/google/stellar-engine/issues/777)) ([0b3f69e](https://github.com/google/stellar-engine/commit/0b3f69ef0b847153e94a1aaddd28918c42dddacc))
  * Updates the restore and destroy automation scripts to dynamically discover configured spoke environments and strictly scope Assured Workloads cleanup to the target enclave, preventing accidental deletion of unrelated organization resources in [#777](https://github.com/google/stellar-engine/issues/777).
* **scripts:** initialize SCRIPT_DIR and source helpers in restore.sh ([#628](https://github.com/google/stellar-engine/issues/628)) ([f912a38](https://github.com/google/stellar-engine/commit/f912a38cf1411829550d8306a67add1ee2e1f1c9))
  * Updates `scripts/restore.sh` to properly initialize directory paths, source helper configurations, and validate operator inputs, preventing disaster recovery commands from executing against incorrect directories or invalid options in [#628](https://github.com/google/stellar-engine/issues/628).
* **stages-aw:** add stage versions.tf, use gcloud storage cp, and bump sourcerepo TF_VERSION ([#662](https://github.com/google/stellar-engine/issues/662)) ([04f8934](https://github.com/google/stellar-engine/commit/04f893489d0374adad93f4b4f29f3bf2632c6290))
  * Adds explicit Terraform and provider version constraints across Assured Workloads stages and updates workflow templates to use GA gcloud storage commands and Terraform 1.13.3 in [#662](https://github.com/google/stellar-engine/issues/662), preventing provider mismatch errors and eliminating pipeline dependencies on alpha gcloud components.
* **stages-aw:** consolidate Stage 2 NGFW hardening, MIG policy, metadata markers, and portability fixes ([#781](https://github.com/google/stellar-engine/issues/781)) ([64ab25b](https://github.com/google/stellar-engine/commit/64ab25bb87ee737c86acc6e70f150e1ad0a7ebdc))
  * Updates Stage 2 FedRAMP and IL5 networking to add configurable NGFW MIG update policies, stabilize bastion zone selection against transient outages, support case-insensitive environment names, and default PSC Service Directory regions to provide more reliable and predictable deployments in [#781](https://github.com/google/stellar-engine/issues/781).
* **stages-aw:** derive Stage 3/4 regions from regions.primary and fix Stage 4 depends_on ([#779](https://github.com/google/stellar-engine/issues/779)) ([3342aa1](https://github.com/google/stellar-engine/commit/3342aa14a990a85bc98810022408e7cf92d7c143))
  * Derives Stage 3 KMS keyring locations and Stage 4 storage defaults from primary regions and fixes Stage 4 resource dependency ordering, requiring existing deployments omitting locations to pin them to avoid resource replacement while preventing apply-time race conditions ([#779](https://github.com/google/stellar-engine/issues/779)).
* **stages-aw:** enforce 7-char prefix and fix Stage 3 README ([#669](https://github.com/google/stellar-engine/issues/669)) ([c603ffb](https://github.com/google/stellar-engine/commit/c603ffb214cac652f3b91de96bf4ddd791a21e2b))
  * Restricts the Stage 3 security module prefix to a maximum of seven characters to align with naming conventions across deployments and clarifies key management and delayed-billing documentation ([#669](https://github.com/google/stellar-engine/issues/669)).
* **stages-aw:** enforce 7-char prefix and fix tfdoc source typo in Stage 2 ([#655](https://github.com/google/stellar-engine/issues/655)) ([4372478](https://github.com/google/stellar-engine/commit/4372478e57eda2dfa0014dafe836f8e62515be91))
  * Enforces a maximum of seven characters for Stage 2 networking resource prefixes, causing deployments with longer prefixes to fail validation to maintain consistent naming conventions across stages ([#655](https://github.com/google/stellar-engine/issues/655)).
* **stages-aw:** export and disable tenant-core service accounts ([#667](https://github.com/google/stellar-engine/issues/667)) ([6d452bf](https://github.com/google/stellar-engine/commit/6d452bfab8e5ef1c69af0b55d810569cc1be852d))
  * Exports Stage 1 core tenant service accounts into resource management outputs and configures security lockdown scripts to disable and validate them by default, ensuring core tenant accounts are automatically locked down across deployments ([#667](https://github.com/google/stellar-engine/issues/667)).
* **stages-aw:** guard Stage 2 tenant subnet IAM lookup ([#625](https://github.com/google/stellar-engine/issues/625)) ([1ab3882](https://github.com/google/stellar-engine/commit/1ab38826fa384605214ab7d96f79576f3d638e9b))
  * Guards tenant subnet IAM member lookups in Stage 2 networking configurations to prevent Terraform plan failures when zero or multiple subnets match a tenant account in [#625](https://github.com/google/stellar-engine/issues/625).
* **stages-aw:** harden setIAM.sh and split CI/CD plan from apply workflows ([#593](https://github.com/google/stellar-engine/issues/593)) ([d36176d](https://github.com/google/stellar-engine/commit/d36176dd9485e1ff22a13efc4c6043a31045d1bb))
  * Hardens the bootstrap setIAM.sh script with stricter input validation and splits CI/CD workflow templates into isolated read-only pull request plan jobs and protected default-branch apply jobs to prevent untrusted state-mutating deployments ([#593](https://github.com/google/stellar-engine/issues/593)).
* **stages-aw:** lock down cross-stage Terraform state and NGFW bucket IAM ([#725](https://github.com/google/stellar-engine/issues/725)) ([23ec5c9](https://github.com/google/stellar-engine/commit/23ec5c9c26d3171b4156f428e5188d2d66c3ec38))
  * Restricts Terraform state and NGFW bootstrap bucket IAM roles across Stage 0, Stage 1, and Stage 2b deployments to block unauthorized cross-stage reading and modification of state and configuration files in [#725](https://github.com/google/stellar-engine/issues/725).
* **stages-aw:** remove obsolete repo_name attribute from source-repository triggers ([#657](https://github.com/google/stellar-engine/issues/657)) ([0c66342](https://github.com/google/stellar-engine/commit/0c663425dbd089959ce05077293db28b221ce2a7))
  * Removes obsolete repo_name attributes from Cloud Source Repositories trigger definitions across FAST bootstrap and resource management stages, eliminating undeclared module arguments without introducing deployment diffs in [#657](https://github.com/google/stellar-engine/issues/657).
* **stages-aw:** skip mock-versions.tf for stages with versions.tf and use gcloud storage cp ([#701](https://github.com/google/stellar-engine/issues/701)) ([3dd2d1b](https://github.com/google/stellar-engine/commit/3dd2d1b1263b90fcd9868e06486ad436a95896f7))
  * Updates mock version generation to skip stages with existing version files and transitions deployment documentation to general availability Cloud Storage commands, preventing duplicate provider errors during Terraform initialization ([#701](https://github.com/google/stellar-engine/issues/701)).
* **stages-aw:** sync org_only_roles, guard Stage 0 lockdown tags, and scrub placeholder domain ([#787](https://github.com/google/stellar-engine/issues/787)) ([e60fc26](https://github.com/google/stellar-engine/commit/e60fc263ee324ada8a54141f91b6733bb24756f6))
  * Synchronizes organization-only IAM role filtering across Stages 0 and 1 and adds plan-time preconditions for IAM deny lockdown policies, preventing apply failures in folder-scoped deployments and catching missing tag IDs early ([#787](https://github.com/google/stellar-engine/issues/787)).
* **stages-aw:** use automation project for generated provider quota project ([#661](https://github.com/google/stellar-engine/issues/661)) ([d470df1](https://github.com/google/stellar-engine/commit/d470df159ab3c74caff7c59138d5e4249dcd74e0))
  * Updates generated Stage 0 provider configurations to use the permanent automation project for API quota and billing, preventing downstream deployment failures after the temporary bootstrap project is deleted ([#661](https://github.com/google/stellar-engine/issues/661)).
* **tools:** fix tfdoc parsing and harden documentation and version checks ([#671](https://github.com/google/stellar-engine/issues/671)) ([d812b9a](https://github.com/google/stellar-engine/commit/d812b9aef68e8e891f39914eeeb2fc91a9c4b071))
  * Hardens documentation and version checks by correcting tfdoc parsing, updating module README tables, and enforcing Terraform and Google provider version constraints across blueprint deployments in [#671](https://github.com/google/stellar-engine/issues/671).
* **tools:** handle denyAll in check_plan_services gcloud exports and document usage ([#791](https://github.com/google/stellar-engine/issues/791)) ([94489b3](https://github.com/google/stellar-engine/commit/94489b3a6b5ba90b3d8b0d71a56e383c1d2a8cfe))
  * Updates the pre-deployment service verification tool to fail closed on unconditional deny-all organization policies and support dry-run exports, preventing unauthorized service enablement during Terraform plan checks ([#791](https://github.com/google/stellar-engine/issues/791)).

## [7.0.0](https://github.com/google/stellar-engine/compare/v6.0.0...v7.0.0) (2026-11-23)


### Breaking Changes

* **blueprints:** scope vertex-mlops IAM bindings to resources ([#492](https://github.com/google/stellar-engine/issues/492)) ([d221ac2](https://github.com/google/stellar-engine/commit/d221ac26f44337c52a48b2d853da97d680ba5ba2))
  * Scopes IAM role bindings in the vertex-mlops blueprint to individual resources instead of entire projects, which revokes broad project-level grants and applies resource-scoped permissions across subnets, storage buckets, BigQuery datasets, and service accounts on existing deployments [#492](https://github.com/google/stellar-engine/issues/492).
* **blueprints:** scope pub-sub-project IAM to topic and subscriptions ([#490](https://github.com/google/stellar-engine/issues/490)) ([6ba1430](https://github.com/google/stellar-engine/commit/6ba1430c59bd07dd8b932197f7380b54ebe34119))
  * Scopes Pub/Sub publisher and subscriber IAM roles to the topic and subscriptions in `pub-sub-project` blueprints, destroying project-level IAM bindings during deployment and requiring subscriptions to be configured via the new `subscriptions` variable to grant subscriber access ([#490](https://github.com/google/stellar-engine/issues/490)).
* **modules:** remove provider blocks from access-context-manager and beyondcorp ([#496](https://github.com/google/stellar-engine/issues/496)) ([d379c44](https://github.com/google/stellar-engine/commit/d379c443383478022c14b9f6568f01e81a83c5fb))
  * Removes embedded provider configurations and unused variables from the access-context-manager and beyondcorp modules, requiring calling root modules to configure their own providers and remove obsolete project_id and region arguments from module calls ([#496](https://github.com/google/stellar-engine/issues/496)).
* **blueprints:** scope Cloud Run invoker role to the deployed service or job ([#488](https://github.com/google/stellar-engine/issues/488)) ([1bab56e](https://github.com/google/stellar-engine/commit/1bab56ee74fa33c3a1e392d742c4ecbd22089137))
  * Scopes the Cloud Run invoker role in the FedRAMP High Cloud Run blueprint to the deployed service or job instead of the entire project, which revokes project-wide invocation permissions from the service account and requires explicit IAM grants if calling other Cloud Run resources ([#488](https://github.com/google/stellar-engine/issues/488)).
* **blueprints:** force private GKE nodes and valid service account IDs ([#462](https://github.com/google/stellar-engine/issues/462)) ([ffffaab](https://github.com/google/stellar-engine/commit/ffffaab25ae865935de825040167bf06e03f9268))
  * This change fixes three defects in the `blueprints/il5/gke` and `blueprints/il5/gke-hardened` blueprints.
* **blueprints:** run GitLab GKE nodes as a dedicated node account ([#463](https://github.com/google/stellar-engine/issues/463)) ([0523432](https://github.com/google/stellar-engine/commit/05234321e4534c4d88f7360f1e57ccfca7ae71ac))
  * The `blueprints/fedramp-high/gitlab` blueprint runs its GKE node pool as `google_service_account.gitlab_sa`, the GitLab VM account.
* **beyondcorp:** require encrypted devices and bind endpoint verification ([#461](https://github.com/google/stellar-engine/issues/461)) ([fff78c2](https://github.com/google/stellar-engine/commit/fff78c2f83ab1b9ed0c3c5fd897a0cf0b19187a6))
  * The `modules/beyondcorp` module creates an endpoint verification access level but does not enforce it.
* **2-networking:** emit spoke host project IDs and skip duplicate PSA peering ([#454](https://github.com/google/stellar-engine/issues/454)) ([1421f71](https://github.com/google/stellar-engine/commit/1421f718b7e5c7588c9c65ed4d85c4f798ee525f))
  * This change fixes two defects in the `fast/stages-aw/2-networking-b-il5-ngfw` stage.
* **stages-aw:** fix firewall constraint, viewer role, bucket CMEK, tenant IAM, and CI/CD templates ([#419](https://github.com/google/stellar-engine/issues/419)) ([a81c277](https://github.com/google/stellar-engine/commit/a81c2772f5c6457e39ccf1c1a7dade8a9c341052))
  * Consolidates module.tenant-core-folders-iam and module.tenant-self-folders-iam into module.tenant-top-folders-iam in fast/stages-aw/1-resman (with declarative removed blocks preserving existing folder IAM bindings) and updates output team_cicd_repositories[*].service_account to a { apply, plan } map ([#369](https://github.com/google/stellar-engine/issues/369)).

### Features

* **blueprints:** block request bodies over WAF inspection size ([#418](https://github.com/google/stellar-engine/issues/418)) ([417ebea](https://github.com/google/stellar-engine/commit/417ebeafe4c047f0a86a2b406ad29fe061fb5dc3))
  * Preconfigured Cloud Armor WAF rules only inspect the first 8KB of a request body on regional security policies.
* **blueprints:** scope bastion firewall rule to its service account ([#466](https://github.com/google/stellar-engine/issues/466)) ([dddfb61](https://github.com/google/stellar-engine/commit/dddfb618d2ec3f8ea309652c86d82876b9f16e56))
  * The `google_compute_firewall.default` ingress rule in `blueprints/il5/bastion-pattern` sets `source_ranges` and `log_config` but no target.
* **blueprints:** scope Cloud Functions runner IAM bindings to resources ([#494](https://github.com/google/stellar-engine/issues/494)) ([2c75af2](https://github.com/google/stellar-engine/commit/2c75af2fb7a451bc2d151145e3eabf4f251de5a5))
  * Scopes Cloud Functions runner IAM bindings in the FedRAMP High blueprint to specific resources rather than the entire project, enforcing least-privilege permissions across deployed function environments ([#494](https://github.com/google/stellar-engine/issues/494)).
* **blueprints:** scope Cloud Run invoker role to the deployed service or job ([#488](https://github.com/google/stellar-engine/issues/488)) ([1bab56e](https://github.com/google/stellar-engine/commit/1bab56ee74fa33c3a1e392d742c4ecbd22089137))
  * Scopes the Cloud Run invoker IAM role in the FedRAMP High Cloud Run blueprint to the deployed service or job instead of the entire project, removing project-level invocation permissions from the service account on deployment ([#488](https://github.com/google/stellar-engine/issues/488)).
* **blueprints:** scope Cloud Workstations IAM bindings to resources ([#493](https://github.com/google/stellar-engine/issues/493)) ([083a181](https://github.com/google/stellar-engine/commit/083a181ef6c0a3bda68acb547ff0beefcf53aa9c))
  * Scopes Cloud Workstations IAM bindings in the FedRAMP High blueprint to target subnetwork and Artifact Registry repository resources instead of whole projects to enforce least privilege ([#493](https://github.com/google/stellar-engine/issues/493)).
* **blueprints:** scope cnap IAP invoker role to its Cloud Run services ([#489](https://github.com/google/stellar-engine/issues/489)) ([2f378c0](https://github.com/google/stellar-engine/commit/2f378c0a6dfdb83d65d09426e29d90d14e3cfcbc))
  * Scopes the IAP service agent Cloud Run invoker role to individual services in the FedRAMP High CNAP blueprint instead of granting project-wide access, replacing the project-level IAM binding with per-service bindings during Terraform apply ([#489](https://github.com/google/stellar-engine/issues/489)).
* **blueprints:** scope Composer network user grant to the Shared VPC subnetwork ([#495](https://github.com/google/stellar-engine/issues/495)) ([628a9d6](https://github.com/google/stellar-engine/commit/628a9d6a2f4f7ba16670ce108bc4ef5d4cb99151))
  * Scopes the Composer service agent compute network user role to the Shared VPC subnetwork instead of the entire host project in the FedRAMP High Cloud Composer blueprint, requiring deploying identities to have subnetwork IAM management permissions ([#495](https://github.com/google/stellar-engine/issues/495)).
* **blueprints:** scope pub-sub-project IAM to topic and subscriptions ([#490](https://github.com/google/stellar-engine/issues/490)) ([6ba1430](https://github.com/google/stellar-engine/commit/6ba1430c59bd07dd8b932197f7380b54ebe34119))
  * Scopes Pub/Sub publisher and subscriber IAM roles directly to topic and subscription resources in the pub-sub-project blueprint, revoking project-wide permissions on the next deployment ([#490](https://github.com/google/stellar-engine/issues/490)).
* **blueprints:** scope vertex-mlops IAM bindings to resources ([#492](https://github.com/google/stellar-engine/issues/492)) ([d221ac2](https://github.com/google/stellar-engine/commit/d221ac26f44337c52a48b2d853da97d680ba5ba2))
  * Scopes IAM role assignments in the FedRAMP High Vertex MLOps blueprint to specific resources rather than entire projects, enforcing least privilege for deployed service accounts and agents ([#492](https://github.com/google/stellar-engine/issues/492)).
* **blueprints:** support CMEK on Cloud Composer environments ([#491](https://github.com/google/stellar-engine/issues/491)) ([736738b](https://github.com/google/stellar-engine/commit/736738b58ce3e3861e2c5774431bfa26d3caf52d))
  * Adds optional customer-managed encryption key support to the FedRAMP High Cloud Composer environment blueprint via a new `kms_key_name` variable, enabling CMEK encryption and automatic KMS IAM grants for Composer and Cloud Storage service agents in [#491](https://github.com/google/stellar-engine/issues/491).
* **blueprints:** support CMEK on Cloud Spanner databases ([#465](https://github.com/google/stellar-engine/issues/465)) ([8f86c03](https://github.com/google/stellar-engine/commit/8f86c03d452e875377201fb55e014e0211b80c84))
  * The `blueprints/fedramp-high/cloud-spanner` blueprint creates its database with Google-managed encryption and exposes no input for a customer-managed key, so operators cannot meet a CMEK requirement with it.
* **modules:** add remaining CFF v60.0.0 GA modules for parity ([#452](https://github.com/google/stellar-engine/issues/452)) ([62de2f4](https://github.com/google/stellar-engine/commit/62de2f4c26aa2006eef216a4d3543b236b718c87))
  * Add the 10 remaining GA Cloud Foundation Fabric `v60.0.0` modules `backup-dr`, `bigquery-connection`, `cloud-build-v2-connection`, `cloud-deploy`, `geap-agent-gateway`, `geap-agent-runtime`, `geap-workbench`, `managed-kafka`, `net-lb-proxy-int-cross-region`, and `secops-rules` into `modules/`, align `modules/README.md` with the `v60.0.0` catalog while excluding frozen `ai-applications` and preserving Stellar Engine's local `modules/workflows` wrapper, and exclude upstream Cloud Foundation Fabric ADR files from the repository.
* **modules:** remove provider blocks from access-context-manager and beyondcorp ([#496](https://github.com/google/stellar-engine/issues/496)) ([d379c44](https://github.com/google/stellar-engine/commit/d379c443383478022c14b9f6568f01e81a83c5fb))
  * Removes embedded provider blocks and unused variables from the Access Context Manager and BeyondCorp modules, requiring calling root modules to configure Google providers directly and update module arguments in [#496](https://github.com/google/stellar-engine/issues/496).


### Bug Fixes

* **0-bootstrap:** attach org policies to enclave folder when org-level policies disabled ([#422](https://github.com/google/stellar-engine/issues/422)) ([bf163a0](https://github.com/google/stellar-engine/commit/bf163a05d1c71e7f3ae4639fff2b27b1c0bbf14e))
  * Attaches Stage 0 organization policies to the enclave root folder when organization-level policy deployment is disabled, preventing baseline security policies from being omitted during folder-scoped deployments in [#422](https://github.com/google/stellar-engine/issues/422).
* **1-resman:** resolve per-tenant KMS location from tenant_info ([#423](https://github.com/google/stellar-engine/issues/423)) ([781312e](https://github.com/google/stellar-engine/commit/781312e71ffc1bdd80aa8496942b00210dd72f4c))
  * Updates per-tenant KMS keyring and storage location resolution in stage 1-resman to ensure tenant encryption keys and buckets deploy to their configured regions instead of falling back to the primary region ([#423](https://github.com/google/stellar-engine/issues/423)).
* **2-networking-a-fedramp:** stop creating enable-oslogin metadata that compute.requireOsLogin already sets ([#511](https://github.com/google/stellar-engine/issues/511)) ([a1c83a9](https://github.com/google/stellar-engine/commit/a1c83a902e79cab9763ee7ca6e45153e259017d2))
  * Prevents initial deployment failures on FedRAMP network host projects by conditionally managing `enable-oslogin` project metadata only when it is not already enforced by organization policy in [#511](https://github.com/google/stellar-engine/issues/511).
* **2-networking-b-il5-ngfw:** add firewall return routes for every spoke range ([#510](https://github.com/google/stellar-engine/issues/510)) ([06cbd43](https://github.com/google/stellar-engine/commit/06cbd4300ec487e11cbdc77ef831939eed8b5da2))
  * Adds static return routes for all spoke subnet and secondary ranges to the IL5 firewall bootstrap configuration, ensuring return traffic reaches spoke VPCs through the trusted interface instead of the DMZ default route in [#510](https://github.com/google/stellar-engine/issues/510).
* **2-networking:** emit spoke host project IDs and skip duplicate PSA peering ([#454](https://github.com/google/stellar-engine/issues/454)) ([1421f71](https://github.com/google/stellar-engine/commit/1421f718b7e5c7588c9c65ed4d85c4f798ee525f))
  * This change fixes two defects in the `fast/stages-aw/2-networking-b-il5-ngfw` stage.
* **2-networking:** harden NGFW template metadata and default crypto profiles ([#455](https://github.com/google/stellar-engine/issues/455)) ([9cd9313](https://github.com/google/stellar-engine/commit/9cd93136c0eec66c39b4cd3cea57cb6319e477a2))
  * `google_compute_region_instance_template.ngfw_template` iterates over `var.regions` and hardcodes `region = var.regions["primary"]`.
* **3-security:** add --project and --prefix filtering to validation.sh ([#427](https://github.com/google/stellar-engine/issues/427)) ([37f7feb](https://github.com/google/stellar-engine/commit/37f7feba29d0ac0961b09b4b74ee8432a83d2440))
  * Adds `--project` and `--prefix` flags and strict error handling to the security stage validation script, preventing silent failures and enabling reliable service account validation in multi-tenant or multi-enclave deployments ([#427](https://github.com/google/stellar-engine/issues/427)).
* **3-security:** add dry_run_spec to trial perimeter changes while enforced ([#457](https://github.com/google/stellar-engine/issues/457)) ([f777fcb](https://github.com/google/stellar-engine/commit/f777fcbd9a82af56254ca2cd404d012d919ef07f))
  * The `3-security` stage removes the enforced default perimeter when an operator turns on dry-run mode.
* **3-security:** cover plan and branch accounts in sa_lockdown.sh ([#459](https://github.com/google/stellar-engine/issues/459)) ([eb4f824](https://github.com/google/stellar-engine/commit/eb4f824f6a1c23d4fc8653ca6ab9d22bb2bc4db5))
  * `fast/stages-aw/3-security/sa_lockdown.sh` disables or enables only the four accounts in `VALID_NAMES=("bootstrap" "resman" "networking" "security")`.
* **3-security:** make validation.sh check every lockdown account and fail closed ([#502](https://github.com/google/stellar-engine/issues/502)) ([45907ff](https://github.com/google/stellar-engine/commit/45907ff9d9511593254c7da93a3bcb544b44ecd8))
  * Updates the Stage 3 security validation script to verify all service accounts targeted by lockdown and exit with an error if any account remains enabled or checks fail, preventing incomplete service account lockdowns from passing deployment validation ([#502](https://github.com/google/stellar-engine/issues/502)).
* **3-security:** restrict tfvars output file permissions ([#453](https://github.com/google/stellar-engine/issues/453)) ([a21837e](https://github.com/google/stellar-engine/commit/a21837e836b1ff56973faa043b161537fe1d5fa4))
  * The `local_file.tfvars` resource in `fast/stages-aw/3-security/outputs.tf` writes `3-security.auto.tfvars.json` with `file_permission = "0644"`, so every local user on the operator workstation or runner can read the file.
* **3-security:** scope KMS admin grants to matching environment accounts ([#456](https://github.com/google/stellar-engine/issues/456)) ([bf9a28f](https://github.com/google/stellar-engine/commit/bf9a28f611569d0bbb1a96cafb4eab8a1c5bafab))
  * The restricted KMS admin lists in `fast/stages-aw/3-security` do not match the environment of the project they apply to.
* **access-context-manager:** evaluate every access level condition ([#460](https://github.com/google/stellar-engine/issues/460)) ([16ceab6](https://github.com/google/stellar-engine/commit/16ceab6d34bd62ecfc178f537f562eabd352d454))
  * The `basic` block reads only `each.value.conditions[0]`.
* **beyondcorp:** require encrypted devices and bind endpoint verification ([#461](https://github.com/google/stellar-engine/issues/461)) ([fff78c2](https://github.com/google/stellar-engine/commit/fff78c2f83ab1b9ed0c3c5fd897a0cf0b19187a6))
  * The `modules/beyondcorp` module creates an endpoint verification access level but does not enforce it.
* **blueprints:** apply iam_members on existing KMS keys ([#464](https://github.com/google/stellar-engine/issues/464)) ([50be2ab](https://github.com/google/stellar-engine/commit/50be2abcb6def7b53e4cae82d40fd13cf0fda68b))
  * The `blueprints/il5/kms-project` blueprint declares `iam_members` on every entry of `var.existing_kms_keys` as a map of role to list of members, but `main.tf` never reads the attribute.
* **blueprints:** create the Pub/Sub service agent before the CMEK grant ([#506](https://github.com/google/stellar-engine/issues/506)) ([38410e3](https://github.com/google/stellar-engine/commit/38410e3ba5f49f333ded828f325565114a7df645))
  * Creates the Pub/Sub service agent with a propagation delay before granting CMEK key permissions in the Pub/Sub project blueprint, preventing initial apply failures on new projects ([#506](https://github.com/google/stellar-engine/issues/506)).
* **blueprints:** fix GitLab zone interpolation, service agent propagation, and VM hardening ([#481](https://github.com/google/stellar-engine/issues/481)) ([69b3d74](https://github.com/google/stellar-engine/commit/69b3d74fa72500a1faf5edbb0203b9fb4b957147))
  * `google_compute_instance_group.umig` and `module.compute-vm` append `"-a"` to `var.zone`, while `var.zone` already defaults to `"us-east4-a"`, producing an invalid zone `"us-east4-a-a"`.
* **blueprints:** force private GKE nodes and valid service account IDs ([#462](https://github.com/google/stellar-engine/issues/462)) ([ffffaab](https://github.com/google/stellar-engine/commit/ffffaab25ae865935de825040167bf06e03f9268))
  * This change fixes three defects in the `blueprints/il5/gke` and `blueprints/il5/gke-hardened` blueprints.
* **blueprints:** grant the Pub/Sub CMEK key to the service agent only ([#499](https://github.com/google/stellar-engine/issues/499)) ([1ff4378](https://github.com/google/stellar-engine/commit/1ff43788bf3f2d25c03b117f30a791da58a856ac))
  * Restricts Pub/Sub customer-managed encryption key access to the Pub/Sub service agent in the DoD IL5 and FedRAMP High Pub/Sub project blueprints, resolving an initial deployment plan error and enforcing least privilege ([#499](https://github.com/google/stellar-engine/issues/499)).
* **blueprints:** let Dataflow derive the network from the Shared VPC subnetwork ([#476](https://github.com/google/stellar-engine/issues/476)) ([6ad9092](https://github.com/google/stellar-engine/commit/6ad9092b53306d9d9b12156a5eb2e84e0151a680))
  * `google_dataflow_job.job` in `blueprints/il5/dataflow/main.tf` sets `network = var.network_project_id`.
* **blueprints:** let postgresql use Private Service Connect and document opt-in PSA ([#509](https://github.com/google/stellar-engine/issues/509)) ([7d6287a](https://github.com/google/stellar-engine/commit/7d6287ac8be3f7a56380c7a10d1449db6d7fe4dd))
  * Adds opt-in Private Service Connect support to the IL5 and FedRAMP High PostgreSQL blueprints and clarifies Private Services Access prerequisites, enabling Cloud SQL deployments to use PSC without affecting existing configurations ([#509](https://github.com/google/stellar-engine/issues/509)).
* **blueprints:** provision Dataflow service agents before IAM grants and fix default zone ([#480](https://github.com/google/stellar-engine/issues/480)) ([ec00e81](https://github.com/google/stellar-engine/commit/ec00e8133ac101cf4bd535a55b180b17b66e7874))
  * `compute.googleapis.com` and `storage.googleapis.com` are not enabled by the blueprint, and the Cloud Storage service agent email is constructed directly without reading `data.google_storage_project_service_account`.
* **blueprints:** remove the untargeted VPC firewall rule from the postgresql blueprint ([#501](https://github.com/google/stellar-engine/issues/501)) ([1b15bc5](https://github.com/google/stellar-engine/commit/1b15bc5b549342da4c0f715023038a214b5f6e85))
  * Removes the untargeted VPC firewall rule from the PostgreSQL blueprint to eliminate unintended port exposure across the Shared VPC while retaining deprecated input variables to prevent breaking existing deployments in [#501](https://github.com/google/stellar-engine/issues/501).
* **blueprints:** run GitLab GKE nodes as a dedicated node account ([#463](https://github.com/google/stellar-engine/issues/463)) ([0523432](https://github.com/google/stellar-engine/commit/05234321e4534c4d88f7360f1e57ccfca7ae71ac))
  * The `blueprints/fedramp-high/gitlab` blueprint runs its GKE node pool as `google_service_account.gitlab_sa`, the GitLab VM account.
* **blueprints:** wait for the Cloud SQL service agent before the CMEK grant ([#479](https://github.com/google/stellar-engine/issues/479)) ([328a1d6](https://github.com/google/stellar-engine/commit/328a1d6698cb7d1b280765df3f1f2e99450a3770))
  * On a project that has never had a Cloud SQL instance, the first `terraform apply` of `blueprints/il5/postgresql` fails on the CMEK grant with `Error 400: Service account service-<number>@gcp-sa-cloud-sql.iam.gserviceaccount.com does not exist`.
* **modules/managed-kafka:** read rebalance_mode in the rebalance_config block ([#498](https://github.com/google/stellar-engine/issues/498)) ([92c7b4d](https://github.com/google/stellar-engine/commit/92c7b4dddc26e862418b37532245c6de1d8bdedb))
  * Fixes an undeclared variable reference in the managed Kafka module by reading `var.rebalance_mode` within `rebalance_config`, enabling clusters configured with a rebalance mode to plan and deploy successfully ([#498](https://github.com/google/stellar-engine/issues/498)).
* **scripts:** remove eval and repair broken paths in automation scripts ([#458](https://github.com/google/stellar-engine/issues/458)) ([ac07fc5](https://github.com/google/stellar-engine/commit/ac07fc5574705878d74d68d7f5b79fc4e057b072))
  * Four automation scripts contain defects that make them unsafe or unable to run.
* **stages-aw:** coalesce assured_workloads.folder in Stage 2/3 parent fallbacks ([#426](https://github.com/google/stellar-engine/issues/426)) ([4113052](https://github.com/google/stellar-engine/commit/41130521806751a973c23b667db079568fa806e7))
  * Updates Stage 2b networking and Stage 3 security folder parent logic to fall back to the Assured Workloads folder, ensuring stage folders deploy within the Assured Workloads enclave boundary when the common services folder is omitted in [#426](https://github.com/google/stellar-engine/issues/426).
* **stages-aw:** fix firewall constraint, viewer role, bucket CMEK, tenant IAM, and CI/CD templates ([#419](https://github.com/google/stellar-engine/issues/419)) ([a81c277](https://github.com/google/stellar-engine/commit/a81c2772f5c6457e39ccf1c1a7dade8a9c341052))
  * Fixes the Stage 0 ingress firewall custom constraint bypass, removes write permission from storage_viewer, wires CMEK and force_destroy across Stage 0 and Stage 1 state buckets, consolidates tenant folder IAM bindings, and fixes GitLab and team CI/CD workflow rendering ([#369](https://github.com/google/stellar-engine/issues/369)).
* **stages-aw:** lock down the prod-resman-envs-0 service account ([#507](https://github.com/google/stellar-engine/issues/507)) ([b2c55ae](https://github.com/google/stellar-engine/commit/b2c55ae8d12f4396eca813883537c280d7eabdea))
  * Adds the `prod-resman-envs-0` service account to Stage 1 outputs and Stage 3 lockdown and validation scripts to ensure it is disabled post-deployment in [#507](https://github.com/google/stellar-engine/issues/507).
* **tools:** eliminate ReDoS backtracking in tfdoc MARK_OPTS_RE ([#414](https://github.com/google/stellar-engine/issues/414)) ([c398f11](https://github.com/google/stellar-engine/commit/c398f11fe0099e72d1729fcc689be92c55032167))
  * Replaces the nested repetition in `MARK_OPTS_RE` inside `tools/tfdoc.py` with an explicit whitespace-delimited `key:value` sequence so unterminated `<!-- TFDOC OPTS` markers cannot trigger exponential regular-expression backtracking.
* **tools:** harden link redirects, CFF sync guards, release regex, and CLI import validation ([#437](https://github.com/google/stellar-engine/issues/437)) ([ccd6291](https://github.com/google/stellar-engine/commit/ccd62916b492f79eafccabaf36a9b2fbee10dc94))
  * `cli/src/stellar_engine/config/validate.py`: Restricts quoted string index keys in `_INDEX` (`import_address_problems`) to printable characters and valid HCL string escapes (`\\`, `\"`, `\n`, `\r`, `\t`) while rejecting HCL template interpolation and directive prefixes (`${`, `%{`) and raw control characters (`\x00`–`\x1f`, `\x7f`).

## [6.0.0](https://github.com/google/stellar-engine/compare/v5.2.0...v6.0.0) (2026-11-10)


### Breaking Changes

* **networking:** modernize FedRAMP stage 2 with NCC hub, NGFW policies, PSC APIs, and SWP egress ([#404](https://github.com/google/stellar-engine/issues/404)) ([d87fdc3](https://github.com/google/stellar-engine/commit/d87fdc39fef5b865012ac7e905ea824d105e7e83))
  * Replaces the legacy VDSS two-VPC topology in `net-vdss.tf`, `simple-nva` instances in `nva.tf`, VPC peering, the `psc.tf` symlink, and classic VPC firewall rules in `fast/stages-aw/2-networking-a-fedramp` with a central `hub-0` VPC, a default `STAR` Network Connectivity Center hub, and Global Network Firewall Policies, requiring existing Stage 2 FedRAMP deployments to update `terraform.tfvars` inputs and recreate networking state.
* **modules:** sync Cloud Foundation Fabric modules to v60.0.0 and add sync tooling ([#311](https://github.com/google/stellar-engine/issues/311)) ([162c7fe](https://github.com/google/stellar-engine/commit/162c7feb644d3bc95a300f371f85221ee185d16a))
  * Raises the minimum Terraform and OpenTofu baseline to `>= 1.12.2`, upgrades `hashicorp/google` and `hashicorp/google-beta` provider constraints to `>= 8.6.0, < 9.0.0` in `default-versions.tf` and `>= 8.10.0, < 9.0.0` across vendored modules, and updates stage and blueprint module inputs for Cloud Foundation Fabric `v60.0.0` compatibility.

### Features

* **modules:** sync Cloud Foundation Fabric modules to v60.0.0 and add sync tooling ([#311](https://github.com/google/stellar-engine/issues/311)) ([162c7fe](https://github.com/google/stellar-engine/commit/162c7feb644d3bc95a300f371f85221ee185d16a))
  * Syncs vendored modules under `modules/` and documentation tooling under `tools/` to Cloud Foundation Fabric `v60.0.0`, vendors `modules/dataplex-aspect-types`, and adds `tools/sync-from-cff.sh`, `tools/cff-sync-pr.sh`, `docs/upstream-sync.md`, and the weekly `.github/workflows/cff-sync.yml` workflow for automated three-way upstream synchronization, closing [#308](https://github.com/google/stellar-engine/issues/308) and [#319](https://github.com/google/stellar-engine/issues/319).
* **networking:** modernize FedRAMP stage 2 with NCC hub, NGFW policies, PSC APIs, and SWP egress ([#404](https://github.com/google/stellar-engine/issues/404)) ([d87fdc3](https://github.com/google/stellar-engine/commit/d87fdc39fef5b865012ac7e905ea824d105e7e83))
  * Adds a dedicated hub project and `hub-0` VPC, a default `STAR` Network Connectivity Center hub extensible via `var.ncc_hubs` and `data/ncc-hubs/`, per-VPC Cloud NGFW Global Network Firewall Policies, non-transitive Private Service Connect Google APIs endpoints with Cloud DNS response policies, and distributed Cloud NAT or opt-in centralized Secure Web Proxy egress in `fast/stages-aw/2-networking-a-fedramp`.


### Bug Fixes

* **cli:** map REST Forbidden and Unauthorized errors to access denied ([#383](https://github.com/google/stellar-engine/issues/383)) ([74a2d0d](https://github.com/google/stellar-engine/commit/74a2d0ddcd0ab0566663c76292f181085089341b))
  * Catches `google.api_core.exceptions.Forbidden` and `Unauthorized` parent classes alongside gRPC subclasses in `cli/src/stellar_engine/gcp/live.py` so HTTP 403 and 401 failures over REST transports report actionable access-denied guidance during preflight checks.
* **gitlab:** store gitlab.rb and TLS key in Secret Manager and validate hostname ([#295](https://github.com/google/stellar-engine/issues/295)) ([8ee6ffe](https://github.com/google/stellar-engine/commit/8ee6ffe069820973187492ac122312c6c54b73fa))
  * Provisions `google_secret_manager_secret` resources and `roles/secretmanager.secretAccessor` IAM bindings for `gitlab.rb` and the TLS private key in `blueprints/third-party-solutions/gitlab`, fetches both secrets via `gcloud` at boot instead of cleartext GCE instance metadata, wires Redis authentication, validates RFC 1123 hostnames, and marks `output "instance"` sensitive.
* **networking:** remove unsupported route_tags on cross-spoke SWP egress routes ([#412](https://github.com/google/stellar-engine/issues/412)) ([6b51712](https://github.com/google/stellar-engine/commit/6b51712bcf3529a6c7d4d158ffecc4d6f91ee6be))
  * Removes `centralized_egress.route_tags` and `tags` bindings from `google_compute_route.hub_swp_egress` and `google_compute_route.spoke_swp_egress` in `fast/stages-aw/2-networking-a-fedramp` so cross-spoke `0.0.0.0/0` static routes targeting the Secure Web Proxy internal passthrough load balancer resolve across Network Connectivity Center, following up on [#404](https://github.com/google/stellar-engine/pull/404).

## [5.2.0](https://github.com/google/stellar-engine/compare/v5.1.1...v5.2.0) (2026-10-31)


### Features

* **0-bootstrap:** add granular deploy_org_resources toggles for folder-scoped deployments ([#381](https://github.com/google/stellar-engine/issues/381)) ([3f9d8a5](https://github.com/google/stellar-engine/commit/3f9d8a5b5d1810b3e7ad2adccf3d42c233db39cd))
  * Adds `var.deploy_org_resources` to `fast/stages-aw/0-bootstrap` so brownfield and folder-scoped deployments can selectively disable organization-level audit configs, custom roles, organization policies, and logging sinks without organization-level IAM permissions.
* **0-bootstrap:** gate compute.requireOsLogin by compliance regime ([#293](https://github.com/google/stellar-engine/issues/293)) ([936a692](https://github.com/google/stellar-engine/commit/936a6925b26ef67d3dfdfb0442fde015c09db5d3))
  * Moves `compute.requireOsLogin` from static `fast/stages-aw/0-bootstrap/data/org-policies/compute_policy.yaml` into regime-aware `fast/stages-aw/0-bootstrap/data/custom-org-policies/compute_policy.yaml` so OS Login is enforced on FedRAMP Moderate, FedRAMP High, and US Region Restricted workloads while skipped on IL4 and IL5 workloads managed directly by Assured Workloads, fixing [#197](https://github.com/google/stellar-engine/issues/197).
* **0-bootstrap:** make compute.restrictVpcPeering producers configurable ([#352](https://github.com/google/stellar-engine/issues/352)) ([59095e9](https://github.com/google/stellar-engine/commit/59095e958c776496cf4c980f3d3b56e692913a91))
  * Adds `org_policies_config.constraints.allowed_vpc_peering_producers` defaulting to `["under:folders/832634261155"]` in `fast/stages-aw/0-bootstrap` so deployments can append or override Google-managed Private Services Access and GKE producer hierarchies on `constraints/compute.restrictVpcPeering`, fixing [#351](https://github.com/google/stellar-engine/issues/351).
* **1-resman:** support project organization policy overrides ([#294](https://github.com/google/stellar-engine/issues/294)) ([db8271c](https://github.com/google/stellar-engine/commit/db8271cffaaf840f87017f8caa1718d7a53b08c7))
  * Adds `org_policies = optional(string, "data/org-policies")` to `var.factories_config` in `fast/stages-aw/1-resman` and passes environment-scoped YAML factory paths to tenant automation and main projects, fixing [#14](https://github.com/google/stellar-engine/issues/14).
* **cli:** configure and render stages 0 and 1 ([#357](https://github.com/google/stellar-engine/issues/357)) ([f68b707](https://github.com/google/stellar-engine/commit/f68b70746f3df790fd342d2e399e1559cd9a0cd8))
  * Adds `stellar init` and `stellar render` commands under `cli/` to validate deployment answers into `answers.yaml` and render ready-to-run Terraform workspaces for `0-bootstrap` and `1-resman`, closing [#50](https://github.com/google/stellar-engine/issues/50).
* **security:** document security advisory policy and release workflow ([#382](https://github.com/google/stellar-engine/issues/382)) ([14f28c2](https://github.com/google/stellar-engine/commit/14f28c2876c44c8a9b24c99305a552fc23bb103e))
  * Adds `SECURITY.md` and a `Security advisories` section in `RELEASES.md` routing vulnerability reports through `https://g.co/vulnz` and reserving GitHub Security Advisories for confirmed vulnerabilities affecting tagged releases.


### Bug Fixes

* **blueprints:** apply fedramp-high/gitlab GKE control plane and node settings ([#345](https://github.com/google/stellar-engine/issues/345)) ([2be6eae](https://github.com/google/stellar-engine/commit/2be6eae2b5a1108157c1da4553f8838e9fc7cd87))
  * Authorizes the internal `10.203.0.0/16` CIDR block on the private GKE control plane endpoint via `vpc_config.master_authorized_ranges` and configures Confidential GKE Nodes on the node pool in `blueprints/fedramp-high/gitlab/main.tf`, closing [#314](https://github.com/google/stellar-engine/issues/314).
* **blueprints:** apply il5/gke-hardened CIS node settings ([#344](https://github.com/google/stellar-engine/issues/344)) ([46e268e](https://github.com/google/stellar-engine/commit/46e268e3d5601a23cf484b9b2e7eacb5fe829028))
  * Passes `block-project-ssh-keys`, `machine_type`, and `confidential_nodes` directly to `module.cluster-nodepool` in `blueprints/il5/gke-hardened` and exposes CIS node pool hardening inputs in `modules/gke-nodepool`, closing [#315](https://github.com/google/stellar-engine/issues/315).
* **docs:** fix stale Cloud Setup steps, a dead clone URL, committed conflict markers and private doc links ([#353](https://github.com/google/stellar-engine/issues/353)) ([5236231](https://github.com/google/stellar-engine/commit/5236231411d4fec25919f4b395ed1ac5b2d42c60))
  * Replaces placeholder clone URLs, committed merge conflict markers, private document links, and stale Cloud Setup group instructions across `README.md`, `docs/`, `fast/stages-aw/README.md`, and blueprint documentation.
* **security:** enforce Trivy SARIF severity filter and suppress false positives ([#342](https://github.com/google/stellar-engine/issues/342)) ([345616a](https://github.com/google/stellar-engine/commit/345616ac5c4f0c68fa4d3b1841233955649727ab))
  * Enables `limit-severities-for-sarif: true` and sample recipe `skip-dirs` on `aquasecurity/trivy-action` in `.github/workflows/ci.yml` and scopes `.trivyignore.yaml` rules to suppress false-positive Code Scanning alerts.


## [5.1.1](https://github.com/google/stellar-engine/compare/v5.1.0...v5.1.1) (2026-10-26)


### Bug Fixes

* **0-bootstrap:** let the Stage 0 folders inherit the logging settings ([#361](https://github.com/google/stellar-engine/issues/361)) ([0a140dd](https://github.com/google/stellar-engine/commit/0a140dd83e54d886b6817ad532c334f5fd789c1b))
  * Removes explicit `logging_settings` from `module.no-compliance-folder` and `module.branch-common-services-folder` in `fast/stages-aw/0-bootstrap/organization.tf` so Stage 0 child folders inherit the regional log storage location from `module.organization-logging` without triggering CMEK `kms_key_name` rejections inside Assured Workloads folders.
* **fast:** drop the size() guard from delegated grant conditions ([#358](https://github.com/google/stellar-engine/issues/358)) ([088a6ae](https://github.com/google/stellar-engine/commit/088a6aeafa5ad2cf57a6c96a02719a317465b102))
  * Removes the `api.getAttribute('iam.googleapis.com/modifiedGrantsByRole', []).size() > 0` CEL subexpression from delegated IAM role grant conditions across `fast/stages-aw/0-bootstrap` and `fast/stages-aw/1-resman` so IAM condition evaluation succeeds within the 12-operator Cloud IAM quota limit.
* **gem4gov-cli:** accept an all-digit suffix in the generate_id test ([#362](https://github.com/google/stellar-engine/issues/362)) ([d21e899](https://github.com/google/stellar-engine/commit/d21e89940d19730c5e9d39e57864be1741ca4de3))
  * Replaces `suffix.isalnum()` and `suffix.islower()` with `set(suffix) <= set(string.ascii_lowercase + string.digits)` in `tests/test_data_stores.py` and adds a deterministic unit test for all-digit random suffixes generated by `secrets.choice`.
* **modules/folder:** pass the folder number to the logging settings ([#359](https://github.com/google/stellar-engine/issues/359)) ([d74fa6e](https://github.com/google/stellar-engine/commit/d74fa6ead847cec24ed3253f6fd260c7ff434ac5))
  * Strips the `"folders/"` prefix via `local.folder_number = trimprefix(local.folder_id, "folders/")` in `modules/folder/logging.tf` so `google_logging_folder_settings.default` receives the bare numeric folder ID whether creating a new folder or referencing an existing folder.


## [5.1.0](https://github.com/google/stellar-engine/compare/v5.0.0...v5.1.0) (2026-10-26)


### Features

* **0-bootstrap:** support pre-created projects and workloads ([#355](https://github.com/google/stellar-engine/issues/355)) ([4c67f6b](https://github.com/google/stellar-engine/commit/4c67f6bbd2195c602fa2601cbf88c68477dea155))
  * Adds `var.project_deletion_policies` (`automation`, `billing`, `logging`) to `fast/stages-aw/0-bootstrap` and ignores `resource_settings` lifecycle changes on `google_assured_workloads_workload.primary` so imported pre-created Stage 0 projects and Assured Workloads workloads are not replaced during `terraform apply` or deleted during `terraform destroy`.
* **tests:** flatten test suite into tests/ and expand unit coverage ([#299](https://github.com/google/stellar-engine/issues/299)) ([5839cff](https://github.com/google/stellar-engine/commit/5839cffc815f5734dee055199c3efc6f64e8eacf))
  * Flattens `tests/gem4gov_cli/`, `tests/tools/`, and `tests/scripts/` into a single `tests/` directory, removes redundant wrapper scripts, and expands Python and shell unit test suites to 103 single-scenario Python tests and 90 shell tests.


### Bug Fixes

* **0-bootstrap:** use DENY condition on custom.kmsRotation so key destroy succeeds ([#284](https://github.com/google/stellar-engine/issues/284)) ([e107746](https://github.com/google/stellar-engine/commit/e107746e4fb6cbe4c8ce75f108984bf1279689d3))
  * Switches `custom.kmsRotation` in `fast/stages-aw/0-bootstrap/data/custom-constraint-policies/cloudkms.yaml` to an `action_type: DENY` condition (`has(resource.rotationPeriod) && resource.rotationPeriod > duration('7776000s')`) so KMS keys cannot exceed a 90-day rotation period while `terraform destroy` can clear `rotationPeriod` prior to key destruction.
* **blueprints:** apply Workbench notebook owners ([#338](https://github.com/google/stellar-engine/issues/338)) ([fc19ec4](https://github.com/google/stellar-engine/commit/fc19ec4eb3e6f4e2b9fb0b74cfd68713517b16af))
  * Wraps `var.notebooks[each.key].owner` as a single-element list `[var.notebooks[each.key].owner]` when set on `google_workbench_instance.playground` in `blueprints/fedramp-high/vertex-mlops/vertex.tf` instead of calling `tolist()` on a string, which previously failed type conversion and evaluated to `null`.
* **blueprints:** configure GitLab Cloud SQL private network ([#339](https://github.com/google/stellar-engine/issues/339)) ([7a5c594](https://github.com/google/stellar-engine/commit/7a5c5942463197b8e0bf03e6ce2a70e01ad14c99))
  * Passes `var.network_config.network_self_link` via `network_config.connectivity.psa_config.private_network` in `blueprints/third-party-solutions/gitlab/services.tf` instead of the undeclared `psa_configs` list attribute so the GitLab Cloud SQL instance attaches to the private VPC network.
* **blueprints:** return the il5/gke bastion external IP ([#343](https://github.com/google/stellar-engine/issues/343)) ([568f5a6](https://github.com/google/stellar-engine/commit/568f5a6f0b115a1139c3652b2e63b8a427168d54))
  * Reads `module.bastion-vm.external_ip` in `blueprints/il5/gke/outputs.tf` instead of the undeclared `network_interfaces` attribute so `bastion_vm_public_ip` returns the bastion external IP address when NAT is configured.
* **cli:** ignore deleted folders in the preflight folder check ([#356](https://github.com/google/stellar-engine/issues/356)) ([54943ac](https://github.com/google/stellar-engine/commit/54943ac498a8fe49ca97c030d410df1770eca8b1))
  * Filters folder searches by `state=ACTIVE` in `cli/src/stellar_engine/gcp/live.py` so `naming.folder` preflight checks ignore `DELETE_REQUESTED` folders left behind by prior Assured Workloads deletions.
* **fast:** omit log sink ingress without logging ([#340](https://github.com/google/stellar-engine/issues/340)) ([d0159cb](https://github.com/google/stellar-engine/commit/d0159cb40a3d5b29cd48ef8ce4deddb9afa5f968))
  * Gates the `"fast-org-log-sinks"` VPC Service Controls perimeter ingress policy reference on `var.logging != null` in `fast/stages-aw/3-security/vpc-sc.tf` so default perimeter configuration succeeds when `var.logging` is `null`.
* **gem4gov-cli:** handle empty data store lists and missing data store names ([#336](https://github.com/google/stellar-engine/issues/336)) ([80b7d4a](https://github.com/google/stellar-engine/commit/80b7d4a24669114345155af41e84f8ebab51a4c4))
  * Guards missing `name` fields and empty search data store lists in `blueprints/gemini-enterprise/gem4gov-cli/data_stores.py` and adds a container `HEALTHCHECK` instruction to `blueprints/gemini-enterprise/analytics/Dockerfile`.
* **gke:** enable shielded nodes by default and fix gke-hardened feature key ([#341](https://github.com/google/stellar-engine/issues/341)) ([a3c90fe](https://github.com/google/stellar-engine/commit/a3c90fed5efd9d1962f1e26da6cee248c2eaaa09))
  * Defaults `enable_features.shielded_nodes` to `true` in `modules/gke-cluster-standard` and `modules/gke-cluster-standard-se` and updates `blueprints/il5/gke-hardened/main.tf` from `enable_shielded_nodes` to `shielded_nodes` so GKE clusters enforce Shielded Nodes by default.
* **modules:** fix the datafusion-se README example and accelerators row ([#354](https://github.com/google/stellar-engine/issues/354)) ([28429c0](https://github.com/google/stellar-engine/commit/28429c0433f9eaeeadf97d5ad6d324042972eb02))
  * Updates the `modules/datafusion-se` README example to reference `datafusion-se` with `kms_key` and removes a blank line in `modules/datafusion-se/variables.tf` so `tools/tfdoc.py` renders the `accelerators` variable default accurately.


## [5.0.0](https://github.com/google/stellar-engine/compare/v4.2.0...v5.0.0) (2026-10-22)


### Breaking Changes

* **modules:** remove deprecated unreferenced cloud-run v1 module ([#298](https://github.com/google/stellar-engine/issues/298)) ([05f9084](https://github.com/google/stellar-engine/commit/05f9084c7fc46a264bd5f414a980cc5e6901e43b))
  * Removes the legacy `modules/cloud-run` v1 wrapper module and its `docs/tdd.md` and `modules/README.md` catalog references so all Cloud Run deployments standardize on `modules/cloud-run-v2` and `modules/cloud-run-v2-se`.
* **repo:** adopt snake_case resource and kebab-case module labels ([#310](https://github.com/google/stellar-engine/issues/310)) ([813e0a8](https://github.com/google/stellar-engine/commit/813e0a85715ae4813149d0f1f72aafc904a79ba7))
  * Renames Terraform resource labels to `snake_case` and module call labels to `kebab-case` across FAST stages and blueprints, adds `moved` blocks so existing Terraform states migrate without recreation, and enforces both conventions via `.tflint.hcl` and `.github/workflows/ci.yml`.


### Features

* **cli:** add the stellar command with preflight checks ([#305](https://github.com/google/stellar-engine/issues/305)) ([0fb5fcb](https://github.com/google/stellar-engine/commit/0fb5fcb3bf7970059353509b611e3cf8a7eadcca))
  * Introduces the `stellar` Python CLI under `cli/` with automated GCP organization, billing, IAM, quota, and regional compliance preflight checks and adds the `Stellar CLI Tests & Code Quality` workflow job in `.github/workflows/ci.yml`.
* **repo:** replace yapf with ruff, adopt 4-space Google Python Style Guide formatting, and run tooling in a locked uv Python 3.14 environment ([#302](https://github.com/google/stellar-engine/issues/302), [#323](https://github.com/google/stellar-engine/issues/323), [#325](https://github.com/google/stellar-engine/issues/325)) ([7595e07](https://github.com/google/stellar-engine/commit/7595e0790674569e6bc7056d5721fd410ab5e4b4), [17de1fa](https://github.com/google/stellar-engine/commit/17de1faf18b5d2b30007e3c530a5a858abfc6947), [faa743d](https://github.com/google/stellar-engine/commit/faa743dbb3b2dc94624c7f197bfbe44a8422ce63))
  * Migrates repository Python formatting and linting from `yapf` and `flake8` to `ruff==0.17.1` with 4-space indentation across 251 files, records the reformat commit in `.git-blame-ignore-revs`, and pins all test and lint dependencies in `pyproject.toml` and `uv.lock` on Python 3.14.
* **stages:** support essential_contacts maps, spoke_project_iam, and NGFW SSH key secrets ([#283](https://github.com/google/stellar-engine/issues/283)) ([d3f7d08](https://github.com/google/stellar-engine/commit/d3f7d08171ac52a718565da6b795f77ad44710ae))
  * Updates `0-bootstrap` to accept `essential_contacts` category maps, wires `spoke_project_iam` bindings into `2-networking-a-fedramp` and `2-networking-b-il5-ngfw`, and stores generated bastion and NGFW SSH private keys in Secret Manager instead of solely in Terraform state outputs.


### Bug Fixes

* **2-networking:** derive the IL5 NGFW landing gateway from the configured region ([#301](https://github.com/google/stellar-engine/issues/301)) ([5bee8f5](https://github.com/google/stellar-engine/commit/5bee8f5914c84978c0ac414dd756c380f23ff413))
  * Computes the default IL5 NGFW landing subnet gateway IP dynamically from `var.regions.primary` instead of hardcoding a `us-east4` CIDR address in `fast/stages-aw/2-networking-b-il5-ngfw/ngfw.tf`.
* **fast:** match stage-links.sh impersonation patterns to the real stage service accounts ([#300](https://github.com/google/stellar-engine/issues/300)) ([d8634b3](https://github.com/google/stellar-engine/commit/d8634b3b183c14b8c690d871ce3d2a740c128bbe))
  * Aligns the service account regex patterns in `fast/stage-links.sh` with the actual Stage 0 through Stage 3 automation service account emails so stage link generation resolves impersonation credentials reliably.
* **folder:** split CA_PROTECTED_B, IL5, HIPAA, and HITRUST in assured_workload_config validation ([#296](https://github.com/google/stellar-engine/issues/296)) ([41c89fb](https://github.com/google/stellar-engine/commit/41c89fb698316e823e5a07b62dfbb588c9a9b281))
  * Separates `CA_PROTECTED_B`, `IL5`, `HIPAA`, and `HITRUST` into distinct allowed strings in `modules/folder/variables.tf` so Assured Workloads folder configurations validate each compliance regime accurately.
* **gemini-enterprise:** harden analytics container permissions, variable validations, and token generation ([#285](https://github.com/google/stellar-engine/issues/285)) ([2b11211](https://github.com/google/stellar-engine/commit/2b112119e7563de3cd1202886e85d4efae3d8da0))
  * Runs the Gemini Enterprise analytics Streamlit container as a non-root user, validates `compliance_regime` and project inputs in `gemini-stage-0/variables.tf`, and hardens OAuth access token retrieval in `deploy.sh` and `gem4gov.py`.
* **modules:** fix health check and backend service configs in net-lb-ext, net-lb-int, and net-lb-proxy-int ([#297](https://github.com/google/stellar-engine/issues/297)) ([ad0370d](https://github.com/google/stellar-engine/commit/ad0370d6bba6ee62df83da593c46cac07ce1093a))
  * Corrects health check protocol blocks in `modules/net-lb-ext` and `modules/net-lb-int` to read `each.value` instead of undefined `var.health_check_config` attributes and removes unsupported attributes from `google_compute_region_backend_service` in `modules/net-lb-proxy-int`.
* **repo:** fix repo-wide lint failures, make tools/lint.sh fail closed, and enforce Repository Lint and Trivy misconfig scanning in CI ([#286](https://github.com/google/stellar-engine/issues/286), [#334](https://github.com/google/stellar-engine/issues/334)) ([e8c4616](https://github.com/google/stellar-engine/commit/e8c4616154fc2af4e3fa3684a6b5d45693460c57), [04d37e6](https://github.com/google/stellar-engine/commit/04d37e61634139393c7f33ec79937e7cf982610c))
  * Updates `tools/lint.sh` to track failing checks in `FAILED_CHECKS` and exit non-zero on any failure, sorts Terraform variable and output declarations and refreshes `tfdoc` tables across 83 module and blueprint files, adds or normalizes Apache 2.0 headers across 21 files, replaces `tfsec-pr-commenter-action` with `aquasecurity/trivy-action` misconfiguration scanning, and enforces `bash tools/lint.sh` via the `Repository Lint` job in `.github/workflows/ci.yml`.
* **scripts:** make deploy.sh exit on failure and honor no and skip answers ([#303](https://github.com/google/stellar-engine/issues/303)) ([39a1c6a](https://github.com/google/stellar-engine/commit/39a1c6a33bf9be08a5561f9ed692b08c3810da78))
  * Updates `scripts/common-functions.sh` and `scripts/deploy.sh` to propagate non-zero exit codes when stage commands fail and to respect `no` and `skip` confirmation responses during interactive deployment prompts.


## [4.2.0](https://github.com/google/stellar-engine/compare/v4.1.0...v4.2.0) (2026-10-17)


### Breaking Changes

* **gemini-enterprise:** relocate blueprint to blueprints/gemini-enterprise, remove us-regimes and experimental regime options, and remove var.auto_delete in bigtable ([#279](https://github.com/google/stellar-engine/issues/279)) ([22ca406](https://github.com/google/stellar-engine/commit/22ca406e867289f2e0738f0c8f6ed79372bdbd91))
  * Moves the Gemini Enterprise blueprint from `blueprints/fedramp-high/gemini-enterprise` to `blueprints/gemini-enterprise`, replaces legacy `US_REGIMES` and `EXPERIMENTAL` compliance regime options with `FEDRAMP_MODERATE`, `FEDRAMP_HIGH`, `IL4`, `IL5`, and `NONE`, and removes the unused `auto_delete` variable from `blueprints/fedramp-high/bigtable/variables.tf` so callers must update module paths and `terraform.tfvars` inputs.


### Features

* **gemini-enterprise:** add BigQuery datastore import and license retract/assign subcommands ([#280](https://github.com/google/stellar-engine/issues/280)) ([c6eafa9](https://github.com/google/stellar-engine/commit/c6eafa9f0c607a8ab60f636efa4e4854cb2508c5))
  * Implements the `bigquery` branch in `import_documents_helper` with `--dataset-id`, `--table-id`, and `--id-field` options on `gem4gov datastore import`, and adds `gem4gov license retract`, `gem4gov license assign`, and `gem4gov license unassign` subcommands so operators can ingest BigQuery tables and manage billing account and `userStores` license seats from the CLI.
* **gemini-enterprise:** harden Brownfield CMEK discovery, identity checks, and Stage 1 VPC and SSL ([#281](https://github.com/google/stellar-engine/issues/281)) ([85efc5f](https://github.com/google/stellar-engine/commit/85efc5f3a8e0433edf8cf3fd30b39a9af3b8ec3d))
  * Updates `blueprints/gemini-enterprise/deploy.sh` and `gemini-stage-1/load_balancer.tf` to discover the Stage 3 security project (`${PREFIX}-${ENVIRONMENT}-sec-core-0`) and regional KMS keyrings in brownfield mode, consolidates Cloud Identity group validation into the identity step, replaces the silent `try()` fallback on `use_shared_vpc` with explicit VPC and subnet preconditions, and adds `ssl_certificate_path` and `ssl_private_key_path` variables to upload self-managed regional SSL certificates from local PEM files.
* **gemini-enterprise:** relocate blueprint and add multi-regime compliance support ([#279](https://github.com/google/stellar-engine/issues/279)) ([22ca406](https://github.com/google/stellar-engine/commit/22ca406e867289f2e0738f0c8f6ed79372bdbd91))
  * Relocates `blueprints/fedramp-high/gemini-enterprise` to `blueprints/gemini-enterprise` and updates `gemini-stage-0`, `deploy.sh`, and `gem4gov.py` to support `FEDRAMP_MODERATE`, `FEDRAMP_HIGH`, `IL4`, `IL5`, and `NONE` with regime-aware KMS protection levels and service gating when deploying across regulated boundaries.


### Bug Fixes

* **0-bootstrap:** resolve logging circular dependency in bootstrap ([#278](https://github.com/google/stellar-engine/issues/278)) ([ae0838f](https://github.com/google/stellar-engine/commit/ae0838fccf0063120e0d13b1febf8279546a0d64))
  * Sets `local.locations.logging` directly to `var.regions.primary` in `fast/stages-aw/0-bootstrap/main.tf` instead of referencing `local.checklist.location` to break the circular dependency between `module.organization-logging`, `local.checklist`, and `module.automation-project` during Stage 0 initialization.
* **modules:** fix IAM key delimiters, log filters, and conditions in custom modules ([#275](https://github.com/google/stellar-engine/issues/275)) ([c4f60fb](https://github.com/google/stellar-engine/commit/c4f60fb7207ac03803cb1a9c19237d8cbc8250cd))
  * Exposes `var.notification_channels` and uses `each.key` for alert condition display names in `modules/cis-log-alerts`, fixes operator precedence parentheses in the `project-owner-log` filter in `modules/cis-log-metrics`, corrects the inverted `create_service_networking_connection` ternary in `modules/intrusion-detection-system`, uses `//` delimiters for `iam-bpa` keys in `modules/organization-se`, and wires dynamic IAM `condition` blocks into `modules/spanner-instance-se` so custom modules evaluate bindings and alerts accurately.
* **security:** harden IAM conditions, Terraform modules, FAST stages, and blueprints ([#274](https://github.com/google/stellar-engine/issues/274)) ([c7353a3](https://github.com/google/stellar-engine/commit/c7353a3991d1e2fedf065f2fb3588c8e10dc5779))
  * Guards delegated IAM role grant CEL conditions against vacuous `hasOnly()` evaluation in `0-bootstrap` and `3-security`, excludes Stage 0 bootstrap service accounts from cross-stage `serviceAccountAdmin` and `serviceAccountTokenCreator` bindings, converts numeric organization IDs via `tostring()` in `checklist.tf`, restricts generated credential and variable files to `0600` permissions, sets `rule_3` in `gemini-stage-0/cloudarmor.tf` to `deny(403)`, passes bearer tokens to `curl` via standard input in `gem4gov.py` and `deploy.sh`, and hardens repository tooling against path traversal, CSV injection, and SSRF.


## [4.1.0](https://github.com/google/stellar-engine/compare/v4.0.1...v4.1.0) (2026-09-28)


### Features

* **fast:** surface stage IAM impersonation context and stale env warnings ([#264](https://github.com/google/stellar-engine/issues/264)) ([7f35560](https://github.com/google/stellar-engine/commit/7f3556091ade0c045d4b55614aecf2842fc355f6))
  * Prints the active automation service account for the target stage in `stage-links.sh`, warns when `GOOGLE_IMPERSONATE_SERVICE_ACCOUNT` or `CLOUDSDK_AUTH_IMPERSONATE_SERVICE_ACCOUNT` is set in the shell, and documents how to troubleshoot cross-stage `403 Forbidden` impersonation errors in `docs/ddg.md`.
* **scripts:** add Windows shell pre-flight check and WSL2 documentation ([#263](https://github.com/google/stellar-engine/issues/263)) ([5cd0bf2](https://github.com/google/stellar-engine/commit/5cd0bf26cadd93156c26d8c7bb158e7a956fd5da))
  * Detects non-WSL Windows shells (Git Bash/MSYS2, Cygwin) before running deployment scripts to prevent symlink and path translation failures, and documents WSL2, Cloud Shell, and Dev Container setup for Windows users.


### Bug Fixes

* **0-bootstrap:** fix org policy parameter encoding and provision logging CMEK settings ([#268](https://github.com/google/stellar-engine/issues/268)) ([13e2e87](https://github.com/google/stellar-engine/commit/13e2e87d2114d473841c1e8c1a3787efe4414bbe))
  * Avoids double-JSON-encoding string parameters in organization policy rules and reads `google_logging_project_settings` on the log-export project first so its Cloud Logging CMEK service agent exists before granting KMS permissions and creating CMEK log buckets.
* **0-bootstrap:** order folders and projects after organization logging settings ([#262](https://github.com/google/stellar-engine/issues/262)) ([b8da03f](https://github.com/google/stellar-engine/commit/b8da03f577cfefcf9d66218c4ac3177024d07fe1))
  * Ensures organization-level Cloud Logging CMEK settings are applied before creating Stage 0 folders and projects so newly created resources inherit the required logging configuration on first apply.
* **2-networking:** fix NVA routing, Spot default, firewall policy prefix, and peering stagger ([#269](https://github.com/google/stellar-engine/issues/269)) ([f43b0a1](https://github.com/google/stellar-engine/commit/f43b0a143c3ec005ab216c7059a81d9b3d35cfc8))
  * Generates NVA routes across all tenant subnets instead of only the first, defaults NVA instances to standard on-demand VMs (`nva_spot_vms = false`), prefixes default hierarchical firewall policy names with `${var.prefix}-net-default`, and ties VPC peering sleep delays to each spoke network instance.
* **blueprints:** enable required service APIs and enforce 30-char ID preconditions ([#271](https://github.com/google/stellar-engine/issues/271)) ([33be48b](https://github.com/google/stellar-engine/commit/33be48b942a142d48ed3e86ea30b6c537d135032))
  * Explicitly enables `appengine.googleapis.com` and `sqladmin.googleapis.com` before provisioning App Engine and Cloud SQL resources, and adds Terraform lifecycle preconditions to fail early with a clear error when generated project or service account IDs exceed GCP's 30-character limit.
* **deploy.sh:** match storage_viewer's real role ID and reject an invalid Stage 2 choice ([#243](https://github.com/google/stellar-engine/issues/243)) ([397fc2e](https://github.com/google/stellar-engine/commit/397fc2ee6b3c1a61b799fe6a627d5821a81de3dc))
  * Filters out the `storage_viewer` custom organization role using its actual snake_case ID during Stage 0 pre-flight checks and exits with an error if an invalid option is entered at the Stage 2 networking prompt.
* **fast:** pass terraform validate output via env in github-script ([#260](https://github.com/google/stellar-engine/issues/260)) ([6689e2a](https://github.com/google/stellar-engine/commit/6689e2a53f16b6254b61f3f6e8535b01a8fbeaf1))
  * Passes `terraform validate` stdout through an environment variable (`process.env.VALIDATE`) in generated GitHub Actions workflow templates to prevent special characters or backticks in validation output from breaking the PR comment script.
* **gemini-enterprise:** enforce compliance settings, validate API patches, and improve deploy script ([#270](https://github.com/google/stellar-engine/issues/270)) ([a48e0ed](https://github.com/google/stellar-engine/commit/a48e0ed36f149db6a9295e7c6dd7bd1bb26677a0))
  * Removes immutable `disableAnalytics` fields from Discovery Engine `PATCH` requests, respects `compliance_regime` and `access_time_zone` settings across Terraform and `gem4gov.py`, validates HTTP responses when patching observability and assistant configs, and updates `deploy.sh` to check the tenant IaC state bucket and reuse compatible local Terraform binaries before invoking `tfenv`.

## [4.0.1](https://github.com/google/stellar-engine/compare/v4.0.0...v4.0.1) (2026-09-17)


### Bug Fixes

* **deploy.sh:** remove kms_project_id and us_keyring_name from gemini-stage-0 tfvars ([#234](https://github.com/google/stellar-engine/issues/234)) ([d843aec](https://github.com/google/stellar-engine/commit/d843aec5243d0207c048df819084b80babe307e1)), closes [#229](https://github.com/google/stellar-engine/issues/229)
  * Resolves a Terraform plan failure where `deploy.sh` generated deprecated KMS arguments that were previously removed from `gemini-stage-0/variables.tf`.
* **kms:** use regime-aware local for kms_protection_level and propagate to downstream stages ([#233](https://github.com/google/stellar-engine/issues/233)) ([a307933](https://github.com/google/stellar-engine/commit/a307933b199d83e678cdc393eb4dbcf9ae18e56c))
  * Automatically aligns Cloud KMS protection levels with compliance regimes (e.g. FedRAMP High HSM vs. standard software keys) and passes the configuration across downstream stages 1, 2, and 3.

## [4.0.0](https://github.com/google/stellar-engine/compare/v3.0.0...v4.0.0) (2026-09-10)


### Breaking Changes

* **2-networking-a-fedramp:** follow the 2-networking-a-fedramp directory rename ([#214](https://github.com/google/stellar-engine/issues/214)) ([dca2f72](https://github.com/google/stellar-engine/commit/dca2f7259283c9e8353cfd2cbf16bc08818bfa36))
  * Updates `scripts/deploy.sh`, `scripts/destroy.sh`, `scripts/restore.sh`, and `scripts/clean.sh` to reference `fast/stages-aw/2-networking-a-fedramp` after the directory rename from `2-networking-a-fedramp-high` so Stage 2 FedRAMP automation scripts do not exit on a missing path.
* **3-security,postgresql:** remove unused variables and require common_services_folder, envs_folders, regions, and tenant_accounts in 3-security ([#207](https://github.com/google/stellar-engine/issues/207)) ([5949fa7](https://github.com/google/stellar-engine/commit/5949fa7ecd1e4cfc11910df2befdc7153b985a86))
  * Removes unreferenced `core_project_id`, `google_compute_global_address_name`, and `subnetwork_name` variables from `blueprints/il5/postgresql` and requires `common_services_folder`, `envs_folders`, `regions`, and `tenant_accounts` in `fast/stages-aw/3-security/variables.tf` so variable declarations match actual resource references.
* **gemini-enterprise:** remove kms_project_id and us_keyring_name from Stage 0 variables ([#210](https://github.com/google/stellar-engine/issues/210)) ([7a32639](https://github.com/google/stellar-engine/commit/7a3263937def0e43167d0fc351fb96954d1a057c))
  * Removes unused `kms_project_id` and `us_keyring_name` variable declarations from `blueprints/fedramp-high/gemini-enterprise/gemini-stage-0/variables.tf` after moving CMEK discovery to regional and multi-region keyrings.


### Features

* **fast:** introduce configurable force_destroy for GCS buckets and enable NGFW bucket versioning ([#226](https://github.com/google/stellar-engine/issues/226)) ([6d7d08c](https://github.com/google/stellar-engine/commit/6d7d08c0997b9aea19d9866434dfc2bc5a5ecbc5)), closes [#56](https://github.com/google/stellar-engine/issues/56)
  * Adds a configurable `force_destroy` variable defaulting to `false` across 10 Cloud Storage buckets in `fast/stages-aw/` and enables object versioning on `ngfw-bootstrap-bucket` in `2-networking-b-il5-ngfw/ngfw.tf` to protect state, logging, and bootstrap buckets from accidental deletion.


### Bug Fixes

* **0-bootstrap:** correct default log retention ([#218](https://github.com/google/stellar-engine/issues/218)) ([61fd227](https://github.com/google/stellar-engine/commit/61fd227d626ecfc96ab3d9f0b2956387d5b1725e))
  * Updates the log retention comment in `fast/stages-aw/0-bootstrap/terraform.tfvars.sample` to reflect the 365-day default of `logging_bucket_retention` instead of an outdated 30-day default.
* **0-bootstrap:** declare billing_override, fix the assured_workload output, align the prefix limit ([#213](https://github.com/google/stellar-engine/issues/213)) ([1ce9c3f](https://github.com/google/stellar-engine/commit/1ce9c3f30d6516ea6c397d35a3e369897472899e))
  * Declares `billing_override` in `fast/stages-aw/0-bootstrap/variables.tf`, removes the duplicate `folders/` prefix from the `assured_workload` output when `assured_workloads.regime` is unspecified, and aligns prefix length documentation with the 7-character validation limit.
* **0-bootstrap:** fix Assured Workloads folder resolution, CMEK logging buckets, and KMS IAM bindings ([#220](https://github.com/google/stellar-engine/issues/220)) ([f78ddd2](https://github.com/google/stellar-engine/commit/f78ddd241b961a6bf1f69d15625a2895467709d4))
  * Wraps consumer folder formatting in `try()` in `modules/folder/main.tf`, removes duplicate keyring-level logging IAM bindings in `fast/stages-aw/0-bootstrap/kms.tf`, adds `depends_on = [module.logging-kms]` to Stage 0 log export destinations, and normalizes custom organization policy constraint names in `modules/organization-se` to prevent race conditions and malformed resource IDs during initial apply.
* **0-bootstrap:** take the organization id explicitly in import.sh ([#215](https://github.com/google/stellar-engine/issues/215)) ([76443c9](https://github.com/google/stellar-engine/commit/76443c994fc33ac62d5fd2808386f73cff043743))
  * Accepts the target organization ID explicitly via CLI argument or `ORGANIZATION_ID` in `fast/stages-aw/0-bootstrap/import.sh` instead of unconditionally reading `gcloud organizations list`, preventing multi-organization output from corrupting generated `imports.tf` blocks.
* **1-resman:** update 1-resman tfvars sample to align with TDD example ([#78](https://github.com/google/stellar-engine/issues/78)) ([fb15e61](https://github.com/google/stellar-engine/commit/fb15e6155f448139ab6d9ccc61b1465148c4e9c7))
  * Updates `fast/stages-aw/0-bootstrap/terraform.tfvars.sample`, `fast/stages-aw/1-resman/terraform.tfvars.sample`, and `docs/ddg.md` to use consistent placeholder values and document the 7-character prefix limit so sample inputs pass validation out of the box.
* **2-networking-a-fedramp:** encrypt NVA boot disk with the vdss KMS key ([#211](https://github.com/google/stellar-engine/issues/211)) ([1b0aa34](https://github.com/google/stellar-engine/commit/1b0aa3425bad7182d782948973cbca752d2bbfb2)), closes [#193](https://github.com/google/stellar-engine/issues/193)
  * Passes the regional `vdss` Cloud KMS key to the NVA instance template boot disk configuration in `fast/stages-aw/2-networking-a-fedramp/nva.tf` so FedRAMP network virtual appliances use CMEK encryption.
* **2-networking-a-fedramp:** validate proxy_subnets and tenant subnets up front ([#216](https://github.com/google/stellar-engine/issues/216)) ([29715f2](https://github.com/google/stellar-engine/commit/29715f206784ab8599fcfed3378f4b25655ae549))
  * Adds plan-time `validation` blocks in `fast/stages-aw/2-networking-a-fedramp/variables.tf` verifying that `proxy_subnets` defines each environment key and that each environment defines at least one tenant subnet in `regions.primary` so missing inputs fail fast at plan time instead of raising `Invalid index` errors inside module resources.
* **3-security:** apply kms_protection_level to keys that set no version_template ([#212](https://github.com/google/stellar-engine/issues/212)) ([ec82b55](https://github.com/google/stellar-engine/commit/ec82b554261054a7a0eff6d8d10e6633ed93e4ca))
  * Applies `var.kms_protection_level` per key in `fast/stages-aw/3-security/core-prod.tf` and `core-dev.tf` so keys without an explicit `version_template` inherit the stage-wide protection level instead of defaulting to `SOFTWARE`.
* **cloudsql-instance:** always emit disabled psc_config ([#200](https://github.com/google/stellar-engine/issues/200)) ([fa14625](https://github.com/google/stellar-engine/commit/fa14625ed8d7e5cf577bcec399c5658d271f3206))
  * Emits `ip_configuration.psc_config` unconditionally on Cloud SQL primary and replica instances in `modules/cloudsql-instance/main.tf` so Terraform manages the disabled SQL Admin default without perpetual plan drift.
* **deploy.sh:** initialise ENABLE_MODEL_ARMOR_FLAG so IL4/IL5 don't abort on an empty jq argument ([#204](https://github.com/google/stellar-engine/issues/204)) ([68cf596](https://github.com/google/stellar-engine/commit/68cf5961baad865d642cbf1713a66d42f18ca6ee))
  * Initializes `ENABLE_MODEL_ARMOR_FLAG=false` before the compliance regime branch in `blueprints/fedramp-high/gemini-enterprise/deploy.sh` so IL4 and IL5 deployments do not abort on an empty `jq --argjson` argument.
* **deploy.sh:** remove false Assured Workload validation confirmation ([#221](https://github.com/google/stellar-engine/issues/221)) ([9578437](https://github.com/google/stellar-engine/commit/9578437bd83d8e9894343630861176dec31ca581)), closes [#134](https://github.com/google/stellar-engine/issues/134)
  * Replaces the premature Assured Workloads validation confirmation banner in `blueprints/fedramp-high/gemini-enterprise/deploy.sh` with a prompt reminding operators to review and apply folder updates in the Cloud Console before continuing.
* **deploy.sh:** replace instead of append gemini_apps assignment ([#223](https://github.com/google/stellar-engine/issues/223)) ([87d1efb](https://github.com/google/stellar-engine/commit/87d1efbde22ff2f05f89f5c26bf1fe991b35a830)), closes [#178](https://github.com/google/stellar-engine/issues/178)
  * Updates `blueprints/fedramp-high/gemini-enterprise/deploy.sh` to replace any existing `gemini_apps` block in `gemini-stage-0/terraform.tfvars` instead of appending duplicate attribute definitions on re-runs.
* **deploy.sh:** set COMPLIANCE_REGIME=NONE for regime option 4 instead of leaving it empty ([#203](https://github.com/google/stellar-engine/issues/203)) ([36f7651](https://github.com/google/stellar-engine/commit/36f7651193d67c779f7717bd03b68a694f5d7991))
  * Sets `COMPLIANCE_REGIME=NONE` when selecting option 4 in `blueprints/fedramp-high/gemini-enterprise/deploy.sh` so downstream Model Armor and compliance configuration prompts evaluate a non-empty regime value.
* **discovery-engine:** grant Discovery Engine service agent objectViewer on corpus bucket ([#219](https://github.com/google/stellar-engine/issues/219)) ([69b9a58](https://github.com/google/stellar-engine/commit/69b9a582ba6d2a142ce41ea3056bd863377238e7)), closes [#145](https://github.com/google/stellar-engine/issues/145)
  * Grants `roles/storage.objectViewer` on GCS corpus buckets to the Discovery Engine service agent in `gemini-stage-0/discovery-engine.tf` so `gem4gov datastore import` can read and index documents without `PERMISSION_DENIED` errors.
* **gem4gov:** name disableAnalytics in the engine updateMask so update-compliance applies it ([#201](https://github.com/google/stellar-engine/issues/201)) ([6afb24a](https://github.com/google/stellar-engine/commit/6afb24aa691a4dcfb8a9ee20c34c96617298425d))
  * Includes `disableAnalytics` in the Discovery Engine `PATCH` `updateMask` in `gem4gov-cli/gem4gov.py` so `update-compliance` applies analytics opt-out settings.
* **gem4gov:** stop update-compliance stripping the Model Armor binding from customerPolicy ([#205](https://github.com/google/stellar-engine/issues/205)) ([45fe5d3](https://github.com/google/stellar-engine/commit/45fe5d34e7202fc5a24673ba078b36ab88bbd906))
  * Removes `customerPolicy` from the assistant `PATCH` `updateMask` and payload in `gem4gov-cli/gem4gov.py` during `update-compliance` so existing `modelArmorConfig` bindings applied by `deploy.sh` are preserved.
* **gemini-enterprise:** align stage-0 tfvars sample and make stage-1 internal subnet lookup configurable ([#209](https://github.com/google/stellar-engine/issues/209)) ([1b1bb1a](https://github.com/google/stellar-engine/commit/1b1bb1ae70fec187d70dc349a1ffb0762e6e53e5))
  * Aligns `gemini-stage-0/terraform.tfvars.sample` with current `gcs_data_store_configs` and `bq_data_store_configs` schemas and adds a configurable `subnet_name` variable in `gemini-stage-1` so internal load balancer subnet lookups resolve across both Shared VPC and greenfield deployments.
* **gemini-enterprise:** clean up dead variables, redundant CLI definitions, and prompt wording ([#206](https://github.com/google/stellar-engine/issues/206)) ([d7d47e0](https://github.com/google/stellar-engine/commit/d7d47e0602d03dc1ce435ac11785af38234988fd))
  * Removes the duplicate `license` command group in `gem4gov.py`, clarifies the datastore onboarding prompt, deletes deprecated `gemini_config_id` from `gemini-stage-1/terraform.tfvars.sample`, and drops unused KMS variables from `gemini-stage-0/variables.tf` so CLI subcommands and sample variable files match current schemas.
* **gemini-enterprise:** parse hyphenated tenant ids and the FAST tenant bucket name in brownfield discovery ([#217](https://github.com/google/stellar-engine/issues/217)) ([60a8138](https://github.com/google/stellar-engine/commit/60a813873e67b0a26f42c0a4cd417f99298c77a5))
  * Updates brownfield project discovery in `blueprints/fedramp-high/gemini-enterprise/deploy.sh` to parse hyphenated FAST tenant identifiers and look up the `<prefix>-tn-<env>-<tenant>-0` state bucket created by `1-resman` instead of failing to detect existing tenant infrastructure.
* **gemini-enterprise:** resolve stage-0 teardown, internal VIP sharing, and access day bounds ([#225](https://github.com/google/stellar-engine/issues/225)) ([2bec226](https://github.com/google/stellar-engine/commit/2bec226eb6c29f49fc19ee987df3a0a4d12ec786)), closes [#174](https://github.com/google/stellar-engine/issues/174) [#185](https://github.com/google/stellar-engine/issues/185) [#186](https://github.com/google/stellar-engine/issues/186)
  * Sets `delete_contents_on_destroy = true` on the analytics BigQuery dataset in `gemini-stage-0`, configures `purpose = "SHARED_LOADBALANCER_VIP"` on the internal load balancer address in `gemini-stage-1`, and enforces `0..6` validation bounds for CEL `getDayOfWeek()` access policy variables so stage teardown, port 80 and 443 VIP sharing, and day-of-week access levels succeed without errors.
* **gemini-stage-0:** enable modelarmor.googleapis.com so terraform apply doesn't fail on a disabled API ([#202](https://github.com/google/stellar-engine/issues/202)) ([c0caf46](https://github.com/google/stellar-engine/commit/c0caf4635042650cd7e73633e11f7a9277e97889))
  * Adds `modelarmor.googleapis.com` to `restricted_services` in `gemini-stage-0/main.tf` so the Model Armor API is enabled before provisioning `google_model_armor_template` resources.
* **load_balancer:** guard keys() indexing against empty gemini_apps map ([#224](https://github.com/google/stellar-engine/issues/224)) ([2ad56c2](https://github.com/google/stellar-engine/commit/2ad56c218d21f703f1ce4738c852812823197fbe)), closes [#181](https://github.com/google/stellar-engine/issues/181)
  * Guards `keys(var.gemini_apps)` indexing with a `first_gemini_widget_id` local in `gemini-stage-1/load_balancer.tf` so Terraform plans succeed when `gemini_apps` is empty.
* **org-policies,docs:** add essential contacts policy parameters and document blueprint deployer permissions ([#210](https://github.com/google/stellar-engine/issues/210)) ([7a32639](https://github.com/google/stellar-engine/commit/7a3263937def0e43167d0fc351fb96954d1a057c))
  * Adds Essential Contacts allowed domain parameters to `fast/stages-aw/0-bootstrap/data/custom-org-policies/platform_policy.yaml` and documents required deployer IAM permissions and service account impersonation in the App Engine and PostgreSQL blueprint READMEs so verified organization contacts and blueprint deployers succeed out of the box.
* **quality:** resolve CodeQL unused local variables and add Python and shell test suites ([#222](https://github.com/google/stellar-engine/issues/222)) ([ed9adbf](https://github.com/google/stellar-engine/commit/ed9adbff347626bc0937932f6bb8f2dedf4c032d))
  * Removes 16 unused local variables across `gem4gov-cli` and `tools/*.py` to satisfy CodeQL `py/unused-local-variable` checks and adds automated Python unit tests, shell script syntax and unit test suites, and `tools/run_tests.sh` in `.github/workflows/ci.yml` so regressions are caught in CI.
* **stages,blueprints:** document 3-security KMS opt-in behavior and update postgresql PSA requirements ([#208](https://github.com/google/stellar-engine/issues/208)) ([df47667](https://github.com/google/stellar-engine/commit/df47667dd9aa11268df867b82de8cec7042c12b5))
  * Documents opt-in Cloud KMS key creation and adds `terraform.tfvars.sample` in `fast/stages-aw/3-security`, and documents Private Service Access VPC peering prerequisites in `blueprints/il5/postgresql/README.md` so operators configure Stage 3 keyrings and PSA networking before applying.


## [3.0.0](https://github.com/google/stellar-engine/compare/v2.13.0...v3.0.0) (2026-08-10)


### Breaking Changes

* **fast:** rename fast/stages-aw/2-networking-a-fedramp-high to fast/stages-aw/2-networking-a-fedramp and add FedRAMP Moderate support ([#162](https://github.com/google/stellar-engine/issues/162)) ([7033b8c](https://github.com/google/stellar-engine/commit/7033b8cc975ee929c5cd961e0a2b96d284669bca))
  * Renames `fast/stages-aw/2-networking-a-fedramp-high` to `fast/stages-aw/2-networking-a-fedramp`, adds FedRAMP Moderate support across FAST Assured Workloads stages, and parameterizes Cloud KMS key protection levels by compliance regime so callers can deploy either FedRAMP Moderate or FedRAMP High landing zones.


### Features

* **compute-mig:** expose instance_lifecycle_policy for managed instance group auto-healing repairs ([#97](https://github.com/google/stellar-engine/issues/97)) ([5cf518a](https://github.com/google/stellar-engine/commit/5cf518a4ff7918e541af8dc9b19a4367e37f0d26))
  * Exposes an optional `instance_lifecycle_policy` block with `force_update_on_repair` and `default_action_on_failure` in `modules/compute-mig` so managed instance group auto-healing repairs apply updated instance templates automatically.
* **net-lb-app-ext-regional:** add strong session affinity cookie support on regional external application load balancers ([#96](https://github.com/google/stellar-engine/issues/96)) ([ce3cb01](https://github.com/google/stellar-engine/commit/ce3cb01491b6d9ade58da8a649c6f10112e7f2a7))
  * Adds `strong_session_affinity_cookie` configuration and validation when `session_affinity` is set to `STRONG_COOKIE_AFFINITY` on regional external application load balancer backend services in `modules/net-lb-app-ext-regional`.


### Bug Fixes

* **ci:** introduce automated Terraform formatting, linting, and security scanning workflow ([#172](https://github.com/google/stellar-engine/issues/172)) ([db567c1](https://github.com/google/stellar-engine/commit/db567c1bb4bd586edc98c6c65544a2b1b7cb2613))
  * Adds `.github/workflows/ci.yml` with explicit least-privilege `GITHUB_TOKEN` permissions to run `terraform fmt`, `terraform validate`, `tflint`, `tfsec`, `trivy`, `shellcheck`, `black`, and `flake8` checks on pull requests and pushes to `main`.
* **deploy.sh:** enable Cloud Identity and Vertex AI APIs automatically during deployment ([#163](https://github.com/google/stellar-engine/issues/163)) ([c47be72](https://github.com/google/stellar-engine/commit/c47be72bfc4283d1e2b1132e4be83317d8354d93))
  * Automatically enables `cloudidentity.googleapis.com` and `aiplatform.googleapis.com` during Gemini Enterprise deployment in `blueprints/fedramp-high/gemini-enterprise/deploy.sh` so API activation prerequisites do not block initial onboarding.
* **docs:** centralize deployment prerequisites, relocate naming convention guide under docs/, and update READMEs for FedRAMP Moderate ([#173](https://github.com/google/stellar-engine/issues/173)) ([f64ce6c](https://github.com/google/stellar-engine/commit/f64ce6cd116fa6ecf5f96c8ba99fc44aafa3411e))
  * Updates root, stage, and networking READMEs for FedRAMP Moderate support, renames networking architecture diagrams, and resolves 84 broken relative documentation links across stages, modules, and blueprints so repository navigation links resolve cleanly.
* **gem4gov:** use testIamPermissions instead of getIamPolicy in check_roles to support group-inherited IAM bindings ([#166](https://github.com/google/stellar-engine/issues/166)) ([5f672e3](https://github.com/google/stellar-engine/commit/5f672e3cb02b57694c5ab5f21d87623a5a0971d4))
  * Replaces `getIamPolicy` role name matching with `testIamPermissions` in `gem4gov-cli` `check_roles()` so operators granted permissions through Google Groups, custom roles, or inherited bindings pass pre-flight validation.


## [2.13.0](https://github.com/google/stellar-engine/compare/v2.12.0...v2.13.0) (2026-07-31)


### Breaking Changes

* **gemini-enterprise:** remove var.gemini_config_id from Stage 1 and provision Gemini Enterprise applications via Terraform ([#150](https://github.com/google/stellar-engine/issues/150)) ([0068ff7](https://github.com/google/stellar-engine/commit/0068ff7c663641b6ea1f8e4ff926efff2b0e3d95))
  * Removes `var.gemini_config_id` from `gemini-stage-1` and migrates Gemini Enterprise application creation and engine feature configuration into `gemini-stage-0/discovery-engine.tf` so Stage 0 provisions Discovery Engine applications declaratively before Stage 1 runs.


### Features

* **0-bootstrap:** add optional billing account budgets for the Assured Workloads folder ([bce87f8](https://github.com/google/stellar-engine/commit/bce87f84b1fadbe033c158e7359ad10f31193738))
  * Adds `fast/stages-aw/0-bootstrap/budgets.tf` and `var.billing_budget` to provision optional Cloud Billing budgets and alert thresholds scoped to the Assured Workloads folder.
* **ci:** add automated monthly minor release workflow and release cadence documentation ([#165](https://github.com/google/stellar-engine/issues/165)) ([8f5b67a](https://github.com/google/stellar-engine/commit/8f5b67a69686f0300d9a73662e890222f88b271d))
  * Adds `.github/workflows/monthly-minor-tag-release.yml` to automate monthly minor version tagging and GitHub Release creation.
* **gemini-enterprise:** configure Model Armor for FedRAMP High deployments ([#150](https://github.com/google/stellar-engine/issues/150)) ([0068ff7](https://github.com/google/stellar-engine/commit/0068ff7c663641b6ea1f8e4ff926efff2b0e3d95))
  * Configures Model Armor templates and floor settings via Terraform in `blueprints/fedramp-high/gemini-enterprise/gemini-stage-0` so FedRAMP High deployments enforce prompt and response screening.


### Bug Fixes

* **0-bootstrap:** default organization log sinks to Cloud Logging buckets with a configurable 365-day retention period for regulatory compliance ([#127](https://github.com/google/stellar-engine/issues/127)) ([2dc67ca](https://github.com/google/stellar-engine/commit/2dc67cacdeccc20604c94ff13f8855fa280af97f))
  * Adds `var.logging_bucket_retention` defaulting to 365 days in `fast/stages-aw/0-bootstrap/variables.tf` so organization log sinks meet NIST SP 800-53 AU-11 retention requirements out of the box.
* **docs:** add ATO compliance reference artifacts, network architecture diagrams, and Stage 3 audit logging guidance in the Detailed Deployment Guide ([#130](https://github.com/google/stellar-engine/issues/130)) ([a08441e](https://github.com/google/stellar-engine/commit/a08441ed8ab26de6b018761c3e9f5f010f46140f))
  * Replaces the Stage 3 placeholder in `docs/ddg.md` with guidance on default audit log routing, 365-day log retention defaults, customization variables, and Pub/Sub SIEM export transitions so operators can configure compliant log retention and export.
* **gem4gov:** handle existing CMEK keys gracefully during Gemini Enterprise onboarding ([0c0b9eb](https://github.com/google/stellar-engine/commit/0c0b9eba7af2b7c03c95b612e59e0146d8ed4d91))
  * Handles pre-existing Cloud KMS keys gracefully during Gemini Enterprise onboarding in `blueprints/fedramp-high/gemini-enterprise/gem4gov-cli/gem4gov.py` instead of exiting on a conflict error.


## [2.12.0](https://github.com/google/stellar-engine/compare/v2.11.0...v2.12.0) (2026-06-22)


### Breaking Changes

* **fast:** replace data/cidrs.yaml networking file inputs with var.cidrs in tfvars ([#66](https://github.com/google/stellar-engine/issues/66)) ([429ab04](https://github.com/google/stellar-engine/commit/429ab04de782463ac28375d6207b76827bd100a0))
  * Replaces static `data/cidrs.yaml` file reads in Stage 2 networking with the `var.cidrs` input variable in `terraform.tfvars` so subnet and peering CIDR ranges are configured directly via Terraform variables.


### Features

* **0-bootstrap:** allow custom parameters on managed organization policy constraints ([#93](https://github.com/google/stellar-engine/issues/93)) ([606979f](https://github.com/google/stellar-engine/commit/606979f69ceb4c203045815fd5e5151b92988a4a))
  * Forwards custom `parameters` definitions on managed organization policy rules in `fast/stages-aw/0-bootstrap/organization.tf` so parameterized constraints such as Essential Contacts allowed domains are applied to GCP.
* **docs:** add incident response runbook template and align naming convention documentation with Detailed Deployment Guide ([#84](https://github.com/google/stellar-engine/issues/84)) ([5746192](https://github.com/google/stellar-engine/commit/5746192a74668375fe8d52b77cd5f5be1ec31065))
  * Adds `docs/runbooks/incident_response_runbook_template.md` and aligns resource naming examples with `docs/ddg.md` so incident response procedures and naming conventions stay consistent.
* **fast:** support dynamic tenant networking and add billing account overrides ([#66](https://github.com/google/stellar-engine/issues/66)) ([429ab04](https://github.com/google/stellar-engine/commit/429ab04de782463ac28375d6207b76827bd100a0))
  * Supports dynamic multi-tenant VPC and subnet provisioning in Stage 2, adds `billing_account_override` variables across stages, configures KMS creation timeouts, and refreshes stage README variable tables so multi-tenant environments scale without static YAML edits.


### Bug Fixes

* **0-bootstrap:** deprivilege bootstrap default service accounts and default regions variable to us-east4 when unspecified ([a13b69e](https://github.com/google/stellar-engine/commit/a13b69ec998e65715de34412f526accfaad56832))
  * Deprivileges default Compute Engine service accounts in `fast/stages-aw/0-bootstrap` projects and defaults `var.regions` to `us-east4` when unspecified in `terraform.tfvars`.
* **2-networking:** update local.cidr_ranges to read from var.cidrs instead of deprecated YAML configuration ([#77](https://github.com/google/stellar-engine/issues/77)) ([f25a895](https://github.com/google/stellar-engine/commit/f25a895b6e6e57ac9c8519055f7de83f9ed8e8af))
  * Updates `local.cidr_ranges` in `fast/stages-aw/2-networking-b-il5-ngfw/ngfw.tf` to read CIDR blocks from `var.cidrs` instead of the removed `data/cidrs.yaml` file.
* **gitlab:** verify GitLab package installation script checksums ([#74](https://github.com/google/stellar-engine/issues/74)) ([e12f2d4](https://github.com/google/stellar-engine/commit/e12f2d4f1049af879b072968f12fd0746f3af8a7))
  * Adds SHA-256 checksum verification for the downloaded GitLab repository installation script in `blueprints/fedramp-high/gitlab/main.tf` before executing the installer.


## [2.11.0](https://github.com/google/stellar-engine/compare/v2.10.0...v2.11.0) (2026-06-02)


### Breaking Changes

* **gemini-enterprise:** remove var.gcs_data_store_names, var.user_group, and six legacy datastore and CMEK outputs from Stage 0 ([bb53825](https://github.com/google/stellar-engine/commit/bb5382589b20aa6cdb2ac2756f323adae45fa17c))
  * Removes legacy single-datastore variables `var.gcs_data_store_names` and `var.user_group` along with six deprecated datastore and CMEK outputs from `gemini-stage-0` in favor of map-driven multi-application configuration so a single project can host multiple Gemini Enterprise apps.
* **net-lb-app-ext:** stop forcing a default port_name on backend services when unset ([#25](https://github.com/google/stellar-engine/issues/25)) ([aae379a](https://github.com/google/stellar-engine/commit/aae379a1829c716eb262b77b9361b6f47750cab1))
  * Stops populating a default `port_name` from the backend protocol in `modules/net-lb-app-ext/backend-service.tf` when `each.value.port_name` is `null`, preventing perpetual plan drift on backend services that omit `port_name`.


### Features

* **alloydb:** add read pool instance configuration support to AlloyDB module ([#16](https://github.com/google/stellar-engine/issues/16)) ([6606345](https://github.com/google/stellar-engine/commit/6606345746dc167ae97ee469eef1108b844757bd))
  * Adds `read_pool_instance` map configuration to `modules/alloydb` to provision and scale AlloyDB read pool instances alongside the primary instance.
* **cloudsql-instance:** allow overriding machine tier per read replica ([#28](https://github.com/google/stellar-engine/issues/28)) ([77f1953](https://github.com/google/stellar-engine/commit/77f1953b055e143df820e00897de3d2696c869cd))
  * Adds an optional `tier` attribute to each entry in `var.replicas` in `modules/cloudsql-instance` so read replicas can override the primary instance machine tier via `coalesce(each.value.tier, var.tier)`.
* **cloudsql-instance:** expose retain_backups_on_delete option on primary and replica instances ([#27](https://github.com/google/stellar-engine/issues/27)) ([d1c1e3e](https://github.com/google/stellar-engine/commit/d1c1e3e1894483d2e6a151a120915ac713f67ee8))
  * Adds an optional `retain_backups_on_delete` variable under `backup_configuration` in `modules/cloudsql-instance` to preserve automated and on-demand backups when primary or replica instances are destroyed.
* **docs:** add incident response runbooks for compromised IAM credentials, compute compromise, CMEK compromise, network intrusion, and VPC-SC violations ([d66ed6d](https://github.com/google/stellar-engine/commit/d66ed6dac85782aebce2b8e56c10c9686e3c00e3))
  * Adds NIST SP 800-53 incident response runbooks under `docs/runbooks/` covering compromised IAM credentials, Compute Engine resource compromise, Cloud KMS CMEK key compromise, network intrusion, and VPC Service Controls violations to support ATO incident handling requirements.
* **gem4gov:** add IL5 compliance regime support and enterprise license management commands ([7c7e133](https://github.com/google/stellar-engine/commit/7c7e13392af024fc1b99cf8525b14285c89011e9))
  * Extends `gem4gov-cli` with IL5 compliance regime feature gates, disabled implicit model caching, enterprise license listing and distribution subcommands, audit log enablement on application creation, and relative GCS path imports so operators can onboard and manage IL5 Gemini Enterprise deployments.
* **gemini-enterprise:** add BigQuery usage analytics dashboard and partitioned audit logging sink views within Assured Workloads boundaries ([751b7ab](https://github.com/google/stellar-engine/commit/751b7ab4156d965b232a2ef4741de92fe73aff51))
  * Adds a containerized Streamlit usage analytics dashboard under `blueprints/fedramp-high/gemini-enterprise/analytics/` backed by BigQuery log sink views and time-partitioned audit tables so operators can monitor Gemini Enterprise adoption inside the Assured Workloads boundary.
* **net-lb-app-ext-regional:** support regional Internet network endpoint groups on external application load balancers ([#26](https://github.com/google/stellar-engine/issues/26)) ([5e33c0b](https://github.com/google/stellar-engine/commit/5e33c0bdd3e1b905214e70726c3de740c0244207))
  * Adds `neg_configs.internet` support for regional `INTERNET_IP_PORT` and `INTERNET_FQDN_PORT` network endpoint groups in `modules/net-lb-app-ext-regional` and splits NEG output maps into `internet_neg_ids`, `psc_neg_ids`, and `serverless_neg_ids` so callers can route regional external load balancers to external endpoints.


### Bug Fixes

* **0-bootstrap:** deprivilege bootstrap default service accounts ([#68](https://github.com/google/stellar-engine/issues/68)) ([2a36067](https://github.com/google/stellar-engine/commit/2a36067d3cdf68d4ed701ab04b51d3e15fecd340))
  * Configures `default_service_account = "deprivilege"` on the Stage 0 automation, billing export, and log export projects in `fast/stages-aw/0-bootstrap` to prevent default Compute Engine service accounts from inheriting broad Editor permissions.
* **docs:** audit and format documentation for public release, refresh Detailed Deployment Guide to v2.9.1, and simplify gcloud service enablement commands ([#76](https://github.com/google/stellar-engine/issues/76)) ([317c358](https://github.com/google/stellar-engine/commit/317c358b7ba1cbf96d7b72ca8e118021a6ea3f07))
  * Updates `docs/ddg.md` with `FAST_PREFIX` environment variable export instructions, `billing_account_override` formatting examples, and streamlined `gcloud services enable` commands so step-by-step stage deployment commands run without manual edits.
* **gemini-enterprise:** support load-balancer-free deployment mode, Certificate Manager SSL, state hydration in deploy.sh, and principalSubject audit log capture ([bb53825](https://github.com/google/stellar-engine/commit/bb5382589b20aa6cdb2ac2756f323adae45fa17c))
  * Adds optional load-balancer-free deployment mode, Certificate Manager SSL certificate provisioning, `terraform.tfvars` hydration from remote state in `deploy.sh`, and `principalSubject` audit log capture in `blueprints/fedramp-high/gemini-enterprise` to simplify iterative stage re-runs and certificate management.
* **gitlab:** verify GitLab package installation script integrity before execution ([#74](https://github.com/google/stellar-engine/issues/74)) ([68684fd](https://github.com/google/stellar-engine/commit/68684fd631bd2483000592745080caa5fb433430))
  * Validates the SHA-256 digest of the GitLab package repository setup script in `blueprints/fedramp-high/gitlab/main.tf` via `var.script_sha256` before execution.
* **repo:** update GitHub issue and pull request templates and apply code quality fixes ([#23](https://github.com/google/stellar-engine/issues/23)) ([0a5939e](https://github.com/google/stellar-engine/commit/0a5939e2b88177faecafe1921eee696b588eee6e))
  * Adds `.github/pull_request_template.md` and issue report templates under `.github/ISSUE_TEMPLATE/` with compliance regime checklists so contributors document affected stages and security controls consistently.


## [2.10.0](https://github.com/google/stellar-engine/compare/v2.9.3...v2.10.0) (2026-03-13)


### Breaking Changes

* **0-bootstrap:** remove var.workforce_identity_providers, var.workload_identity_providers, and google_iam_workforce_pool_provider.default and delete modules/__experimental_deprecated ([#25](https://github.com/google/stellar-engine/issues/25)) ([114141a](https://github.com/google/stellar-engine/commit/114141ac8b249592fee2e64c52d17fa4fbe66bb0))
  * Removes unused `var.workforce_identity_providers`, `var.workload_identity_providers`, and `google_iam_workforce_pool_provider.default` from `fast/stages-aw/0-bootstrap` and deletes the unreferenced `modules/__experimental_deprecated` directory so Stage 0 only manages active bootstrap resources.


### Features

* **blueprints:** parameterize snapshot retention policies and compute boot images across blueprints ([63fe276](https://github.com/google/stellar-engine/commit/63fe276b3e758b90f754e176c8b45022c48e5c0f))
  * Adds configurable disk snapshot retention variables in `blueprints/fedramp-high/gitlab` and parameterizes the worker node boot image in `blueprints/il5/gke-hardened` so operators can customize backup retention and node images without editing module code.
* **scripts:** enhance deployment and destruction scripts with shared helper utilities, race-condition fixes, and safety validations ([#18](https://github.com/google/stellar-engine/issues/18)) ([1892784](https://github.com/google/stellar-engine/commit/1892784a5039c11f468ef43b5d67a8b7e2d4b307))
  * Adds `experimental/common-functions.sh` and updates `deploy.sh`, `destroy.sh`, `restore.sh`, and `clean.sh` with pre-flight IAM checks, retry loops, state backup validation, and resource teardown ordering to prevent race conditions during automated stage lifecycle operations.


### Bug Fixes

* **0-bootstrap:** skip custom organization policy import during initial bootstrap, remove invalid gcp.accessTransparency.enforcement constraint, and set structural org policy root_node ([0d3f83c](https://github.com/google/stellar-engine/commit/0d3f83cb140eac2143bb1e58c9e89a040cb640ea))
  * Enables `compute.googleapis.com` on the Stage 0 log export project, sets `root_node` on structural organization policies in `fast/stages-aw/0-bootstrap/organization.tf`, and removes the unsupported `gcp.accessTransparency.enforcement` constraint so initial Stage 0 organization policy applies succeed.
* **2-networking:** default custom firewall rule logging to INCLUDE_ALL_METADATA across stages and blueprints ([3704dfa](https://github.com/google/stellar-engine/commit/3704dfa6e90d4b3dc335440b1f598ac9e03695c1))
  * Updates `modules/net-vpc-firewall/main.tf` to default custom firewall rule `log_config` metadata to `INCLUDE_ALL_METADATA` when logging is enabled.
* **docs:** add Code of Conduct and relocate CONTRIBUTING.md under docs/ ([#16](https://github.com/google/stellar-engine/issues/16)) ([161e0a9](https://github.com/google/stellar-engine/commit/161e0a9d886b93c825daac45a5cd8ee7ed50e114))
  * Adds `docs/code-of-conduct.md` and moves `CONTRIBUTING.md` into `docs/CONTRIBUTING.md` to standardize open-source contributor documentation under `docs/`.
* **gem4gov:** update Discovery Engine datastore creation for collections API path and BigQuery schemas ([#22](https://github.com/google/stellar-engine/issues/22)) ([e6d9db7](https://github.com/google/stellar-engine/commit/e6d9db7a1c19c8eb9d6438e6833f6204ccc66c29))
  * Updates Discovery Engine datastore creation in `gem4gov-cli/data_stores.py` to use the `collections/default_collection/dataStores` API path and removes the redundant CMEK validation check on BigQuery datastores.
* **gemini-enterprise:** refine Access Context Manager device policy access levels and deployment script prompts ([#17](https://github.com/google/stellar-engine/issues/17)) ([7bc9f3b](https://github.com/google/stellar-engine/commit/7bc9f3bd9e30e18d68d7f740339a48586f418f17))
  * Refines Access Context Manager device policy access levels in `gemini-stage-0/access_policy.tf` and improves interactive prompts and documentation in `blueprints/fedramp-high/gemini-enterprise` so device trust rules match Workforce Identity Federation requirements.
* **security:** harden IAM conditions, storage encryption, compute defaults, networking controls, and logging configurations across stages and blueprints ([#25](https://github.com/google/stellar-engine/issues/25)) ([114141a](https://github.com/google/stellar-engine/commit/114141ac8b249592fee2e64c52d17fa4fbe66bb0))
  * Hardens IAM bindings, Cloud Storage CMEK encryption, Compute Engine Shielded VM and OS Login defaults, VPC firewall logging, and audit logging across FAST stages and blueprints to satisfy FedRAMP High and IL5 baseline security controls.


## [2.9.3](https://github.com/google/stellar-engine/compare/v2.9.2...v2.9.3) (2025-12-17)


### Breaking Changes

* **gemini-enterprise:** remove var.gcs_label_environment in Stage 0 and replace Stage 1 manual project and policy inputs with required var.gemini_enterprise_domain and remote state lookups ([#14](https://github.com/google/stellar-engine/issues/14)) ([ce7b94b](https://github.com/google/stellar-engine/commit/ce7b94bf722272f0858c6d6a3bf11b2960d6701f))
  * Removes `var.gcs_label_environment` from `gemini-stage-0` and replaces manual project and access policy inputs in `gemini-stage-1` with `var.gemini_enterprise_domain` and `terraform_remote_state` lookups from Stage 0 so Stage 1 consumes Stage 0 outputs automatically.


### Features

* **gem4gov:** introduce gem4gov-cli for Gemini Enterprise onboarding, identity provider configuration, and modular datastore management ([#6](https://github.com/google/stellar-engine/issues/6)) ([be7c12f](https://github.com/google/stellar-engine/commit/be7c12f3f1cb13219596aa8f602507ed8d6c09a3))
  * Adds `gem4gov-cli` under `blueprints/fedramp-high/gemini-enterprise/gem4gov-cli/` for CLI-driven Gemini Enterprise project onboarding, Workforce Identity Federation configuration, and Discovery Engine datastore lifecycle management.
* **gemini-enterprise:** implement greenfield and brownfield deployment modes with Shared VPC, multi-region US CMEK, and Workforce Identity Federation support ([#5](https://github.com/google/stellar-engine/issues/5)) ([070cc4e](https://github.com/google/stellar-engine/commit/070cc4ec1b3c62ecc61d5f148593cadc2366bea3))
  * Adds greenfield and brownfield deployment modes to `blueprints/fedramp-high/gemini-enterprise` supporting Shared VPC attachment, multi-region `us` Cloud KMS keys, and Workforce Identity Federation access policies.


### Bug Fixes

* **docs:** add CONTRIBUTING.md, Apache 2.0 license headers, and reorganized OSS VRP documentation ([#9](https://github.com/google/stellar-engine/issues/9)) ([46a9c1f](https://github.com/google/stellar-engine/commit/46a9c1f4508387a8b4db4c062fce631f40a97f52))
  * Reorganizes the Google Open Source Software Vulnerability Rewards Program section in `README.md` and adds Apache 2.0 license headers across repository files to meet open-source release compliance.
* **gemini-enterprise:** add prefix discovery, state bucket reading, and graceful Terraform failure handling in deploy.sh ([#8](https://github.com/google/stellar-engine/issues/8)) ([833317b](https://github.com/google/stellar-engine/commit/833317bed61721902402c315a0fee374846ac4d7))
  * Refactors FAST prefix discovery, remote state bucket lookups, and Terraform error handling in `blueprints/fedramp-high/gemini-enterprise/deploy.sh` so failed Terraform commands surface actionable diagnostics instead of exiting silently.


## [2.9.2](https://github.com/google/stellar-engine/compare/v2.9.1...v2.9.2) (2025-11-12)


### Breaking Changes

* **fast:** remove hardcoded us-east4 defaults, require var.regions in Stage 2 networking, and remove var.locations in 1-resman ([78e71ac](https://github.com/google/stellar-engine/commit/78e71aca46560b286bb50ae1a9e736361832454a))
  * Removes hardcoded `us-east4` region defaults in `fast/stages-aw/0-bootstrap`, makes `var.regions` required across stages, and removes the deprecated `var.locations` input from `fast/stages-aw/1-resman` so operators explicitly declare target deployment regions.
* **blueprints:** replace var.create_topic, var.new_topic_name, and var.region in cloud-scheduler-job with required var.topic_id ([2048bde](https://github.com/google/stellar-engine/commit/2048bded2fa8d1042f32c7e17623237193341eb1))
  * Replaces `var.create_topic`, `var.new_topic_name`, and `var.region` in `blueprints/fedramp-high/cloud-scheduler-job` with a required `var.topic_id` referencing an existing Pub/Sub topic so scheduled jobs bind to pre-provisioned messaging topics.


### Features

* **gemini-enterprise:** add two-stage Gemini Enterprise blueprint with Vertex AI Discovery Engine, regional internal load balancer, and Google Workspace IAM integration ([582e30e](https://github.com/google/stellar-engine/commit/582e30eb1131e0f3a7c06d2ca17ea8e0f403e368))
  * Splits `blueprints/fedramp-high/gemini-enterprise` into `gemini-stage-0` for project, CMEK, Discovery Engine, and Access Context Manager provisioning and `gemini-stage-1` for regional internal load balancing and Google Workspace IAM integration.


### Bug Fixes

* **3-security:** add Stage 3 security validation script ([5ee81eb](https://github.com/google/stellar-engine/commit/5ee81ebd95e4f385e5e44a9bb444741dd4adf73f))
  * Adds `fast/stages-aw/3-security/validation.sh` to verify Stage 3 Cloud KMS keys, keyrings, and security project resources after deployment.
* **blueprints:** align Cloud Armor WAF rules with preconfigured security best practices ([2048bde](https://github.com/google/stellar-engine/commit/2048bded2fa8d1042f32c7e17623237193341eb1))
  * Updates `blueprints/fedramp-high/cloud-armor/rules.yaml` and `main.tf` to enforce preconfigured OWASP ModSecurity CRS WAF rules and rate-based throttling policies.
* **docs:** add Apache 2.0 license headers, OSS VRP exclusion notice, CONTRIBUTING.md, and GEMINI.md contributor guidelines ([fb14045](https://github.com/google/stellar-engine/commit/fb14045f2fc26485734a6557c13dbe1038588810))
  * Adds the Google Open Source Software Vulnerability Rewards Program exclusion notice to `README.md` along with contributor and `GEMINI.md` repository guidelines.


## [2.9.1](https://github.com/google/stellar-engine/compare/v2.9.0...v2.9.1) (2025-09-19)


### Breaking Changes

* **1-resman:** remove tenant-core-folders and tenant-self-folders modules and drop var.tag_names and var.tags ([f667c1c](https://github.com/google/stellar-engine/commit/f667c1c36f645bb0032880c784de6cb074045ec6))
  * Collapses `module.tenant-core-folders` and `module.tenant-self-folders` in `fast/stages-aw/1-resman/branch-tenants.tf` so tenant resources reside directly under each tenant folder, and removes `var.tag_names` and `var.tags`.
* **blueprints:** replace gke-project, logging, and vpc-peering-project blueprints, decouple inline KMS creation across 7 IL5 blueprints, and require var.kms_key_name in bigtable ([2f91cb2](https://github.com/google/stellar-engine/commit/2f91cb2d67926b8ec5a60f4170728d647e08841f))
  * Replaces the legacy `gke-project`, `logging`, and `vpc-peering-project` directories, decouples inline Cloud KMS key creation across seven IL5 blueprints to consume existing Stage 3 KMS keys, and requires `var.kms_key_name` in `blueprints/fedramp-high/bigtable`.


### Features

* **blueprints:** add BeyondCorp Application Protection, GKE standard, GKE hardened, and GKE GitOps blueprints ([fd74626](https://github.com/google/stellar-engine/commit/fd74626e568330d0657eeb9ff36d0c4e38855ea1))
  * Adds `blueprints/il5/bcap`, `blueprints/il5/gke`, `blueprints/il5/gke-hardened`, and `blueprints/il5/gke-gitops` with Policy Controller constraints disallowing privileged pods and enforcing namespace governance for IL5 Kubernetes workloads.
* **scripts:** add automated deployment, teardown, and redeployment orchestration scripts ([6adabf9](https://github.com/google/stellar-engine/commit/6adabf9276963c02230c0924ed629da341ace4f8))
  * Adds `experimental/deploy.sh`, `experimental/destroy.sh`, `experimental/restore.sh`, and `experimental/clean.sh` to automate end-to-end FAST stage deployment, state backup, and teardown.


### Bug Fixes

* **0-bootstrap:** resolve Terraform type consistency error in organization.tf and add .managed org policy IDs for import.sh ([e1be125](https://github.com/google/stellar-engine/commit/e1be1256e9d78d10a5e6b5d8176cf6e62d0d73e3))
  * Fixes a Terraform type unification error in `fast/stages-aw/0-bootstrap/organization.tf` and adds `.managed` organization policy resource IDs in `import.sh` so existing managed constraints import cleanly into Stage 0 state.
* **2-networking:** configure Cloud DNS across FedRAMP High and IL5 networking stages ([398b514](https://github.com/google/stellar-engine/commit/398b514f324ed4fa11245d8a3bc01235769e2265))
  * Configures Cloud DNS forwarding zones, response policies, and `dns-policy-rules.yaml` in `fast/stages-aw/2-networking-a-fedramp-high` and `fast/stages-aw/2-networking-b-il5-ngfw` so spoke VPCs resolve private Google APIs and on-premises domains through the landing zone.
* **docs:** migrate repository links to GitHub and add contribution guidelines ([4c7a62c](https://github.com/google/stellar-engine/commit/4c7a62c32a683395e2e2918b07c0f9aaa49f3a41))
  * Migrates repository URLs from internal GitLab instances to `https://github.com/google/stellar-engine` across `README.md` and `blueprints/README.md`.


## [2.9.0](https://github.com/google/stellar-engine/compare/v2.8.1...v2.9.0) (2025-04-08)


### Breaking Changes

* **modules:** bump minimum Terraform required_version to >= 1.10.2 and hashicorp/google provider constraints to >= 6.21.0, < 7.0.0 ([a717964](https://github.com/google/stellar-engine/commit/a717964c522a26c391ca12c5f1a77372c52564ac))
  * Upgrades `required_version` to `>= 1.10.2` and `hashicorp/google` and `hashicorp/google-beta` provider constraints to `>= 6.21.0, < 7.0.0` across all modules, stages, and blueprints.
* **blueprints:** replace compute-persistent-disk with compute-engine and standardize input variable names across 32 FedRAMP High and IL5 blueprints ([9668230](https://github.com/google/stellar-engine/commit/96682303739dc09420da6c54ae89495c37d719e9))
  * Replaces `blueprints/il5/compute-persistent-disk` with `blueprints/il5/compute-engine` and standardizes input variable names across 32 FedRAMP High and IL5 blueprints to match `docs/naming-convention.md`.


### Features

* **1-resman:** include environment name in top-level tenant folder naming ([3d99cb0](https://github.com/google/stellar-engine/commit/3d99cb03505ac208393077809a2c357a1d322670))
  * Includes the environment key in top-level tenant folder names in `fast/stages-aw/1-resman/branch-tenants.tf` so tenant folders follow the `<prefix>-<env>-<tenant>` naming convention.
* **blueprints:** add Cloud Functions and self-managed GitLab blueprints ([9668230](https://github.com/google/stellar-engine/commit/96682303739dc09420da6c54ae89495c37d719e9))
  * Adds the FedRAMP High Cloud Functions blueprint under `blueprints/fedramp-high/cloud-functions` and the self-managed GitLab blueprint under `blueprints/fedramp-high/gitlab` so regulated tenants can deploy serverless functions and self-hosted source control.
* **docs:** add GCP resource naming standard documentation and refresh FAST stage README guides ([bc1d214](https://github.com/google/stellar-engine/commit/bc1d214e443632dd9e90862f3f9c407f9833a419))
  * Adds `documentation/naming-convention.md` defining resource, variable, and prefix naming standards across Stellar Engine stages and blueprints so module and blueprint interfaces follow a uniform schema.


### Bug Fixes

* **0-bootstrap:** update setIAM.sh to append rather than overwrite IAM policy bindings and remove obsolete DNS CIS log metric block ([8767554](https://github.com/google/stellar-engine/commit/876755487c2744d50bb5fa085ed9ce1720fca71c))
  * Updates `fast/stages-aw/0-bootstrap/setIAM.sh` to add IAM policy bindings incrementally via `gcloud organizations add-iam-policy-binding` instead of replacing the entire organization IAM policy.
* **scripts:** resolve ShellCheck warnings across repository shell scripts ([e428024](https://github.com/google/stellar-engine/commit/e4280249054faa66b6f2843b27304d080675569d))
  * Resolves ShellCheck warnings across `fast/stage-links.sh`, `fast/stages-aw/0-bootstrap/import.sh`, `fast/stages-aw/0-bootstrap/setIAM.sh`, `generate-mocks.sh`, and `tools/lint.sh` to prevent unquoted variable expansion and word-splitting defects.


## [2.8.1](https://github.com/google/stellar-engine/compare/v2.8.0...v2.8.1) (2025-03-24)


### Bug Fixes

* **0-bootstrap:** remove unsupported VPC Flow Logs organization policy constraint ([064c618](https://github.com/google/stellar-engine/commit/064c6182a159fad5498a8e19376cf47454860abd))
  * Removes the unsupported VPC Flow Logs organization policy constraint from `fast/stages-aw/0-bootstrap/data/org-policies/networking_policy.yaml` so Stage 0 organization policy applies succeed.
* **blueprints:** update GitLab blueprint deployment documentation ([f8ea573](https://github.com/google/stellar-engine/commit/f8ea5734bb4c11c27e80e34680cf8923f208dabf))
  * Updates deployment instructions and variable examples in `blueprints/third-party-solutions/gitlab/README.md` so operators configure prerequisite VPC networking and KMS keys before deploying GitLab.


## [2.8.0](https://github.com/google/stellar-engine/compare/v2.7.2...v2.8.0) (2025-03-17)


### Features

* **0-bootstrap:** lower prefix length validation limit, add tenant name validation, and map Assured Workloads compliance regimes ([c2309b9](https://github.com/google/stellar-engine/commit/c2309b9419c507020b1fa1184229e0393d6fd415))
  * Lowers the maximum `prefix` length validation limit in `fast/stages-aw/0-bootstrap` and `1-resman` to prevent generated project and service account IDs from exceeding 30 characters, adds tenant name validation, and maps Assured Workloads compliance regimes.


### Bug Fixes

* **2-networking:** increase Private Service Connect subnet sizing in IL5 NGFW networking stage ([a9222c1](https://github.com/google/stellar-engine/commit/a9222c143e11af04392fd34fb98b73955f7fdef4))
  * Increases the Private Service Connect subnet CIDR prefix size in `fast/stages-aw/2-networking-b-il5-ngfw/psc.tf` to satisfy GCP minimum subnet size requirements.
* **blueprints:** update GKE project blueprint initial deployment configuration ([db9a846](https://github.com/google/stellar-engine/commit/db9a846bbeed00a7ce3fca529e71ba0400482fbd))
  * Updates initial cluster deployment settings in `blueprints/il5/gke-project/main.tf` so first-time Terraform applies complete without node pool dependency errors.


## [2.7.2](https://github.com/google/stellar-engine/compare/v.2.7.1...v2.7.2) (2025-03-06)


### Features

* **docs:** add comprehensive root README architecture overview and export Checkov reports for SonarQube ([354d256](https://github.com/google/stellar-engine/commit/354d25671eddc1cda597ad287f53f86476eff611))
  * Expands the root `README.md` with an architecture overview of FAST stages and workload blueprints and configures Checkov XML report exports for SonarQube ingestion.


### Bug Fixes

* **0-bootstrap:** support deployments without a billing export project and fix organization policy configuration typo ([eede38c](https://github.com/google/stellar-engine/commit/eede38c8a797b272f272a06abc376494ce1d1fe1))
  * Makes the billing export project optional in `fast/stages-aw/0-bootstrap` and fixes a constraint key typo in `fast/stages-aw/0-bootstrap/organization.tf` so organizations without local billing export can complete Stage 0 bootstrap.
* **modules:** truncate generated folder and resource identifiers exceeding 30-character limits ([00b9983](https://github.com/google/stellar-engine/commit/00b998324a46178d65de9f714639e0aa81958c89))
  * Truncates generated folder, project, and service account identifiers in `modules/folder`, `modules/project`, and `modules/iam-service-account` when combined prefix strings exceed 30 characters.


## [v.2.7.1](https://github.com/google/stellar-engine/compare/v2.7.0...v.2.7.1) (2025-01-24)


### Bug Fixes

* **fast:** synchronize FAST stage links, stage variable templates, and upstream module configurations ([7972c1a](https://github.com/google/stellar-engine/commit/7972c1a0f080762b45305d0d0b029a831afc0ed5))
  * Synchronizes `fast/stage-links.sh`, stage output templates, and module references across `fast/stages-aw/0-bootstrap`, `1-resman`, `2-networking-b-il5-ngfw`, and `3-security` so generated `.auto.tfvars.json` files and provider definitions match downstream stage inputs.


## [2.7.0](https://github.com/google/stellar-engine/compare/v.2.6.0...v2.7.0) (2025-01-17)


### Breaking Changes

* **blueprints:** remove var.email and var.gke_service_account_id in gke-project and var.project in pub-sub-project ([4cca0af](https://github.com/google/stellar-engine/commit/4cca0af901567cbffd54ec97f8ed6c50e3b25246))
  * Removes unused `var.email` and `var.gke_service_account_id` from `blueprints/il5/gke-project/variables.tf` and removes `var.project` from `blueprints/il5/pub-sub-project/variables.tf` so callers only supply variables referenced by each blueprint.


### Features

* **blueprints:** add Access Context Manager, BeyondCorp Enterprise, Cloud Data Fusion, Cloud IDS, Cloud Workstations, Network Connectivity Center, and Private Service Connect blueprints ([20fcd12](https://github.com/google/stellar-engine/commit/20fcd12b1c6d74f39e4ed2cdc4d4c6444bb3582f))
  * Adds FedRAMP High blueprints for Access Context Manager, BeyondCorp Enterprise, Cloud Data Fusion, Cloud IDS, Cloud Workstations, Network Connectivity Center, and Private Service Connect under `blueprints/fedramp-high/` to expand regulated workload coverage.
* **ci:** add SonarQube analysis stage and blueprint documentation validation rules to CI pipeline ([5d28140](https://github.com/google/stellar-engine/commit/5d28140b1f5689b580edc2ade5ff8dcaf32fbd9d))
  * Adds a SonarQube static analysis stage in `.gitlab-ci.yml` and configures `sonar-project.properties` for automated repository quality scanning in CI.


### Bug Fixes

* **0-bootstrap:** conditionally include billing export project in log metric alerts and remove deprecated bootstrap project config ([fba8809](https://github.com/google/stellar-engine/commit/fba8809f9ee9125f63c0d7e8824fbe1f73b30c70))
  * Conditionally includes the billing export project in `fast/stages-aw/0-bootstrap/log-metric-alerts.tf` only when billing export is enabled.
* **1-resman:** enforce OS Login on common services projects, disable VDSS project-wide SSH keys, and enable Cloud DNS logging ([9cd07f0](https://github.com/google/stellar-engine/commit/9cd07f0b0fe05fd16482167bb52217d92ebf8331))
  * Enforces `enable-oslogin = "TRUE"` on the Stage 0 automation, billing export, and log export projects in `fast/stages-aw/0-bootstrap` and disables project-wide SSH keys in `1-resman` to satisfy CIS Compute Engine access controls.
* **blueprints:** prevent privileged pods in GKE blueprint, enforce KMS key rotation, and refine Cloud SQL log metric filters ([4cca0af](https://github.com/google/stellar-engine/commit/4cca0af901567cbffd54ec97f8ed6c50e3b25246))
  * Adds Kubernetes Policy Controller manifests in `blueprints/il5/gke-project/policies/` to block privileged pods, enforces Cloud KMS key rotation periods, and refines Cloud SQL log metric filters.


## [v.2.6.0](https://github.com/google/stellar-engine/compare/v2.5.0...v.2.6.0) (2024-12-13)


### Breaking Changes

* **blueprints:** remove var.key and var.keyring from Cloud SQL for PostgreSQL blueprint ([18e0d90](https://github.com/google/stellar-engine/commit/18e0d90988241cc7ce58c4a7f30593633b8cd99a))
  * Removes `var.key` and `var.keyring` from `blueprints/il5/postgresql/variables.tf` in favor of referencing an existing Cloud KMS key ID so the blueprint consumes Stage 3 security keys directly.


### Features

* **blueprints:** add Cloud Composer, Cloud Scheduler, Cloud Spanner, Cloud Translation, Document AI, Firestore, and Workflows blueprints for FedRAMP High ([18e0d90](https://github.com/google/stellar-engine/commit/18e0d90988241cc7ce58c4a7f30593633b8cd99a))
  * Adds FedRAMP High workload blueprints under `blueprints/fedramp-high/` for Cloud Composer, Cloud Scheduler, Cloud Spanner, Cloud Translation, Document AI, Firestore, and Workflows so operators can deploy CMEK-encrypted data and orchestration services.
* **modules:** add reusable Cloud Scheduler and Workflows Terraform modules ([74d2a88](https://github.com/google/stellar-engine/commit/74d2a885d99673215a4371b8823f75f393659b16))
  * Adds reusable `modules/cloud-scheduler` and `modules/workflows` Terraform modules for provisioning scheduled jobs and serverless orchestration workflows across blueprints.


### Bug Fixes

* **0-bootstrap:** grant Organization Policy Admin role during bootstrap and refine organization policy definitions ([dc104da](https://github.com/google/stellar-engine/commit/dc104da9cd84bf14633d3c93e94c52423f30d1fc))
  * Adds `roles/orgpolicy.policyAdmin` to `fast/stages-aw/0-bootstrap/setIAM.yaml.sample` so bootstrap deployers can manage organization policies during Stage 0 apply.
* **2-networking:** enable VPC Flow Logs, prevent 0.0.0.0/0 allow rules in firewall policies, and allow bastion SSH to NVA management instances ([257e8f3](https://github.com/google/stellar-engine/commit/257e8f306a6b62357d9428b1919ffa1d56c19847))
  * Adds bastion CIDR ranges and updates `fast/stages-aw/2-networking-b-il5-ngfw/data/firewall-rules/mgmt/rules.yaml` to permit SSH access from the management bastion to NGFW appliance interfaces.
* **3-security:** align Stage 3 security resource cleanup and CIS log alert metric configurations ([cff48b4](https://github.com/google/stellar-engine/commit/cff48b4ac761a1eddf94bf7adfc555d5ce7119ee))
  * Adds `fast/stages-aw/3-security/sa_lockdown.sh` and README instructions to deprivilege default service accounts and align CIS log alert metric configurations.


## [2.5.0](https://github.com/google/stellar-engine/compare/v2.2.0...v2.5.0) (2024-11-22)


### Breaking Changes

* **fast,blueprints:** remove fast/stages-aw/2-networking-c-nva, rename fast/stages-aw/2-security to fast/stages-aw/3-security, and replace blueprints/il5/logging ([5a2e335](https://github.com/google/stellar-engine/commit/5a2e33558408ba184225ae739dc043f58c4d1341))
  * Removes `fast/stages-aw/2-networking-c-nva`, renames `fast/stages-aw/2-security` to `fast/stages-aw/3-security`, and replaces `blueprints/il5/logging` with integrated Stage 0 audit logging and CIS log metric modules so stage numbering matches the deployment execution order.


### Features

* **2-networking:** add hierarchical firewall policy rule blocking 0.0.0.0/0 ingress across stage networks ([0e17b71](https://github.com/google/stellar-engine/commit/0e17b71b63adbb884d99fd17849a49f505c71254))
  * Adds a custom organization policy constraint in `fast/stages-aw/0-bootstrap/data/custom-constraint-policies/networking.yaml` that blocks VPC firewall rules allowing `0.0.0.0/0` ingress.
* **blueprints:** add App Engine, Cloud Run, Dataproc cluster, Datastore, and Vertex AI Workbench MLOps blueprints for FedRAMP High ([26994c1](https://github.com/google/stellar-engine/commit/26994c140eee3e81bef6b5e48cab63ae174281ec))
  * Adds FedRAMP High blueprints under `blueprints/fedramp-high/` for App Engine, Cloud Run, Dataproc, Firestore in Datastore mode, and Vertex AI Workbench MLOps alongside `modules/app-engine` to support serverless, analytics, and ML workloads.


### Bug Fixes

* **blueprints:** remove unused var.keys in Cloud SQL for PostgreSQL blueprint and verify service account bindings ([0cef625](https://github.com/google/stellar-engine/commit/0cef6251146c8442a8e278d7c5177893a122daf2))
  * Simplifies `blueprints/il5/postgresql` by removing unused `var.keys` declarations and verifying Cloud KMS service agent IAM bindings before instance creation.


## [2.2.0](https://github.com/google/stellar-engine/compare/v2.1.0...v2.2.0) (2024-11-13)


### Breaking Changes

* **modules:** upgrade hashicorp/google and hashicorp/google-beta provider constraints to >= 6.1.0, < 7.0.0 and remove modules/private-service-connect ([cb9a955](https://github.com/google/stellar-engine/commit/cb9a955a9d558160e5984593689ae5259591399e))
  * Upgrades `modules/` to the upstream Cloud Foundation Fabric module baseline with `hashicorp/google` and `hashicorp/google-beta` `>= 6.1.0, < 7.0.0` constraints and removes the standalone `modules/private-service-connect` directory so all stages and blueprints use Google provider 6.x.


### Bug Fixes

* **blueprints:** update blueprints for upgraded provider compatibility and restore backend service Cloud Armor security policy attachment ([9fd3b7f](https://github.com/google/stellar-engine/commit/9fd3b7ff252dcf8137a8be85dc820987f05f2c75))
  * Restores the `security_policy` attribute on `google_compute_region_backend_service` in `modules/net-lb-app-ext-regional/backend-service.tf` so regional external load balancers attach Cloud Armor policies.


## [2.1.0](https://github.com/google/stellar-engine/compare/v2.0.0...v2.1.0) (2024-11-12)


### Breaking Changes

* **fast,blueprints:** remove fast/stages-aw/2-networking-f-ngfw, fast/stages-aw/3-project-factory, legacy upstream stages and blueprints, and relocate cnap to blueprints/fedramp-high/cnap ([0ab08e0](https://github.com/google/stellar-engine/commit/0ab08e0c185a1c15ded742154910a6f138853c8a))
  * Removes obsolete `fast/stages-aw/2-networking-f-ngfw` and `fast/stages-aw/3-project-factory` directories along with unused upstream stages and moves the Cloud Native Access Point blueprint to `blueprints/fedramp-high/cnap` so the repository retains only supported Assured Workloads stages.


### Features

* **2-networking:** configure Private Service Connect endpoints, restrictVPCPeering organization policies, and Cloud Armor WAF throttling rules ([747d72b](https://github.com/google/stellar-engine/commit/747d72b1d2157fc620bff2f4274b11ceebb94255))
  * Configures Private Service Connect global endpoints, updates `compute.restrictVpcPeering` organization policies, and adds Cloud Armor rate-limiting rules in Stage 2 networking and blueprints to restrict private Google API egress and throttle abusive traffic.
* **2-security:** enforce KMS key rotation schedules and enable Container Scanning API for vulnerability management ([10bc0aa](https://github.com/google/stellar-engine/commit/10bc0aaadd1df69a2b499e7caa87696282f4b39c))
  * Configures automated Cloud KMS key rotation periods across stage and blueprint keyrings and enables `containerscanning.googleapis.com` for container image vulnerability scanning.
* **blueprints:** add Cloud Armor security policy blueprint with YAML-driven rule definitions ([da0a11b](https://github.com/google/stellar-engine/commit/da0a11b6ba97025e11a7c970dca2429f19e1bda8))
  * Refactors `blueprints/fedramp-high/cloud-armor` to parse WAF and rate-limiting security rules from a simplified `rules.yaml` configuration file.
* **blueprints:** add Secret Manager blueprint with CMEK encryption and secret version management helper script ([c3264d3](https://github.com/google/stellar-engine/commit/c3264d3cf3a4c25be426484540f610cde14432a1))
  * Adds `blueprints/fedramp-high/secret-manager` with Customer-Managed Encryption Key support and an `add_secret_versions.sh` helper script for populating secret versions.


### Bug Fixes

* **0-bootstrap:** restore bootstrap user variable and add IAM permission helper scripts for Stage 0 and Stage 1 ([2be4597](https://github.com/google/stellar-engine/commit/2be4597418988c40801d411c78c39aa3ff235952))
  * Adds `fast/stages-aw/0-bootstrap/setIAM.sh` and stage permission helper scripts to automate prerequisite IAM role bindings for Stage 0 and Stage 1.
* **2-networking:** enforce Confidential Compute on NGFW management bastion and disable project-wide SSH keys across compute resources ([cd1ed94](https://github.com/google/stellar-engine/commit/cd1ed941f637cb947ba5846229bb888f67c290b6))
  * Enables Confidential Compute on the `n2d-highcpu-2` management bastion in `fast/stages-aw/2-networking-b-il5-ngfw/bastion.tf` and sets `block-project-ssh-keys = true` across compute blueprints and networking stages to prevent project-wide SSH key escalation.


## [2.0.0](https://github.com/google/stellar-engine/compare/v1.0.2...v2.0.0) (2024-10-18)


### Breaking Changes

* **fast:** remove module.kms in 0-bootstrap, replace 12 tenant and branch folder modules in 1-resman with the common-services hierarchy, split Stage 2 into 2-networking-a-fedramp-high and 2-networking-b-il5-ngfw, and bump provider minimum to >= 5.43.1 ([056ba34](https://github.com/google/stellar-engine/commit/056ba344f836fa50a3ac067271ad2be609f45e04))
  * Restructures `fast/stages-aw/1-resman` to place IaC, audit log, and billing projects under a `common-services` folder hierarchy, splits Stage 2 networking into `2-networking-a-fedramp-high` and `2-networking-b-il5-ngfw`, removes `module.kms` from `0-bootstrap`, and bumps minimum provider constraints to `>= 5.43.1`.
* **blueprints:** remove var.project and var.region in gcs-project and var.billing_account and var.organization in cnap ([35ba33a](https://github.com/google/stellar-engine/commit/35ba33a09ed42c08381249c31de0435b5967615f))
  * Removes `var.project` and `var.region` from `blueprints/il5/gcs-project` and removes `var.billing_account` and `var.organization` from `blueprints/networking/cnap` to deploy into existing stage-managed projects.


### Features

* **0-bootstrap:** implement CIS Google Cloud Platform Foundation Benchmark 1.x and 2.x IAM and logging controls ([f4b8fc4](https://github.com/google/stellar-engine/commit/f4b8fc49f5e961a751a64d0d2ac786f344a2a964))
  * Implements CIS Google Cloud Platform Foundation Benchmark 1.x and 2.x IAM separation of duties, KMS rotation, and audit logging controls across `fast/stages-aw/0-bootstrap` and workload blueprints to satisfy foundational compliance audit checks.
* **2-networking:** deploy Cloud Armor security policies, Access Context Manager perimeters, and Confidential Compute bastion hosts ([c2796d5](https://github.com/google/stellar-engine/commit/c2796d54c9aec5d64e37b9be0cd270abd2faa055))
  * Deploys Cloud Armor edge security policies, Access Context Manager service perimeters, and IAP-protected Confidential Compute bastion hosts in `blueprints/networking/cnap` to secure ingress into regulated application backends.
* **blueprints:** add Cloud Bigtable blueprint for FedRAMP High workloads ([bff7319](https://github.com/google/stellar-engine/commit/bff73191a64d66a2d4ed695def3c0d95b326eddb))
  * Adds `blueprints/fedramp-high/bigtable` to provision CMEK-encrypted Cloud Bigtable instances, clusters, and tables for FedRAMP High workloads.
* **blueprints:** add Cloud IDS intrusion detection blueprint with packet mirroring ([b93bdb6](https://github.com/google/stellar-engine/commit/b93bdb63a27eb2a4382d873ed3f2eebe95d24b1e))
  * Integrates Cloud IDS threat detection endpoints and VPC packet mirroring policies into `blueprints/networking/cnap` so ingress and east-west traffic is inspected for network intrusions.


### Bug Fixes

* **1-resman:** encrypt resource management state buckets with CMEK and grant KMS admin permissions to stage service accounts ([920c502](https://github.com/google/stellar-engine/commit/920c5028650661e433a79214a4cb12784d986c07))
  * Configures Customer-Managed Encryption Keys on Stage 1 Terraform state buckets and grants Cloud KMS admin permissions to stage automation service accounts.
* **2-networking:** dynamically generate NVA routes per environment subnet and standardize subnet naming across environments ([866e882](https://github.com/google/stellar-engine/commit/866e8826771eb89b21ed6b33a6dcf71c250cc1a6))
  * Dynamically generates NVA internal routes across environment subnets in `fast/stages-aw/2-networking-a-fedramp-high/nva.tf` so spoke networks route traffic through the network virtual appliances without hardcoded subnet indices.


## [1.0.2](https://github.com/google/stellar-engine/compare/v1.0.1...v1.0.2) (2024-09-24)


### Breaking Changes

* **0-bootstrap:** reorganize Stage 0 and Stage 1 resource hierarchy under a single top-level Assured Workloads folder ([5a7b8de](https://github.com/google/stellar-engine/commit/5a7b8de8a8939f361862f5edfacc22ee04690003))
  * Consolidates Stage 0 and Stage 1 folders and automation projects under a single top-level Assured Workloads folder in `fast/stages-aw/0-bootstrap` and `fast/stages-aw/1-resman` so all landing zone resources inherit the compliance regime boundary.
* **blueprints:** rename artifact-registry and postgresql directories, remove gcp-ce-security-onion, require var.keyring in gcs-project, remove output.self_link in bq-project, and drop legacy input variables across 10 IL5 blueprints ([2cd25e5](https://github.com/google/stellar-engine/commit/2cd25e58646f7bb95f6a756dfc269b12dd989e2f))
  * Renames `artifact-registies` to `artifact-registry` and `cloud-sql-postgres` to `postgresql`, removes `gcp-ce-security-onion`, requires `var.keyring` in `gcs-project`, removes `output.self_link` in `bq-project`, and standardizes input variables across 10 IL5 blueprints.


### Features

* **1-resman:** enforce CIS Google Cloud Platform Foundation Benchmark 3.0 and 4.x networking and compute security controls ([913fe60](https://github.com/google/stellar-engine/commit/913fe60781f53f3e819072ee598e01fff4aaaebe))
  * Enforces CIS Google Cloud Platform Foundation Benchmark 3.0 and 4.x networking and Compute Engine security controls across `blueprints/il5/*` and `fast/stages-aw/3-project-factory` to harden VM metadata, SSH access, and default network rules.
* **blueprints:** add Cloud Native Access Point blueprint with load balancer, IAP, and Cloud Armor edge protection ([d6caaba](https://github.com/google/stellar-engine/commit/d6caaba7ec499aaf2790156aa04ea6373a790952))
  * Adds `blueprints/networking/cnap` provisioning an external Application Load Balancer, Identity-Aware Proxy, Cloud Run backend, Access Context Manager policy, and Cloud Armor WAF policy for zero-trust application ingress.
* **blueprints:** enforce CIS Benchmark 6.2 database auditing and logging flags in Cloud SQL for PostgreSQL blueprint ([739a748](https://github.com/google/stellar-engine/commit/739a7482f04992cc73a3901158701806557117c6))
  * Enforces CIS Benchmark 6.2 PostgreSQL database flags (`log_connections`, `log_disconnections`, `log_error_verbosity`, `log_statement`, and `log_min_error_statement`) in `blueprints/il5/postgresql` so database connection and statement events are captured in Cloud Logging.
* **ci:** integrate tflint, Checkov, terraform fmt, and documentation verification into the CI pipeline ([052ccd5](https://github.com/google/stellar-engine/commit/052ccd5a1102da4d0b23529ae67e464608623d91))
  * Adds `tflint`, `checkov`, `terraform fmt`, and documentation verification jobs to `.gitlab-ci.yml`.


## [1.0.1](https://github.com/google/stellar-engine/compare/v1.0.0...v1.0.1) (2024-07-30)


### Features

* **blueprints:** add IL5 Dataflow streaming pipeline blueprint connecting Pub/Sub to BigQuery with CMEK encryption and dedicated VPC networking ([52d0295](https://github.com/google/stellar-engine/commit/52d02957614eea6495c40acbdf1e017537ec998d))
  * Adds `blueprints/il5/dataflow` to deploy a CMEK-encrypted Dataflow streaming pipeline reading from Pub/Sub and writing to BigQuery inside a dedicated VPC.


## [1.0.0](https://github.com/google/stellar-engine/compare/v0.9.0...v1.0.0) (2024-07-19)


### Breaking Changes

* **blueprints:** remove 0.0.0.0/0 CIDR defaults, var.subnet_name_1 in gke-project, and var.shielded_config in shielded-vm-project ([66056b0](https://github.com/google/stellar-engine/commit/66056b0d6e77b54ade214ce7b2ad93ac56ede7b4))
  * Removes `0.0.0.0/0` CIDR default values, replaces `var.subnet_name_1` in `blueprints/il5/gke-project`, and removes `var.shielded_config` in `blueprints/il5/shielded-vm-project` so callers must specify explicit ingress CIDRs and subnet names.


### Features

* **0-bootstrap:** merge organization policy templates with Cloud Foundation Fabric defaults and parameterize organization-scoped constraints ([67b26b8](https://github.com/google/stellar-engine/commit/67b26b8ebf1ba42add0867b511fbad43e2a92dc0))
  * Merges custom organization policy YAML templates with Cloud Foundation Fabric defaults in `fast/stages-aw/0-bootstrap/organization.tf` and parameterizes organization-scoped constraints so customer policy overrides do not discard baseline security rules.
* **2-networking:** align network firewall rules and subnet CIDR ranges with FedRAMP High compliance requirements ([48a4b75](https://github.com/google/stellar-engine/commit/48a4b753725311104562fd9614f5aa4bf0dfc78f))
  * Updates firewall rules, bastion settings, and NGFW subnet configurations in `fast/stages-aw/2-networking-f-ngfw` and `0-bootstrap` organization policies to satisfy FedRAMP High networking controls.
* **modules:** add Private Service Connect module from Cloud Foundation Fabric ([4487583](https://github.com/google/stellar-engine/commit/44875835298a1ae9433f5ee1daec9dae10a5aa7f))
  * Adds `modules/private-service-connect` to provision Private Service Connect endpoints and private Cloud DNS forwarding zones.


### Bug Fixes

* **ci:** add GitLab CI pipeline configuration for repository validation ([c08b392](https://github.com/google/stellar-engine/commit/c08b39241902e42b617af37010b48e8c5273f1d4))
  * Updates `.gitlab-ci.yml` to run automated repository validation checks in GitLab CI.


## [0.9.0](https://github.com/google/stellar-engine/compare/daily-2024.06.12...v0.9.0) (2024-06-28)


### Features

* **0-bootstrap:** provision Assured Workloads folder and enable Access Transparency in Stage 0 bootstrap ([a6f4a89](https://github.com/google/stellar-engine/commit/a6f4a8923c359e5b2c674afdcbf5ab9ea27d0718))
  * Provisions the top-level Assured Workloads folder and enables Access Transparency organization IAM bindings during Stage 0 bootstrap in `fast/stages-aw/0-bootstrap` so downstream stages deploy into a compliant Assured Workloads hierarchy.
* **blueprints:** add Artifact Registry blueprint with CMEK encryption and consumer VM startup configuration ([5ecc0e5](https://github.com/google/stellar-engine/commit/5ecc0e51713b6d8000a814b9c4babd056e4663b7))
  * Adds `blueprints/il5/artifact-registies` with HSM-backed Cloud KMS encryption and least-privilege service account bindings for container image repositories.
* **blueprints:** add Compute Engine bastion host pattern blueprint with IAP SSH firewall rules and existing tenant VPC lookup ([8a46b37](https://github.com/google/stellar-engine/commit/8a46b3797dc0a1b4014f16ea9309ff0bf57ef3f9))
  * Adds the Compute Engine bastion host pattern blueprint with IAP TCP forwarding firewall rules and removes deprecated `sourcerepo.googleapis.com` API activations across stages so administrators can connect to private VMs without public IP addresses.
* **blueprints:** add private GKE cluster blueprint with Shielded GKE Nodes, Dataplane V2, Binary Authorization, and HSM CMEK encryption ([2078cda](https://github.com/google/stellar-engine/commit/2078cdab25c3d0f65f737727b61733441b4e0559))
  * Adds `blueprints/il5/gke-project` to provision a private GKE cluster with Shielded GKE Nodes, Dataplane V2, Binary Authorization, and HSM-backed application-layer secret encryption.
* **blueprints:** add Security Onion intrusion detection blueprint on Compute Engine with HSM-backed CMEK encryption ([7d9cd1d](https://github.com/google/stellar-engine/commit/7d9cd1d0f25accc96b950b0f6c2a33735b801310))
  * Adds `blueprints/il5/gcp-ce-security-onion` to deploy a Security Onion network monitoring instance on Compute Engine with HSM-encrypted persistent disks.
* **blueprints:** add multi-subnet VPC peering blueprint with secondary CIDR range support ([56bb583](https://github.com/google/stellar-engine/commit/56bb583347f9580f62974a2610aed3fabee54801))
  * Adds `blueprints/il5/vpc-peering-project` supporting multi-subnet VPC network peering and secondary GKE pod and service CIDR ranges so tenant projects can peer with shared landing zone networks.


### Bug Fixes

* **0-bootstrap:** interpolate project IDs directly during initial bootstrap before projects exist in state ([69805fc](https://github.com/google/stellar-engine/commit/69805fcdf406621f086b572419734a8d4ca49ae4))
  * Removes a premature `data.google_project` lookup in `fast/stages-aw/2-networking-f-ngfw/ngfw.tf` that failed during initial bootstrap before target projects existed.
* **2-networking:** add management and us-east4 DMZ subnets and extend NGFW bootstrap readiness wait duration ([235b080](https://github.com/google/stellar-engine/commit/235b0809d2be9682d1a519f7261fd843a5e44bcd))
  * Extends the NGFW bootstrap readiness wait duration in `fast/stages-aw/2-networking-f-ngfw/ngfw.tf` and replaces personal sample project YAML files in `3-project-factory` with a single `sample-dev.yaml.sample` template so firewall appliances finish bootstrapping before dependent routes apply.
* **blueprints:** standardize Cloud KMS keys across IL5 blueprints to use HSM protection level ([8f48b2d](https://github.com/google/stellar-engine/commit/8f48b2dc6f163320413de8d03de5b59202990b9f))
  * Updates default Cloud KMS key configurations across `blueprints/il5/*` to use the `HSM` protection level required for IL5 workloads.


## [daily-2024.06.12](https://github.com/google/stellar-engine/compare/daily-2024.06.08...daily-2024.06.12) (2024-06-11)


### Features

* **0-bootstrap:** enable KMS encryption support and regional location configuration for Pub/Sub log sinks ([7868da2](https://github.com/google/stellar-engine/commit/7868da2402e3bfbb523bf87dba1a845ed2c88038))
  * Configures Cloud KMS encryption keys and regional location handling for Pub/Sub log export sinks in `fast/stages-aw/0-bootstrap/log-export.tf` so organization audit logs exported to Pub/Sub are encrypted with CMEK.
* **3-project-factory:** provision per-project tenant VPCs with peering to the landing zone and dynamic CIDR allocation ([7f0313b](https://github.com/google/stellar-engine/commit/7f0313b616df74df2c026587155a9195457a33d9))
  * Refactors `fast/stages-aw/3-project-factory/dev` to read project and VPC peering parameters directly from Terraform variables instead of external files.


### Bug Fixes

* **2-networking:** add tenant return routes on the NGFW Cloud Router and allow SSH ingress to the management bastion ([1960e8c](https://github.com/google/stellar-engine/commit/1960e8cb53167f128b1166443eea150d2461be3c))
  * Adds static return routes for `10.200.0.0/16` tenant subnets on the NGFW Cloud Router and adds management bastion SSH ingress rules in `fast/stages-aw/2-networking-f-ngfw` so return traffic reaches spoke workloads and operators can administer firewall appliances over IAP.


## [daily-2024.06.08](https://github.com/google/stellar-engine/compare/daily-2024.06.07...daily-2024.06.08) (2024-06-07)


### Features

* **blueprints:** add Cloud Pub/Sub blueprint with HSM-backed CMEK encryption and dedicated publisher and subscriber service accounts ([0486fd3](https://github.com/google/stellar-engine/commit/0486fd336d2e2c5211d989d85927d1c752cfcf93))
  * Adds `blueprints/il5/pub-sub-project` to provision Pub/Sub topics and subscriptions encrypted with HSM-backed Cloud KMS keys and dedicated publisher and subscriber service accounts.


## [daily-2024.06.07](https://github.com/google/stellar-engine/compare/daily-2024.06.04...daily-2024.06.07) (2024-06-06)


### Bug Fixes

* **blueprints:** refactor Compute Engine Shielded VM blueprint variable declarations and module wiring ([469904e](https://github.com/google/stellar-engine/commit/469904e49d42d20e0586229ebbd7b977dc420665))
  * Refactors variable declarations, module inputs, and `terraform.tfvars.sample` in `blueprints/il5/shielded-vm-project` so Compute Engine instance and disk encryption settings are configured through top-level variables.


## [daily-2024.06.04](https://github.com/google/stellar-engine/compare/daily-2024.05.24...daily-2024.06.04) (2024-06-03)


### Features

* **0-bootstrap:** support CMEK encryption keys and custom log filters for organization log sink destinations ([1421565](https://github.com/google/stellar-engine/commit/14215650e48c77cc67b8a0570e7acf8173d30a28))
  * Grants Cloud KMS decrypter and encrypter IAM bindings to logging service agents and supports custom log sink filters in `fast/stages-aw/0-bootstrap`.
* **2-networking:** add Palo Alto Networks Next-Generation Firewall stage with management bastion, Cloud NAT, and regional KMS encryption ([30cbc7a](https://github.com/google/stellar-engine/commit/30cbc7aba2421455e80531c841fab4990a3897fb))
  * Adds the Palo Alto Networks Next-Generation Firewall networking stage under `fast/stages-aw/2-networking-f-ngfw` with a management bastion, Cloud NAT, and regional KMS disk encryption to inspect north-south and east-west IL5 traffic.
* **blueprints:** add Compute Engine persistent disk blueprint with CMEK encryption and dedicated service account bindings ([d0bfcde](https://github.com/google/stellar-engine/commit/d0bfcde872d23dbda0596c8be5141493e49e4a1f))
  * Adds `blueprints/il5/compute-persistent-disk` to provision Compute Engine instances with CMEK-encrypted persistent disks and dedicated service accounts.


### Bug Fixes

* **2-networking:** configure default landing zone routes, health check firewall rules, and sensitive NGFW bootstrap password outputs ([e6e0076](https://github.com/google/stellar-engine/commit/e6e0076842abbf9d8e8591e47cdb64b6ef8dd0ec))
  * Configures default landing zone routes, load balancer health check firewall rules, and sensitive NGFW bootstrap password outputs in `fast/stages-aw/2-networking-f-ngfw` so appliance health probes succeed and bootstrap credentials are redacted from CLI output.


## [daily-2024.05.24](https://github.com/google/stellar-engine/compare/daily-2024.05.18...daily-2024.05.24) (2024-05-23)


### Features

* **blueprints:** add BigQuery project blueprint with CMEK-encrypted dataset provisioning and sample configuration ([dd9fae7](https://github.com/google/stellar-engine/commit/dd9fae7816000b53fd354edf12eaa6d81c40a702))
  * Adds `blueprints/il5/bq-project` to provision a project, Cloud KMS keyring, and CMEK-encrypted BigQuery dataset with sample `terraform.tfvars.sample` inputs.


### Bug Fixes

* **blueprints:** standardize BigQuery blueprint directory layout, module variable bindings, and deployment documentation ([13b8778](https://github.com/google/stellar-engine/commit/13b8778b5eff8fda112b8a60ddb55c769861b443))
  * Removes unused variable declarations in `blueprints/il5/bq-project/variables.tf` and aligns module inputs with the blueprint README so sample configurations plan cleanly.


## [daily-2024.05.18](https://github.com/google/stellar-engine/compare/daily-2024.04.24...daily-2024.05.18) (2024-05-17)


### Features

* **1-resman:** integrate Assured Workloads folder provisioning and CMEK state buckets at the tenant folder level ([d43db29](https://github.com/google/stellar-engine/commit/d43db297b39e6acc8314321cfe155a8ee3b17a90))
  * Integrates `modules/assured-workload` into `fast/stages-aw/1-resman` to create Assured Workloads folders per tenant compliance regime and encrypts Stage 1 state buckets with a `gcs` Cloud KMS key in `iac-core-0`.
* **3-project-factory:** configure initial tenant project definitions and IAM group bindings for IL5 workloads ([bd4e5f3](https://github.com/google/stellar-engine/commit/bd4e5f37bfb46b15d458665ab2869f4dc87539c6))
  * Adds IAM group bindings and sample configuration variables in `blueprints/il5/kms-project` and `fast/stages-aw/3-project-factory` for IL5 tenant workloads.
* **blueprints:** add Cloud KMS blueprint with CMEK keyring and key provisioning for IL5 projects ([96ee83c](https://github.com/google/stellar-engine/commit/96ee83c9ab1b452bc0cce88240572994a4fd2527))
  * Adds `blueprints/il5/kms-project` to provision dedicated Cloud KMS keyrings, HSM keys, and rotation schedules for IL5 projects.
* **blueprints:** add Cloud SQL for PostgreSQL blueprint with CMEK encryption ([5d69bd9](https://github.com/google/stellar-engine/commit/5d69bd98373476084ae28ac77b4115ddfc26f541))
  * Adds `blueprints/il5/postgresql` to provision a private-IP Cloud SQL for PostgreSQL instance encrypted with a Customer-Managed Encryption Key.
* **blueprints:** add Cloud Storage blueprint with private bucket defaults, CMEK encryption, and Autoclass support ([25863ed](https://github.com/google/stellar-engine/commit/25863edf7ca7f819c8e733ffcf182a5d192859cb))
  * Adds `blueprints/il5/gcs-project` to provision Cloud Storage buckets with uniform bucket-level access, public access prevention, CMEK encryption, and Autoclass lifecycle management.
* **blueprints:** add Compute Engine Shielded VM blueprint with hardened instance defaults and sample configuration ([4f26a18](https://github.com/google/stellar-engine/commit/4f26a18aa058eec61cdecc4364d3d8fded251442))
  * Adds `blueprints/il5/shielded-vm-project` to provision Shielded Compute Engine VMs with vTPM, integrity monitoring, Secure Boot, and CMEK-encrypted boot disks.


### Bug Fixes

* **1-resman:** place top-level tenant core project inside the IL5 Assured Workloads folder ([4a602b2](https://github.com/google/stellar-engine/commit/4a602b2f6ced1e3768d9a80b3f0480d819cf70de))
  * Updates `fast/stages-aw/1-resman/branch-tenants.tf` so the top-level tenant `core` project is created inside the tenant's IL5 Assured Workloads folder.
* **blueprints:** remove hardcoded project and email defaults and enforce explicit KMS module dependencies in Cloud Storage blueprint ([897df83](https://github.com/google/stellar-engine/commit/897df833140e67d5fa65ef15cbb25cb03652f891))
  * Removes hardcoded project ID and email default values in `blueprints/il5/gcs-project/variables.tf` so callers must supply explicit environment values.
* **tests:** adapt FAST stage unit test fixtures for fast/stages-aw ([b5110ad](https://github.com/google/stellar-engine/commit/b5110add18f165adbb415fcf048a96216db68386))
  * Clones and adapts FAST Stage 0 `tftest` unit test fixtures under `tests/fast/stages-aw/s0_bootstrap` so `fast/stages-aw` changes can be validated with `terraform test`.


## [daily-2024.04.24](https://github.com/google/stellar-engine/compare/daily-2024.04.23...daily-2024.04.24) (2024-04-23)


### Bug Fixes

* **0-bootstrap:** default sample organization location and storage region to US in terraform.tfvars.sample ([0ada075](https://github.com/google/stellar-engine/commit/0ada075e607c0cf1143cf0283a903a11691b0a0a))
  * Updates `fast/stages-aw/0-bootstrap/terraform.tfvars.sample` to default organization and storage locations to `US` and `us` so sample bootstrap deployments keep resources inside US regions.
* **0-bootstrap:** include bootstrap_user variable in the initial stage apply command and remove obsolete symlink instructions ([a0926c2](https://github.com/google/stellar-engine/commit/a0926c2999e5aa9822b46e4da9ac8e9ab9cbd600))
  * Includes `-var bootstrap_user=...` in the initial `terraform apply` command and removes obsolete symlink instructions in `fast/stages-aw/0-bootstrap/README.md` so first-time operators pass required bootstrap identity inputs.
* **fast:** document gcloud config set project prerequisites across 1-resman, 2-networking, and 2-security stage READMEs ([c3c0190](https://github.com/google/stellar-engine/commit/c3c019085f755aa741c89d97bd5aad637a989b91))
  * Adds `gcloud config set project` prerequisite steps to the table of contents and deployment instructions in `fast/stages-aw/1-resman`, `2-networking-c-nva`, and `2-security` READMEs.


## [daily-2024.04.23](https://github.com/google/stellar-engine/compare/0494d36...daily-2024.04.23) (2024-04-23)


### Features

* **0-bootstrap:** document bootstrap service account IAM permission requirements ([7b9f013](https://github.com/google/stellar-engine/commit/7b9f013317827f8239f81a9bd4a45a23f78c26e7))
  * Documents required organization and folder IAM permissions for stage automation service accounts in `fast/stages-aw/1-resman`, `2-networking-c-nva`, and `2-security` READMEs so operators grant prerequisite roles before running Terraform.
* **fast:** initialize Assured Workloads stages under fast/stages-aw and default regions to US locations ([997ba85](https://github.com/google/stellar-engine/commit/997ba85f90642e1c391b5aab50e855b221ab1ceb))
  * Initializes the Assured Workloads stage hierarchy under `fast/stages-aw/` and updates default subnet and resource regions from European locations to `us-east1` and `us-east4`.


### Bug Fixes

* **fast:** prune unused networking and project factory stage variants from fast/stages-aw ([a7882c0](https://github.com/google/stellar-engine/commit/a7882c0efcc82fb1a39f814be8a844f3981a04f4))
  * Removes unused upstream `3-data-platform`, `3-gke-multitenant`, and `3-secops` stage directories from `fast/stages-aw/` so the repository contains only Assured Workloads stages.
* **fast:** replace cross-stage file symlinks with direct stage configurations and document Terraform version constraints ([e7be33a](https://github.com/google/stellar-engine/commit/e7be33abad805b17039ea4a52bdd92ad433cfe4a))
  * Replaces broken cross-stage file symlinks in `fast/stages-aw/` with direct stage configuration files and documents Terraform version constraints in stage READMEs so stages can be cloned and initialized across platforms.
