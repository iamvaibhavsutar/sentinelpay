# 7. System design and SRE

## Requirements
Functional: take a payment, score it, store it, never double-charge.
Targets (SLOs): 99.5% non-5xx; p95 under 300 ms; DR RTO 60 min (with standby prepared); RPO = backup interval.

## Capacity (example to practise)
1 million payments/day ÷ 86,400 ≈ 12/s average; assume 10x peak ≈ 120/s. Row about 200 bytes → 0.2 GB/day.
Load-test to find **your** real per-pod limit; do not quote numbers you did not measure.

## High availability by layer
| Layer | Here | Production next step |
|---|---|---|
| Pods | 2+, spread, PDB | PodDisruptionBudget by %, priority classes |
| Nodes | 2 across 2 AZs | 3 AZs, Karpenter |
| Network | 1 NAT (single point of failure for outbound) | NAT per AZ |
| Database | Single AZ (drill: Multi-AZ) | Multi-AZ + read replica + PITR |
| Cloud | Azure warm/cold DR by backup | Replication, global DNS failover |

## Scaling order
Tune requests → HPA → nodes → DB connection pool (RDS Proxy/PgBouncer) → read replica → cache (Redis) →
queue (SQS/Service Bus) for non-urgent work → partition data.
Weak point today: a new DB connection per request. Fix this first after load testing.

## Trade-offs to explain
- **Active-passive, not active-active:** two writable databases across clouds need conflict handling.
- **Synchronous fraud call with 800 ms timeout:** decision is needed now; queue would be better for notifications.
- **Model in image:** simple and reproducible; large models would be loaded from a registry.
- **Kustomize, not Helm, for own app:** small differences between clouds. Helm for third-party tools.
- **Multi-cloud costs** more work. Good reasons: regulation, outage tolerance. Otherwise multi-AZ/region is simpler.

## DR runbook
Declare incident → freeze deploys → check AWS Health → apply Azure stack → deploy → restore → smoke → switch DNS
→ announce. Fail back: back up Azure data first, restore to AWS, or those payments are lost.
`failover-to-azure.sh` assumes Azure is already built; add the build time to your RTO if it is not.

With your own domain: a DNS provider with health checks (e.g. Route 53 failover records) can switch automatically.

## Toil and error budget policy
Budget left → release freely. Budget spent → only reliability work. Automate anything you did by hand twice.

## Security: done vs missing
Done: no static CI keys, private DB, secret in Secrets Manager (AWS), non-root read-only containers,
network policies, image scan, restricted API endpoint.
Missing: TLS and authentication, WAF, External Secrets/Key Vault, private endpoint for Azure Postgres,
remote Terraform state with locking (state holds the Azure DB password: never commit it), image signing.
