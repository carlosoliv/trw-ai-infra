terraform {
  required_version = ">= 1.5.0"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 7.0"
    }
  }
}

provider "google" {
  project = var.project_id
  region  = var.region
  zone    = var.zone
}

provider "google" {
  alias                 = "quota_project"
  project               = var.project_id
  region                = var.region
  zone                  = var.zone
  billing_project       = var.project_id
  user_project_override = true
}

locals {
  vm_name            = "${var.name_prefix}-vm"
  vm_tag             = "${var.name_prefix}-vm"
  screenshot_api_tag = "${var.name_prefix}-screenshot-api"
  storage_bucket_name = coalesce(
    var.storage_bucket_name,
    "${var.project_id}-${var.name_prefix}-automation",
  )

  core_services = toset([
    "apikeys.googleapis.com",
    "compute.googleapis.com",
    "iam.googleapis.com",
    "iap.googleapis.com",
    "logging.googleapis.com",
    "monitoring.googleapis.com",
    "osconfig.googleapis.com",
    "oslogin.googleapis.com",
    "secretmanager.googleapis.com",
    "serviceusage.googleapis.com",
    "storage.googleapis.com",
  ])

  required_services = setunion(local.core_services, var.additional_services)

  screenshot_api_ingress_source_ranges = distinct(concat(
    var.screenshot_api_source_ranges,
    var.screenshot_api_allow_vm_public_ip ? ["${google_compute_address.vm.address}/32"] : [],
  ))

  maps_api_key_server_allowed_ips = (
    var.maps_api_key_server_allowed_ips == null
    ? [google_compute_address.vm.address]
    : var.maps_api_key_server_allowed_ips
  )

  vm_iam_roles = toset([
    "roles/logging.logWriter",
    "roles/monitoring.metricWriter",
    "roles/osconfig.serviceAgent",
    "roles/stackdriver.resourceMetadata.writer",
    "roles/storage.objectAdmin",
  ])

  ansible_operator_roles = toset([
    "roles/compute.osAdminLogin",
    "roles/compute.viewer",
    "roles/iap.tunnelResourceAccessor",
  ])

  ansible_secret_roles = toset([
    "roles/secretmanager.secretAccessor",
    "roles/secretmanager.secretVersionAdder",
  ])

  ansible_operator_bindings = {
    for binding in setproduct(var.ansible_operator_members, local.ansible_operator_roles) :
    "${binding[0]}|${binding[1]}" => {
      member = binding[0]
      role   = binding[1]
    }
  }

  ansible_secret_bindings = {
    for binding in setproduct(var.ansible_operator_members, local.ansible_secret_roles) :
    "${binding[0]}|${binding[1]}" => {
      member = binding[0]
      role   = binding[1]
    }
  }
}

resource "google_project_service" "required" {
  for_each = local.required_services

  project            = var.project_id
  service            = each.value
  disable_on_destroy = false
}

resource "google_storage_bucket" "automation" {
  project                     = var.project_id
  name                        = local.storage_bucket_name
  location                    = var.storage_bucket_location
  storage_class               = var.storage_bucket_storage_class
  force_destroy               = false
  public_access_prevention    = "inherited"
  uniform_bucket_level_access = true
  rpo                         = "DEFAULT"

  versioning {
    enabled = false
  }

  dynamic "lifecycle_rule" {
    for_each = var.storage_bucket_delete_objects_after_days == null ? [] : [var.storage_bucket_delete_objects_after_days]

    content {
      action {
        type = "Delete"
      }

      condition {
        age = lifecycle_rule.value
      }
    }
  }

  dynamic "soft_delete_policy" {
    for_each = var.storage_bucket_soft_delete_retention_seconds == 0 ? [] : [1]

    content {
      retention_duration_seconds = var.storage_bucket_soft_delete_retention_seconds
    }
  }

  depends_on = [google_project_service.required["storage.googleapis.com"]]
}

resource "google_storage_bucket_iam_member" "public_read" {
  count = var.storage_bucket_public_read ? 1 : 0

  bucket = google_storage_bucket.automation.name
  role   = "roles/storage.objectViewer"
  member = "allUsers"
}

resource "google_compute_network" "main" {
  project                 = var.project_id
  name                    = "${var.name_prefix}-network"
  auto_create_subnetworks = false
  routing_mode            = "REGIONAL"

  depends_on = [google_project_service.required["compute.googleapis.com"]]
}

resource "google_compute_subnetwork" "main" {
  project       = var.project_id
  name          = "${var.name_prefix}-subnet"
  region        = var.region
  network       = google_compute_network.main.id
  ip_cidr_range = var.subnet_cidr
}

