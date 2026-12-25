# SentinelPay — multi-cloud payment risk platform (AWS EKS + Azure AKS) with MLOps and AIOps

Every payment is scored for fraud by an ML model. The platform runs on AWS (primary) and Azure (DR),
is delivered by CI/CD + GitOps, watched by Prometheus/Grafana, and has an AIOps agent that detects
incidents. All data is synthetic. It is a learning project, not a real payment system.

```mermaid
flowchart LR
  U[Client] --> LB[AWS NLB]
  subgraph AWS ap-south-1 - primary
    LB --> P[payment-api x2-6] --> F[fraud-api x2-4 + model]
    P --> DB[(RDS PostgreSQL)]
    PR[Prometheus + Grafana]
    PR -. scrapes .-> P & F
  end
  subgraph Azure centralindia - DR
    AP[payment-api] --> AF[fraud-api]
    AP --> ADB[(PostgreSQL Flexible)]
  end
  GH[GitHub Actions: test, train, gate, scan] --> ECR & ACR
  ARGO[Argo CD] --> P
  ARGO --> AP
  DB -- pg_dump --> S3[(S3)] & BLOB[(Azure Blob)]
  BLOB -. restore .-> ADB
  AI[AIOps detector] -. queries .-> PR
```

## Read and do in this order
| # | File | What you get |
|---|---|---|
| 1 | docs/01-accounts-setup.md | Credits plan, tools, AWS, Azure and GitHub setup |
| 2 | docs/02-build-and-deploy.md | Phases 0-7 with commands and checks |
| 3 | docs/03-console-walkthrough.md | The same resources by hand in both portals, with why |
| 4 | docs/04-concepts.md | What, why, where, when — in simple words |
| 5 | docs/05-mlops-aiops.md | MLOps and AIOps from zero |
| 6 | docs/06-break-it-labs.md | Break it, find it, fix it |
| 7 | docs/07-system-design-sre.md | HA, scaling, SLOs, DR, security, trade-offs |
| 8 | docs/08-cv-interview.md | CV lines, interview answers, next steps |

## What was checked, and what was not
Checked: 4 unit tests; a local end-to-end run of both APIs; `kubeconform` on all three overlays;
`validate` of all four Terraform stacks (OpenTofu 1.10). **Not** checked: applying to real AWS/Azure,
Docker builds, Helm installs, the CI run and the chaos/DR scripts. Expect to fix small things there.
