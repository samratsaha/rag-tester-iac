# RAG Tester Infrastructure as Code

Centralized infrastructure repository for all RAG Tester services.

## Structure

```
rag-tester-iac/
├── embedder-service/       # Embedder service infrastructure
│   ├── terraform/          # Terraform configuration
│   └── .github/workflows/  # CI/CD workflows
├── shared/                 # Shared Terraform modules
│   └── modules/
└── README.md
```

## Services

### Embedder Service
- **Branch:** `embedder-service`
- **Infrastructure:** GCE Spot VM + MIG (n=1)
- **Deployment:** GitHub Actions → GCR → manual deploy
- **Docs:** [embedder-service/README.md](embedder-service/README.md)

## Branch Strategy

Each service gets its own branch for isolated development:
- `main` - stable, production-ready infrastructure
- `embedder-service` - embedder service infrastructure changes
- `llm-service` - (future) LLM service infrastructure
- etc.

## Getting Started

1. Clone this repo
2. Check out service branch: `git checkout embedder-service`
3. Navigate to service: `cd embedder-service/terraform`
4. Configure: `cp terraform.tfvars.example terraform.tfvars`
5. Deploy: `terraform init && terraform plan`

## Security

- **No secrets in repo** - uses Workload Identity Federation
- **Terraform state** - stored in GCS bucket (configured per service)
- **Service accounts** - managed via Terraform

## Contributing

1. Create feature branch from service branch
2. Make infrastructure changes
3. Test with `terraform plan`
4. PR back to service branch
5. Merge service branch to `main` for production
