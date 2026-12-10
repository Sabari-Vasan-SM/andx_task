import http from 'k6/http';
import { check, sleep } from 'k6';
import exec from 'k6/execution';
import { Counter, Rate } from 'k6/metrics';

const target = (__ENV.TARGET || 'http://127.0.0.1:8080').replace(/\/$/, '');
const strategy = __ENV.STRATEGY || 'backoff'; // 'fixed' or 'backoff'
const clients = Number(__ENV.CLIENTS || 100);
const envRunId = __ENV.RUN_ID || '';
const userOffset = Number(__ENV.USER_OFFSET || 9900);

const reconnectSuccess = new Rate('reconnect_success');
const retry429 = new Counter('reconnect_429_responses');
const totalAttempts = new Counter('reconnect_total_attempts');

export const options = {
  scenarios: {
    reconnect_burst: {
      executor: 'per-vu-iterations',
      vus: clients,
      iterations: 1,
      maxDuration: '30s',
    },
  },
  thresholds: {
    reconnect_success: ['rate==1'],
  },
};

export function setup() {
  // Arm rate-once on load-user-(userOffset..userOffset+clients-1) so each client hits a real 429 Retry-After: 1
  for (let i = 0; i < clients; i++) {
    const user = `load-user-${String(userOffset + i).padStart(5, '0')}`;
    http.post(
      `${target}/__lab__/fault`,
      JSON.stringify({ userId: user, mode: 'rate-once' }),
      { headers: { 'Content-Type': 'application/json' } }
    );
  }
  return { runId: envRunId || String(Date.now()) };
}

function deterministicUnit(vu, attempt) {
  const x = ((vu + 1) * 1103515245 + (attempt + 1) * 12345) >>> 0;
  return (x % 1000) / 1000;
}

export default function (data) {
  const idx = exec.vu.idInTest - 1;
  const user = `load-user-${String(userOffset + idx).padStart(5, '0')}`;
  const key = `reconn-${strategy}-${data.runId}-${idx}`;
  const headers = {
    'Content-Type': 'application/json',
    Authorization: `Bearer lab-${user}`,
    'Idempotency-Key': key,
  };
  const payload = JSON.stringify({
    recipient: '0x1111111111111111111111111111111111111111',
    chainId: 31337,
    amountUnits: '1',
  });

  if (strategy === 'backoff') {
    // Stagger initial reconnect across a 5s window to avoid synchronized thundering herd
    sleep(deterministicUnit(idx, 0) * 5.0);
  }

  let succeeded = false;
  const maxAttempts = 5;
  for (let attempt = 0; attempt < maxAttempts; attempt++) {
    totalAttempts.add(1, { strategy });
    const res = http.post(`${target}/v1/transfers`, payload, {
      headers,
      tags: { strategy, attempt: String(attempt + 1) },
      timeout: '5s',
    });

    if (res.status === 201 || res.status === 200) {
      succeeded = true;
      break;
    }

    if (res.status === 429 || res.status >= 500) {
      if (res.status === 429) {
        retry429.add(1, { strategy });
      }
      if (strategy === 'fixed') {
        // Fixed immediate retry (100ms, ignoring Retry-After) -> thundering herd
        sleep(0.1);
      } else {
        // Bounded exponential backoff + full jitter, respecting Retry-After
        const retryAfter = Number(res.headers['Retry-After'] || 0);
        const capMs = 8000;
        const baseMs = 500;
        const expMs = Math.min(capMs, baseMs * Math.pow(2, attempt));
        const jitterMs = expMs * deterministicUnit(idx, attempt + 1);
        const waitSec = Math.max(retryAfter, jitterMs / 1000);
        sleep(waitSec);
      }
    } else {
      break;
    }
  }

  reconnectSuccess.add(succeeded, { strategy });
  check(succeeded, { 'client reconnected and committed transfer': (v) => v === true });
}

export function teardown() {
  // Clear rate-once fault mode for the load users
  for (let i = 0; i < clients; i++) {
    const user = `load-user-${String(userOffset + i).padStart(5, '0')}`;
    http.post(
      `${target}/__lab__/fault`,
      JSON.stringify({ userId: user, mode: 'none' }),
      { headers: { 'Content-Type': 'application/json' } }
    );
  }
}
