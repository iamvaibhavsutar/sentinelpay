import importlib.util, os, sys
from pathlib import Path

from fastapi.testclient import TestClient

ROOT = Path(__file__).resolve().parents[1]


def load(name, rel):
    spec = importlib.util.spec_from_file_location(name, ROOT / rel)
    mod = importlib.util.module_from_spec(spec)
    sys.modules[name] = mod
    spec.loader.exec_module(mod)
    return mod


os.environ["MODEL_DIR"] = str(ROOT / "model")
os.environ["SQLITE_PATH"] = f"/tmp/test-{os.getpid()}.db"
os.environ["FRAUD_URL"] = "http://127.0.0.1:1"  # nothing listens: tests the fallback

fraud = load("fraud", "services/fraud-api/app.py")
pay = load("pay", "services/payment-api/app.py")
det = load("det", "aiops/detector.py")

TXN = {"amount": 500, "hour": 14, "txn_count_1h": 1, "new_device": 0, "foreign": 0}
RISKY = {"amount": 90000, "hour": 2, "txn_count_1h": 9, "new_device": 1, "foreign": 1}


def test_model_scores_risky_higher():
    c = TestClient(fraud.app)
    assert c.post("/score", json=RISKY).json()["score"] > c.post("/score", json=TXN).json()["score"]


def test_fallback_and_idempotency():
    c = TestClient(pay.app)
    first = c.post("/payments", json=TXN, headers={"Idempotency-Key": "k1"}).json()
    again = c.post("/payments", json=TXN, headers={"Idempotency-Key": "k1"}).json()
    assert first["decision"] == "REVIEW"
    assert again["id"] == first["id"] and again["replayed"]


def test_validation_and_metrics():
    c = TestClient(pay.app)
    assert c.post("/payments", json={**TXN, "amount": -1}).status_code == 422
    assert "http_requests_total" in c.get("/metrics").text


def test_anomaly_detector():
    assert not det.is_anomaly("error_ratio", [0.001] * 60)
    assert det.is_anomaly("error_ratio", [0.001] * 52 + [0.3] * 8)
    assert det.diagnose({"fallback_rate": 1})[0].startswith("fraud-api")
