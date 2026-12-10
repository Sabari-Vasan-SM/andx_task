#!/usr/bin/env bash
set -euo pipefail

# QA Script: End-to-end verification of Dockerized mock-api contract, auth rotation, idempotency, faults, and pagination.
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
API_URL="${HOST_TARGET:-http://127.0.0.1:8080}"

cd "$ROOT_DIR"
make up >/dev/null
make seed >/dev/null

python3 - "$API_URL" <<'PY'
import json
import sys
import time
import urllib.error
import urllib.request
import uuid

API = sys.argv[1]


def req(method, path, body=None, headers=None):
    h = dict(headers or {})
    data = None
    if body is not None:
        data = json.dumps(body).encode()
        h.setdefault("Content-Type", "application/json")
    r = urllib.request.Request(f"{API}{path}", data=data, headers=h, method=method)
    try:
        with urllib.request.urlopen(r, timeout=10) as resp:
            return resp.status, json.loads(resp.read())
    except urllib.error.HTTPError as e:
        raw = e.read().decode()
        try:
            return e.code, json.loads(raw)
        except Exception:
            return e.code, raw


# 1. Health check
st, body = req("GET", "/health")
assert st == 200 and body.get("ready") is True and body.get("lab") is True, f"Health failed: {st} {body}"

# 2. Login alice & bob
st, alice_sess = req("POST", "/v1/session", {"userId": "alice"})
assert st == 200 and "accessToken" in alice_sess and "refreshToken" in alice_sess
st, bob_sess = req("POST", "/v1/session", {"userId": "bob"})
assert st == 200 and "accessToken" in bob_sess

# 3. Rotating refresh token check
old_refresh = bob_sess["refreshToken"]
st, bob_refreshed = req("POST", "/v1/session/refresh", {"refreshToken": old_refresh})
assert st == 200 and bob_refreshed["refreshToken"] != old_refresh
st, _ = req("POST", "/v1/session/refresh", {"refreshToken": old_refresh})
assert st == 401, f"Expected 401 for reused rotated refresh token, got {st}"

# 4. Transfer 201 -> same-key 200 replay -> 409 conflict -> 422 insufficient funds
auth_alice = {"Authorization": f"Bearer {alice_sess['accessToken']}"}
_, before_stats = req("GET", "/__lab__/stats?userId=alice")
key1 = f"qa-e2e-{uuid.uuid4().hex[:12]}"
payload1 = {
    "recipient": "0x1111111111111111111111111111111111111111",
    "chainId": 31337,
    "amountUnits": "100000",
}

st, tx1 = req("POST", "/v1/transfers", payload1, {**auth_alice, "Idempotency-Key": key1})
assert st == 201 and tx1["idempotencyKey"] == key1, f"Expected 201, got {st} {tx1}"

st, tx1_replay = req("POST", "/v1/transfers", payload1, {**auth_alice, "Idempotency-Key": key1})
assert st == 200 and tx1_replay["id"] == tx1["id"], f"Expected 200 replay, got {st}"

st, conflict = req(
    "POST",
    "/v1/transfers",
    {**payload1, "amountUnits": "200000"},
    {**auth_alice, "Idempotency-Key": key1},
)
assert st == 409 and conflict.get("code") == "IDEMPOTENCY_CONFLICT", f"Expected 409, got {st} {conflict}"

key_insuff = f"qa-insuff-{uuid.uuid4().hex[:12]}"
st, insuff = req(
    "POST",
    "/v1/transfers",
    {**payload1, "amountUnits": "999999999999999999"},
    {**auth_alice, "Idempotency-Key": key_insuff},
)
assert st == 422 and insuff.get("code") == "INSUFFICIENT_FUNDS", f"Expected 422, got {st} {insuff}"

# 5. drop-after-commit + by-key reconciliation
key_drop = f"qa-drop-{uuid.uuid4().hex[:12]}"
st, _ = req("POST", "/__lab__/fault", {"userId": "alice", "mode": "drop-after-commit"})
assert st == 200
try:
    req("POST", "/v1/transfers", payload1, {**auth_alice, "Idempotency-Key": key_drop})
except Exception:
    pass  # Expected dropped socket after commit
req("POST", "/__lab__/fault", {"userId": "alice", "mode": "none"})

st, found = req("GET", f"/v1/transfers/by-key?key={key_drop}", headers=auth_alice)
assert st == 200 and found["idempotencyKey"] == key_drop, f"Expected by-key 200, got {st} {found}"

_, after_stats = req("GET", "/__lab__/stats?userId=alice")
assert after_stats["transferCount"] == before_stats["transferCount"] + 2
assert int(after_stats["totalDebitedUnits"]) - int(before_stats["totalDebitedUnits"]) == 200000

# 6. Pagination & version increment
st, page = req("GET", "/v1/history?limit=50", headers=auth_alice)
assert st == 200 and len(page["items"]) == 50 and page["nextCursor"] is not None
st, ver_res = req("POST", "/__lab__/version", {"userId": "alice", "idempotencyKey": key1, "status": "succeeded"})
assert st == 200
st, updated_tx = req("GET", f"/v1/transfers/by-key?key={key1}", headers=auth_alice)
assert st == 200 and updated_tx["version"] >= 2, f"Expected version >= 2, got {updated_tx}"

print("MOCK API E2E QA PASSED: health, auth/refresh rotation, 201/200/409/422, drop-after-commit/by-key, pagination & versioning verified.")
PY
