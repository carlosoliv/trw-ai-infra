# n8n on Google Cloud with Terraform, Ansible, and Caddy

A reusable deployment for running the latest n8n release and a Playwright screenshot service on a Debian 12 Compute Engine VM.

Terraform creates the cloud infrastructure. Ansible configures the operating system, deploys n8n and Caddy with Docker Compose, and installs the screenshot API from its public Git repository as a PM2-managed host service. Caddy obtains and renews the TLS certificate and proxies HTTPS traffic to n8n over a private Docker network.

## What it creates

- required Google Cloud APIs;
- one custom VPC and subnet;
- public HTTP, HTTPS, and HTTP/3 firewall access;
- configurable public TCP/3333 access for the screenshot API;
- optional direct SSH and private SSH through Google Cloud IAP;
- one reserved external IP;
- one public-read Cloud Storage automation bucket with two-day object lifecycle deletion and seven-day soft delete;
- one dedicated VM service account with storage object-admin access;
- one external automation service account with configurable project roles;
- one IP- and API-restricted Maps Platform API key;
- one balanced persistent boot disk with daily snapshots;
- one Secret Manager secret container for the n8n encryption key;
- one shielded Debian 12 VM with OS Login and the Ops Agent;
- Docker Engine and Docker Compose;
- the latest `docker.n8n.io/n8nio/n8n:latest` image;
- Chromium, Node.js, PM2, and the configured screenshot API Git revision; and
- Caddy with automatic HTTPS.

n8n port 5678 is not exposed publicly. Caddy reaches n8n through a private Docker network. The screenshot service runs on the VM and is reachable from n8n through `host.docker.internal` at the configured port, while optional direct access uses the same port on the VM external IP.

The project does not create an organization, billing account, Google Cloud project, domain, or DNS zone.

## Prerequisites

- an existing billed Google Cloud project;
- a domain or subdomain for n8n;
- permission to enable APIs, manage project IAM, create Compute resources, and use Secret Manager;
- Terraform 1.5 or newer;
- Google Cloud CLI;
- Python 3;
- Ansible Core and `ansible-galaxy`; and
- OpenSSL.

Authenticate both Terraform and the Google Cloud CLI:

```bash
gcloud auth login
gcloud auth application-default login
```

For automation, Application Default Credentials can instead come from `GOOGLE_APPLICATION_CREDENTIALS`. Keep service-account JSON files outside this repository.

## Configure

Copy the single root configuration template:

```bash
cp terraform.tfvars.example terraform.tfvars
```

Edit `terraform.tfvars` and replace all placeholders. Important inputs include:

- `project_id`;
- `n8n_domain`;
- `letsencrypt_email`;
- `timezone`;
- storage bucket visibility, lifecycle deletion, and soft-delete retention;
- external automation service-account roles;
- Maps API-key creation, allowed caller IPs, and API targets;
- screenshot API repository, Git branch/tag/commit, port, and network access; and
- optional `ansible_operator_members`.

Never put passwords, existing API keys, access tokens, private keys, or `N8N_ENCRYPTION_KEY` in this file. Terraform creates a new Maps Platform key for each deployment when `create_maps_api_key` is true.

The `additional_services` list contains the non-core APIs enabled by the reference stack, including Vertex AI and Vision AI. Terraform always enables the APIs required by this deployment, including API Keys, Compute Engine, IAP, IAM, Logging, Monitoring, OS Config, OS Login, Secret Manager, Service Usage, and Cloud Storage.

The reference infrastructure has two intentionally broad settings:

- `storage_bucket_public_read = true` lets anyone on the internet read every object in the bucket.
- `automation_service_account_roles = ["roles/owner"]` gives the external automation identity complete project control.

They are preserved in the example for reproducibility. For a real deployment, make the bucket private and replace `roles/owner` with the smallest roles the integration actually needs whenever possible.

## Deploy the infrastructure

```bash
./deploy.sh check
./deploy.sh plan
./deploy.sh apply
```

The apply step creates a saved plan and requires typing `APPLY`.

After apply, retrieve the reserved IP:

```bash
terraform output -raw external_ip
```

The automation bucket name defaults to `<project_id>-<name_prefix>-automation`, avoiding a personal or fixed bucket name while remaining globally unique in normal use. Override `storage_bucket_name` in `terraform.tfvars` if that generated name is unavailable.

## Service-account credentials

Terraform creates the two user-managed service accounts and their IAM assignments, but deliberately does not create or store a private service-account key. Existing private key material cannot be downloaded from Google Cloud again, and generating a new key through Terraform would copy that credential into Terraform state.

The VM uses its attached service account through Application Default Credentials and needs no JSON key.

For an external system, prefer service-account impersonation or Workload Identity Federation. If the external system can only accept a JSON key, create a new one explicitly after deployment and write it directly to a secure path outside this repository:

```bash
umask 077
gcloud iam service-accounts keys create /secure/path/automation-key.json \
  --iam-account="$(terraform output -raw automation_service_account_email)" \
  --project="$(terraform output -raw project_id)"
```

Treat that file as a password, rotate it, and never commit it. If an organization policy blocks key creation, do not disable the policy casually; use a keyless authentication method or involve the organization administrator.

## Maps Platform API key

Terraform creates a fresh Maps Platform key instead of copying the reference account's key. It is restricted to the configured API targets and, by default, to the VM's reserved external IP. Set `maps_api_key_server_allowed_ips` to the real caller IPs/CIDRs if the key will be used elsewhere, or disable creation when Maps Platform is not needed.

