"""Fraud API: serves the model, and watches live data for drift."""
import json, math, os, threading, time
from bisect import bisect_left
from collections import deque
from pathlib import Path

import joblib
from fastapi import FastAPI, Response
from prometheus_client import CONTENT_TYPE_LATEST, CollectorRegistry, Counter, Gauge, Histogram, generate_latest
from pydantic import BaseModel

MODEL_DIR = Path(os.getenv("MODEL_DIR", "/app/model"))
model = joblib.load(MODEL_DIR / "model.joblib")
model.n_jobs = 1
meta = json.loads((MODEL_DIR / "metadata.json").read_text())

REG = CollectorRegistry()  # own registry so tests can load both apps
REQS = Counter("http_requests_total", "Requests", ["service", "path", "status"], registry=REG)
LAT = Histogram("http_request_duration_seconds", "Latency", ["service", "path"],
                buckets=(.01, .025, .05, .1, .2, .3, .5, 1, 2, 5), registry=REG)
SCORE = Histogram("fraud_score", "Model scores", buckets=(.1, .2, .3, .4, .5, .6, .7, .8, .9, 1), registry=REG)
DRIFT = Gauge("fraud_amount_psi", "Population Stability Index of amount (>0.25 = drift)", registry=REG)
Gauge("fraud_model_info", "Loaded model", ["version"], registry=REG).labels(meta["version"]).set(1)

window: deque = deque(maxlen=500)
window_lock = threading.Lock()
app = FastAPI(title="fraud-api")


class Txn(BaseModel):
    amount: float
    hour: int
    txn_count_1h: int
    new_device: int
    foreign: int


def psi(expected, values, edges):
    counts = [0] * len(expected)
    for v in values:
        counts[bisect_left(edges, v)] += 1
    total = 0.0
    for e, c in zip(expected, counts):
        a, e = max(c / len(values), 1e-4), max(e, 1e-4)
        total += (a - e) * math.log(a / e)
    return total


@app.get("/healthz")
def healthz():
    return {"ok": True}


@app.get("/readyz")
def readyz():
    return {"ready": True, "model_version": meta["version"]}


@app.get("/metrics")
def prom():
    return Response(generate_latest(REG), media_type=CONTENT_TYPE_LATEST)


@app.post("/score")
def score(t: Txn):
    start = time.time()
    row = [[getattr(t, f) for f in meta["features"]]]
    s = float(model.predict_proba(row)[0][1])
    SCORE.observe(s)
    with window_lock:  # copy under a lock, then calculate on the copy
        window.append(t.amount)
        recent = list(window)
    if len(recent) >= 100:
        DRIFT.set(psi(meta["amount_share"], recent, meta["amount_edges"]))
    REQS.labels("fraud-api", "/score", "200").inc()
    LAT.labels("fraud-api", "/score").observe(time.time() - start)
    return {"score": round(s, 4), "fraud": s >= meta["threshold"], "model_version": meta["version"]}
