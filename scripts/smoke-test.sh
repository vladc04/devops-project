#!/usr/bin/env bash
set -euo pipefail

BASE_URL="${1:-http://localhost}"
TASK_TITLE="Smoke test $(date +%s)"
TASK_ID=""

cleanup() {
    if [ -n "$TASK_ID" ]; then
        curl -fsS -X DELETE \
            "$BASE_URL/api/tasks/$TASK_ID" >/dev/null || true
    fi
}

trap cleanup EXIT

echo "[1/6] Checking frontend..."
curl -fsS --retry 20 --retry-delay 3 --retry-all-errors --max-time 10 "$BASE_URL/" >/dev/null

echo "[2/6] Checking API readiness..."
curl -fsS --retry 20 --retry-delay 3 \
    --retry-all-errors "$BASE_URL/api/tasks" |
    jq -e 'type == "array"' >/dev/null

echo "[3/6] Creating test task..."
RESPONSE=$(curl -fsS -X POST \
    -H "Content-Type: application/json" \
    -d "{\"title\":\"$TASK_TITLE\"}" \
    "$BASE_URL/api/tasks")

TASK_ID=$(echo "$RESPONSE" | jq -er '.id')

echo "[4/6] Verifying task exists..."
curl -fsS "$BASE_URL/api/tasks" |
    jq -e --argjson id "$TASK_ID" \
    --arg title "$TASK_TITLE" \
    'any(.[]; .id == $id and .title == $title)' >/dev/null

echo "[5/6] Deleting test task..."
STATUS=$(curl -fsS -o /dev/null -w '%{http_code}' \
    -X DELETE "$BASE_URL/api/tasks/$TASK_ID")

test "$STATUS" = "204"

echo "[6/6] Verifying task deletion..."
curl -fsS "$BASE_URL/api/tasks" |
    jq -e --argjson id "$TASK_ID" \
    'all(.[]; .id != $id)' >/dev/null

TASK_ID=""

echo "SUCCESS: All smoke tests passed."
