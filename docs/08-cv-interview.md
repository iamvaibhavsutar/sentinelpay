# 8. CV, interview and what you did not ask for

Call it a **personal project**. Claim a line only after you have run it. Replace <…> with measured values.

## CV
**SentinelPay — Multi-cloud payment risk platform (personal project)** · AWS EKS, Azure AKS, Terraform,
GitHub Actions, Argo CD, Prometheus, Grafana, Python
- Provisioned EKS and AKS with Terraform; GitOps delivery with keyless (OIDC) CI, image scanning and a model quality gate.
- Built an MLOps flow for a fraud model: training, versioning, serving and drift monitoring (PSI).
- Wrote a Python AIOps detector that correlates Prometheus signals and suggests probable cause.
- Defined SLOs with burn-rate alerts, ran <N> failure drills, and failed over AWS → Azure in <X> minutes.

## Interview
**30 seconds:** "I built a payment fraud-scoring platform on EKS with Azure as DR. A push trains and checks the
model, builds and scans images, and Argo CD deploys. I monitor SLOs and model drift, and I broke it on purpose
to practise incidents."
**2 minutes:** add the request flow, why active-passive, one incident story (symptom → cause → prevention),
one trade-off and one thing you would change.

| Question | Short answer |
|---|---|
| MLOps vs DevOps? | Models also depend on data, so you version data, gate on metrics and watch drift |
| Code is fine but results are bad? | Check drift and input pipeline, not only pods |
| Why not restart on failed DB check? | Liveness restarts would cause a restart storm; readiness only removes traffic |
| What if the model service is down? | 800 ms timeout, mark REVIEW, alert. Money risk is a business choice |
| Two retries at once? | Unique constraint on the key; both get the same record |
| Why OIDC? | Short-lived tokens scoped to one repo and branch |
| What would you fix first? | TLS/auth, connection pooling, remote state, External Secrets |
| Did you use this at work? | "No, this is personal. At work I do <your real Lyra tasks>." |

## Suggestions (things you did not mention)
1. **Cost evidence:** screenshot Cost Explorer; FinOps talk impresses.
2. **Record a 3-minute demo** and save screenshots before the accounts close.
3. **ADRs:** half a page per big decision.
4. **Later, one at a time:** HTTPS with a domain, Loki logs, OpenTelemetry tracing, Argo Rollouts canary,
   Kyverno policies, External Secrets, Karpenter, MLflow, Terraform plan in pull requests.
5. **Ingress-NGINX is retired** — if you add ingress, learn Gateway API.
6. **Certification:** CKA would back up this project.

## 6-week plan
W1 phases 0-1 (and earn the AWS activity credits) · W2 phase 2 · W3 phases 3-4 · W4 phase 5 ·
W5 (mid-January onwards, one 30-day window) Azure + DR · W6 evidence, CV, destroy.
