# 2. Build and deploy — phases

Rule: do not start a phase until the previous **GO check** passes.

## Phase 0 — Laptop (free)
```bash
python3 -m venv .venv && source .venv/bin/activate
pip install -r services/payment-api/requirements.txt -r services/fraud-api/requirements.txt pytest boto3
python ml/train.py --out model      # train + quality gate
pytest -q tests
docker compose up --build -d
./scripts/smoke.sh http://localhost:8000
curl -s -XPOST localhost:8000/payments -H 'content-type: application/json' -d '{"amount":90000,"hour":2,"txn_count_1h":9,"new_device":1,"foreign":1}'
docker compose down
```
**GO:** tests pass; normal payment APPROVED, risky one DECLINED.

## Phase 1 — Kubernetes on your laptop with kind (free)
```bash
kind create cluster --name sp
docker build -f services/payment-api/Dockerfile -t payment-api:local .
docker build -f services/fraud-api/Dockerfile  -t fraud-api:local .
kind load docker-image payment-api:local fraud-api:local --name sp
kubectl apply -k deploy/overlays/local
kubectl -n sentinelpay get pods
kubectl -n sentinelpay port-forward svc/payment-api 8000:8000
```
Local mode uses SQLite inside each pod, so pods do not share data. kind may not enforce every NetworkPolicy,
and HPA needs metrics-server. **GO:** 4 pods Running. Clean up: `kind delete cluster --name sp`.

## Phase 2 — AWS persistent resources (cents)
```bash
cd terraform/aws-bootstrap
export TF_VAR_email=you@example.com
export TF_VAR_github_owner_id=<from github-ids.sh> TF_VAR_github_repo_id=<from github-ids.sh>
terraform init && terraform plan && terraform apply
# If it says the OIDC provider already exists: export TF_VAR_create_github_oidc_provider=false
```
GitHub → repo → *Settings* → *Secrets and variables* → *Actions* → *Variables* → *New repository variable*:
`AWS_ROLE_ARN` = output `ci_role_arn`, `MODEL_BUCKET` = output `bucket`.
Then *Actions* → *ci* → *Run workflow*. **GO:** green run; ECR has two images with a new tag.
`git pull` afterwards: CI committed the tag.

The subject in the trust policy uses the new ID-based format. If your repo was created before 15 July 2026,
change `local.subject` to `repo:owner/repo:ref:refs/heads/main`.

## Phase 3 — EKS lab session (billing starts)
```bash
export TF_VAR_email=you@example.com TF_VAR_my_ip_cidr="$(curl -s https://checkip.amazonaws.com)/32"
cd terraform/aws && terraform init && terraform apply     # about 15-20 minutes
cd ../..
TAG=$(grep -m1 newTag deploy/overlays/eks/kustomization.yaml | awk '{print $2}')
./scripts/deploy.sh eks $TAG
kubectl --context eks get nodes -o wide
```
Confirm the SNS email. Wait 2-3 minutes for the load balancer, then:
```bash
LB=$(kubectl --context eks -n sentinelpay get svc payment-api -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')
./scripts/smoke.sh http://$LB:8000
```
The endpoint is plain HTTP with no login. Use synthetic data only and destroy after the session.
**GO:** `/readyz` shows `"cloud":"aws"` and a payment is APPROVED.

## Phase 4 — Monitoring, autoscaling, GitOps
```bash
export GRAFANA_PASSWORD='choose-a-strong-one'
./scripts/addons.sh eks
git add deploy && git commit -m "deploy eks" && git push      # Git must match the cluster first
kubectl --context eks apply -f deploy/argocd/app-eks.yaml
kubectl --context eks -n monitoring port-forward svc/kps-grafana 3000:80
kubectl --context eks -n monitoring port-forward svc/kps-kube-prometheus-stack-prometheus 9090
kubectl --context eks -n argocd port-forward svc/argocd-server 8080:443
kubectl --context eks -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d
```
**GO:** Grafana dashboard *SentinelPay* shows traffic; Prometheus *Status → Targets* is UP; Argo shows Synced.

## Phase 5 — Load, AIOps, break-it labs
```bash
k6 run -e URL=http://$LB:8000 load/load.js
python aiops/detector.py --prom http://localhost:9090        # second terminal
kubectl --context eks -n sentinelpay get hpa -w              # third terminal
```
Then docs/06-break-it-labs.md. **GO:** you saw HPA scale out and the detector report an incident.

## Phase 6 — Azure and DR (inside your 30-day window)
```bash
export ARM_SUBSCRIPTION_ID=<id> TF_VAR_github_owner_id=<id> TF_VAR_github_repo_id=<id>
terraform -chdir=terraform/azure-bootstrap init && terraform -chdir=terraform/azure-bootstrap apply
```
Add GitHub variables: `AZURE_CLIENT_ID` (output ci_client_id), `AZURE_TENANT_ID` (tenant_id),
`AZURE_SUBSCRIPTION_ID`, `ACR_NAME` (acr_name). Run the *ci* workflow again, then `git pull`.
```bash
export TF_VAR_acr_id=$(terraform -chdir=terraform/azure-bootstrap output -raw acr_id)
export TF_VAR_my_ip_cidr="$(curl -s https://checkip.amazonaws.com)/32"
terraform -chdir=terraform/azure init && terraform -chdir=terraform/azure apply
TAG=$(grep -m1 newTag deploy/overlays/aks/kustomization.yaml | awk '{print $2}')
./scripts/deploy.sh aks $TAG
export GRAFANA_PASSWORD=...; ./scripts/addons.sh aks
./scripts/backup-db.sh            # EKS must be up: dump to S3 and Azure Blob
./scripts/failover-to-azure.sh    # restore into Azure and time it
```
Argo CD on AKS: push, then `kubectl --context aks apply -f deploy/argocd/app-aks.yaml`.
**GO:** `/readyz` shows `"cloud":"azure"`; write down RTO and RPO.

## Phase 7 — Teardown (every session)
```bash
export TF_VAR_email=you@example.com
./scripts/destroy.sh aws
./scripts/destroy.sh azure
```
Before March: take screenshots, then `terraform destroy` in both bootstrap folders too.
Next day check *Billing → Bills* and Azure *Cost analysis* for leftovers.

## Common first-run errors
| Error | Cause and fix |
|---|---|
| `InvalidParameterCombination ... free tier` | Instance type not allowed on Free plan; keep m7i-flex.large / db.t4g.micro |
| kubectl times out | Your public IP changed: re-export TF_VAR_my_ip_cidr and apply |
| `ImagePullBackOff` | Tag in overlay is not in the registry: check ECR/ACR, rerun CI |
| `QuotaExceeded` on AKS | Free trial 4 vCPU: delete other VMs or try another size/region |
| Postgres `LocationIsOfferRestricted` | `export TF_VAR_db_location=southindia` or another region |
| RDS engine/version error | `aws rds describe-db-engine-versions --engine postgres` and change engine_version |
| VPC will not delete | A load balancer or its security group remains: delete it in EC2 console, rerun |
| `/readyz` 503 | DB secret or firewall: `kubectl -n sentinelpay describe pod` and logs |