resource "google_compute_firewall" "internal" {
  project       = var.project_id
  name          = "${var.name_prefix}-allow-internal"
  network       = google_compute_network.main.id
  direction     = "INGRESS"
  source_ranges = [var.subnet_cidr]

  allow {
    protocol = "tcp"
    ports    = ["0-65535"]
  }

  allow {
    protocol = "udp"
    ports    = ["0-65535"]
  }

  allow {
    protocol = "icmp"
  }
}

resource "google_compute_firewall" "web" {
  project       = var.project_id
  name          = "${var.name_prefix}-allow-web"
  network       = google_compute_network.main.id
  direction     = "INGRESS"
  source_ranges = var.web_source_ranges
  target_tags   = [local.vm_tag]

  allow {
    protocol = "tcp"
    ports    = ["80", "443"]
  }

  allow {
    protocol = "udp"
    ports    = ["443"]
  }
}

resource "google_compute_firewall" "screenshot_api" {
  count = var.screenshot_api_allow_vm_public_ip || length(var.screenshot_api_source_ranges) > 0 ? 1 : 0

  project       = var.project_id
  name          = "${var.name_prefix}-allow-screenshot-api"
  network       = google_compute_network.main.id
  direction     = "INGRESS"
  source_ranges = local.screenshot_api_ingress_source_ranges
  target_tags   = [local.screenshot_api_tag]

  allow {
    protocol = "tcp"
    ports    = [tostring(var.screenshot_api_port)]
  }
}

resource "google_compute_firewall" "ssh" {
  count = length(var.ssh_source_ranges) == 0 ? 0 : 1

  project       = var.project_id
  name          = "${var.name_prefix}-allow-ssh"
  network       = google_compute_network.main.id
  direction     = "INGRESS"
  source_ranges = var.ssh_source_ranges
  target_tags   = [local.vm_tag]

  allow {
    protocol = "tcp"
    ports    = ["22"]
  }
}

resource "google_compute_firewall" "iap_ssh" {
  count = var.enable_iap_ssh ? 1 : 0

  project       = var.project_id
  name          = "${var.name_prefix}-allow-iap-ssh"
  network       = google_compute_network.main.id
  direction     = "INGRESS"
  source_ranges = ["35.235.240.0/20"]
  target_tags   = [local.vm_tag]

  allow {
    protocol = "tcp"
    ports    = ["22"]
  }
}

resource "google_compute_address" "vm" {
  project      = var.project_id
  name         = "${var.name_prefix}-ip"
  region       = var.region
  address_type = "EXTERNAL"
  network_tier = "PREMIUM"

  depends_on = [google_project_service.required["compute.googleapis.com"]]
}

resource "google_apikeys_key" "maps_platform" {
  provider = google.quota_project
  count    = var.create_maps_api_key ? 1 : 0

  project      = var.project_id
  name         = "${var.name_prefix}-maps-platform"
  display_name = "${var.name_prefix} Maps Platform API key"

  restrictions {
    dynamic "api_targets" {
      for_each = var.maps_api_key_api_targets

      content {
        service = api_targets.value
      }
    }

    dynamic "server_key_restrictions" {
      for_each = length(local.maps_api_key_server_allowed_ips) == 0 ? [] : [1]

      content {
        allowed_ips = local.maps_api_key_server_allowed_ips
      }
    }
  }

  depends_on = [google_project_service.required["apikeys.googleapis.com"]]
}

resource "google_service_account" "vm" {
  project      = var.project_id
  account_id   = "${var.name_prefix}-vm"
  display_name = "${var.name_prefix} VM and screenshot service account"

  depends_on = [google_project_service.required["iam.googleapis.com"]]
}

resource "google_service_account" "automation" {
  project      = var.project_id
  account_id   = substr("${var.name_prefix}-automation", 0, 30)
  display_name = "${var.name_prefix} external automation service account"

  depends_on = [google_project_service.required["iam.googleapis.com"]]
}

resource "google_project_iam_member" "vm" {
  for_each = local.vm_iam_roles

  project = var.project_id
  role    = each.value
  member  = "serviceAccount:${google_service_account.vm.email}"
}

resource "google_project_iam_member" "automation" {
  for_each = var.automation_service_account_roles

  project = var.project_id
  role    = each.value
  member  = "serviceAccount:${google_service_account.automation.email}"
}

resource "google_project_iam_member" "ansible_operator" {
  for_each = local.ansible_operator_bindings

  project = var.project_id
  role    = each.value.role
  member  = each.value.member
}

