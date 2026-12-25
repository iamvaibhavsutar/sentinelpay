# 4. What, why, where, when

Story: you pay ₹90,000 at 2 a.m. from a new phone. The bank must answer in under a second: approve, decline or hold.

**One request:** client → cloud load balancer → Service → a payment-api pod → checks the Idempotency-Key →
calls fraud-api → model returns a score → saves to PostgreSQL → replies. Prometheus reads `/metrics` every 15 s.

| Thing | In simple words | Where / when used here | Real-life example |
|---|---|---|---|
| VPC, subnets | Your private network, split into rooms | Public: load balancer, NAT. Private: nodes. DB subnets: database | Bank lobby, staff area, vault |
| IGW / NAT | Main door / exit-only door | NAT lets private nodes pull images, nobody can dial in | Staff can call out; outsiders cannot call their desks |
| SG vs NACL | Guard at each desk (stateful) vs gate at the floor (stateless) | SG: who reaches RDS. NACL: DB subnets | Two checks, so one mistake is not fatal |
| IAM, OIDC | Who may do what, with temporary passes | CI, autoscaler | Visitor badge that expires, not a copied key |
| Docker | App plus everything it needs in one box | Both services | Same tiffin box everywhere |
| Kubernetes (EKS/AKS) | Keeps the wanted number of boxes running | Whole app | Shift manager replacing a sick worker |
| Readiness / liveness | "Can you take work?" / "Are you alive?" | /readyz checks DB; /healthz does not | Never restart everyone just because the DB is down |
| HPA | More pods when CPU is high | 2 to 6 | Open more counters at rush hour |
| Cluster Autoscaler | More nodes when pods cannot fit | EKS, 2 to 3 | Rent another floor |
| PDB, spread | Keep at least one up; do not sit together | Upgrades, node failure | Two cashiers never take lunch together |
| Network policy | Firewall between pods | Only payment-api calls fraud-api | Only tellers enter the back office |
| RDS / Flexible Server | Database run by the cloud | Payments | Locker maintained by the bank |
| Idempotency key | Same request twice = one payment | Retries after timeouts | You are not charged twice for double-tapping Pay |
| Graceful degradation | Fail softly | Model down → REVIEW, not error | Card machine offline → write it down, check later |
| Terraform | Infrastructure as a recipe file | Everything | Build and destroy the same kitchen daily |
| GitHub Actions | Robot that tests and ships | On every push | Factory quality line |
| Argo CD (GitOps) | Cluster follows Git | Deploy and rollback by commit | The master timetable on the wall wins |
| Prometheus / Grafana | Meter reader / dashboard | Metrics and alerts | Car engine sensors and dashboard |
| SLI / SLO / error budget | Measurement / target / allowed failure | 99.5% success = 3.6 h of bad time per 30 days | A monthly allowance you can spend on risky releases |

**Jenkins:** you already use it at work, so this project uses GitHub Actions (free, no server). The stages map
one to one; a Jenkinsfile version is a good extension.

**CloudWatch vs Prometheus:** CloudWatch watches AWS resources (RDS CPU); Prometheus watches your app and pods.
