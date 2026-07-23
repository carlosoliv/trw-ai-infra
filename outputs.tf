output "vm_name" {
  value = google_compute_instance.vm.name
}

output "project_id" {
  value = var.project_id
}

output "zone" {
  value = var.zone
}

output "external_ip" {
  value = google_compute_address.vm.address
}

output "n8n_domain" {
  value = var.n8n_domain
}

output "letsencrypt_email" {
  value = var.letsencrypt_email
}

output "timezone" {
  value = var.timezone
}

output "n8n_encryption_key_secret_id" {
  value = google_secret_manager_secret.n8n_encryption_key.secret_id
}

output "iap_ssh_enabled" {
  value = var.enable_iap_ssh
}

output "application_url" {
  value = "https://${var.n8n_domain}"
}

output "ssh_command" {
  value = "gcloud compute ssh ${google_compute_instance.vm.name} --project=${var.project_id} --zone=${var.zone} --tunnel-through-iap"
}
