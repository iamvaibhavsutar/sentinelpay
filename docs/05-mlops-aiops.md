# 5. MLOps and AIOps from zero

- **ML model:** a program that learned a rule from examples instead of you writing `if` statements.
- **MLOps:** DevOps for models — *use operations to run ML*.
- **AIOps:** *use smart analysis to run operations*.

## MLOps: the loop in this project
| Step | Meaning | File | Why / when |
|---|---|---|---|
| Data | Examples with the right answer (fraud or not) | `ml/train.py` `make_data` | Synthetic: no real customer data |
| Features | The clues: amount, hour, payments in 1 h, new device, foreign | `FEATURES` | Model only sees these |
| Train | Learn on 75% of rows (Random Forest = many decision trees voting) | train | Rest is kept for an honest exam |
| Evaluate | AUC: ranks fraud above normal. Recall: share of fraud caught. Precision: share of alarms that are real | metrics | Fraud is rare, so plain "accuracy" lies |
| Quality gate | Build fails if scores are low | `GATE` | A bad model never ships |
| Version | version + data hash + metrics; files in S3 | `metadata.json` | Answer "which model declined me?" |
| Package | Model inside the image | fraud-api Dockerfile | Rollback model = rollback image |
| Serve | HTTP API | `/score` | Real-time decision |
| Monitor | Score histogram and **drift (PSI)** | `fraud_amount_psi` | World changes; PSI > 0.25 means inputs look very different |
| Retrain | Run CI again | *Actions → ci → Run* | After confirmed drift, with new data |

**Production example:** during a festival sale everyone pays bigger amounts. Drift rises. The model may
start declining good customers although no pod is broken and no error appears. Only model monitoring shows it.

**Try it:** `k6 run -e URL=http://$LB:8000 -e DRIFT=1 load/load.js` → watch the drift panel and alert.
Each pod measures its own last 500 requests.

**Honest limits** (say these in interviews): synthetic data; retraining on the same generator does not
"learn" the drift; only one feature is watched; the gate has absolute thresholds, not champion-vs-challenger.
Improve with: MLflow registry, compare against the live model, delayed fraud labels, canary of models.

## AIOps: `aiops/detector.py`
1. **Collect** 60 minutes of 5 signals from Prometheus.
2. **Detect:** *median/MAD z-score* asks "how far from usual is now?", plus a minimum floor to avoid noise.
3. **Correlate:** several symptoms become one incident (fraud down → fallbacks, not ten alerts).
4. **Explain:** probable cause and the next command (simple rules).
5. **Summarise (optional):** a Bedrock LLM writes a short summary. Set `BEDROCK_MODEL_ID` to a model ID
   shown in your Bedrock console (needs `pip install boto3` and `bedrock:InvokeModel`). Tokens cost credit.
6. **Act (optional, `--act`):** one rollback per 15 minutes, only after repeated errors and no restarts.

Guardrails matter: the LLM only explains, never runs commands. With Argo CD auto-sync, `rollout undo` is
reverted to Git, so in real GitOps the fix is `git revert`. Use `--act` only while auto-sync is paused.

Fixed alert rules answer "is it above 5%?". Anomaly detection answers "is it strange for this system?".
Use both; never replace your alerts with AI.
