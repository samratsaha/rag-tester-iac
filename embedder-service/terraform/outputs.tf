output "service_account_email" {
  value = google_service_account.embedder_service.email
}

output "instance_group_name" {
  value = google_compute_instance_group_manager.embedder_service.name
}

output "internal_ip_address" {
  value = var.enable_load_balancer ? google_compute_address.embedder_service_internal[0].address : "LB disabled"
}

output "embedder_internal_ip" {
  description = "Internal IP address for local dev and Cloud Run connectivity"
  value       = var.enable_load_balancer ? google_compute_address.embedder_service_internal[0].address : (local.instance_name != "" ? data.google_compute_instance.embedder_service[0].network_interface[0].network_ip : "Instance not yet available")
}

output "embedder_internal_dns" {
  description = "Internal DNS name for service discovery"
  value       = var.enable_dns ? "embedder.internal" : "DNS disabled"
}

output "service_url" {
  value = var.enable_dns ? "http://embedder.internal:${var.service_port}" : (
    var.enable_load_balancer ? "http://${google_compute_address.embedder_service_internal[0].address}:${var.service_port}" : "DNS disabled - use instance IP directly"
  )
}

output "deployment_summary" {
  value = {
    project     = var.project_id
    region      = var.region
    zone        = var.zone
    machine     = var.machine_type
    port        = var.service_port
    image       = var.container_image
    instances   = 1
    cost        = "~$15/month"
  }
}

output "github_workload_identity_provider" {
  description = "Workload Identity Provider for GitHub Actions"
  value       = google_iam_workload_identity_pool_provider.github.name
}

output "github_service_account_email" {
  description = "Service account email for GitHub Actions"
  value       = google_service_account.github_actions.email
}
