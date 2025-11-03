# ============================================================================
# Embedder Service - GCE Spot Instance + MIG (n=1)
# ============================================================================
# Deploys embedder service as single spot instance with auto-restart via MIG
# Internal-only access, ~$15/month cost
# ============================================================================

terraform {
  required_version = ">= 1.5"
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 5.0"
    }
  }
}

provider "google" {
  project = var.project_id
  region  = var.region
}

# ============================================================================
# Enable Required APIs
# ============================================================================

resource "google_project_service" "compute" {
  project = var.project_id
  service = "compute.googleapis.com"

  disable_on_destroy = false
}

resource "google_project_service" "dns" {
  project = var.project_id
  service = "dns.googleapis.com"

  disable_on_destroy = false
}

# ============================================================================
# Data Sources
# ============================================================================

data "google_compute_network" "default" {
  name = var.network_name

  depends_on = [google_project_service.compute]
}

data "google_compute_subnetwork" "default" {
  name   = var.subnet_name
  region = var.region

  depends_on = [google_project_service.compute]
}

# Import and manage the existing default subnet to enable Private Google Access
# This allows internal-only instances to reach GCR/Artifact Registry without external IP
# Run once: terraform import google_compute_subnetwork.default_managed projects/PROJECT_ID/regions/REGION/subnetworks/default
resource "google_compute_subnetwork" "default_managed" {
  name                     = "default"
  ip_cidr_range            = "10.128.0.0/20"
  region                   = var.region
  network                  = data.google_compute_network.default.id
  private_ip_google_access = true

  depends_on = [google_project_service.compute]
}

# ============================================================================
# Service Account
# ============================================================================

resource "google_service_account" "embedder_service" {
  account_id   = "${var.service_name}-sa"
  display_name = "Embedder Service Account"
  description  = "Service account for embedder service GCE instance"
}

# Grant logging and monitoring permissions
resource "google_project_iam_member" "logging" {
  project = var.project_id
  role    = "roles/logging.logWriter"
  member  = "serviceAccount:${google_service_account.embedder_service.email}"
}

resource "google_project_iam_member" "monitoring" {
  project = var.project_id
  role    = "roles/monitoring.metricWriter"
  member  = "serviceAccount:${google_service_account.embedder_service.email}"
}

# Grant Artifact Registry read access for pulling container images
resource "google_project_iam_member" "artifact_registry_reader" {
  project = var.project_id
  role    = "roles/artifactregistry.reader"
  member  = "serviceAccount:${google_service_account.embedder_service.email}"
}

# ============================================================================
# CI/CD Service Account (for GitHub Actions image builds)
# ============================================================================

resource "google_service_account" "github_actions" {
  account_id   = "${var.service_name}-github-ci"
  display_name = "GitHub Actions CI/CD"
  description  = "Service account for GitHub Actions to build and push container images"
}

# Grant permissions to push container images
resource "google_project_iam_member" "github_artifact_registry_writer" {
  project = var.project_id
  role    = "roles/artifactregistry.writer"
  member  = "serviceAccount:${google_service_account.github_actions.email}"
}

# ============================================================================
# Workload Identity Federation for GitHub Actions
# ============================================================================

# Create Workload Identity Pool
resource "google_iam_workload_identity_pool" "github" {
  workload_identity_pool_id = "github-pool"
  display_name              = "GitHub Actions Pool"
  description               = "Workload Identity Pool for GitHub Actions"
}

# Create Workload Identity Provider for GitHub
resource "google_iam_workload_identity_pool_provider" "github" {
  workload_identity_pool_id          = google_iam_workload_identity_pool.github.workload_identity_pool_id
  workload_identity_pool_provider_id = "github-provider"
  display_name                       = "GitHub Provider"
  description                        = "OIDC provider for GitHub Actions"

  attribute_mapping = {
    "google.subject"       = "assertion.sub"
    "attribute.actor"      = "assertion.actor"
    "attribute.repository" = "assertion.repository"
  }

  oidc {
    issuer_uri = "https://token.actions.githubusercontent.com"
  }
}

# Bind GitHub repository to service account
resource "google_service_account_iam_member" "github_workload_identity" {
  service_account_id = google_service_account.github_actions.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "principalSet://iam.googleapis.com/${google_iam_workload_identity_pool.github.name}/attribute.repository/${var.github_repository}"
}

# ============================================================================
# Health Check
# ============================================================================

resource "google_compute_health_check" "embedder_service" {
  name                = "${var.service_name}-health"
  description         = "Health check for embedder service"
  check_interval_sec  = 30
  timeout_sec         = 10
  healthy_threshold   = 2
  unhealthy_threshold = 3

  http_health_check {
    port         = var.service_port
    request_path = "/api/health"
  }
}

