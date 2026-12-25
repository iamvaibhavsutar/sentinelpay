"""Payment API: accepts a payment, asks fraud-api for a risk score, stores the result."""
import os, random, sqlite3, threading, time, uuid
from contextlib import contextmanager

import httpx
from fastapi import FastAPI, Header, HTTPException, Request, Response
from prometheus_client import CONTENT_TYPE_LATEST, CollectorRegistry, Counter, Histogram, generate_latest
from pydantic import BaseModel, Field

FRAUD_URL = os.getenv("FRAUD_URL", "http://fraud-api:8000")
DB_HOST = os.getenv("DB_HOST")  # empty -> SQLite (laptop only)

REG = CollectorRegistry()  # own registry so tests can load both apps
REQS = Counter("http_requests_total", "Requests", ["service", "path", "status"], registry=REG)
LAT = Histogram("http_request_duration_seconds", "Latency", ["service", "path"],
                buckets=(.01, .025, .05, .1, .2, .3, .5, 1, 2, 5), registry=REG)
DECISIONS = Counter("payment_decisions_total", "Payments by decision", ["decision"], registry=REG)
FALLBACK = Counter("fraud_fallback_total", "Fraud service unavailable", registry=REG)

app = FastAPI(title="payment-api")


# Reuse the HTTP client (building one per request costs CPU). No keep-alive, so
# Kubernetes still spreads calls across all fraud-api pods.
HTTP = httpx.Client(timeout=0.8, limits=httpx.Limits(max_keepalive_connections=0))

_pool = None
_pool_lock = threading.Lock()


def pool():
    """Keep database connections open instead of a new TLS login per query."""
    global _pool
    with _pool_lock:
        if _pool is None:
            from psycopg_pool import ConnectionPool
            _pool = ConnectionPool(
                kwargs=dict(host=DB_HOST, dbname=os.getenv("DB_NAME", "payments"),
                            user=os.environ["DB_USER"], password=os.environ["DB_PASSWORD"],
                            sslmode=os.getenv("DB_SSLMODE", "require"), connect_timeout=3),
                min_size=1, max_size=5, timeout=3, open=True,
                check=ConnectionPool.check_connection)  # drop dead connections after a DB failover
    return _pool


@contextmanager
def db():
    if DB_HOST:
        with pool().connection() as conn:  # commits on success, rolls back on error
            yield conn, "%s"
        return
    conn = sqlite3.connect(os.getenv("SQLITE_PATH", "/tmp/payments.db"), timeout=5)
    try:
        yield conn, "?"
        conn.commit()
    finally:
        conn.close()


_schema_ready = False


def ensure_schema():
    global _schema_ready
    if _schema_ready:
        return
    with db() as (conn, _):
        conn.cursor().execute(
            "CREATE TABLE IF NOT EXISTS payments (id TEXT PRIMARY KEY, idem_key TEXT UNIQUE,"
            " amount REAL, decision TEXT, score REAL, created REAL)")
    _schema_ready = True


class Payment(BaseModel):
    amount: float = Field(gt=0, le=1_000_000)
    hour: int = Field(ge=0, le=23)
    txn_count_1h: int = Field(ge=0, le=1000)
    new_device: int = Field(ge=0, le=1)
    foreign: int = Field(ge=0, le=1)


@app.middleware("http")
async def metrics(request: Request, call_next):
    start, status = time.time(), 500
    try:
        response = await call_next(request)
        status = response.status_code
        return response
    finally:
        route = request.scope.get("route")
        path = route.path if route else "unknown"
        if path == "/payments" or path.startswith("/payments/"):
            REQS.labels("payment-api", path, str(status)).inc()
            LAT.labels("payment-api", path).observe(time.time() - start)


@app.get("/healthz")   # liveness: is the process alive?
def healthz():
    return {"ok": True}


@app.get("/readyz")    # readiness: can it serve traffic (DB reachable)?
def readyz():
    try:
        ensure_schema()
        with db() as (conn, _):
            conn.cursor().execute("SELECT 1")
    except Exception as exc:
        raise HTTPException(503, f"db not ready: {type(exc).__name__}")
    return {"ready": True, "cloud": os.getenv("CLOUD", "local")}


@app.get("/metrics")
def prom():
    return Response(generate_latest(REG), media_type=CONTENT_TYPE_LATEST)


@app.post("/payments")
def create_payment(p: Payment, idempotency_key: str | None = Header(default=None)):
    # Fault injection for the break-it labs
    time.sleep(int(os.getenv("CHAOS_LATENCY_MS", "0")) / 1000)
    if random.random() < float(os.getenv("CHAOS_ERROR_RATE", "0")):
        raise HTTPException(500, "injected failure")

    ensure_schema()
    key = idempotency_key or str(uuid.uuid4())
    select = "SELECT id, decision, score FROM payments WHERE idem_key={m}"
    with db() as (conn, m):
        cur = conn.cursor()
        cur.execute(select.format(m=m), (key,))
        row = cur.fetchone()
    if row:
        return {"id": row[0], "decision": row[1], "score": row[2], "replayed": True}

    try:
        r = HTTP.post(f"{FRAUD_URL}/score", json=p.model_dump())
        r.raise_for_status()
        score = r.json()["score"]
        decision = "DECLINED" if r.json()["fraud"] else "APPROVED"
    except (httpx.HTTPError, KeyError, ValueError):
        FALLBACK.inc()  # graceful degradation: hold for manual review
        score, decision = None, "REVIEW"

    pid = str(uuid.uuid4())
    with db() as (conn, m):
        cur = conn.cursor()
        cur.execute(f"INSERT INTO payments VALUES ({m},{m},{m},{m},{m},{m}) ON CONFLICT (idem_key) DO NOTHING",
                    (pid, key, p.amount, decision, score, time.time()))
        cur.execute(select.format(m=m), (key,))
        row = cur.fetchone()
    replayed = row[0] != pid
    if not replayed:
        DECISIONS.labels(decision).inc()
    return {"id": row[0], "decision": row[1], "score": row[2], "replayed": replayed}
