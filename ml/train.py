"""MLOps training step: make data -> train -> evaluate -> quality gate -> save versioned model."""
import argparse, hashlib, json, sys, time
from pathlib import Path

import joblib
import numpy as np
from sklearn.ensemble import RandomForestClassifier
from sklearn.metrics import precision_score, recall_score, roc_auc_score
from sklearn.model_selection import train_test_split

FEATURES = ["amount", "hour", "txn_count_1h", "new_device", "foreign"]
GATE = {"auc": 0.85, "recall": 0.55, "precision": 0.30}
THRESHOLD = 0.15


def make_data(n=20000, seed=42):
    rng = np.random.default_rng(seed)
    amount = rng.lognormal(7.5, 1.1, n)
    hour = rng.integers(0, 24, n)
    count = rng.poisson(1.5, n)
    device = rng.binomial(1, 0.08, n)
    foreign = rng.binomial(1, 0.05, n)
    risk = (-7 + 3.0 * (amount > 8000) + 2.0 * (hour < 5) + 1.5 * np.clip(count - 3, 0, None)
            + 4.0 * device + 3.5 * foreign)
    y = rng.binomial(1, 1 / (1 + np.exp(-risk)))
    return np.column_stack([amount, hour, count, device, foreign]).astype(float), y


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default="model")
    ap.add_argument("--seed", type=int, default=42)
    args = ap.parse_args()

    X, y = make_data(seed=args.seed)
    Xtr, Xte, ytr, yte = train_test_split(X, y, test_size=0.25, stratify=y, random_state=1)
    model = RandomForestClassifier(n_estimators=60, max_depth=8, min_samples_leaf=5,
                                   random_state=1).fit(Xtr, ytr)
    proba = model.predict_proba(Xte)[:, 1]
    pred = proba >= THRESHOLD
    metrics = {"auc": roc_auc_score(yte, proba), "recall": recall_score(yte, pred),
               "precision": precision_score(yte, pred, zero_division=0)}
    metrics = {k: round(float(v), 3) for k, v in metrics.items()}
    print("metrics:", metrics)

    failed = [k for k, v in GATE.items() if metrics[k] < v]
    if failed:
        sys.exit(f"QUALITY GATE FAILED: {failed} (needed {GATE})")

    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    joblib.dump(model, out / "model.joblib")

    # Baseline distribution of "amount", used later for drift detection
    edges = np.quantile(Xtr[:, 0], np.linspace(0, 1, 11))[1:-1]
    share = np.bincount(np.searchsorted(edges, Xtr[:, 0]), minlength=10) / len(Xtr)
    meta = {"version": time.strftime("%Y%m%d%H%M%S"), "metrics": metrics, "threshold": THRESHOLD,
            "features": FEATURES, "data_sha": hashlib.sha256(X.tobytes()).hexdigest()[:12],
            "amount_edges": edges.tolist(), "amount_share": share.tolist()}
    (out / "metadata.json").write_text(json.dumps(meta, indent=2))
    print("saved model version", meta["version"])


if __name__ == "__main__":
    main()