# ============================================================================
# Firewall Rules
# ============================================================================

resource "google_compute_firewall" "allow_internal" {
  name    = "allow-${var.service_name}-internal"
  network = data.google_compute_network.default.name

  description = "Allow internal traffic to embedder service"

  allow {
    protocol = "tcp"
    ports    = [var.service_port]
  }

  source_ranges = [var.allowed_source_cidr]
  target_tags   = ["embedder-service"]
}

resource "google_compute_firewall" "allow_health_check" {
  name    = "allow-${var.service_name}-health-check"
  network = data.google_compute_network.default.name

  description = "Allow health check probes from Google load balancers"

  allow {
    protocol = "tcp"
    ports    = [var.service_port]
  }

  # Google Cloud health check IP ranges
  source_ranges = ["35.191.0.0/16", "130.211.0.0/22"]
  target_tags   = ["embedder-service"]
}

resource "google_compute_firewall" "allow_iap_ssh" {
  name    = "allow-${var.service_name}-iap-ssh"
  network = data.google_compute_network.default.name

  description = "Allow SSH via IAP for localhost tunneling"

  allow {
    protocol = "tcp"
    ports    = ["22"]
  }

  # IAP CIDR range
  source_ranges = ["35.235.240.0/20"]
  target_tags   = ["embedder-service"]
}

# ============================================================================
# Instance Template (Spot Instance with Container)
# ============================================================================

resource "google_compute_instance_template" "embedder_service" {
  name_prefix  = "${var.service_name}-template-"
  description  = "Instance template for embedder service spot instance"
  machine_type = var.machine_type
  region       = var.region

  # Spot instance configuration
  scheduling {
    automatic_restart   = false
    on_host_maintenance = "TERMINATE"
    preemptible         = true
    provisioning_model  = "SPOT"
    instance_termination_action = "STOP"
  }

  # Boot disk
  disk {
    source_image = "projects/cos-cloud/global/images/family/cos-stable"
    auto_delete  = true
    boot         = true
    disk_size_gb = var.boot_disk_size_gb
    disk_type    = "pd-balanced"
  }

  # Network configuration (no external IP)
  network_interface {
    network    = data.google_compute_network.default.id
    subnetwork = data.google_compute_subnetwork.default.id
    # No access_config block = no external IP (internal only)
  }

  # Service account
  service_account {
    email  = google_service_account.embedder_service.email
    scopes = ["cloud-platform"]
  }

  # Tags for firewall rules
  tags = ["embedder-service", "internal-only"]

  # Attach resource policy for instance scheduling (optional)
  resource_policies = var.enable_instance_schedule ? [google_compute_resource_policy.embedder_schedule[0].id] : []

  # Container-Optimized OS metadata
  metadata = {
    gce-container-declaration = yamlencode({
      spec = {
        containers = [
          {
            name  = "embedder-service"
            image = var.container_image
            env = [
              {
                name  = "APP_PORT"
                value = tostring(var.service_port)
              },
              {
                name  = "PRELOAD_MODELS"
                value = "true"
              },
              {
                name  = "ENVIRONMENT"
                value = var.environment
              },
              {
                name  = "MODEL_DIR"
                value = "/models/bge-base-en-v1.5"
              }
            ]
            stdin = true
            tty   = true
          }
        ]
        restartPolicy = "Always"
      }
    })
    google-logging-enabled = "true"
  }

  # Lifecycle to create new template before destroying old one
  lifecycle {
    create_before_destroy = true
  }
}

# ============================================================================
# Cost Optimization: Instance Schedule (Optional)
# ============================================================================

resource "google_compute_resource_policy" "embedder_schedule" {
  count = var.enable_instance_schedule ? 1 : 0

  name   = "${var.service_name}-schedule"
  region = var.region

  instance_schedule_policy {
    vm_start_schedule {
      schedule = var.instance_start_schedule
    }
    vm_stop_schedule {
      schedule = var.instance_stop_schedule
    }
    time_zone = var.instance_schedule_timezone
  }

  depends_on = [google_project_service.compute]
}

# ============================================================================
# Managed Instance Group (n=1)
# ============================================================================

resource "google_compute_instance_group_manager" "embedder_service" {
  name               = "${var.service_name}-mig"
  base_instance_name = var.service_name
  zone               = var.zone
  description        = "Managed instance group for embedder service (n=1)"

  version {
    instance_template = google_compute_instance_template.embedder_service.id
  }

  # Force exactly 1 instance
  target_size = 1

  # Health check configuration
  auto_healing_policies {
    health_check      = google_compute_health_check.embedder_service.id
    initial_delay_sec = 120
  }

  # Update policy
  update_policy {
    type                         = "PROACTIVE"
    minimal_action               = "REPLACE"
    max_unavailable_fixed        = 1
    replacement_method           = "RECREATE"
  }

  named_port {
    name = "http"
    port = var.service_port
  }

  # Attach instance schedule for cost savings (optional)
  lifecycle {
    create_before_destroy = true
  }
}

