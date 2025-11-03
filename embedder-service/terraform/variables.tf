variable "project_id" {
  description = "GCP project ID"
  type        = string
}

variable "region" {
  description = "GCP region"
  type        = string
  default     = "us-central1"
}

variable "zone" {
  description = "GCP zone"
  type        = string
  default     = "us-central1-a"
}

variable "service_name" {
  description = "Service name"
  type        = string
  default     = "embedder-service"
}

variable "environment" {
  description = "Environment"
  type        = string
  default     = "production"
}

variable "network_name" {
  description = "VPC network"
  type        = string
  default     = "default"
}

variable "subnet_name" {
  description = "Subnet name"
  type        = string
  default     = "default"
}

variable "allowed_source_cidr" {
  description = "CIDR allowed to access service"
  type        = string
  default     = "10.128.0.0/20"
}

variable "machine_type" {
  description = "GCE machine type"
  type        = string
  default     = "n1-standard-2"
}

variable "boot_disk_size_gb" {
  description = "Boot disk size GB"
  type        = number
  default     = 20
}

variable "service_port" {
  description = "Service port"
  type        = number
  default     = 8020
}

variable "container_image" {
  description = "Container image URL"
  type        = string
}

variable "enable_load_balancer" {
  description = "Enable internal LB"
  type        = bool
  default     = false
}

variable "enable_dns" {
  description = "Enable Cloud DNS"
  type        = bool
  default     = true
}

variable "enable_instance_schedule" {
  description = "Enable instance start/stop schedule for cost savings"
  type        = bool
  default     = false
}

variable "instance_start_schedule" {
  description = "Cron schedule for instance start (e.g., '0 6 * * *' for 6 AM UTC)"
  type        = string
  default     = "0 6 * * *"
}

variable "instance_stop_schedule" {
  description = "Cron schedule for instance stop (e.g., '0 2 * * *' for 2 AM UTC)"
  type        = string
  default     = "0 2 * * *"
}

variable "instance_schedule_timezone" {
  description = "Timezone for instance schedule"
  type        = string
  default     = "Etc/UTC"
}

variable "github_repository" {
  description = "GitHub repository in format 'owner/repo' for Workload Identity Federation"
  type        = string
}
