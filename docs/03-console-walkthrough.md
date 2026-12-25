# 3. Doing it by hand in the portals (to understand what Terraform creates)

Do this **once** for learning, delete it, then use Terraform. Do not mix both for the same resource.
Menu names change now and then. Region: **ap-south-1** / **Central India**.

## AWS
| Order | Click path | Choose | Why |
|---|---|---|---|
| Budget | Billing → Budgets → Create → Customize → Cost | $30 monthly, untick Credits, alert 50/80/100% | See spend even while credits pay |
| VPC | VPC → Create VPC → **VPC and more** | 10.20.0.0/16, 2 AZs, 2 public, 2 private, NAT in 1 AZ, S3 gateway endpoint | Creates IGW and route tables too; 2 AZs survive one failure |
| Subnet tags | VPC → Subnets → Tags | public `kubernetes.io/role/elb=1`, private `.../internal-elb=1` | EKS finds where to put load balancers |
| NACL | VPC → Network ACLs → Create | DB subnets: in 5432 from VPC, out 1024-65535 | Stateless second wall; you must allow return traffic |
| Security group | EC2 → Security Groups → Create | DB: 5432 **from the node SG**, not an IP | Stateful; follows nodes as they change |
| EKS | EKS → Create cluster → Custom configuration | v1.36, Auto Mode **off**, private+public endpoint limited to your IP, logs api/audit/authenticator, add-ons CoreDNS, kube-proxy, VPC CNI, Pod Identity, Metrics Server | Managed control plane; Auto Mode hides what you want to learn |
| Cluster role | (same wizard) *Create recommended role* | AmazonEKSClusterPolicy | Lets EKS manage AWS resources |
| Node group | Cluster → Compute → Add node group | AL2023, m7i-flex.large, min 2 desired 2 max 3, private subnets; node role: WorkerNode, CNI, ECR ReadOnly policies | Workers that run your pods |
| RDS | RDS → Create database → Standard → PostgreSQL | db.t4g.micro, 20 GB gp3, *Manage credentials in Secrets Manager*, public access **No**, DB SG, database `payments` | Managed backups and patching |
| ECR | ECR → Create repository | `sentinelpay/payment-api`, `.../fraud-api`, tags **immutable**, scan on push | A tag can never silently change |
| S3 | S3 → Create bucket | Block all public access, versioning on | Model versions and DB backups |
| SNS | SNS → Topics → Standard → Create subscription (email) | confirm the mail | Where alarms go |
| Alarm | CloudWatch → Alarms → RDS → CPUUtilization | > 80% for 2x5 min → SNS | Cloud-level alert, works even if the cluster is down |
| CI role | IAM → Identity providers → OpenID Connect | URL token.actions.githubusercontent.com, audience sts.amazonaws.com; then a role limited to your repo's subject | No long-lived keys in GitHub |

Delete order: Kubernetes LoadBalancer service → node group → cluster → RDS → NAT → Elastic IP → VPC.

## Azure
| Order | Click path | Choose | Why |
|---|---|---|---|
| Resource group | Resource groups → Create | `sentinelpay-lab` | A folder; deleting it deletes everything inside |
| VNet | Virtual networks → Create | 10.30.0.0/16, subnet `aks` /22 | Azure's VPC |
| ACR | Container registries → Create | Basic | Azure's ECR |
| AKS | Kubernetes services → Create → Kubernetes cluster | **Free** tier, v1.36, 2 nodes Standard_B2s_v2; Networking: Azure CNI Overlay with Cilium; attach ACR; authorised IP ranges | Free control plane, you pay nodes |
| PostgreSQL | Azure Database for PostgreSQL flexible servers → Create | Burstable B1ms, v17, allow Azure services (lab only) | Azure's RDS |
| Storage | Storage accounts → Create → then Containers | LRS, no anonymous access, `db-backups` | Second-cloud copy of backups |
| Identity | Managed Identities → Create → Federated credentials → GitHub Actions | repo, branch main; role AcrPush on the registry | Same idea as AWS OIDC |

| AWS | Azure | Meaning |
|---|---|---|
| IAM role | Managed identity + RBAC | Permissions without passwords |
| VPC / SG | VNet / NSG | Private network / firewall |
| EKS / ECR | AKS / ACR | Kubernetes / image registry |
| RDS / S3 | Flexible Server / Blob | Database / object storage |
| CloudWatch | Azure Monitor | Cloud metrics and logs |
