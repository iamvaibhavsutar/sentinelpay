# 6. Break it, find it, fix it

Keep k6 running. Usage: `./chaos/chaos.sh eks <lab> break` then `... fix`.
`break` pauses Argo auto-sync. Re-enable afterwards: `kubectl --context eks apply -f deploy/argocd/app-eks.yaml`.
Use `K="kubectl --context eks -n sentinelpay"`.

Method every time: **symptom → scope → what changed → logs/events → fix → prevent**.

| Lab | What you will see | How to find it | Root cause and prevention |
|---|---|---|---|
| pod-kill | Little or no errors | `$K get pods -w` | Self-healing; 2+ replicas |
| errors | Error ratio ~30%, FastBurn alert (after about 15 min) | Grafana; `$K get deploy payment-api -o yaml`; rollout history | Bad release. Readiness cannot see it: use canary + auto rollback |
| latency | p95 above 0.6 s, latency alert | p95 panel; pods and DB healthy → config change | Add latency to release checks |
| fraud-down | Payments become REVIEW, not errors | fallback panel; `$K get endpoints fraud-api` | Degradation works; alert on fallback |
| oom | New fraud pods restart, old ones keep serving | `$K describe pod` → OOMKilled; `$K logs <pod> --previous` | Limit too low; size from real usage |
| bad-image | Rollout stuck, ImagePullBackOff, users fine | `$K get events --sort-by=.lastTimestamp` | maxUnavailable 0 protected you |
| db-block | All payment pods turn NotReady; requests fail | readyz 503 in `$K describe pod`; `$K get netpol` | Needs network policy enforcement. Check netpol/SG/NACL in that order |
| drain | Pods move to the other node | `$K get pods -o wide -w` | PDB keeps one up. With little spare capacity some stay Pending |

## Two more, by hand
**HPA and node scaling:** raise k6 targets to 200. `$K get hpa -w`, `kubectl get nodes -w`,
`kubectl -n kube-system logs -l app.kubernetes.io/name=aws-cluster-autoscaler`.
If pods are Pending: `$K describe pod` → *Insufficient cpu*. CPU-based HPA may not move for I/O-bound load.

**Database failover (about an extra RDS instance per hour):** set `multi_az = true`, apply, wait until
available, then `aws rds reboot-db-instance --db-instance-identifier sentinelpay --force-failover`.
Measure how long `/readyz` fails. Set it back to false.

**Cloud outage:** docs/02 Phase 6. Simulate by `$K scale deploy/payment-api --replicas=0`
(pause Argo first) after a backup, run the failover, and record RTO and how much data was lost (RPO).

## Postmortem template (copy per incident)
Title · Date · Impact (users, minutes, error budget spent) · Timeline · Detection (who/what noticed) ·
Root cause (5 whys) · What went well / badly · Actions (owner, date). Blameless: fix systems, not people.
