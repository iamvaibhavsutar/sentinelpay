"""AIOps: watch Prometheus, detect anomalies, correlate them, explain, optionally fix.

  python aiops/detector.py --prom http://localhost:9090            # watch and report
  python aiops/detector.py --act                                   # also roll back (guarded)
Optional LLM summary: export BEDROCK_MODEL_ID=<model id enabled in your account>
"""
import argparse, json, os, statistics, subprocess, time, urllib.parse, urllib.request

QUERIES = {
    "error_ratio": 'sum(rate(http_requests_total{service="payment-api",status=~"5.."}[2m])) / clamp_min(sum(rate(http_requests_total{service="payment-api"}[2m])),0.001)',
    "p95_latency": 'histogram_quantile(0.95, sum(rate(http_request_duration_seconds_bucket{service="payment-api"}[2m])) by (le))',
    "fallback_rate": 'sum(rate(fraud_fallback_total[2m]))',
    "restarts": 'sum(increase(kube_pod_container_status_restarts_total{namespace="sentinelpay"}[5m]))',
    "drift_psi": 'max(fraud_amount_psi)',
}
# A value must be statistically unusual AND above this floor, to avoid noisy alerts
FLOORS = {"error_ratio": 0.02, "p95_latency": 0.5, "fallback_rate": 0.05, "restarts": 1, "drift_psi": 0.25}


def robust_z(history, current):
    """Median/MAD based z-score: one old spike does not distort the baseline."""
    med = statistics.median(history)
    mad = statistics.median(abs(x - med) for x in history)
    return (current - med) / max(1.4826 * mad, 0.001 + 0.05 * abs(med))


def is_anomaly(name, series, z_limit=3.5):
    if not series:
        return False
    current = series[-1]
    if current < FLOORS[name]:
        return False
    if name in ("drift_psi", "restarts") or len(series) < 12:
        return True
    return robust_z(series[:-8], current) > z_limit


def diagnose(a):
    if "restarts" in a:
        return "Pods are restarting (crash/OOM/bad probe)", "kubectl -n sentinelpay describe pod; kubectl logs --previous"
    if "fallback_rate" in a:
        return "fraud-api unreachable or slow; payments go to REVIEW", "kubectl -n sentinelpay get pods,endpoints -l app=fraud-api"
    if "error_ratio" in a:
        return "payment-api errors: check last deploy and database", "kubectl -n sentinelpay rollout history deploy/payment-api"
    if "p95_latency" in a:
        return "latency up: check CPU throttling, DB, last deploy", "kubectl -n sentinelpay top pods; kubectl get hpa"
    if "drift_psi" in a:
        return "data drift: live amounts differ from training data", "investigate the data, then run the ci workflow (it retrains)"
    return "unknown", "check Grafana"


def fetch(prom, query, minutes=60):
    end = time.time()
    qs = urllib.parse.urlencode({"query": query, "start": end - minutes * 60, "end": end, "step": "30s"})
    with urllib.request.urlopen(f"{prom}/api/v1/query_range?{qs}", timeout=10) as r:
        result = json.load(r)["data"]["result"]
    if not result:
        return []
    return [float(v) for _, v in result[0]["values"] if v not in ("NaN", "+Inf", "-Inf")]


def llm_summary(incident):
    model = os.getenv("BEDROCK_MODEL_ID")
    if not model:
        return None
    try:
        import boto3
        out = boto3.client("bedrock-runtime", region_name=os.getenv("AWS_REGION", "ap-south-1")).converse(
            modelId=model, inferenceConfig={"maxTokens": 300},
            messages=[{"role": "user", "content": [{"text":
                "You are an SRE. Using only this data, write a short incident summary and next 3 checks:\n"
                + json.dumps(incident)}]}])
        return out["output"]["message"]["content"][0]["text"]
    except Exception as exc:  # the LLM is a helper; alerting must work without it
        return f"(LLM summary unavailable: {type(exc).__name__})"


def rollback():
    cmd = ["kubectl", "-n", "sentinelpay", "rollout", "undo", "deploy/payment-api"]
    print("ACTION:", " ".join(cmd))
    subprocess.run(cmd, check=False)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--prom", default="http://localhost:9090")
    ap.add_argument("--interval", type=int, default=30)
    ap.add_argument("--act", action="store_true", help="allow one rollback per 15 min")
    args = ap.parse_args()
    bad_streak, last_action, open_incident = 0, 0.0, None
    while True:
        series = {}
        for name, q in QUERIES.items():
            try:
                series[name] = fetch(args.prom, q)
            except OSError as exc:
                print("cannot reach Prometheus:", exc)
                series[name] = []
        if not any(series.values()):
            print(time.strftime("%T"), "NO DATA: cannot judge, check the Prometheus port-forward")
            time.sleep(args.interval)
            continue
        anomalies = {n: round(s[-1], 3) for n, s in series.items() if is_anomaly(n, s)}
        bad_streak = bad_streak + 1 if anomalies else 0
        if bad_streak >= 2 and set(anomalies) != open_incident:
            cause, next_step = diagnose(anomalies)
            incident = {"time": time.strftime("%F %T"), "signals": anomalies,
                        "probable_cause": cause, "next_step": next_step}
            print("INCIDENT", json.dumps(incident, indent=2))
            summary = llm_summary(incident)
            if summary:
                print(summary)
            with open("incidents.jsonl", "a") as f:
                f.write(json.dumps(incident) + "\n")
            open_incident = set(anomalies)
        if (args.act and bad_streak >= 4 and "error_ratio" in anomalies
                and "restarts" not in anomalies and time.time() - last_action > 900):
            rollback()
            last_action = time.time()
        if not anomalies:
            open_incident = None
        print(time.strftime("%T"), "anomalies:", anomalies or "none")
        time.sleep(args.interval)


if __name__ == "__main__":
    main()
