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

locals {
  vm_name = "${var.name_prefix}-vm"
  vm_tag  = "${var.name_prefix}-vm"

  core_services = toset([
    "compute.googleapis.com",
    "iam.googleapis.com",
    "logging.googleapis.com",
    "monitoring.googleapis.com",
    "osconfig.googleapis.com",
    "serviceusage.googleapis.com",
  ])

  required_services = setunion(local.core_services, var.additional_services)

  vm_iam_roles = toset([
    "roles/logging.logWriter",
    "roles/monitoring.metricWriter",
    "roles/osconfig.serviceAgent",
    "roles/stackdriver.resourceMetadata.writer",
  ])
}

resource "google_project_service" "required" {
  for_each = local.required_services

  project            = var.project_id
  service            = each.value
  disable_on_destroy = false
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
}

resource "google_compute_firewall" "application" {
  project       = var.project_id
  name          = "${var.name_prefix}-allow-application"
  network       = google_compute_network.main.id
  direction     = "INGRESS"
  source_ranges = var.application_source_ranges
  target_tags   = [local.vm_tag]

  allow {
    protocol = "tcp"
    ports    = [tostring(var.application_port)]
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

resource "google_compute_address" "vm" {
  project      = var.project_id
  name         = "${var.name_prefix}-ip"
  region       = var.region
  address_type = "EXTERNAL"
  network_tier = "PREMIUM"

  depends_on = [google_project_service.required["compute.googleapis.com"]]
}

resource "google_service_account" "vm" {
  project      = var.project_id
  account_id   = "${var.name_prefix}-vm"
  display_name = "${var.name_prefix} VM service account"

  depends_on = [google_project_service.required["iam.googleapis.com"]]
}

resource "google_project_iam_member" "vm" {
  for_each = local.vm_iam_roles

  project = var.project_id
  role    = each.value
  member  = "serviceAccount:${google_service_account.vm.email}"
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

  tags = [local.vm_tag]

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
  }

  metadata_startup_script = var.startup_script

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
