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

output "storage_bucket_name" {
  value = google_storage_bucket.automation.name
}

output "storage_bucket_url" {
  value = google_storage_bucket.automation.url
}

output "screenshot_api_port" {
  value = var.screenshot_api_port
}

output "screenshot_api_repository" {
  value = var.screenshot_api_repository
}

output "screenshot_api_version" {
  value = var.screenshot_api_version
}

output "screenshot_api_url" {
  value = "http://${google_compute_address.vm.address}:${var.screenshot_api_port}/screenshot"
}

output "vm_service_account_email" {
  value = google_service_account.vm.email
}

output "automation_service_account_email" {
  value = google_service_account.automation.email
}

output "maps_api_key_id" {
  value = try(google_apikeys_key.maps_platform[0].id, null)
}

output "maps_api_key" {
  description = "Generated Maps Platform API key. Store it securely and do not commit it."
  value       = try(google_apikeys_key.maps_platform[0].key_string, null)
  sensitive   = true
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
