// k6 run -e URL=http://HOST:8000 load/load.js      add -e DRIFT=1 to simulate data drift
import http from 'k6/http';
import { check, sleep } from 'k6';

export const options = {
  stages: [{ duration: '1m', target: 20 }, { duration: '8m', target: 50 }, { duration: '1m', target: 0 }],
  thresholds: { http_req_failed: ['rate<0.005'], http_req_duration: ['p(95)<300'] },
};

export default function () {
  const base = __ENV.DRIFT ? 40000 : 1800;
  const body = JSON.stringify({
    amount: Math.max(1, base * Math.exp((Math.random() + Math.random() + Math.random() - 1.5) * 2)),
    hour: Math.floor(Math.random() * 24),
    txn_count_1h: Math.floor(Math.random() * 4),
    new_device: Math.random() < 0.08 ? 1 : 0,
    foreign: Math.random() < 0.05 ? 1 : 0,
  });
  const res = http.post(`${__ENV.URL}/payments`, body, { headers: { 'Content-Type': 'application/json' } });
  check(res, { 'status 200': (r) => r.status === 200 });
  sleep(0.5);
}
