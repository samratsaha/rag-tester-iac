# Embedder Service - Terraform Deployment

Deploy embedder service to GCE spot instance with MIG (n=1).

## Quick Start

```bash
# 1. Build and push Docker image
cd ..
docker build -t gcr.io/YOUR-PROJECT/embedder-service:latest -f Dockerfile .
docker push gcr.io/YOUR-PROJECT/embedder-service:latest

# 2. Configure Terraform
cd terraform
cp terraform.tfvars.example terraform.tfvars
# Edit terraform.tfvars with your values

# 3. Deploy
terraform init
terraform plan
terraform apply

# 4. Get service URL
terraform output service_url
# Returns: http://embedder.internal:8020
```

## What Gets Created

- **GCE Spot Instance**: n1-standard-2 (2 vCPU, 7.5GB RAM), ~$14/month
- **MIG**: Managed instance group with n=1 (auto-restart on failure)
- **Health Check**: HTTP check on /api/health every 30s
- **Internal Load Balancer**: Stable internal IP for service-to-service calls
- **Cloud DNS**: embedder.internal DNS name (optional)
- **Firewall Rules**: Internal-only access
- **Service Account**: Minimal permissions (logging + monitoring)

## Cost Estimate

~$15/month total:
- Compute: $14.60/month (spot pricing, 24/7)
- Disk: $0.80/month (20GB standard)
- Egress: Negligible (internal only)

## Usage from Main Service

```python
# In services/src/config.py or similar
EMBEDDER_SERVICE_URL = "http://embedder.internal:8020"

# Call embedder service
import httpx

async def get_embedding(text: str) -> List[float]:
    async with httpx.AsyncClient() as client:
        resp = await client.post(
            f"{EMBEDDER_SERVICE_URL}/api/textEmbedding",
            json={"texts": [text], "model": "bge-base"}
        )
        resp.raise_for_status()
        return resp.json()["embeddings"][0]
```

## Troubleshooting

```bash
# Check MIG status
terraform output instance_group_name
gcloud compute instance-groups managed describe <name> --zone=us-central1-a

# SSH to instance
gcloud compute ssh <instance-name> --zone=us-central1-a --tunnel-through-iap

# View logs
gcloud logging read "resource.type=gce_instance" --limit=50

# Restart instance
terraform taint google_compute_instance_group_manager.embedder_service
terraform apply
```

## Cleanup

```bash
terraform destroy
```
