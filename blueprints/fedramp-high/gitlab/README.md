# GitLab Blueprint
This blueprint will deploy all the required infrastructure to host a GitLab instance that can support 40 RPS.

## Note
To have external access to the GitLab instance, the shared vpc networks in the Common Services folder need to be used for the GCE VM, GKE Cluster, and Load Balancer. To enable support for GKE clusters, manual steps to add the pods and service range to the network is required.

## Service accounts
The blueprint creates two service accounts in the deployment project:

- The GitLab VM runs as the account named by the `sa` variable.
- The GKE nodes run as a separate account named after the first 24 characters of the `gke_name` variable followed by `-nodes`. It holds only `roles/artifactregistry.reader`, `roles/autoscaling.metricsWriter`, `roles/logging.logWriter`, `roles/monitoring.metricWriter`, and `roles/monitoring.viewer` on the deployment project.

## Manual Pre-Requisite Steps
Go to the VPC Network inside of the net-host project inside of the Networking folder in the Stellar Engine environment.

![alt text](images/image.png)

Next, go to organization policies and change the Policy source to Google-managed default for the "Restrict Load Balancer Creation Based on Load Balancer Types" policy.

![alt text](images/image-3.png)

## Manual Post-Requisite Steps
Navigate to the deployed Load Balancer in Network Services on the Google Cloud Console. Note the HTTPS frontend IP address, configure DNS for the hostname in `gitlab_uri`, and use that HTTPS URL when connecting the GKE cluster (for example `https://gitlab.example.com`). Run the following commands in order on the deployed virtual machine via SSH.
```bash
gcloud container clusters get-credentials <CLUSTER_NAME> --region=CLUSTER_LOCATION --project <PROJECT_ID>
```
```bash
kubectl apply -f https://github.com/jetstack/cert-manager/releases/download/v1.7.1/cert-manager.yaml
```
```bash
curl --silent --location "https://github.com/operator-framework/operator-lifecycle-manager/releases/download/v0.24.0/install.sh" \ | bash -s v0.24.0
```
```bash
kubectl create -f https://operatorhub.io/install/gitlab-runner-operator.yaml
```
```bash
cat > certificate-issuer-install.yaml << EOF
apiVersion: v1
kind: Namespace
metadata:
  labels:
    app.kubernetes.io/component: controller-manager
    app.kubernetes.io/managed-by: olm
    app.kubernetes.io/name: gitlab-runner-operator
  name: gitlab-runner-system
---
apiVersion: cert-manager.io/v1
kind: Certificate
metadata:
  name: gitlab-runner-serving-cert
  namespace: gitlab-runner-system
spec:
  dnsNames:
  - gitlab-runner-webhook-service.gitlab-runner-system.svc
  - gitlab-runner-webhook-service.gitlab-runner-system.svc.cluster.local
  issuerRef:
    kind: Issuer
    name: gitlab-runner-selfsigned-issuer
  secretName: webhook-server-cert
---
apiVersion: cert-manager.io/v1
kind: Issuer
metadata:
  name: gitlab-runner-selfsigned-issuer
  namespace: gitlab-runner-system
spec:
  selfSigned: {}
EOF
```
```bash
kubectl create -f certificate-issuer-install.yaml
```
In the SSH connection run the following command to get admin credentials.
```bash
sudo cat /etc/gitlab/initial_root_password | grep "^Password: "
```
Navigate to your deployed GitLab instance in your browser and login as root.
Navigate to Admin Page -> CI/CD -> Runners -> New instance runner.
Choose the Linux operating system option.
Note the runner's authentication token.
```bash
cat > gitlab-runner-secret.yml << EOF
apiVersion: v1
kind: Secret
metadata:
  name: gitlab-runner-secret
type: Opaque
stringData:
  runner-token: YOUR_RUNNER_AUTHENTICATION_TOKEN
EOF
```
Before moving onto this step you have to wait about 30 minutes for the earlier changes to have been applied to the cluster. The GitLab OLM runner is installing on the clusters. There will be no visual indication when the process is done.
```bash
kubectl apply -f gitlab-runner-secret.yml
```

## Enabling HTTPS

Terraform terminates TLS at the regional external application load balancer (`protocol = "HTTPS"` on port `443`) using a regional SSL policy (`profile = "RESTRICTED"`, `min_tls_version = "TLS_1_2"`) and proxies traffic over HTTP on port `80` to the GitLab VM inside the VPC:

- By default (`ssl_certificate = null`), Terraform generates a 720-hour self-signed certificate (`tls_certificate_pem`) whose common name and SAN match the hostname in `gitlab_uri`, stores a copy of the generated private key in a CMEK-encrypted Secret Manager secret (`tls_private_key_secret_id`) using a write-only secret version, and attaches the certificate to the load balancer. Because `tls_private_key.default[0]` and `google_compute_region_ssl_certificate` still record key material in Terraform state, store Terraform state in a CMEK-encrypted Cloud Storage bucket with least-privilege IAM.
- For production deployments or certificate renewal, pass a CA-signed certificate through `ssl_certificate` (`certificate_id` for an existing self-managed regional Compute Engine SSL certificate, or `certificate` and `private_key` PEM values). Inline certificates use a content-hashed regional SSL certificate name so renewals replace the certificate cleanly before updating the HTTPS proxy, and setting `ssl_certificate` automatically destroys the temporary self-signed fallback resources and `tls_private_key_secret_id` secret.
- On initial bootstrap (when `/etc/gitlab/gitlab.rb` is absent or `gitlab-ee` is not yet installed), the VM startup script writes `/etc/gitlab/gitlab.rb` with `external_url`, `letsencrypt['enable'] = false`, `nginx['listen_port'] = 80`, `nginx['listen_https'] = false`, and `X-Forwarded-Proto` and `X-Forwarded-Ssl` proxy headers before installing `gitlab-ee` and running `gitlab-ctl reconfigure`. Subsequent VM reboots preserve operator edits to `/etc/gitlab/gitlab.rb`.

