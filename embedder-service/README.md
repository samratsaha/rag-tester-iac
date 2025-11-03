# Embedder Service Infrastructure

Infrastructure as Code for the Embedder Service deployment on Google Cloud Platform.

## Architecture

- **Compute:** Single GCE Spot VM (n1-standard-2)
- **Orchestration:** Managed Instance Group (n=1) with auto-healing
- **Networking:** Internal-only (no external IP), Private Google Access enabled
- **DNS:** Private Cloud DNS (`embedder.internal`)
- **Cost:** ~$15/month

## Prerequisites

1. **GCP Project:** rag-tester-471313
2. **Terraform:** >= 1.5
3. **gcloud CLI:** Authenticated
4. **GitHub repo:** Set up with Workload Identity

## Initial Setup

### 1. Configure Terraform

```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars
# Edit terraform.tfvars with your GitHub repo name
```

### 2. Initialize Terraform

```bash
terraform init
terraform plan
terraform apply
```

### 3. Configure GitHub Secrets

After Terraform creates the Workload Identity resources, add these secrets to your GitHub repo:

```bash
# Get the values from Terraform outputs
terraform output github_workload_identity_provider
terraform output github_service_account_email
```

Add to GitHub repo settings → Secrets:
- `GCP_WORKLOAD_IDENTITY_PROVIDER`: <value from output>
- `GCP_SERVICE_ACCOUNT_EMAIL`: <value from output>

## Deployment Workflow

### Automatic Image Builds

Push to `embedder-service` or `main` branch triggers:
1. Checkout application code from main repo
2. Build multi-arch Docker image (AMD64 + ARM64)
3. Push to GCR as `latest` and `<commit-sha>`

### Manual Deployment to GCE

After image is built, deploy to production:

```bash
gcloud compute instance-groups managed recreate-instances embedder-service-mig \
  --zone=us-central1-a \
  --instances=$(gcloud compute instance-groups managed list-instances \
    embedder-service-mig --zone=us-central1-a --format='value(name)') \
  --project=rag-tester-471313
```

## Connectivity

### From Cloud Run (same project/region)
```
http://embedder.internal:8020
```

### From Local Development (via IAP tunnel)
```bash
gcloud compute start-iap-tunnel \
  $(gcloud compute instance-groups managed list-instances embedder-service-mig \
    --zone=us-central1-a --format='value(name)') \
  8020 --local-host-port=localhost:8020 \
  --zone=us-central1-a

# Then connect to:
curl http://localhost:8020/api/health
```

## Cost Optimization (Optional)

Enable instance scheduling to stop/start on a schedule:

```hcl
# In terraform.tfvars
enable_instance_schedule = true
instance_start_schedule  = "0 6 * * *"   # 6 AM UTC
instance_stop_schedule   = "0 22 * * *"  # 10 PM UTC
```

## Terraform Resources

- Service Account (embedder-service-sa)
- Service Account (github-actions-ci)
- Workload Identity Pool + Provider
- Health Check
- Firewall Rules (internal + IAP)
- Instance Template (Spot VM)
- Managed Instance Group
- Autoscaler (locked to n=1)
- Private DNS Zone + Record
- Subnet (Private Google Access enabled)

## Troubleshooting

### Instance won't start container

Check logs:
```bash
gcloud compute instances get-serial-port-output <instance-name> \
  --zone=us-central1-a | grep -i "error\|container"
```

### Can't reach service from Cloud Run

Verify:
1. Private DNS: `nslookup embedder.internal` from Cloud Run
2. Firewall: Check source CIDR allows Cloud Run subnet
3. Health check: Instance must be healthy

### Image architecture mismatch

Ensure GitHub Actions builds for `linux/amd64` platform.

## State Management

Terraform state is stored locally. **TODO:** Move to GCS backend:

```hcl
terraform {
  backend "gcs" {
    bucket = "rag-tester-terraform-state"
    prefix = "embedder-service"
  }
}
```
