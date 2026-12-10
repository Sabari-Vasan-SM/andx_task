import http from 'k6/http';
import { check } from 'k6';
import exec from 'k6/execution';
import { Counter, Rate } from 'k6/metrics';

const target = (__ENV.TARGET || 'http://127.0.0.1:8080').replace(/\/$/, '');
const mode = __ENV.CONTENTION_MODE || 'same-key'; // 'same-key' or 'competing-keys'
const envRunId = __ENV.RUN_ID || '';
const user = __ENV.TEST_USER || (mode === 'same-key' ? 'alice' : 'bob');
const amountUnits = __ENV.AMOUNT_UNITS || (mode === 'same-key' ? '1000000' : '100000000000');
const recipient = '0x1111111111111111111111111111111111111111';

const contentionCorrect = new Rate('contention_correctness');
const status201 = new Counter('http_201_created');
const status200 = new Counter('http_200_replayed');
const status422 = new Counter('http_422_insufficient');
const status409 = new Counter('http_409_conflict');
const statusOther = new Counter('http_other_unexpected');

export const options = {
  scenarios: {
    concurrent_writes: {
      executor: 'per-vu-iterations',
      vus: 20,
      iterations: 1,
      maxDuration: '30s',
    },
  },
  thresholds: {
    contention_correctness: ['rate==1'],
    http_409_conflict: ['count==0'],
    http_other_unexpected: ['count==0'],
  },
};

export function setup() {
  // Ensure normal mode (no injected fault)
  http.post(
    `${target}/__lab__/fault`,
    JSON.stringify({ userId: user, mode: 'none' }),
    { headers: { 'Content-Type': 'application/json' } }
  );

  const sessRes = http.post(
    `${target}/v1/session`,
    JSON.stringify({ userId: user }),
    { headers: { 'Content-Type': 'application/json' } }
  );
  if (sessRes.status !== 200) {
    throw new Error(`Session creation failed: ${sessRes.status} ${sessRes.body}`);
  }
  const sess = sessRes.json();

  const statsRes = http.get(`${target}/__lab__/stats?userId=${user}`);
  if (statsRes.status !== 200) {
    throw new Error(`Stats fetch failed: ${statsRes.status} ${statsRes.body}`);
  }
  const before = statsRes.json();

  return {
    runId: envRunId || String(Date.now()),
    token: sess.accessToken,
    beforeBalance: String(before.balanceUnits),
    beforeCount: Number(before.transferCount),
    beforeDebited: String(before.totalDebitedUnits),
  };
}

export default function (data) {
  const vu = exec.vu.idInTest;
  const key = mode === 'same-key' ? `wc-same-${data.runId}` : `wc-comp-${data.runId}-${vu}`;

  const res = http.post(
    `${target}/v1/transfers`,
    JSON.stringify({
      recipient,
      chainId: 31337,
      amountUnits,
    }),
    {
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${data.token}`,
        'Idempotency-Key': key,
      },
      timeout: '10s',
    }
  );

  let ok = false;
  if (res.status === 201) {
    status201.add(1);
    ok = true;
  } else if (res.status === 200) {
    status200.add(1);
    ok = mode === 'same-key';
  } else if (res.status === 422) {
    status422.add(1);
    ok = mode === 'competing-keys';
  } else if (res.status === 409) {
    status409.add(1);
    ok = false;
  } else {
    statusOther.add(1);
    ok = false;
  }

  contentionCorrect.add(ok);
  check(res, {
    'valid contention response status': () => ok,
  });
}

export function teardown(data) {
  const statsRes = http.get(`${target}/__lab__/stats?userId=${user}`);
  if (statsRes.status !== 200) {
    throw new Error(`Teardown stats fetch failed: ${statsRes.status}`);
  }
  const beforeBalance = BigInt(data.beforeBalance);
  const beforeDebited = BigInt(data.beforeDebited);
  const after = statsRes.json();
  const afterBalance = BigInt(after.balanceUnits);
  const afterCount = Number(after.transferCount);
  const afterDebited = BigInt(after.totalDebitedUnits);

  const deltaCount = afterCount - Number(data.beforeCount);
  const deltaDebited = afterDebited - beforeDebited;
  const deltaBalance = beforeBalance - afterBalance;
  const amt = BigInt(amountUnits);

  console.log(
    JSON.stringify({
      mode,
      user,
      runId: data.runId,
      beforeCount: data.beforeCount,
      afterCount,
      deltaCount,
      beforeBalance: String(beforeBalance),
      afterBalance: String(afterBalance),
      deltaDebited: String(deltaDebited),
      deltaBalance: String(deltaBalance),
    })
  );

  if (deltaDebited !== deltaBalance) {
    throw new Error(`Balance/debit mismatch: debited=${deltaDebited} balanceDelta=${deltaBalance}`);
  }

  if (mode === 'same-key') {
    if (deltaCount !== 1 || deltaDebited !== amt) {
      throw new Error(`Same-key invariant failed: deltaCount=${deltaCount}, deltaDebited=${deltaDebited}`);
    }
  } else {
    const expectedMax = beforeBalance / amt;
    if (BigInt(deltaCount) > expectedMax || deltaDebited !== BigInt(deltaCount) * amt || afterBalance < 0n) {
      throw new Error(
        `Competing-keys invariant failed: deltaCount=${deltaCount}, expectedMax=${expectedMax}, afterBalance=${afterBalance}`
      );
    }
  }
}
