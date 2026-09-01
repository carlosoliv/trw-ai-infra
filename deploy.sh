#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ACTION="${1:-check}"
VARS_FILE="$ROOT_DIR/terraform.tfvars"
PLAN_DIR="$ROOT_DIR/.deploy"
PLAN_FILE="$PLAN_DIR/deploy.tfplan"

fail() {
  echo "ERROR: $*" >&2
  exit 1
}

case "$ACTION" in
  check|plan|apply|output) ;;
  *) fail "usage: ./deploy.sh {check|plan|apply|output}" ;;
esac

command -v terraform >/dev/null 2>&1 || fail "terraform is not installed or not in PATH"
command -v gcloud >/dev/null 2>&1 || fail "gcloud is not installed or not in PATH"

if [[ ! -f "$VARS_FILE" ]]; then
  cp "$ROOT_DIR/terraform.tfvars.example" "$VARS_FILE"
  fail "created terraform.tfvars; edit it, then run this command again"
fi

grep -q "REPLACE-WITH" "$VARS_FILE" && fail "replace every placeholder in terraform.tfvars"

CREDENTIAL_KEY=""
if ! CREDENTIAL_KEY="$(
  awk -F= '
    /^[[:space:]]*#/ { next }
    /^[[:space:]]*[A-Za-z_][A-Za-z0-9_-]*[[:space:]]*=/ {
      key = tolower($1)
      gsub(/[[:space:]]/, "", key)
      safe_api_key_setting = key == "create_maps_api_key" || key == "maps_api_key_server_allowed_ips" || key == "maps_api_key_api_targets"

      if (!safe_api_key_setting && key ~ /(private[_-]?key|client[_-]?secret|access[_-]?token|api[_-]?key|credentials)/) {
        print key
        exit
      }
    }
' "$VARS_FILE"
)"; then
  fail "could not scan terraform.tfvars for credential-like assignments"
fi

if [[ -n "$CREDENTIAL_KEY" ]]; then
  fail "credential-like variable '$CREDENTIAL_KEY' found in terraform.tfvars; authenticate through ADC or environment variables"
fi

if [[ -n "${GOOGLE_APPLICATION_CREDENTIALS:-}" ]]; then
  [[ -r "$GOOGLE_APPLICATION_CREDENTIALS" ]] || \
    fail "GOOGLE_APPLICATION_CREDENTIALS is not readable"
else
  gcloud auth application-default print-access-token >/dev/null 2>&1 || \
    fail "run: gcloud auth application-default login"
fi

terraform -chdir="$ROOT_DIR" init -input=false
terraform -chdir="$ROOT_DIR" fmt -check
terraform -chdir="$ROOT_DIR" validate

if [[ "$ACTION" == "check" ]]; then
  echo "Configuration and credentials are valid."
  exit 0
fi

if [[ "$ACTION" == "output" ]]; then
  terraform -chdir="$ROOT_DIR" output
  exit 0
fi

mkdir -p "$PLAN_DIR"
terraform -chdir="$ROOT_DIR" plan -input=false -out="$PLAN_FILE"

if [[ "$ACTION" == "plan" ]]; then
  echo "Saved plan to $PLAN_FILE"
  exit 0
fi

if [[ "${CONFIRM_APPLY:-}" != "APPLY" ]]; then
  [[ -t 0 ]] || fail "non-interactive apply requires CONFIRM_APPLY=APPLY"
  read -r -p "Type APPLY to deploy the plan shown above: " CONFIRMATION
  [[ "$CONFIRMATION" == "APPLY" ]] || fail "apply cancelled"
fi

terraform -chdir="$ROOT_DIR" apply -input=false "$PLAN_FILE"