resource "google_secret_manager_secret" "n8n_encryption_key" {
  project   = var.project_id
  secret_id = "${var.name_prefix}-n8n-encryption-key"

  replication {
    auto {}
  }

  labels = {
    managed-by = "terraform"
  }

  depends_on = [google_project_service.required["secretmanager.googleapis.com"]]
}

resource "google_secret_manager_secret_iam_member" "ansible_operator" {
  for_each = local.ansible_secret_bindings

  project   = var.project_id
  secret_id = google_secret_manager_secret.n8n_encryption_key.secret_id
  role      = each.value.role
  member    = each.value.member
}

resource "google_compute_resource_policy" "daily_snapshot" {
  project = var.project_id
  name    = "${var.name_prefix}-daily-snapshot"
  region  = var.region

  snapshot_schedule_policy {
    schedule {
      daily_schedule {
        days_in_cycle = 1
        start_time    = var.snapshot_start_time
      }
    }

    retention_policy {
      max_retention_days    = var.snapshot_retention_days
      on_source_disk_delete = "KEEP_AUTO_SNAPSHOTS"
    }

    snapshot_properties {
      guest_flush = false
    }
  }

  depends_on = [google_project_service.required["compute.googleapis.com"]]
}

resource "google_compute_disk" "boot" {
  project  = var.project_id
  name     = "${var.name_prefix}-boot"
  zone     = var.zone
  type     = var.boot_disk_type
  size     = var.boot_disk_size_gb
  image    = var.boot_snapshot == null ? var.boot_image : null
  snapshot = var.boot_snapshot

  depends_on = [google_project_service.required["compute.googleapis.com"]]
}

resource "google_compute_disk_resource_policy_attachment" "boot" {
  project = var.project_id
  name    = google_compute_resource_policy.daily_snapshot.name
  disk    = google_compute_disk.boot.name
  zone    = var.zone
}

resource "google_os_config_os_policy_assignment" "ops_agent" {
  project     = var.project_id
  name        = "${var.name_prefix}-ops-agent-${var.zone}"
  location    = var.zone
  description = "Installs the Google Cloud Ops Agent on Debian 12 VMs in this deployment."

  instance_filter {
    all = false

    inclusion_labels {
      labels = {
        ops-agent-policy = var.name_prefix
      }
    }
  }

  os_policies {
    id                            = "install-google-cloud-ops-agent"
    mode                          = "ENFORCEMENT"
    allow_no_resource_group_match = false

    resource_groups {
      inventory_filters {
        os_short_name = "debian"
        os_version    = "12"
      }

      resources {
        id = "add-ops-agent-repository"

        repository {
          apt {
            archive_type = "DEB"
            components   = ["main"]
            distribution = "google-cloud-ops-agent-bookworm-2"
            gpg_key      = "https://packages.cloud.google.com/apt/doc/apt-key.gpg"
            uri          = "https://packages.cloud.google.com/apt"
          }
        }
      }

      resources {
        id = "install-ops-agent"

        pkg {
          desired_state = "INSTALLED"

          apt {
            name = "google-cloud-ops-agent"
          }
        }
      }
    }
  }

  rollout {
    disruption_budget {
      percent = 100
    }

    min_wait_duration = "0s"
  }

  depends_on = [google_project_service.required["osconfig.googleapis.com"]]
}

resource "google_compute_instance" "vm" {
  project      = var.project_id
  name         = local.vm_name
  zone         = var.zone
  machine_type = var.machine_type

  allow_stopping_for_update = true
  can_ip_forward            = false
  deletion_protection       = false

  labels = {
    managed-by       = "terraform"
    ops-agent-policy = var.name_prefix
  }

  tags = [local.vm_tag, local.screenshot_api_tag]

  boot_disk {
    source      = google_compute_disk.boot.id
    auto_delete = false
    mode        = "READ_WRITE"
  }

  network_interface {
    subnetwork = google_compute_subnetwork.main.id
    stack_type = "IPV4_ONLY"

    access_config {
      nat_ip       = google_compute_address.vm.address
      network_tier = "PREMIUM"
    }
  }

  metadata = {
    enable-osconfig = "TRUE"
    enable-oslogin  = "TRUE"
  }

  scheduling {
    automatic_restart   = true
    on_host_maintenance = "MIGRATE"
    preemptible         = false
    provisioning_model  = "STANDARD"
  }

  shielded_instance_config {
    enable_secure_boot          = false
    enable_vtpm                 = true
    enable_integrity_monitoring = true
  }

  service_account {
    email  = google_service_account.vm.email
    scopes = ["cloud-platform"]
  }

  depends_on = [
    google_compute_disk_resource_policy_attachment.boot,
    google_os_config_os_policy_assignment.ops_agent,
    google_project_iam_member.vm,
  ]
}
