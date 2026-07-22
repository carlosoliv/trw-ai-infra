# Minimal Google Cloud VM infrastructure

A small, reusable Terraform project for deploying a production-shaped Compute Engine VM into an existing, billed Google Cloud project.

It creates only the infrastructure needed for a complete VM deployment:

- required Google Cloud APIs;
- one custom VPC and subnet;
- essential internal, web, application, and optional SSH firewall rules;
- one reserved external IP;
- one dedicated least-privilege VM service account;
- one balanced persistent boot disk;
- a daily snapshot policy;
- one shielded Compute Engine VM; and
- a compact OS Config policy that installs the Google Cloud Ops Agent on Debian 12.

It deliberately does not create organizations, billing accounts, projects, API keys, or account-level IAM. Those are account-specific rather than application infrastructure.

## Prerequisites

- an existing Google Cloud project with billing enabled;
- permission to enable APIs, manage project IAM, and create Compute resources;
- Google Cloud CLI (`gcloud`); and
- Terraform 1.5 or newer.

## Configure

Copy the single configuration template in the repository root:

```bash
cp terraform.tfvars.example terraform.tfvars
```

Edit `terraform.tfvars`. At minimum, replace `project_id`. Every other user-adjustable value is in that same file.

The `additional_services` list contains every non-core API enabled by the reference stack, including BigQuery, Dataform, Dataplex, Datastore, Google Workspace, Maps, Storage, Trace, and Telemetry services. Terraform also always enables the foundational Compute Engine, IAM, Logging, Monitoring, OS Config, and Service Usage APIs. Remove optional entries you do not need or add other valid `*.googleapis.com` service names in this one list.

Do not put credentials, access tokens, private keys, or API keys in `terraform.tfvars`. Authenticate separately using one of:

```bash
# Recommended for interactive use
gcloud auth application-default login

# Supported for automation; keep the JSON file outside the repository
export GOOGLE_APPLICATION_CREDENTIALS="/secure/path/deployer.json"
```

## Deploy

```bash
./deploy.sh check
./deploy.sh plan
./deploy.sh apply
```

The apply step always creates a saved plan and requires typing `APPLY`. It never reads credentials from the variables file.

After deployment:

```bash
./deploy.sh output
```

## Application and disk contents

By default, this project creates a plain Debian 12 VM. Set `startup_script` in `terraform.tfvars` to install an application, or set `boot_snapshot` to a snapshot the authenticated deployer can access.

Snapshots and custom images may contain private application data. Never commit their contents or sensitive identifiers to a public repository.

## Network access

- Public SSH is disabled until `ssh_source_ranges` contains one or more CIDRs. Prefer your public IP with `/32`.
- HTTP, HTTPS, and `application_port` are public by default. Restrict their source ranges for private deployments.
- RDP and broad all-protocol internet rules are not created.

## State

Terraform state is local by default and ignored by Git. It can still contain infrastructure identifiers, so keep it encrypted and backed up. Teams should configure a secure remote backend before deployment.
