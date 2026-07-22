output "vm_name" {
  value = google_compute_instance.vm.name
}

output "external_ip" {
  value = google_compute_address.vm.address
}

output "application_url" {
  value = "http://${google_compute_address.vm.address}:${var.application_port}"
}

output "ssh_command" {
  value = "gcloud compute ssh ${google_compute_instance.vm.name} --project=${var.project_id} --zone=${var.zone}"
}
