# Networking with network virtual appliances

Stage 2 deploys centralized hub-and-spoke Shared VPC infrastructure inspected by Network Virtual Appliances between the landing and DMZ zones for IL4 and IL5 Assured Workloads environments:

- The landing hub VPC centralizes connectivity to on-premises networks, spoke VPCs, and shared services such as CI/CD, repositories, and monitoring.
- Environment spoke VPCs isolate workloads per environment while preserving controlled transit to central services.
- Dedicated Shared VPC host projects separate network administration from workload service projects.
- Cloud DNS peering and forwarding zones centralize hybrid and internal name resolution across the hub and spokes.

[VPC network peering](https://cloud.google.com/vpc/docs/vpc-peering) connects the landing hub VPC to environment spoke VPCs with full bandwidth and low latency. Customize subnet counts and CIDR allocations through Terraform variables or YAML factory files without modifying module code.

<p align="center">
  <img src="images/Stellar-Engine-Network-IL-5.png" alt="Networking diagram">
</p>

<!-- BEGIN TOC -->
- [1 Design overview](#1-design-overview)
  - [Palo Alto NGFW](#palo-alto-ngfw)
  - [Multi-regional deployment](#multi-regional-deployment)
  - [VPC design](#vpc-design)
  - [Internal connectivity](#internal-connectivity)
  - [IP addressing and routing](#ip-addressing-and-routing)
  - [Internet egress](#internet-egress)
  - [VPC and hierarchical firewalls](#vpc-and-hierarchical-firewalls)
  - [DNS design](#dns-design)
- [2 Stage file layout](#2-stage-file-layout)
  - [VPCs](#vpcs)
  - [Hybrid connectivity](#hybrid-connectivity)
  - [Routing](#routing)
  - [Firewalls](#firewalls)
  - [DNS architecture](#dns-architecture)
    - [Cloud environment](#cloud-environment)
- [3 Stage deployment](#3-stage-deployment)
  - [Provider and variable files](#provider-and-variable-files)
  - [Service account impersonation](#service-account-impersonation)
  - [Default gcloud project](#default-gcloud-project)
  - [Variable configuration](#variable-configuration)
  - [Delayed billing association](#delayed-billing-association)
  - [Terraform execution](#terraform-execution)
    - [Private Google Access](#private-google-access)
- [4 Customizations](#4-customizations)
  - [Default regions](#default-regions)
  - [Cloud KMS protection level](#cloud-kms-protection-level)
  - [Network Connectivity Center transit](#network-connectivity-center-transit)
  - [Per-VPC Private Service Connect](#per-vpc-private-service-connect)
  - [Private Services Access VPC Service Controls](#private-services-access-vpc-service-controls)
  - [Hybrid Cloud DNS forwarding](#hybrid-cloud-dns-forwarding)
  - [NGFW health checks and load balancers](#ngfw-health-checks-and-load-balancers)
  - [NGFW STIG hardening and secrets](#ngfw-stig-hardening-and-secrets)
  - [NGFW TLS syslog forwarding](#ngfw-tls-syslog-forwarding)
  - [NGFW BYOL licensing](#ngfw-byol-licensing)
  - [NGFW Panorama registration](#ngfw-panorama-registration)
  - [NGFW Redis session resiliency](#ngfw-redis-session-resiliency)
  - [IAM Deny guardrails](#iam-deny-guardrails)
- [5 Palo Alto NGFW configuration](#5-palo-alto-ngfw-configuration)
  - [Management console access](#management-console-access)
  - [Bootstrap XML updates](#bootstrap-xml-updates)
- [6 Redeployment](#6-redeployment)
- [Variables](#variables)
- [Outputs](#outputs)
<!-- END TOC -->

## 1 Design overview

### Palo Alto NGFW

This stage deploys Palo Alto VM-Series Next-Generation Firewalls to provide intrusion detection, intrusion prevention, and TLS inspection for IL4 and IL5 accreditations.

### Multi-regional deployment

Configure the `regions` variable to deploy regional NVA instance templates, managed instance groups, internal load balancers, and test VMs into one or two Assured Workloads regions supported for IL4 or IL5. Weigh the operational cost of running dual-region firewall appliances against your availability requirements when selecting single-region versus multi-region topology.

### VPC design

The central VDSS inspection boundary separates traffic across two transit VPC networks connected by regional multi-zone [Managed Instance Groups](https://cloud.google.com/compute/docs/instance-groups) of Palo Alto VM-Series appliances fronted by regional internal passthrough Network Load Balancers:

- The landing VPC serves as the trusted hub peered with environment spoke VPCs and terminates Cloud VPN tunnels from on-premises networks.
- The DMZ VPC serves as the untrusted boundary towards the public internet and hosts [Cloud NAT](https://cloud.google.com/nat/docs/overview).
- Cross-environment traffic and north-south traffic between landing and DMZ networks traverse the NVA appliances, which come up unlicensed for initial routing and NAT bootstrap until you apply production licenses and security policies.
- Outbound traffic from landing networks to DMZ networks undergoes source NAT on the NVAs unless excluded by policy.

Each VPC operates as a [Shared VPC](https://cloud.google.com/vpc/docs/shared-vpc) in a dedicated host project so organization administrators retain central control over subnets, routes, and firewalls while delegating workload deployment to service project administrators. Environment spoke definitions flow directly from `0-bootstrap` and `1-resman`, and you can extend spokes across single-organization or multi-organization layouts.

### Internal connectivity

Environment spokes peer directly with the landing hub VPC while multi-NIC appliances bridge the landing and DMZ VPCs:

- [VPC Network Peering](https://cloud.google.com/vpc/docs/vpc-peering) connects the landing VPC to spoke VPCs with zero per-GB transit cost, full line-rate bandwidth, and no added latency, though peering is non-transitive, exchanges all subnet routes without granular filtering, and shares peering-group quotas.
- [Multi-NIC NVA appliances](https://cloud.google.com/architecture/best-practices-vpc-design#multi-nic) connect the landing and DMZ VPCs to enforce Layer 7 IPS inspection and vendor policy parity with on-premises firewalls, trading off higher VM and licensing costs, VM throughput ceilings, and HA failover management.

### IP addressing and routing

Plan your cloud IP address space up front so routes aggregate into larger CIDR blocks and stay well within [Cloud Router](https://cloud.google.com/network-connectivity/docs/router/quotas) and [VPC](https://cloud.google.com/vpc/docs/quota) quotas.

By default, `terraform.tfvars.sample` places the three VDSS transit subnets inside `10.64.0.0/11` in `regions.primary` and assigns dedicated `/16` tenant workload ranges, `/24` proxy-only subnets (`proxy_subnets`), and optional [Private Services Access](https://cloud.google.com/vpc/docs/private-services-access) ranges (`psa_ranges`) per environment in `terraform.tfvars`.

The `<prefix>-net-vdss-host` project hosts three VDSS networks alongside one peered spoke VPC in a dedicated `<prefix>-<env>-net-host` Shared VPC host project created for each `<env>` environment defined in `1-resman`:

| name | description |
| --- | --- |
| `vdss-mgmt-0` | Management network for the Palo Alto NGFW appliances and bastion host. |
| `vdss-dmz-0` | Internet-facing untrusted DMZ network. |
| `vdss-landing-0` | Trusted landing hub network peered with environment spoke VPCs. |

Default VDSS subnets allocate from the primary region:

| name | region | VPC network | CIDR |
| --- | --- | --- | --- |
| `mgmt-default` | `<primary-region>` | `vdss-mgmt-0` | `10.64.129.0/24` |
| `dmz-default` | `<primary-region>` | `vdss-dmz-0` | `10.64.128.0/24` |
| `landing-default` | `<primary-region>` | `vdss-landing-0` | `10.64.0.0/24` |

Each environment spoke VPC also receives workload subnets (`subnets`) and a regional proxy-only subnet (`proxy_subnets`).

Routing combines automatic subnet routes, VPC peering route exchange, and static routes on the VPCs and NVA appliances:

- Subnets within the same VPC exchange routes automatically.
- Environment spoke VPCs and the landing hub VPC exchange subnet routes over VPC peering by default (or via a STAR-topology Network Connectivity Center hub when `transit_mode = "ncc"`).
- Static routes in `vdss-landing-0` and `vdss-mgmt-0` steer default egress traffic toward the regional NVA internal load balancer VIP and the management default internet gateway respectively.
- Static routes on the NVA trusted interface return traffic to every spoke primary subnet, secondary subnet range, and proxy-only subnet. Because the NVAs hold a default route on the DMZ interface only, a reply to any spoke range missing a static route exits through the DMZ. Private Services Access ranges have no static route because VPC peering is not transitive.
- When extending `vdss-landing-0` with Cloud VPN or Cloud Interconnect, configure Cloud Routers to disable default subnet advertisements and advertise aggregated CIDR blocks through custom advertisements to conserve route quotas.

### Internet egress

Outbound internet traffic traverses a NAT policy from the landing zone to the DMZ zone on the Palo Alto NGFW. This stage deploys [Cloud NAT](https://cloud.google.com/nat/docs/overview) unconditionally in `vdss-dmz-0` (`module.dmz-nat-primary`) and `vdss-mgmt-0` (`module.dmz-nat-mgmt`) via `net-vdss.tf`. You can also adapt the design for per-VPC Cloud NAT, explicit forwarding proxies with URL filtering, or hairpinned egress through on-premises firewalls.

### VPC and hierarchical firewalls

Stage 2 combines a folder-level hierarchical firewall policy on the `Networking` folder with per-VPC firewall rules configured through `firewall_rules` and `cidrs`.

### DNS design

Cloud DNS private zones, peering zones, and response policies centralize name resolution across the VDSS hub and environment spokes:

- The `<prefix>-net-vdss-host` project hosts the root private zone (`<organization.domain>`) attached to `vdss-landing-0` and a `googleapis` response policy attached to `vdss-dmz-0`, `vdss-landing-0`, and `vdss-mgmt-0`.
- Environment spoke host projects host environment subdomains (`<env>.<organization.domain>`) visible to `vdss-landing-0` and delegate root `.` resolution to `vdss-landing-0` via DNS peering.
- [Cloud DNS response policies](https://cloud.google.com/dns/docs/zones/manage-response-policies#create-response-policy-rule) resolve [Private Google Access domains](https://cloud.google.com/vpc/docs/configure-private-google-access#domain-options) privately.

If adding hybrid Cloud VPN connectivity, route `35.199.192.0/19` from on-premises networks into the tunnels and forward `private.googleapis.com`, `restricted.googleapis.com`, and `<organization.domain>` queries to inbound DNS addresses on `vdss-landing-0`.

## 2 Stage file layout

### VPCs

The `net-vdss.tf` and `branch-net-envs.tf` files define the VDSS transit networks and environment spoke networks:

- The [`project`](../../../modules/project) module provisions `<prefix>-net-vdss-host` and each `<prefix>-<env>-net-host` [Shared VPC host project](https://cloud.google.com/vpc/docs/shared-vpc) and enables required APIs.
- The [`net-vpc`](../../../modules/net-vpc) module manages subnets from `subnets` and `proxy_subnets`, Private Google Access routes, landing DNS inbound policies, and [Private Services Access](https://cloud.google.com/vpc/docs/configure-private-services-access#allocating-range) ranges via `psa_ranges`, while `psc.tf` falls back to a default `/22` `default-peering` range when `psa_ranges` is empty for an environment (or its `dev` fallback).
- The [`net-cloudnat`](../../../modules/net-cloudnat) module provisions Cloud NAT in `vdss-dmz-0` and `vdss-mgmt-0`.

### Hybrid connectivity

This stage does not deploy VPN or Interconnect tunnels by default. When hybrid connectivity is required, add [`net-vpn-ha`](../../../modules/net-vpn-ha) resources targeting `vdss-landing-0` or deploy `blueprints/il5/ha-vpn-multicloud`.

### Routing

Each [`net-vpc`](../../../modules/net-vpc) call in `net-vdss.tf` and `branch-net-envs.tf` configures Private Google Access routes (unless `psc_google_apis.enabled = true`), while `ngfw-routes.tf` computes NGFW return routes across every spoke primary subnet, secondary range, and proxy-only subnet for `templates/bootstrap.xml.tpl`, `ngfw.tf` configures `default-route-nva` in `vdss-landing-0`, `net-vdss.tf` configures `default-route-mgmt` in `vdss-mgmt-0`, and `factory-ncc.tf` with `ngfw.tf` configures spoke default routes when `transit_mode = "ncc"`.

### Firewalls

Per-VPC firewall rules use [`net-vpc-firewall`](../../../modules/net-vpc-firewall) configured via `firewall_rules` and `cidrs` in `net-vdss.tf` and `branch-net-envs.tf`.

Folder-level hierarchical firewall policies in `main.tf` attach to the `Networking` folder via [`folder`](../../../modules/folder) and [`net-firewall-policy`](../../../modules/net-firewall-policy/README.md#factory) using optional factory files under `factories_config.data_dir` (`cidrs.yaml` and `hierarchical-ingress-rules.yaml`).

### DNS architecture

The `net-vdss.tf`, `branch-net-envs.tf`, `dns.tf`, and `psc-google-apis.tf` files configure [`dns`](../../../modules/dns) and [`dns-response-policy`](../../../modules/dns-response-policy) resources for the root domain (`org-domain`), optional hybrid forwarding zones (`dns_forwarding_zones`), Google APIs response policies (`googleapis` and optional per-VPC PSC response policies), and per-environment subdomains (`<env>-org-domain` and `<env>-root-dns-peering`).

#### Cloud environment

The root DNS zone in `<prefix>-net-vdss-host` acts as the central resolver for spoke VPCs through root DNS peering (`<env>-root-dns-peering`). Grant visibility to both `vdss-landing-0` and `vdss-dmz-0` when adding spoke private zones (`<env>-org-domain`) if DMZ workloads also need to resolve spoke names.

## 3 Stage deployment

Deploy this stage after [0-bootstrap](../0-bootstrap) and [1-resman](../1-resman) so the Stage 2 automation service account, state bucket, and upstream `.auto.tfvars.json` files exist.

### Provider and variable files

Stage 2 consumes generated provider and `.auto.tfvars.json` files from [Stage 0 and Stage 1](../0-bootstrap/README.md). Run `stage-links.sh` from the FAST root directory with your Stage 0 outputs bucket or local outputs path to print the `gcloud storage cp` commands:

```bash
../../stage-links.sh gs://xxx-prod-iac-core-outputs-0
```

Copy the generated provider and variable files into the stage directory:

```bash
gcloud storage cp gs://xxx-prod-iac-core-outputs-0/providers/2-networking-providers.tf ./
gcloud storage cp gs://xxx-prod-iac-core-outputs-0/tfvars/0-globals.auto.tfvars.json ./
gcloud storage cp gs://xxx-prod-iac-core-outputs-0/tfvars/0-bootstrap.auto.tfvars.json ./
gcloud storage cp gs://xxx-prod-iac-core-outputs-0/tfvars/1-resman.auto.tfvars.json ./
```

### Service account impersonation

The generated provider file impersonates the Stage 2 automation service account. Ensure your active user identity belongs to `gcp-devops` or `gcp-organization-admins`.

### Default gcloud project

Set your default `gcloud` project to the Stage 0 automation project before running Terraform manually from the command line.

Look up the automation project ID from Stage 0 outputs:

```bash
cd ../0-bootstrap
terraform output project_ids
```

Configure the default project in `gcloud` and return to the Stage 2 directory:

```bash
gcloud config set project <prefix>-prod-iac-core-0
cd ../2-networking-b-il5-ngfw
```

### Variable configuration

Stage 2 inputs fall into three groups:

- Organization-wide globals populated from `0-globals.auto.tfvars.json`.
- Upstream stage resource identifiers populated from `0-bootstrap.auto.tfvars.json` and `1-resman.auto.tfvars.json`.
- Stage-specific customizations set in `terraform.tfvars`, documented in [Customizations](#4-customizations) and the [Variables](#variables) table.

To write downstream stage output files to a local directory, set `outputs_location` in `terraform.tfvars`:

```tfvars
outputs_location = "~/fast-config"
```

### Delayed billing association

Delayed billing linkage is unsupported for production and intended only for development environments where Terraform cannot attach billing accounts directly:

- Set `billing_account.id` to `null` temporarily in `0-globals.auto.tfvars.json`.
- Target each project resource (`module.vdss-host-project`, `module.env-spoke-projects["Prod"]`, `module.env-spoke-projects["Int"]`, `module.env-spoke-projects["Test"]`) individually and untaint it if needed:
  `terraform apply -target 'module.vdss-host-project.google_project.project[0]'`
  `terraform untaint 'module.vdss-host-project.google_project.project[0]'`
- Link the billing account to the created projects manually.
- Restore `billing_account.id` in `0-globals.auto.tfvars.json` and run `terraform apply`.

### Terraform execution

Initialize and apply the stage once provider and variable files are in place:

```bash
terraform init
terraform plan
terraform apply
```

#### Private Google Access

[Private Google Access](https://cloud.google.com/vpc/docs/private-google-access) comes preconfigured across Stage 2:

- Cloud DNS response policies in the landing project resolve supported Google API domains to Private Google Access VIPs.
- Static routes for `private.googleapis.com` and `restricted.googleapis.com` VIP ranges exist on every VPC except the DMZ VPC.
- Advertise the Private Google Access VIP ranges through custom Cloud Router or VPN tunnel advertisements if adding hybrid connectivity so on-premises networks can reach Google APIs privately.

## 4 Customizations

### Default regions

The `regions` variable maps `regions.primary` to a Google Cloud region. Replace every `<region>` placeholder in `terraform.tfvars` with the `regions.primary` value from Stage 0:

- Update the region values in `regions` to match your target Assured Workloads regions.
- Keep `landing-default`, `dmz-default`, and `mgmt-default` in `regions.primary` because the NGFW instance templates and bootstrap configuration look up those subnets by primary region.

### Cloud KMS protection level

The `kms_protection_level` variable (inherited from `0-bootstrap.auto.tfvars.json` and defaulting to `"HSM"` when `null`) sets `version_template.protection_level` (`"HSM"` or `"SOFTWARE"`) on `module.kms.google_kms_crypto_key.default["default"]`:

- Use `"HSM"` for IL4 and IL5 accreditations; `"SOFTWARE"` is supported for lower-assurance or sandbox environments.
- Existing deployments provisioned before this stage honored `kms_protection_level` created `vdss-keyring/cryptoKeys/default` with `"HSM"` even if `0-bootstrap.auto.tfvars.json` exported `kms_protection_level = "SOFTWARE"`. Because `protection_level` is `ForceNew` and Cloud KMS never permanently deletes CryptoKey names, pin `kms_protection_level = "HSM"` in a lexically later `*.auto.tfvars` file (for example `z-kms-override.auto.tfvars`, since `*.auto.tfvars.json` overrides `terraform.tfvars`) or pass `-var="kms_protection_level=HSM"` before upgrading such deployments.

### Network Connectivity Center transit

Set `transit_mode = "ncc"` to replace classic VPC network peering between environment spokes and the landing hub with a STAR-topology Network Connectivity Center hub (`main`) inside the VDSS host project:

- Leaving `transit_mode` at its default value `peering` preserves existing VPC peering between environment spokes and `vdss-landing-0`.
- Setting `transit_mode = "ncc"` enables `networkconnectivity.googleapis.com`, places `vdss-landing-0` in the `center` group and every `<env>-spoke-0` VPC in the `edge` group, and skips classic peering resources (`module.peering-envs` and `time_sleep.peering_delay`).
- Because NCC VPC spokes exchange subnet routes only and do not propagate custom static routes, `transit_mode = "ncc"` creates one `0.0.0.0/0` `google_compute_route` per environment spoke (`google_compute_route.ncc_spoke_default`) with `next_hop_ilb` set to the IPv4 VIP of `module.ilb-nva-vdss["primary"]` after spoke attachment completes.
- Switching `transit_mode` from `peering` to `ncc` destroys classic VPC peerings before attaching NCC VPC spokes; if reverting from `ncc` to `peering`, apply a two-step transition by removing the NCC VPC spokes first before re-enabling VPC peering.
- Extend the `main` hub or define additional hubs through `ncc_hubs` or YAML files under `data/ncc-hubs/` using `factories_config.ncc_hubs` and `schemas/ncc-hub.schema.json`.
- Plan-time validations and lifecycle preconditions require explicit project IDs in `auto_accept`, reject wildcard `*` auto-accept entries, and prevent `vdss-mgmt-0` from attaching to a data-plane NCC hub.

### Per-VPC Private Service Connect

Set `psc_google_apis.enabled = true` to provision per-VPC Private Service Connect endpoints for Google APIs targeting `vpc-sc` by default or `all-apis`, avoiding NGFW source NAT hairpinning for Google API traffic:

- Each environment spoke VPC and `vdss-landing-0` receives its own PSC forwarding rule (`modules/net-address`) and Cloud DNS response policy (`data/dns-policy-rules.yaml`) setting `accounts.google.com.` to `bypassResponsePolicy`.
- Service Directory registration defaults to `regions.primary` when `psc_google_apis.service_directory_registration` or its `region` is unset so single-region Assured Workloads enclaves avoid Google Cloud's implicit `us-central1` fallback.
- Under the default `bundle = "vpc-sc"`, the per-VPC response policies map `restricted.googleapis.com.` and VPC-SC Google API domains to the local PSC IP while setting `private.googleapis.com.` and non-VPC-SC domains (`dl.google.com`, `*.gstatic.com`, `packages.cloud.google.com`, `source.developers.google.com`) to `bypassResponsePolicy` because the `vpc-sc` bundle rejects non-VPC-SC services. Reach `dl.google.com` or `packages.cloud.google.com` by switching to `bundle = "all-apis"` or routing them through an explicit egress proxy or NGFW policy.
- Enabling per-VPC PSC removes legacy `199.36.153.4/30` and `199.36.153.8/30` Google API routes from `vdss-landing-0` and spoke VPCs, scopes `landing-dns-policy-googleapis` to `vdss-landing-0`, and attaches a dedicated Private Google Access response policy (`module.vdss-mgmt-dmz-dns-policy-googleapis`) to `vdss-mgmt-0` and `vdss-dmz-0` after detaching them from `landing-dns-policy-googleapis` so `management-bastion` and NGFW bootstrap keep resolving Google APIs privately via `199.36.153.4/30` (`vpc-sc`) or `199.36.153.8/30` (`all-apis`).
- Enabling `psc_google_apis.enabled = true` on a brownfield deployment triggers a ForceNew replacement of each spoke's root `.` DNS peering zone (`module.env-dns-peer-landing-root`) with `${organization.domain}.`, causing a brief DNS interruption during apply and dropping automatic peering for custom private DNS zones outside `${organization.domain}.` and `dns_forwarding_zones` unless you add dedicated peering zones for them.
- Environment keys in `envs_folders` must produce unique 20-character PSC forwarding rule names when `psc_google_apis.enabled` is `true`.
- DNS response policy rules that answer with a PSC endpoint IP read the IP from the `modules/net-address` PSC outputs, so Terraform creates or updates them only after the PSC forwarding rules exist.
- To revert `psc_google_apis.enabled` from `true` to `false`, apply a two-step transition because a VPC network can bind to only one Cloud DNS response policy: run `terraform apply -destroy -target='module.vdss-mgmt-dmz-dns-policy-googleapis'` to detach the dedicated response policy from `vdss-mgmt-0` and `vdss-dmz-0`, then set `psc_google_apis.enabled = false` and run `terraform apply` so `landing-dns-policy-googleapis` binds to both VPCs again.

Migrate legacy `dns_policy_rules` before enabling `psc_google_apis` on an existing deployment, because the landing, spoke, and `vdss-mgmt-0`/`vdss-dmz-0` response policies then load the rules factory together with `dns_policy_rules`:

- Entries in `dns_policy_rules` override factory rules with the same key, so the Google API entries copied from `terraform.tfvars.sample` would keep Google API names on `private.googleapis.com.` and bypass the PSC endpoints and VPC Service Controls.
- Plan fails when `psc_google_apis.enabled` is `true` and a `dns_policy_rules` entry reuses a factory rule key or `dns_name`, or points `local_data` at `private.googleapis.com.`, `restricted.googleapis.com.`, or their `199.36.153.4/30` and `199.36.153.8/30` VIPs.
- Delete those Google API entries from `dns_policy_rules` in the same change that enables `psc_google_apis`, and keep only custom rules such as on-premises names. Leave them in place while `psc_google_apis.enabled` is `false`, because the default mode resolves Google APIs from `dns_policy_rules` alone.
- To change Google API handling, copy `data/dns-policy-rules.yaml`, edit the copy, and set `factories_config.dns_policy_rules_file` to its path, or set `factories_config.data_dir` to a directory that contains `dns-policy-rules.yaml`.
- An explicit `factories_config.dns_policy_rules_file` must point to an existing file, otherwise plan fails. When it is unset, the stage reads `<factories_config.data_dir>/dns-policy-rules.yaml` and falls back to the stage's `data/dns-policy-rules.yaml`. The stage reads the rules factory only when `psc_google_apis.enabled` is `true`.

### Private Services Access VPC Service Controls

Set `enable_psa_vpc_sc = true` (default `false`) to enable VPC Service Controls on every environment spoke VPC Private Services Access peering (`servicenetworking.googleapis.com`) through `google_service_networking_vpc_service_controls.psa` in `psa-vpc-sc.tf`:

- Without this setting, Google-managed PSA producer VPC networks (used by services such as AlloyDB, Cloud SQL, Filestore, and Vertex AI private peering) retain a default `0.0.0.0/0` internet gateway route even when the host project is enrolled in a VPC Service Controls perimeter.
- Enabling `enable_psa_vpc_sc` removes that default internet route from the producer VPC network and configures routing and private DNS for `199.36.153.4/30` (`restricted.googleapis.com`).
- The resource mirrors the `psa_ranges` environment lookup order (lowercase key, exact-case key, `dev` fallback, or default `/22` peering in `psc.tf`), skips environments whose custom `psa_ranges` target only non-`servicenetworking.googleapis.com` producers, and orders automatically after both `modules/net-vpc` PSA connections and `google_service_networking_connection.default`.
- If `export_routes = true` is set on a `psa_ranges` entry and the spoke VPC exports a custom `0.0.0.0/0` route, the producer network still imports that exported route.
- Destroying `google_service_networking_vpc_service_controls.psa` removes it from Terraform state without disabling VPC Service Controls on the service producer network; use `gcloud services vpc-peerings disable-vpc-service-controls` if disabling intentionally.

### Hybrid Cloud DNS forwarding

Configure `dns_forwarding_zones` to create Cloud DNS forwarding zones in the VDSS host project for on-premises or cross-cloud domains:

- Every zone domain must end with a trailing dot and cannot be the root domain `.` because a root forwarding zone breaks Compute Engine internal DNS resolution.
- Every forwarder map key must be a valid IPv4 address paired with a `forwarding_path` of `default` or `private`.
- When `psc_google_apis.enabled` is `true`, each environment spoke also receives a DNS peering zone to `vdss-landing-0` for every configured forwarding domain so spokes keep resolving hybrid names.

### NGFW health checks and load balancers

Customize dataplane probing and load balancer failover behavior with `ngfw_health_check` and `ngfw_ilb_config`:

- By default, `ngfw_health_check` probes TCP port 22 with `enable_logging = null`, preserving `false` on the managed instance group and `true` on the internal load balancers for zero-diff upgrades. Set `enable_logging` explicitly to `true` or `false` to override logging on both the managed instance group and internal load balancers.
- `ngfw_health_check.protocol` accepts only `TCP` or `HTTPS`. `templates/bootstrap.xml.tpl` disables HTTP on both dataplane interface management profiles, so HTTP probes would always fail and make managed instance group autohealing replace every NGFW.
- Before switching `ngfw_health_check.protocol = "HTTPS"` with port 443 and `request_path = "/unauth/php/health.php"`, add TCP port 443 ingress firewall rules from `cidrs.healthchecks` on both `vdss` (`landing`) and `dmz` VPCs. Applying HTTPS health checks without TCP port 443 firewall rules causes Google health check probes to fail and mark every NGFW backend unhealthy.
- Set `ngfw_ilb_config.persist_conn_on_unhealthy = "NEVER_PERSIST"` with optional `connection_draining_timeout_sec` and `failover_config` to drop stale sessions when an NGFW instance fails health checks.
- Set `ngfw_ilb_config.trusted_static_ips` and `ngfw_ilb_config.untrusted_static_ips` keyed by region name or alias to reserve deterministic internal VIPs through `modules/net-address`.

### NGFW STIG hardening and secrets

Configure DISA STIG bootstrap defaults, instance sizing, and write-only Secret Manager storage with `ngfw_stig_config`, `ngfw_machine_type`, and `ngfw_admin_password_secret`:

- Leaving `ngfw_stig_config = null` preserves legacy bootstrap defaults (`minimum-length` 12, `US/Pacific` timezone, no login banner, no admin lockout, and no default security rule override) while keeping `init-cfg.txt` unchanged when `ngfw_byol_license` is `null`.
- Setting `ngfw_stig_config` enforces a `min_password_length` of at least 16, defaults `timezone` to `UTC`, renders an XML-escaped `login_banner` with acknowledgment when provided, enables PAN-OS `<admin-lockout>` (`admin_lockout_failed_attempts = 3` and `admin_lockout_time_minutes = 15` by default; set `admin_lockout_failed_attempts = 0` to omit lockout, and note that `admin_lockout_time_minutes = 0` requires manual CLI unlock), and overrides `intrazone-default` (`allow`) and `interzone-default` (`deny`) with `log-end` enabled (`log_default_security_rules = true` by default).
- Set `ngfw_machine_type` to override the default `n2d-standard-4` machine type on `ngfw_template` (for example `n2d-standard-8`) when higher throughput or additional interfaces are required.
- PAN-OS VM-Series FIPS-CC mode cannot be enabled through `init-cfg.txt`. Enable FIPS-CC mode post-boot through the PAN-OS CLI (`debug fips-cc on`) or the Maintenance Recovery Tool (MRT); activation triggers a factory reset and requires re-applying a FIPS-compliant running configuration.
- Setting `ngfw_admin_password_secret.enabled = true` stores the generated administrator password in a regional CMEK-encrypted Secret Manager secret (`ngfw-admin-password` by default) using write-only secret versions (`wo_version`) and returns `null` from the legacy `ngfw_password` output. Although `wo_version` avoids a second copy in Secret Manager version state, `random_password.password` remains in Terraform state, so treat the Terraform state bucket as sensitive and restrict access strictly.
- Write-only secret versions resend the password only when `wo_version` changes. Increment `ngfw_admin_password_secret.wo_version` in the same apply as any change that replaces `random_password.password`, such as raising `ngfw_stig_config.min_password_length` above 16 or running `terraform apply -replace=random_password.password`. Otherwise replacement NGFW instances boot with the new password from `bootstrap.xml` while Secret Manager keeps the previous one.

### NGFW TLS syslog forwarding

Configure `ngfw_syslog_config` to forward PAN-OS system, configuration, traffic, and threat logs off-box over TLS (`SSL` on TCP port `6514` by default; `TCP` is also supported, and UDP is rejected) so managed instance group replacements do not discard local firewall audit logs:

- Leaving `ngfw_syslog_config = null` omits all syslog server profiles, CA certificates, and `Forward-To-Syslog` log-forwarding entries from `bootstrap.xml`.
- Pair this stage with the [syslog-collector](../../../blueprints/il5/syslog-collector) blueprint by setting `ngfw_syslog_config.server` to the collector internal load balancer IP address or DNS FQDN and aligning `ngfw_syslog_config.format` with the collector Fluent Bit parser (`IETF` pairs with `syslog-rfc5424` and `BSD` pairs with `syslog-rfc3164`).
- Populate `ngfw_syslog_config.ca_cert_secret` with a regional Secret Manager reference (`secret_id`, optional `project_id`, optional `location`, and optional `version`) to import the collector CA certificate into `<certificate>`, `<ssl-decrypt>`, and `<certificate-profile>` in `bootstrap.xml`. Grant `roles/secretmanager.secretAccessor` on that secret to the Stage 2 deploying service account; inline PEM certificates and private keys are rejected at plan time.
- When `forward_default_rules` is `true` (default), `bootstrap.xml` overrides `intrazone-default` and `interzone-default` with `log-end` enabled and attaches the `Forward-To-Syslog` profile alongside `Allow Trust to Untrust`.
- When the syslog collector enforces mutual TLS client authentication (`tls.verify_client_cert On` in `blueprints/il5/syslog-collector`), import the NGFW client certificate and private key post-boot through the PAN-OS XML API, CLI, or Panorama with `Certificate for Secure Syslog` enabled. PAN-OS encrypts `<private-key>` elements with a per-firewall master key and rejects plaintext PEM private keys in `bootstrap.xml`.

### NGFW BYOL licensing

Configure `ngfw_byol_license` with a regional Secret Manager reference (`secret_id`, optional `project_id`, optional `location`, and optional `version`) to activate Palo Alto VM-Series Bring Your Own License (BYOL) instances automatically during bootstrap:

- Leaving `ngfw_byol_license = null` skips `license/authcodes`, leaves `config/init-cfg.txt` unchanged, and omits `authcodes-version` and `init-cfg-md5` from `ngfw_template` metadata.
- When enabled, Stage 2 reads the authorization code from regional Secret Manager and writes it only to `license/authcodes` in each regional bootstrap bucket, the file PAN-OS reads for BYOL activation. `config/init-cfg.txt` carries no authorization code because `auth-code` is not a PAN-OS `init-cfg.txt` parameter.
- Stage 2 adds an `authcodes-version` rollout marker and `init-cfg-md5` to `ngfw_template` metadata so a new secret version or a changed `init-cfg.txt` triggers a managed instance group rollout. `authcodes-version` is a SHA-256 digest of the resolved secret version resource name and creation time, so it changes on every new secret version, including `latest` rotations that keep the same code, and never derives from the authorization code itself.
- Instance metadata is readable by any principal with `compute.instanceTemplates.get` or `compute.instances.get`, such as project viewers. Never publish digests of short secrets such as authorization codes there, because an offline brute force recovers them quickly.
- Grant `roles/secretmanager.secretAccessor` on the BYOL secret to the Stage 2 deploying service account. Inline raw authorization codes are rejected at plan time, and Terraform marks the code as sensitive so plan output redacts it.
- The authorization code still persists in Terraform state and in the `license/authcodes` bootstrap bucket object. Protect the Terraform state bucket with the cross-stage state lockdown, and protect the regional NGFW bootstrap buckets with the evicted legacy bucket bindings and the opt-in [IAM Deny guardrails](#iam-deny-guardrails).
- Operators using capacity or flexible BYOL license pools should configure Palo Alto automated license deactivation before scaling in or replacing managed instance group instances.

### NGFW Panorama registration

Configure `ngfw_panorama_config` to register every bootstrapped NGFW instance with Panorama for centralized policy, template, and log management:

```hcl
ngfw_panorama_config = {
  panorama_server   = "10.10.1.10"
  panorama_server_2 = "panorama-2.example.com"
  template_stack    = "ngfw-template-stack"
  device_group      = "ngfw-device-group"
  vm_auth_key_secret = {
    secret_id = "ngfw-panorama-vm-auth-key"
  }
}
```

- Leaving `ngfw_panorama_config = null` (default) leaves `config/init-cfg.txt` byte-for-byte unchanged, reads no Panorama secret, and adds no `ngfw_template` metadata.
- When enabled, Stage 2 appends `panorama-server`, optional `panorama-server-2`, optional `tplname` (from `template_stack`), optional `dgname` (from `device_group`), and `vm-auth-key` to `config/init-cfg.txt` in each regional bootstrap bucket.
- Stage 2 adds a `panorama-key-version` rollout marker and `init-cfg-md5` to `ngfw_template` metadata so a new VM auth key secret version or a changed Panorama setting rolls a new instance template through the managed instance group. `panorama-key-version` is a SHA-256 digest of the resolved secret version resource name and creation time, and `init-cfg-md5` is an MD5 digest of `config/init-cfg.txt` rendered with a blank `vm-auth-key`, so no metadata value derives from the VM auth key.
- Generate the VM auth key on Panorama (`request bootstrap vm-auth-key generate lifetime <hours>` or the Device Registration Auth Key page), then store it in a regional Secret Manager secret protected by a Cloud KMS customer-managed encryption key in the NGFW region. The secret defaults to the `<prefix>-net-vdss-host` project, the primary region, and the `latest` version; override these with `vm_auth_key_secret.project_id`, `location`, and `version`.
- Grant `roles/secretmanager.secretAccessor` on the VM auth key secret to the Stage 2 deploying service account. Plan-time validation rejects raw VM auth keys in `vm_auth_key_secret.secret_id`, and a data source postcondition rejects secret payloads containing whitespace or line breaks that could inject extra `init-cfg.txt` keys.
- Panorama must be reachable from the NGFW management interface in the `vdss-mgmt-0` VPC because `mgmt-interface-swap` moves management traffic to that interface. Route the management subnet to Panorama through Cloud NAT or hybrid connectivity, and allow egress on TCP `3978` (device management and log forwarding) and TCP `28443` (content updates from Panorama) through `firewall_rules.mgmt.egress`.
- Choose a key lifetime that covers managed instance group autohealing and scale-out events, because new instances fail registration once the key expires. Adding a new secret version changes `panorama-key-version`, which rolls every NGFW instance on the next apply when `vm_auth_key_secret.version` is `latest`.
- Terraform marks the VM auth key as sensitive so plan output redacts it, but the key still persists in Terraform state and in the `config/init-cfg.txt` bootstrap bucket object. Protect the Terraform state bucket with the cross-stage state lockdown, and protect the regional NGFW bootstrap buckets with the opt-in [IAM Deny guardrails](#iam-deny-guardrails).

### NGFW Redis session resiliency

Configure `ngfw_redis_config` to provision a Memorystore for Redis instance that VM-Series firewalls use for session resiliency, so a replacement or healthy peer firewall can resume sessions after an instance fails:

```hcl
ngfw_redis_config = {
  memory_size_gb = 5
  psa_range      = "10.64.130.0/24"
}
```

- Leaving `ngfw_redis_config = null` (default) leaves `config/init-cfg.txt` byte-for-byte unchanged and creates no Redis instance, Private Services Access range, firewall rule, API enablement, Cloud KMS grant, or `ngfw_template` metadata.
- `redis.tf` declares `google_redis_instance` directly because `modules/` has no Memorystore for Redis module. Memorystore for Redis (`redis.googleapis.com`) is listed for the IL5 data boundary on the [Assured Workloads supported products](https://cloud.google.com/assured-workloads/docs/supported-products) page.
- The instance always uses the `STANDARD_HA` tier, [Redis AUTH](https://cloud.google.com/memorystore/docs/redis/about-redis-auth), and [in-transit encryption](https://cloud.google.com/memorystore/docs/redis/in-transit-encryption) (`SERVER_AUTHENTICATION`). Plan-time validation rejects any other tier, and AUTH and TLS have no input to turn them off.
- The instance runs in `regions.primary` with its primary and replica nodes in the first two zones of `local.nva_zones`, the same zones as the NGFW managed instance group.
- `authorized_network` is `vdss-mgmt-0`, because `mgmt-interface-swap` moves NGFW management traffic, including session resiliency, to the `nic1` interface in that VPC. Stage 2 allocates `psa_range` on `vdss-mgmt-0` as the `ngfw-redis` Private Services Access range and creates the instance with `connect_mode = "PRIVATE_SERVICE_ACCESS"` in that range. Choose a range that does not overlap any subnet, PSA range, or hybrid route.
- Stage 2 enables `redis.googleapis.com` and `servicenetworking.googleapis.com` in `<prefix>-net-vdss-host`. With `enable_psa_vpc_sc = true`, Stage 2 also enables VPC Service Controls on the `vdss-mgmt-0` Private Services Access peering.
- [CMEK](https://cloud.google.com/memorystore/docs/redis/cmek) defaults to the stage `vdss-keyring` `default` key, and Stage 2 grants `roles/cloudkms.cryptoKeyEncrypterDecrypter` on that keyring to the Memorystore service agent (`service-<project-number>@cloud-redis.iam.gserviceaccount.com`). To use a different key, set `kms_key_id` to a key in `regions.primary` and grant that role to the service agent yourself. Memorystore requires the key in the same region as the instance and can't add CMEK to an existing instance.
- Stage 2 merges an `allow-ngfw-redis-tls-mgmt` egress rule into the `vdss-mgmt-0` firewall that allows only TCP `6378`, the Memorystore in-transit encryption port, from the NGFW service account to `psa_range`.
- When enabled, Stage 2 appends the [`init-cfg.txt` session resiliency parameters](https://docs.paloaltonetworks.com/vm-series/11-1/vm-series-deployment/bootstrap-the-vm-series-firewall/create-the-init-cfgtxt-file/init-cfgtxt-file-components) `plugin-op-commands=set-sess-ress:True`, `redis-endpoint` (instance host and port), `redis-auth` (the instance AUTH string), and `redis-certificate` to `config/init-cfg.txt`. `redis-certificate` is the base64 encoding of every PEM server CA in `server_ca_certs`, because PAN-OS expects a base64 string and Memorystore asks clients to install every available CA ahead of [CA rotation](https://cloud.google.com/memorystore/docs/redis/manage-in-transit-encryption). A postcondition fails the apply if the instance reports no server CA, a port other than `6378`, or an AUTH string that is not a single token.
- Stage 2 adds a `redis-version` rollout marker and `init-cfg-md5` to `ngfw_template` metadata. `redis-version` is a SHA-256 digest of the instance ID, creation time, and server CA serial numbers, and `init-cfg-md5` hashes `config/init-cfg.txt` rendered with blank `redis-auth` and `vm-auth-key` values, so no metadata value derives from the AUTH string. Replacing the instance or a new server CA rolls the managed instance group.
- Terraform marks the AUTH string as sensitive so plan output redacts it, but it still persists in Terraform state and in the `config/init-cfg.txt` bootstrap bucket object. Protect the Terraform state bucket with the cross-stage state lockdown, and protect the regional NGFW bootstrap buckets with the opt-in [IAM Deny guardrails](#iam-deny-guardrails).
- `deletion_protection` defaults to `true`. Set it to `false` and apply before disabling `ngfw_redis_config` or destroying the stage. Use `maintenance_window` (`day` and `start_hour` in UTC) to pin the weekly Memorystore maintenance window, and `redis_version` to pick `REDIS_4_0` through `REDIS_7_2` (default `REDIS_7_2`).
- Size `memory_size_gb` for the session table of your VM-Series model, and confirm that your PAN-OS and VM-Series plugin versions support session resiliency on Google Cloud before enabling it.

### IAM Deny guardrails

Set `iam_deny_guardrails.enabled = true` to enforce an IAM v2 Deny policy on the VDSS host project that protects every regional NGFW bootstrap bucket from unauthorized reads, writes, deletions, IAM edits, and tag removals. Google Cloud only supports `roles/iam.denyAdmin` and `roles/iam.denyReviewer` at the organization scope and rejects bindings on folders or projects. Bind `roles/iam.denyAdmin` for the Stage 2 automation service account (`networking`) and `roles/iam.denyReviewer` for the split read-only CI/CD `plan` service account (`networking-r` / `<prefix>-prod-resman-net-0r`) at the organization scope before enabling these guardrails, and grant `roles/resourcemanager.tagAdmin` and `roles/resourcemanager.tagUser` to `networking` plus `roles/resourcemanager.tagViewer` to `networking-r` on the `Networking` folder or VDSS host project.

> [!WARNING]
> Operators running Terraform directly with human Application Default Credentials without impersonating the `networking` automation service account must include `principal://goog/subject/<email>` in `iam_deny_guardrails.exception_principals` before applying so they do not lock themselves out of reading or updating NGFW bootstrap bucket objects.

- Leave `iam_deny_guardrails.enabled` at its default value `false` to skip tag creation and create zero `google_iam_deny_policy` resources on existing deployments.
- When `iam_deny_guardrails.enabled` is `true` and `service_accounts.networking-r` is populated, Stage 2 binds additive `roles/resourcemanager.tagViewer` on the VDSS host project for `networking-r` while `roles/iam.denyReviewer` remains an organization-level prerequisite.
- The guardrail binds a project-scoped `ngfw-bootstrap=protected` Secure Tag to each regional bootstrap bucket and enforces a `resource.matchTag` denial condition because IAM Deny conditions support only resource tag functions.
- Only the NGFW compute service account, the VDSS host project service agent set needed by Compute Engine at VM boot, the Stage 2 automation service accounts from `service_accounts`, and explicit IAM v2 `exception_principals` are exempted.
- Plan-time validation requires either a non-blank `service_accounts.networking` or at least one entry in `exception_principals` whenever `enabled = true` so Stage 2 cannot lock itself out of managing bootstrap objects.

## 5 Palo Alto NGFW configuration

### Management console access

Gather three prerequisites to reach the Palo Alto web management console:

1. Retrieve the initial administrator password from Terraform outputs with `terraform output -json | jq ".ngfw_password.value.result"`, or from Secret Manager with `gcloud secrets versions access latest --secret=ngfw-admin-password --location=<region> --project=<vdss-host-project-id>` when `ngfw_admin_password_secret.enabled` is `true`.
2. Start the `management-bastion` VM on the management network if it is stopped.
3. Target the second network interface (`nic1`) attached to `vdss-mgmt-0`, which is the only NGFW interface enabled for administration.

Open an Identity-Aware Proxy SSH tunnel through `management-bastion` in its deployed `<ZONE>` (`${var.regions.primary}-c`), targeting the `<vdss-host-project-id>` (`<prefix>-net-vdss-host`) project:

```bash
gcloud compute ssh management-bastion --project=<vdss-host-project-id> --zone <ZONE> --tunnel-through-iap -- -L 8443:<ip-of-ngfw>:443
```

Sign in at `https://localhost:8443/` with username `admin` and the password from Terraform outputs or Secret Manager.

To connect to the NGFW over SSH from `management-bastion`, fetch the SSH private key from Secret Manager on the bastion host:

```bash
mkdir -p ~/.ssh && gcloud secrets versions access latest --secret=ngfw-ssh-private-key --project=<vdss-host-project-id> > ~/.ssh/id_rsa && chmod 600 ~/.ssh/id_rsa
```

### Bootstrap XML updates

After changing firewall settings in the Palo Alto console, export the running configuration archive from the Device Operations tab to extract `running-config.xml`, then merge your changes back into `templates/bootstrap.xml.tpl` while preserving the Terraform template expressions:

- `password_hash` and `min_password_length` appear under `mgt-config` near the top of `templates/bootstrap.xml.tpl`.
- `syslog_ca_cert`, `syslog_ca_cert_algorithm`, `syslog_enabled`, `syslog_profile_name`, `syslog_transport`, `syslog_port`, `syslog_format`, `syslog_server`, and `syslog_facility` render under `shared` and `vsys1` log-forwarding profiles.
- `ssh_pubkey` appears twice, once near the top and once under `initcfg`.
- `healthcheck_cidrs`, `iap_cidrs`, and `enable_https_healthcheck` render inside the `ssh-healthcheck` interface management profile.
- `return_routes` and `lz_gateway_ip` wrap the static-route template loop from `%{ for` to `%{ endfor`.
- `timezone` and `login_banner` appear under `deviceconfig` and `system`, and `admin_lockout_enabled`, `admin_lockout_failed_attempts`, and `admin_lockout_time_minutes` appear under `deviceconfig`, `setting`, and `management`.
- `log_default_security_rules` and `syslog_forward_default_rules` render `<default-security-rules>` under `vsys1` and `rulebase`.

Terraform builds `return_routes` from every spoke subnet, secondary range, and proxy-only subnet, and the NGFW instance template tracks the hash of the rendered `bootstrap.xml` file. Adding or removing a spoke range causes the next `terraform apply` to create a new instance template and replace running NGFW instances through the managed instance group, dropping active connections on replaced instances and discarding any live NGFW changes not merged into `templates/bootstrap.xml.tpl`.

## 6 Redeployment

When redeploying this stage with the same `prefix` after teardown or state loss, recover soft-deleted host projects and KMS key versions and import retained resources (`module.vdss-host-project.google_project.project[0]`, `module.env-spoke-projects["<Env>"].google_project.project[0]`, `module.kms.google_kms_key_ring.default[0]`, and `module.kms.google_kms_crypto_key.default["default"]`) into Terraform state before running `terraform apply`. See [the experimental restore script](../../../scripts/restore.sh) for the reference `gcloud` and `terraform import` sequence.
<!-- BEGIN TFDOC -->
## Variables

| name | description | type | required | default |
|---|---|:---:|:---:|:---:|
| [alert_email](variables.tf#L17) | Email to receive log alerts. | <code>string</code> | ✓ |  |
| [automation](variables.tf#L33) | Automation resources created by the bootstrap stage. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> | ✓ |  |
| [billing_account](variables.tf#L41) | Billing account id. If billing account is not part of the same org set `is_org_level` to false. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> | ✓ |  |
| [envs_folders](variables.tf#L176) | List of environments to be created for projects to go into. | <code>map&#40;object&#40;&#123;&#8230;&#125;&#41;&#41;</code> | ✓ |  |
| [folder_ids](variables.tf#L263) | Folders to be used for the networking resources in folders/nnnnnnnnnnn format. If null, folder will be created. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> | ✓ |  |
| [organization](variables.tf#L1129) | Organization details. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> | ✓ |  |
| [prefix](variables.tf#L1145) | Prefix used for resources that need unique names. Use 7 characters or less. | <code>string</code> | ✓ |  |
| [regions](variables.tf#L1229) | Region definitions. Inherited from 0-bootstrap outputs. Must be specified in bootstrap terraform.tfvars. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> | ✓ |  |
| [tenant_accounts](variables.tf#L1308) | Base Tenant accounts that are created for each folder, provided as a combination of environment and tenant. | <code>map&#40;object&#40;&#123;&#8230;&#125;&#41;&#41;</code> | ✓ |  |
| [assured_workloads](variables.tf#L22) | Configuration for Assured Workloads. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [billing_override](variables.tf#L54) | Optional billing override configuration. If set, disables service account impersonation for project billing linkage and runs under the user account using the specified quota projects. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>null</code> |
| [cidrs](variables.tf#L63) | Named CIDR ranges to use in firewall rules. | <code>map&#40;list&#40;string&#41;&#41;</code> |  | <code>&#123;&#125;</code> |
| [common_services_folder](variables.tf#L70) | Common services folder ID. | <code>string</code> |  | <code>null</code> |
| [custom_roles](variables.tf#L76) | Custom roles defined at the org level, in key => id format. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>null</code> |
| [dns](variables.tf#L85) | DNS configuration. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [dns_forwarding_zones](variables.tf#L95) | Optional hybrid Cloud DNS forwarding zones created in the VDSS host project, keyed by zone name suffix. Root domain '.' is forbidden because it breaks Compute Engine internal DNS. | <code>map&#40;object&#40;&#123;&#8230;&#125;&#41;&#41;</code> |  | <code>&#123;&#125;</code> |
| [dns_policy_rules](variables.tf#L131) | DNS response policy rules in name => rule format. | <code>map&#40;object&#40;&#123;&#8230;&#125;&#41;&#41;</code> |  | <code>&#123;&#125;</code> |
| [enable_psa_vpc_sc](variables.tf#L169) | Enable VPC Service Controls on Private Services Access (servicenetworking.googleapis.com) peerings for environment spoke VPCs and the opt-in NGFW Redis peering on vdss-mgmt-0. | <code>bool</code> |  | <code>false</code> |
| [essential_contacts](variables.tf#L183) | Email or map of emails to notification category lists used for essential contacts, unset if null or empty. | <code>any</code> |  | <code>&#123;&#125;</code> |
| [factories_config](variables.tf#L197) | Configuration for network resource factories. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#8230;&#125;</code> |
| [fast_features](variables.tf#L226) | FAST features enabled. | <code>any</code> |  | <code>null</code> |
| [firewall_rules](variables.tf#L232) | Firewall rules for each VPC / environment spoke. | <code>map&#40;object&#40;&#123;&#8230;&#125;&#41;&#41;</code> |  | <code>&#123;&#125;</code> |
| [force_destroy](variables.tf#L272) | Toggles force_destroy for GCS buckets. | <code>bool</code> |  | <code>false</code> |
| [groups](variables.tf#L278) | IAM groups mapping. | <code>any</code> |  | <code>null</code> |
| [iam_deny_guardrails](variables.tf#L284) | Opt-in IAM v2 Deny baseline guardrails locking down the NGFW bootstrap bucket. Requires roles/iam.denyAdmin for apply and roles/iam.denyReviewer for read-only plan bound at the organization scope rather than on folders or projects, plus roles/resourcemanager.tagAdmin and roles/resourcemanager.tagUser for the bucket lockdown tag. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [kms_protection_level](variables.tf#L309) | Cloud KMS protection level for the VDSS keyring key (defaults to HSM when null). | <code>string</code> |  | <code>null</code> |
| [logging](variables.tf#L324) | Logging configuration. | <code>any</code> |  | <code>null</code> |
| [ncc_hubs](variables.tf#L330) | Network Connectivity Center hubs, groups, and spokes in hub_name => config format, merged with YAML definitions from factories_config.ncc_hubs. | <code>map&#40;object&#40;&#123;&#8230;&#125;&#41;&#41;</code> |  | <code>&#123;&#125;</code> |
| [ngfw_admin_password_secret](variables.tf#L457) | Opt-in NGFW password secret; raise wo_version on rotation. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [ngfw_byol_license](variables.tf#L491) | Regional Secret Manager reference for NGFW BYOL auth code. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>null</code> |
| [ngfw_health_check](variables.tf#L560) | Health check configuration for NGFW managed instance groups and internal load balancers. Defaults to TCP port 22 for backward compatibility; set protocol to HTTPS with port 443 and request_path /unauth/php/health.php for dataplane health probing after adding TCP/443 health check firewall rules on landing and dmz. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [ngfw_ilb_config](variables.tf#L596) | Optional internal passthrough load balancer hardening and static VIP configuration for the NGFW trusted landing and untrusted DMZ frontends. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [ngfw_machine_type](variables.tf#L633) | Compute Engine machine type for Palo Alto NGFW instances. | <code>string</code> |  | <code>&#34;n2d-standard-4&#34;</code> |
| [ngfw_panorama_config](variables.tf#L646) | Opt-in Panorama registration settings for NGFW bootstrap. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>null</code> |
| [ngfw_redis_config](variables.tf#L785) | Opt-in Memorystore for Redis instance for VM-Series session resiliency. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>null</code> |
| [ngfw_stig_config](variables.tf#L894) | Optional DISA STIG hardening settings for the Palo Alto NGFW bootstrap XML template. Leave null to keep legacy defaults. FIPS-CC mode requires post-boot CLI or MRT activation rather than bootstrap files. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>null</code> |
| [ngfw_syslog_config](variables.tf#L951) | Optional off-box TLS syslog forwarding settings for NGFW. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>null</code> |
| [outputs_location](variables.tf#L1139) | Path where providers and tfvars files for the following stages are written. Leave empty to disable. | <code>string</code> |  | <code>null</code> |
| [proxy_subnets](variables.tf#L1156) | VPC proxy-only subnet CIDRs keyed by environment. | <code>map&#40;string&#41;</code> |  | <code>&#123;&#125;</code> |
| [psa_ranges](variables.tf#L1163) | IP ranges used for Private Service Access (e.g. CloudSQL) keyed by lowercase environment name (for example prod, int, test, or dev fallback). | <code>map&#40;list&#40;object&#40;&#123;&#8230;&#125;&#41;&#41;&#41;</code> |  | <code>&#123;&#125;</code> |
| [psc_google_apis](variables.tf#L1183) | Optional per-VPC Private Service Connect endpoints for Google APIs created in the landing hub VPC and environment spoke VPCs. Defaults Service Directory registration to regions.primary when service_directory_registration or its region is unset. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [regime_mapping](variables.tf#L1223) | Compliance regime shorthand mapping. | <code>any</code> |  | <code>null</code> |
| [service_accounts](variables.tf#L1237) | Automation service accounts in name => email format. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>null</code> |
| [spoke_project_iam](variables.tf#L1253) | Additional authoritative IAM bindings for environment spoke host projects, keyed by environment name (for example dev or prod) and role. | <code>map&#40;map&#40;list&#40;string&#41;&#41;&#41;</code> |  | <code>&#123;&#125;</code> |
| [subnets](variables.tf#L1260) | VPC subnet configurations keyed by network name. | <code>map&#40;list&#40;object&#40;&#123;&#8230;&#125;&#41;&#41;&#41;</code> |  | <code>&#123;&#125;</code> |
| [transit_mode](variables.tf#L1319) | Spoke-to-landing transit mode: peering for classic VPC peering or ncc for Network Connectivity Center. | <code>string</code> |  | <code>&#34;peering&#34;</code> |
| [vmseries_image](variables.tf#L1333) | The image name from which to boot an instance, including a license type (bundle/flex) and version. | <code>string</code> |  | <code>&#34;vmseries-112&#34;</code> |

## Outputs

| name | description | sensitive |
|---|---|:---:|
| [dns_forwarding_zones](outputs.tf#L123) | Optional hybrid Cloud DNS forwarding zones created in the VDSS host project. |  |
| [host_project_ids](outputs.tf#L128) | Network project ids. |  |
| [host_project_numbers](outputs.tf#L133) | Network project numbers. |  |
| [ncc_groups](outputs.tf#L138) | Network Connectivity Center group IDs keyed by hub/group. |  |
| [ncc_hubs](outputs.tf#L143) | Network Connectivity Center hub IDs keyed by hub name. |  |
| [ncc_spokes](outputs.tf#L148) | Network Connectivity Center spoke IDs grouped by spoke type. |  |
| [ngfw_admin_password_secret_id](outputs.tf#L153) | Regional Secret Manager secret ID storing the NGFW administrator password when ngfw_admin_password_secret.enabled is true. |  |
| [ngfw_password](outputs.tf#L161) | Password for authenticating to the NGFW. Returns null when ngfw_admin_password_secret.enabled is true. | ✓ |
| [ngfw_ssh_private_key_secret_id](outputs.tf#L167) | Secret Manager secret ID storing the NGFW SSH private key. |  |
| [psc_google_apis_endpoints](outputs.tf#L172) | Per-VPC Private Service Connect Google APIs endpoint addresses and forwarding rules. |  |
| [tfvars](outputs.tf#L177) | Terraform variables file for the following stages. | ✓ |
<!-- END TFDOC -->