Retrieve the generated value only when an application needs it:

```bash
terraform output -raw maps_api_key
```

The value is marked sensitive and is never written to source files, but it is stored in Terraform state. Protect and back up the state as secret-bearing data.

## Configure DNS

Before running Ansible, create an `A` record:

```text
Name: your chosen n8n subdomain
Value: the Terraform external_ip output
```

Ports 80 and 443 must reach the VM so Caddy can complete the ACME challenge. If using Cloudflare, initially select **DNS only** rather than proxied. `configure.sh` refuses to continue until the domain resolves directly to the reserved VM IP.

## Configure n8n

```bash
./configure.sh
```

The configuration runner:

1. reads the VM details from Terraform outputs;
2. verifies DNS;
3. creates the first n8n encryption-key secret version when none exists;
4. connects using IAP and OS Login;
5. installs the required Ansible collection;
6. installs Docker, Chromium, Node.js, and PM2;
7. clones the configured screenshot API Git revision, renders its PM2 configuration, and runs its `setup.sh`;
8. verifies that the screenshot API port is accepting connections;
9. deploys n8n and Caddy; and
10. verifies the public n8n HTTPS endpoint.

It never places the encryption key on the command line or in Terraform state. A temporary local variables file is created with owner-only permissions and deleted on exit. The VM copy is stored in `/opt/n8n/.env` with mode `0600`.

Running `./configure.sh` again is safe. It always pulls `n8n:latest`, updates the screenshot API checkout to the configured Git revision, reruns its setup script, and reconciles the Compose stack.

## Why the encryption key matters

n8n encrypts saved credentials in its database. A generated local key works on one persistent installation, but losing it during a rebuild or database restore makes those credentials unreadable.

This deployment stores a stable key in Google Secret Manager and reuses it for future VM rebuilds. Back up access to that secret together with the n8n data.

## Access and networking

- HTTP and HTTPS are public for certificate issuance and application traffic.
- Port 5678 is private to the Docker network.
- TCP/3333 has no application-level authentication. The reference firewall allows only the VM's reserved public IP; this is reproduced by `screenshot_api_allow_vm_public_ip = true`. n8n uses the private host gateway and does not require public ingress. Add trusted CIDRs with `screenshot_api_source_ranges`, or set the boolean to false and leave the list empty to create no port-3333 firewall rule.
- IAP SSH is enabled by default from `35.235.240.0/20`.
- Direct public SSH remains disabled while `ssh_source_ranges` is empty.
- OS Login replaces project-wide metadata SSH keys.

The account applying Terraform often already has enough access. For a dedicated operator, add an IAM member such as `user:operator@example.com` to `ansible_operator_members`. Terraform grants the IAP and OS Login project roles plus access and version-add permissions scoped only to this deployment's encryption-key secret.

## Screenshot API

Ansible clones the repository configured by `screenshot_api_repository`, checks out `screenshot_api_version`, replaces `ecosystem.config.cjs` with deployment-specific paths, bucket name, Chromium path, and port, and then runs the repository's `setup.sh`.

The API accepts a list of URLs. For each URL, it captures a 1440×900 desktop rendering and a 390×844 mobile rendering, uploads both PNG files to the automation bucket, removes the VM-local temporary files, and returns their Cloud Storage URLs.

From an n8n HTTP Request node, use the VM host gateway and the configured port:

```text
POST http://host.docker.internal:3333/screenshot
Content-Type: application/json
```

Request body:

```json
{
  "urls": [
    "https://example.com"
  ]
}
```

To test through the external firewall:

```bash
curl --fail-with-body \
  --request POST "$(terraform output -raw screenshot_api_url)" \
  --header "Content-Type: application/json" \
  --data '{"urls":["https://example.com"]}'
```

The service uses the VM-attached Google service account through Application Default Credentials; it does not need a JSON key. URL validation, request limits, concurrency, and error handling are defined by the selected screenshot API repository revision.

The returned `storage.googleapis.com` links are directly viewable only while `storage_bucket_public_read = true`. If the bucket is private, callers need authenticated object access or a separate signed-URL implementation.

## Operations

Reapply the desired configuration or update n8n:

```bash
./configure.sh
```

Connect to the VM:

```bash
terraform output -raw ssh_command
```

On the VM:

```bash
cd /opt/n8n
sudo docker compose ps
sudo docker compose logs -f n8n
sudo docker compose logs -f caddy
pm2 status
pm2 logs screenshot-api
```

## Data and recovery

The n8n data and Caddy certificate state are Docker volumes on the persistent boot disk. The disk has a daily snapshot policy and is not automatically deleted with the VM.

Bucket objects become eligible for lifecycle deletion after two days by default. Deleted objects then remain recoverable through Cloud Storage soft delete for seven days. Set `storage_bucket_delete_objects_after_days = null` to keep live objects indefinitely. Lifecycle processing is asynchronous, and soft delete is not a backup; use object versioning or a separate backup location when object history matters.

For important production workflows, additionally implement application-aware n8n/database backups. Disk snapshots alone do not guarantee a transaction-consistent database backup.

Terraform state is local by default and ignored by Git. It contains infrastructure identifiers and the generated Maps API key, so store it securely or configure an encrypted remote backend for team use.