# ============================================================================
# Autoscaler (Force n=1, no scaling)
# ============================================================================

resource "google_compute_autoscaler" "embedder_service" {
  name   = "${var.service_name}-autoscaler"
  zone   = var.zone
  target = google_compute_instance_group_manager.embedder_service.id

  autoscaling_policy {
    min_replicas    = 1
    max_replicas    = 1
    cooldown_period = 60

    cpu_utilization {
      target = 0.8
    }
  }
}

# ============================================================================
# Internal Load Balancer (Optional but Recommended)
# ============================================================================

# Backend service
resource "google_compute_region_backend_service" "embedder_service" {
  count = var.enable_load_balancer ? 1 : 0

  name                  = "${var.service_name}-backend"
  region                = var.region
  protocol              = "HTTP"
  load_balancing_scheme = "INTERNAL"
  timeout_sec           = 300
  health_checks         = [google_compute_health_check.embedder_service.id]

  backend {
    group           = google_compute_instance_group_manager.embedder_service.instance_group
    balancing_mode  = "UTILIZATION"
    capacity_scaler = 1.0
  }
}

# Reserved internal IP
resource "google_compute_address" "embedder_service_internal" {
  count = var.enable_load_balancer ? 1 : 0

  name         = "${var.service_name}-internal-ip"
  address_type = "INTERNAL"
  region       = var.region
  subnetwork   = data.google_compute_subnetwork.default.id
  purpose      = "SHARED_LOADBALANCER_VIP"
}

# Forwarding rule (internal load balancer frontend)
resource "google_compute_forwarding_rule" "embedder_service" {
  count = var.enable_load_balancer ? 1 : 0

  name                  = "${var.service_name}-forwarding-rule"
  region                = var.region
  load_balancing_scheme = "INTERNAL"
  backend_service       = google_compute_region_backend_service.embedder_service[0].id
  ip_address            = google_compute_address.embedder_service_internal[0].address
  ip_protocol           = "TCP"
  ports                 = [var.service_port]
  network               = data.google_compute_network.default.id
  subnetwork            = data.google_compute_subnetwork.default.id
  allow_global_access   = false
}

# ============================================================================
# Cloud DNS Private Zone (Optional)
# ============================================================================

resource "google_dns_managed_zone" "embedder_service" {
  count = var.enable_dns ? 1 : 0

  name        = "${var.service_name}-zone"
  dns_name    = "embedder.internal."
  description = "Private DNS zone for embedder service"
  visibility  = "private"

  private_visibility_config {
    networks {
      network_url = data.google_compute_network.default.id
    }
  }

  depends_on = [google_project_service.dns]
}

# Data source to get instances from MIG (when LB is disabled)
data "google_compute_instance_group" "embedder_service" {
  count = var.enable_dns && !var.enable_load_balancer ? 1 : 0

  name = google_compute_instance_group_manager.embedder_service.name
  zone = var.zone

  depends_on = [
    google_compute_instance_group_manager.embedder_service,
    google_compute_autoscaler.embedder_service
  ]
}

# Local value to safely get first instance or empty string
locals {
  instance_self_link = var.enable_dns && !var.enable_load_balancer && length(data.google_compute_instance_group.embedder_service) > 0 && length(data.google_compute_instance_group.embedder_service[0].instances) > 0 ? tolist(data.google_compute_instance_group.embedder_service[0].instances)[0] : ""
  instance_name      = local.instance_self_link != "" ? element(split("/", local.instance_self_link), 10) : ""
}

# Data source to get the actual instance details
data "google_compute_instance" "embedder_service" {
  count = local.instance_name != "" ? 1 : 0

  name = local.instance_name
  zone = var.zone

  depends_on = [data.google_compute_instance_group.embedder_service]
}

resource "google_dns_record_set" "embedder_service" {
  count = var.enable_dns && (var.enable_load_balancer || local.instance_name != "") ? 1 : 0

  name         = "embedder.internal."
  type         = "A"
  ttl          = 300
  managed_zone = google_dns_managed_zone.embedder_service[0].name

  rrdatas = [
    var.enable_load_balancer ? google_compute_address.embedder_service_internal[0].address : data.google_compute_instance.embedder_service[0].network_interface[0].network_ip
  ]
}
