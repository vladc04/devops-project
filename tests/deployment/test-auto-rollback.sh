#!/usr/bin/env bash
set -euo pipefail

SCENARIO="${1:-pre-switch}"

case "$SCENARIO" in
    pre-switch|post-switch) ;;
    *) echo "ERROR: Invalid test scenario."; exit 1 ;;
esac

export SCENARIO

PROJECT_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TEST_DIR="$(mktemp -d)"

trap 'rm -rf "$TEST_DIR"' EXIT

BLUE_SHA="36ff9fa334a5b4f2fd63e409feb1c5616102e0c4"
GREEN_SHA="07d4a340ec1e06ca43f11aa450757cf847bf2a18"
NEW_SHA="aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"

mkdir -p "$TEST_DIR/scripts"
mkdir -p "$TEST_DIR/runtime/nginx"
mkdir -p "$TEST_DIR/bin"

cp "$PROJECT_ROOT/scripts/deploy-prod.sh" "$TEST_DIR/scripts/"

touch "$TEST_DIR/.env"

cat > "$TEST_DIR/runtime/deployment.env" <<EOF
ACTIVE_COLOR=blue
BLUE_TAG=$BLUE_SHA
GREEN_TAG=$GREEN_SHA
EOF

cat > "$TEST_DIR/runtime/nginx/active.conf" <<'EOF'
location / {
    proxy_pass http://frontend-blue:3000;
}

location /api/ {
    proxy_pass http://backend-blue:5000/;
}
EOF

cp "$TEST_DIR/runtime/deployment.env" "$TEST_DIR/expected-state"
cp "$TEST_DIR/runtime/nginx/active.conf" "$TEST_DIR/expected-nginx"

# Mock Docker commands
cat > "$TEST_DIR/bin/docker" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

echo "MOCK Docker: $*"
printf '%s | BLUE_TAG=%s | GREEN_TAG=%s\n' \
    "$*" "${BLUE_TAG:-}" "${GREEN_TAG:-}" >> "$TEST_LOG"

exit 0
EOF

# Fail the first Green smoke test only
cat > "$TEST_DIR/scripts/smoke-test.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

BASE_URL="$1"

if [[ "$SCENARIO" == "pre-switch" ]] &&
   [[ "$BASE_URL" == "http://127.0.0.1:8082" ]] &&
   [[ ! -f runtime/failure-injected ]]; then

    touch runtime/failure-injected
    echo "MOCK: Simulated Green smoke test failure."
    exit 1
fi

echo "MOCK: Smoke test passed for $BASE_URL"
EOF

# Mock production HTTP health checks
cat > "$TEST_DIR/bin/curl" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

if [[ "$SCENARIO" == "post-switch" ]] &&
   grep -Fq 'frontend-green:3000' runtime/nginx/active.conf &&
   grep -Fq 'backend-green:5000' runtime/nginx/active.conf; then

    touch runtime/failure-injected
    echo "MOCK: Simulated post-switch HTTP failure." >&2
    exit 22
fi

echo "ERROR: Unexpected curl invocation." >&2
exit 1
EOF

chmod +x "$TEST_DIR/bin/curl"

chmod +x "$TEST_DIR/bin/docker"
chmod +x "$TEST_DIR/scripts/smoke-test.sh"

export PATH="$TEST_DIR/bin:$PATH"
export TEST_LOG="$TEST_DIR/docker.log"

echo "=== Automated Rollback Test ==="
echo "Initial active environment: blue"
echo "Failure scenario: $SCENARIO"

EXIT_CODE=0

bash "$TEST_DIR/scripts/deploy-prod.sh" "$NEW_SHA" \
    > "$TEST_DIR/deployment.log" 2>&1 || EXIT_CODE=$?

cat "$TEST_DIR/deployment.log"

echo
echo "=== Validating rollback results ==="

test "$EXIT_CODE" -eq 1
echo "[PASS] Deployment returned expected failure code."

test -f "$TEST_DIR/runtime/failure-injected"
echo "[PASS] Controlled failure was triggered."

if [[ "$SCENARIO" == "post-switch" ]]; then
    grep -Fq "Starting 10-minute post-switch monitoring..." "$TEST_DIR/deployment.log"
    grep -Fq "MOCK: Simulated post-switch HTTP failure." "$TEST_DIR/deployment.log"
    grep -Fq "ERROR: Production health check failed." "$TEST_DIR/deployment.log"
    echo "[PASS] Failure detected after traffic switching."
fi

grep -Fq "SUCCESS: Previous deployment restored." \
    "$TEST_DIR/deployment.log"
echo "[PASS] Automatic rollback completed."

cmp "$TEST_DIR/expected-state" \
    "$TEST_DIR/runtime/deployment.env"
echo "[PASS] Original deployment state preserved."

cmp "$TEST_DIR/expected-nginx" \
    "$TEST_DIR/runtime/nginx/active.conf"
echo "[PASS] Original Nginx routing restored."

grep -F "up -d --no-deps" "$TEST_LOG" |
    grep -Fq "GREEN_TAG=$NEW_SHA"
echo "[PASS] New Green deployment attempted."

grep -F "up -d --no-deps" "$TEST_LOG" |
    grep -Fq "GREEN_TAG=$GREEN_SHA"
echo "[PASS] Previous Green version restored."

echo
echo "SUCCESS: All automated rollback assertions passed."