If you are using the default self-signed certificate (`ssl_certificate = null`) or a private CA, create a Kubernetes Secret containing the certificate PEM under `tls.crt` (for example, export `terraform output -raw tls_certificate_pem > tls.crt` where Terraform was applied, copy `tls.crt` to the VM, and run `kubectl create secret generic gitlab-tls-ca --from-file=tls.crt=tls.crt`) and set `spec.ca: gitlab-tls-ca` in `gitlab-runner.yml` so runner registration does not fail with `x509: certificate signed by unknown authority`. When `ssl_certificate` supplies a certificate signed by a publicly trusted CA, omit `ca` from `spec`.

Configure the GitLab Runner to connect using your HTTPS `gitlab_uri`:
```bash
cat > gitlab-runner.yml << EOF
apiVersion: apps.gitlab.com/v1beta2
kind: Runner
metadata:
  name: gitlab-runner
spec:
  gitlabUrl: <your gitlab url here (e.g. https://gitlab.example.com)>
  buildImage: alpine
  token: gitlab-runner-secret
  # Uncomment when using the default self-signed certificate or a private CA:
  # ca: gitlab-tls-ca
EOF
```
```bash
kubectl apply -f gitlab-runner.yml
```
<!-- BEGIN TFDOC -->
## Variables

| name | description | type | required | default |
|---|---|:---:|:---:|:---:|
| [gitlab_uri](variables.tf#L31) | The HTTPS URL that the GitLab instance will be served on. | <code>string</code> | ✓ |  |
| [kms_key](variables.tf#L58) | KMS key path. | <code>string</code> | ✓ |  |
| [net_project](variables.tf#L69) | Project name of the spoke network. This project has the Stellar Engine deployed default VPC and is in the Networking folder. | <code>string</code> | ✓ |  |
| [network](variables.tf#L74) | Network path to use for cluster, VM, and load balancer. | <code>string</code> | ✓ |  |
| [network_name](variables.tf#L79) | Network name to use for Firewall rules. E.G. test-net-spoke. | <code>string</code> | ✓ |  |
| [nodepool_node_count](variables.tf#L84) | Number of node per zone in the Nodepool. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> | ✓ |  |
| [project_id](variables.tf#L93) | Project ID where the GitLab cluster, VM, and load balancer will be deployed to. | <code>string</code> | ✓ |  |
| [sa](variables.tf#L104) | Account ID of the service account that runs the GitLab VM. | <code>string</code> | ✓ |  |
| [subnetwork](variables.tf#L136) | Subnet path to use for cluster, VM, and load balancer. | <code>string</code> | ✓ |  |
| [compute_image](variables.tf#L15) | The image used to provision the compute instance. | <code>string</code> |  | <code>&#34;projects&#47;ubuntu-os-cloud&#47;global&#47;images&#47;ubuntu-2404-noble-amd64-v20241219&#34;</code> |
| [gitlab_install_script_sha256](variables.tf#L21) | Expected SHA-256 hash for the GitLab package repository install script. | <code>string</code> |  | <code>&#34;47c124527729776870cf09cd6bd46a9b94f55d40c7545ca26640c75de86b560d&#34;</code> |
| [gke_initial_node_per_zone](variables.tf#L40) | Initial node amount per zone. | <code>number</code> |  | <code>1</code> |
| [gke_name](variables.tf#L46) | Name of the GKE cluster. | <code>string</code> |  | <code>&#34;gitlab-cluster&#34;</code> |
| [instance_name](variables.tf#L52) | Name of the vm. | <code>string</code> |  | <code>&#34;gitlab-instance&#34;</code> |
| [lb_name](variables.tf#L63) | Application load balancer name. | <code>string</code> |  | <code>&#34;gitlab-load-balancer&#34;</code> |
| [region](variables.tf#L98) | Region for deployment. | <code>string</code> |  | <code>&#34;us-east4&#34;</code> |
| [ssl_certificate](variables.tf#L109) | Optional TLS certificate configuration for the HTTPS load balancer. Generates a self-signed certificate and stores its key in Secret Manager when null. | <code>object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>null</code> |
| [vm_name](variables.tf#L141) | VM name. | <code>string</code> |  | <code>&#34;gitlab-vm&#34;</code> |
| [zone](variables.tf#L147) | Zone to deploy to. | <code>string</code> |  | <code>&#34;us-east4-a&#34;</code> |

## Outputs

| name | description | sensitive |
|---|---|:---:|
| [gke_cluster](outputs.tf#L15) | Deployed GKE cluster. | ✓ |
| [lb](outputs.tf#L21) | Application Load Balancer. | ✓ |
| [tls_certificate_pem](outputs.tf#L27) | PEM-encoded self-signed TLS certificate generated when ssl_certificate is null, or null when using a custom certificate. |  |
| [tls_private_key_secret_id](outputs.tf#L32) | Secret Manager ID storing the generated self-signed TLS private key, or null when using a custom certificate. |  |
| [umig](outputs.tf#L41) | Unmanaged instance group. | ✓ |
| [vm](outputs.tf#L47) | Deployed VM. | ✓ |
<!-- END TFDOC -->
