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
    "aiplatform.googleapis.com",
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
    "visionai.googleapis.com",
  ]

  validation {
    condition = alltrue([
      for service in var.additional_services :
      can(regex("^[a-z0-9-]+(\\.[a-z0-9-]+)*\\.googleapis\\.com$", service))
    ])
    error_message = "Every additional_services entry must be a valid googleapis.com service name."
  }
}

variable "storage_bucket_name" {
  description = "Globally unique automation bucket name. Null derives one from project_id and name_prefix."
  type        = string
  default     = null
  nullable    = true

  validation {
    condition = (
      var.storage_bucket_name == null ||
      can(regex("^[a-z0-9][a-z0-9._-]{1,61}[a-z0-9]$", var.storage_bucket_name))
    )
    error_message = "storage_bucket_name must be null or a valid 3-63 character Cloud Storage bucket name."
  }
}

variable "storage_bucket_location" {
  description = "Cloud Storage bucket location."
  type        = string
  default     = "US"
}

variable "storage_bucket_storage_class" {
  description = "Default Cloud Storage class."
  type        = string
  default     = "STANDARD"
}

variable "storage_bucket_public_read" {
  description = "Grant allUsers permission to read every object in the automation bucket."
  type        = bool
  default     = true
}

variable "storage_bucket_soft_delete_retention_seconds" {
  description = "Soft-delete retention in seconds. Use 0 to omit the policy."
  type        = number
  default     = 604800

  validation {
    condition = (
      var.storage_bucket_soft_delete_retention_seconds == 0 ||
      (
        var.storage_bucket_soft_delete_retention_seconds >= 604800 &&
        var.storage_bucket_soft_delete_retention_seconds <= 7776000
      )
    )
    error_message = "Soft-delete retention must be 0 or between 604800 (7 days) and 7776000 (90 days)."
  }
}

variable "storage_bucket_delete_objects_after_days" {
  description = "Delete live bucket objects after this many days. Null disables lifecycle deletion."
  type        = number
  default     = 2
  nullable    = true

  validation {
    condition = (
      var.storage_bucket_delete_objects_after_days == null
      ? true
      : var.storage_bucket_delete_objects_after_days >= 1 && floor(var.storage_bucket_delete_objects_after_days) == var.storage_bucket_delete_objects_after_days
    )
    error_message = "storage_bucket_delete_objects_after_days must be null or a positive whole number."
  }
}

variable "automation_service_account_roles" {
  description = "Project IAM roles granted to the external automation service account."
  type        = set(string)
  default     = ["roles/owner"]

  validation {
    condition = alltrue([
      for role in var.automation_service_account_roles :
      can(regex("^roles/[A-Za-z0-9_.]+$", role))
    ])
    error_message = "Every automation_service_account_roles entry must be a predefined roles/... IAM role."
  }
}

variable "create_maps_api_key" {
  description = "Create a Maps Platform API key with API and server-IP restrictions."
  type        = bool
  default     = true
}

variable "maps_api_key_api_targets" {
  description = "Google API services the generated Maps Platform API key may call."
  type        = set(string)
  default = [
    "addressvalidation.googleapis.com",
    "aerialview.googleapis.com",
    "airquality.googleapis.com",
    "areainsights.googleapis.com",
    "directions-backend.googleapis.com",
    "distance-matrix-backend.googleapis.com",
    "elevation-backend.googleapis.com",
    "geocoding-backend.googleapis.com",
    "geolocation.googleapis.com",
    "maps-android-backend.googleapis.com",
    "maps-backend.googleapis.com",
    "maps-embed-backend.googleapis.com",
    "maps-ios-backend.googleapis.com",
    "mapmanagement.googleapis.com",
    "mapsandroid.googleapis.com",
    "mapsios.googleapis.com",
    "mapsplatformdatasets.googleapis.com",
    "mapstools.googleapis.com",
    "navigationsdk.googleapis.com",
    "placewidgets.googleapis.com",
    "places-backend.googleapis.com",
    "places.googleapis.com",
    "pollen.googleapis.com",
    "roads.googleapis.com",
    "routeoptimization.googleapis.com",
    "routes.googleapis.com",
    "solar.googleapis.com",
    "static-maps-backend.googleapis.com",
    "street-view-image-backend.googleapis.com",
    "streetviewpublish.googleapis.com",
    "tile.googleapis.com",
    "timezone-backend.googleapis.com",
    "weather.googleapis.com",
  ]

  validation {
    condition = length(var.maps_api_key_api_targets) > 0 && alltrue([
      for service in var.maps_api_key_api_targets :
      can(regex("^[a-z0-9-]+(\\.[a-z0-9-]+)*\\.googleapis\\.com$", service))
    ])
    error_message = "maps_api_key_api_targets must contain at least one valid googleapis.com service name."
  }
}

variable "maps_api_key_server_allowed_ips" {
  description = "Caller IP addresses/CIDRs allowed to use the Maps key. Null restricts it to the reserved VM IP; an empty list removes the server-IP restriction."
  type        = list(string)
  default     = null
  nullable    = true

  validation {
    condition = alltrue([
      for ip in coalesce(var.maps_api_key_server_allowed_ips, []) :
      can(cidrhost(ip, 0)) || can(cidrhost("${ip}/32", 0))
    ])
    error_message = "Every maps_api_key_server_allowed_ips entry must be a valid IP address or CIDR."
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
  default     = "e2-medium"
}

variable "boot_disk_size_gb" {
  description = "Boot disk size in GB."
  type        = number
  default     = 100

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

variable "screenshot_api_port" {
  description = "Public TCP port used by the Ansible-managed screenshot API."
  type        = number
  default     = 3333

  validation {
    condition     = var.screenshot_api_port >= 1 && var.screenshot_api_port <= 65535
    error_message = "screenshot_api_port must be between 1 and 65535."
  }
}

variable "screenshot_api_repository" {
  description = "Public HTTPS Git repository cloned by Ansible for the screenshot API."
  type        = string
  default     = "https://github.com/carlosoliv/screenshot-api.git"

  validation {
    condition     = can(regex("^https://[^[:space:]\"']+\\.git$", var.screenshot_api_repository))
    error_message = "screenshot_api_repository must be a public HTTPS Git URL ending in .git."
  }
}

variable "screenshot_api_version" {
  description = "Git branch, tag, or commit deployed for the screenshot API."
  type        = string
  default     = "main"

  validation {
    condition     = can(regex("^[A-Za-z0-9._/-]+$", var.screenshot_api_version))
    error_message = "screenshot_api_version may contain only letters, numbers, dots, underscores, slashes, and hyphens."
  }
}

variable "screenshot_api_source_ranges" {
  description = "Additional CIDRs allowed to access the screenshot API."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for cidr in var.screenshot_api_source_ranges : can(cidrnetmask(cidr))])
    error_message = "Every screenshot_api_source_ranges entry must be a valid IPv4 CIDR."
  }
}

variable "screenshot_api_allow_vm_public_ip" {
  description = "Allow the VM's own reserved public IP to reach the screenshot API, matching the reference firewall."
  type        = bool
  default     = true
}

variable "snapshot_start_time" {
  description = "Daily snapshot start time in UTC using HH:00 format."
  type        = string
  default     = "01:00"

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
