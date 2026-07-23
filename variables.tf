variable "project_id" {
  description = "Existing billed Google Cloud project ID."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", var.project_id))
    error_message = "project_id must be a valid 6-30 character Google Cloud project ID."
  }
}

variable "additional_services" {
  description = "Additional Google Cloud APIs enabled alongside the core VM services."
  type        = set(string)
  default = [
    "analyticshub.googleapis.com",
    "bigquery.googleapis.com",
    "bigqueryconnection.googleapis.com",
    "bigquerydatapolicy.googleapis.com",
    "bigquerydatatransfer.googleapis.com",
    "bigquerymigration.googleapis.com",
    "bigqueryreservation.googleapis.com",
    "bigquerystorage.googleapis.com",
    "cloudapis.googleapis.com",
    "cloudasset.googleapis.com",
    "cloudtrace.googleapis.com",
    "dataform.googleapis.com",
    "dataplex.googleapis.com",
    "datastore.googleapis.com",
    "drive.googleapis.com",
    "geocoding-backend.googleapis.com",
    "gmail.googleapis.com",
    "places.googleapis.com",
    "servicemanagement.googleapis.com",
    "sheets.googleapis.com",
    "sql-component.googleapis.com",
    "storage-api.googleapis.com",
    "storage-component.googleapis.com",
    "storage.googleapis.com",
    "telemetry.googleapis.com",
  ]

  validation {
    condition = alltrue([
      for service in var.additional_services :
      can(regex("^[a-z0-9-]+(\\.[a-z0-9-]+)*\\.googleapis\\.com$", service))
    ])
    error_message = "Every additional_services entry must be a valid googleapis.com service name."
  }
}

variable "region" {
  description = "Google Cloud region for regional resources."
  type        = string
  default     = "us-central1"
}

variable "zone" {
  description = "Google Cloud zone for the VM and disk."
  type        = string
  default     = "us-central1-a"
}

variable "name_prefix" {
  description = "Short prefix used for resource names."
  type        = string
  default     = "app"

  validation {
    condition     = can(regex("^[a-z]([-a-z0-9]{0,18}[a-z0-9])?$", var.name_prefix))
    error_message = "name_prefix must be 1-20 lowercase letters, digits, or hyphens and start with a letter."
  }
}

variable "n8n_domain" {
  description = "Public DNS name that resolves to the VM external IP."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$", var.n8n_domain))
    error_message = "n8n_domain must be a lowercase fully qualified DNS name such as n8n.example.com."
  }
}

variable "letsencrypt_email" {
  description = "Email address used by Caddy for ACME certificate registration."
  type        = string

  validation {
    condition     = can(regex("^[^[:space:]@]+@[^[:space:]@]+\\.[^[:space:]@]+$", var.letsencrypt_email))
    error_message = "letsencrypt_email must be a valid email address."
  }
}

variable "timezone" {
  description = "IANA timezone used by n8n."
  type        = string
  default     = "Europe/Dublin"

  validation {
    condition     = can(regex("^(UTC|[A-Za-z_+-]+/[A-Za-z0-9_+.-]+)$", var.timezone))
    error_message = "timezone must be UTC or an IANA timezone such as Europe/Dublin."
  }
}

variable "enable_iap_ssh" {
  description = "Allow SSH through Google Cloud IAP for Ansible configuration."
  type        = bool
  default     = true
}

variable "ansible_operator_members" {
  description = "Optional IAM members allowed to configure the VM through IAP and OS Login."
  type        = set(string)
  default     = []

  validation {
    condition = alltrue([
      for member in var.ansible_operator_members :
      can(regex("^(user|group|serviceAccount):\\S+$", member))
    ])
    error_message = "Each ansible_operator_members entry must use user:, group:, or serviceAccount: IAM syntax."
  }
}

variable "machine_type" {
  description = "Compute Engine machine type."
  type        = string
  default     = "n2-standard-2"
}

variable "boot_disk_size_gb" {
  description = "Boot disk size in GB."
  type        = number
  default     = 10

  validation {
    condition     = var.boot_disk_size_gb >= 10
    error_message = "boot_disk_size_gb must be at least 10."
  }
}

variable "boot_disk_type" {
  description = "Zonal persistent-disk type."
  type        = string
  default     = "pd-balanced"
}

variable "boot_image" {
  description = "Public or custom image used when boot_snapshot is null."
  type        = string
  default     = "debian-cloud/debian-12"
}

variable "boot_snapshot" {
  description = "Optional snapshot self-link used instead of boot_image."
  type        = string
  default     = null
  nullable    = true
}

variable "subnet_cidr" {
  description = "IPv4 CIDR for the application subnet."
  type        = string
  default     = "10.10.0.0/24"

  validation {
    condition     = can(cidrnetmask(var.subnet_cidr))
    error_message = "subnet_cidr must be a valid IPv4 CIDR."
  }
}

variable "ssh_source_ranges" {
  description = "CIDRs allowed to SSH to the VM. Leave empty to disable public SSH."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for cidr in var.ssh_source_ranges : can(cidrnetmask(cidr))])
    error_message = "Every ssh_source_ranges entry must be a valid IPv4 CIDR."
  }
}

variable "web_source_ranges" {
  description = "CIDRs allowed to access HTTP and HTTPS."
  type        = list(string)
  default     = ["0.0.0.0/0"]

  validation {
    condition     = alltrue([for cidr in var.web_source_ranges : can(cidrnetmask(cidr))])
    error_message = "Every web_source_ranges entry must be a valid IPv4 CIDR."
  }
}

variable "snapshot_start_time" {
  description = "Daily snapshot start time in UTC using HH:00 format."
  type        = string
  default     = "04:00"

  validation {
    condition     = can(regex("^([01][0-9]|2[0-3]):00$", var.snapshot_start_time))
    error_message = "snapshot_start_time must use HH:00 UTC format."
  }
}

variable "snapshot_retention_days" {
  description = "Number of days scheduled snapshots are retained."
  type        = number
  default     = 14

  validation {
    condition     = var.snapshot_retention_days >= 1 && var.snapshot_retention_days <= 3653
    error_message = "snapshot_retention_days must be between 1 and 3653."
  }
}
