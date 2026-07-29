#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
TERRAFORM_INIT_DIR="$ROOT_DIR/.terraform"
TEMP_DIR=""

fail() {
  echo "ERROR: $*" >&2
  exit 1
}

cleanup() {
  if [[ -n "$TEMP_DIR" && -d "$TEMP_DIR" ]]; then
    rm -rf -- "$TEMP_DIR"
  fi
}

terraform_output() {
  terraform -chdir="$ROOT_DIR" output -raw "$1" 2>/dev/null ||
    fail "Terraform output '$1' is unavailable; run ./deploy.sh apply first"
}

for command_name in terraform gcloud ansible-playbook ansible-galaxy openssl python3; do
  command -v "$command_name" >/dev/null 2>&1 ||
    fail "$command_name is not installed or not in PATH"
done

[[ -d "$TERRAFORM_INIT_DIR" ]] ||
  fail "Terraform is not initialized; run ./deploy.sh apply first"

PROJECT_ID="$(terraform_output project_id)"
ZONE="$(terraform_output zone)"
VM_NAME="$(terraform_output vm_name)"
EXTERNAL_IP="$(terraform_output external_ip)"
N8N_DOMAIN="$(terraform_output n8n_domain)"
LETSENCRYPT_EMAIL="$(terraform_output letsencrypt_email)"
N8N_TIMEZONE="$(terraform_output timezone)"
SECRET_ID="$(terraform_output n8n_encryption_key_secret_id)"
IAP_SSH_ENABLED="$(terraform_output iap_ssh_enabled)"
STORAGE_BUCKET_NAME="$(terraform_output storage_bucket_name)"
SCREENSHOT_API_PORT="$(terraform_output screenshot_api_port)"
SCREENSHOT_API_REPOSITORY="$(terraform_output screenshot_api_repository)"
SCREENSHOT_API_VERSION="$(terraform_output screenshot_api_version)"

[[ "$IAP_SSH_ENABLED" == "true" ]] ||
  fail "enable_iap_ssh must be true to use configure.sh"

gcloud auth list --filter=status:ACTIVE --format='value(account)' |
  grep -q . || fail "run: gcloud auth login"

python3 - "$N8N_DOMAIN" "$EXTERNAL_IP" <<'PY'
import socket
import sys

domain, expected_ip = sys.argv[1:3]
try:
    resolved_ips = {
        item[4][0]
        for item in socket.getaddrinfo(domain, 443, type=socket.SOCK_STREAM)
        if ":" not in item[4][0]
    }
except socket.gaierror as error:
    raise SystemExit(f"ERROR: DNS lookup failed for {domain}: {error}") from error

if expected_ip not in resolved_ips:
    found = ", ".join(sorted(resolved_ips)) or "no IPv4 addresses"
    raise SystemExit(
        f"ERROR: {domain} resolves to {found}, expected Terraform IP {expected_ip}"
    )
PY

umask 077
TEMP_DIR="$(mktemp -d)"
trap cleanup EXIT

KEY_FILE="$TEMP_DIR/n8n-encryption-key"
INVENTORY_FILE="$TEMP_DIR/inventory.yml"
VARS_FILE="$TEMP_DIR/vars.yml"
KNOWN_HOSTS_FILE="$TEMP_DIR/known_hosts"
SSH_KEY_FILE="${GOOGLE_COMPUTE_SSH_KEY_FILE:-$HOME/.ssh/google_compute_engine}"

if gcloud secrets versions access latest \
  --secret="$SECRET_ID" \
  --project="$PROJECT_ID" >"$KEY_FILE" 2>/dev/null; then
  echo "Reusing the existing n8n encryption key."
else
  openssl rand -hex 32 >"$KEY_FILE"
  gcloud secrets versions add "$SECRET_ID" \
    --project="$PROJECT_ID" \
    --data-file="$KEY_FILE" >/dev/null
  echo "Created the first n8n encryption-key secret version."
fi

[[ -s "$KEY_FILE" ]] || fail "the n8n encryption key is empty"

gcloud compute ssh "$VM_NAME" \
  --project="$PROJECT_ID" \
  --zone="$ZONE" \
  --tunnel-through-iap \
  --ssh-key-file="$SSH_KEY_FILE" \
  --command=true \
  --quiet

[[ -r "$SSH_KEY_FILE" ]] ||
  fail "gcloud SSH key not found at $SSH_KEY_FILE"

OS_LOGIN_USER="$(
  gcloud compute os-login describe-profile \
    --project="$PROJECT_ID" \
    --format='value(posixAccounts[0].username)'
)"
[[ -n "$OS_LOGIN_USER" ]] ||
  fail "could not determine the OS Login username for the active gcloud account"

cat >"$INVENTORY_FILE" <<EOF
all:
  hosts:
    n8n:
      ansible_host: ${VM_NAME}
      ansible_user: ${OS_LOGIN_USER}
      ansible_python_interpreter: /usr/bin/python3
      ansible_ssh_private_key_file: "${SSH_KEY_FILE}"
      ansible_ssh_common_args: >-
        -o ProxyCommand="gcloud compute start-iap-tunnel ${VM_NAME} 22 --listen-on-stdin --project=${PROJECT_ID} --zone=${ZONE} --verbosity=warning"
        -o StrictHostKeyChecking=accept-new
        -o UserKnownHostsFile=${KNOWN_HOSTS_FILE}
EOF

cat >"$VARS_FILE" <<EOF
n8n_domain: "${N8N_DOMAIN}"
letsencrypt_email: "${LETSENCRYPT_EMAIL}"
n8n_timezone: "${N8N_TIMEZONE}"
n8n_encryption_key: "$(tr -d '\r\n' <"$KEY_FILE")"
storage_bucket_name: "${STORAGE_BUCKET_NAME}"
screenshot_api_port: ${SCREENSHOT_API_PORT}
screenshot_api_repository: "${SCREENSHOT_API_REPOSITORY}"
screenshot_api_version: "${SCREENSHOT_API_VERSION}"
EOF

ansible-galaxy collection install \
  -r "$ROOT_DIR/ansible/requirements.yml"

ANSIBLE_CONFIG="$ROOT_DIR/ansible/ansible.cfg" \
  ansible-playbook \
  -i "$INVENTORY_FILE" \
  "$ROOT_DIR/ansible/site.yml" \
  --extra-vars "@$VARS_FILE"

echo "n8n is configured at https://$N8N_DOMAIN"
echo "Screenshot API is configured at http://$EXTERNAL_IP:$SCREENSHOT_API_PORT/screenshot"
