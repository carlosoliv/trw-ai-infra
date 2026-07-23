# n8n on Google Cloud with Terraform, Ansible, and Caddy

A reusable deployment for running the latest n8n release on a Debian 12 Compute Engine VM.

Terraform creates the cloud infrastructure. Ansible configures the operating system and deploys n8n with Docker Compose. Caddy obtains and renews the TLS certificate and proxies HTTPS traffic to n8n over a private Docker network.

## What it creates

- required Google Cloud APIs;
- one custom VPC and subnet;
- public HTTP, HTTPS, and HTTP/3 firewall access;
- optional direct SSH and private SSH through Google Cloud IAP;
- one reserved external IP;
- one dedicated VM service account;
- one balanced persistent boot disk with daily snapshots;
- one Secret Manager secret container for the n8n encryption key;
- one shielded Debian 12 VM with OS Login and the Ops Agent;
- Docker Engine and Docker Compose;
- the latest `docker.n8n.io/n8nio/n8n:latest` image; and
- Caddy with automatic HTTPS.

The application port is not exposed publicly. Caddy reaches n8n on port 5678 through a private Docker network.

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
- `timezone`; and
- optional `ansible_operator_members`.

Never put passwords, API keys, access tokens, private keys, or `N8N_ENCRYPTION_KEY` in this file.

The `additional_services` list contains the non-core APIs enabled by the reference stack. Terraform always enables the APIs required by this deployment, including Compute Engine, IAP, IAM, Logging, Monitoring, OS Config, OS Login, Secret Manager, and Service Usage.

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
6. installs Docker and deploys n8n with Caddy; and
7. verifies the public HTTPS endpoint.

It never places the encryption key on the command line or in Terraform state. A temporary local variables file is created with owner-only permissions and deleted on exit. The VM copy is stored in `/opt/n8n/.env` with mode `0600`.

Running `./configure.sh` again is safe. It always pulls `n8n:latest`, so rerunning it upgrades n8n when a newer image exists.

## Why the encryption key matters

n8n encrypts saved credentials in its database. A generated local key works on one persistent installation, but losing it during a rebuild or database restore makes those credentials unreadable.

This deployment stores a stable key in Google Secret Manager and reuses it for future VM rebuilds. Back up access to that secret together with the n8n data.

## Access and networking

- HTTP and HTTPS are public for certificate issuance and application traffic.
- Port 5678 is private to the Docker network.
- IAP SSH is enabled by default from `35.235.240.0/20`.
- Direct public SSH remains disabled while `ssh_source_ranges` is empty.
- OS Login replaces project-wide metadata SSH keys.

The account applying Terraform often already has enough access. For a dedicated operator, add an IAM member such as `user:operator@example.com` to `ansible_operator_members`. Terraform grants the IAP and OS Login project roles plus access and version-add permissions scoped only to this deployment's encryption-key secret.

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
```

## Data and recovery

The n8n data and Caddy certificate state are Docker volumes on the persistent boot disk. The disk has a daily snapshot policy and is not automatically deleted with the VM.

For important production workflows, additionally implement application-aware n8n/database backups. Disk snapshots alone do not guarantee a transaction-consistent database backup.

Terraform state is local by default and ignored by Git. It still contains infrastructure identifiers, so store it securely or configure an encrypted remote backend for team use.
