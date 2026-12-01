#!/usr/bin/env bash
set -euo pipefail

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

if [[ "$BASE_URL" == "http://127.0.0.1:8082" ]] &&
   [[ ! -f runtime/failure-injected ]]; then

    touch runtime/failure-injected
    echo "MOCK: Simulated Green smoke test failure."
    exit 1
fi

echo "MOCK: Smoke test passed for $BASE_URL"
EOF

chmod +x "$TEST_DIR/bin/docker"
chmod +x "$TEST_DIR/scripts/smoke-test.sh"

export PATH="$TEST_DIR/bin:$PATH"
export TEST_LOG="$TEST_DIR/docker.log"

echo "=== Automated Rollback Test ==="
echo "Initial active environment: blue"
echo "Injecting failure into inactive Green environment..."

EXIT_CODE=0

bash "$TEST_DIR/scripts/deploy-prod.sh" "$NEW_SHA" \
    > "$TEST_DIR/deployment.log" 2>&1 || EXIT_CODE=$?

cat "$TEST_DIR/deployment.log"

echo
echo "=== Validating rollback results ==="

test "$EXIT_CODE" -eq 1
echo "[PASS] Deployment returned expected failure code."

test -f "$TEST_DIR/runtime/failure-injected"
echo "[PASS] Controlled smoke test failure was triggered."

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
