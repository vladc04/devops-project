#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

RUNTIME_DIR="runtime"
STATE_FILE="$RUNTIME_DIR/deployment.env"
NGINX_DIR="$RUNTIME_DIR/nginx"

if [[ ! -f "$STATE_FILE" || ! -f .env ]]; then
    echo "ERROR: Production deployment is not initialized."
    exit 1
fi

exec 9>"$RUNTIME_DIR/deploy.lock"
flock -n 9 || {
    echo "ERROR: Another deployment or rollback is running."
    exit 1
}

source "$STATE_FILE"
export BLUE_TAG GREEN_TAG

if [[ ! "$BLUE_TAG" =~ ^[a-f0-9]{40}$ ]] ||
   [[ ! "$GREEN_TAG" =~ ^[a-f0-9]{40}$ ]]; then
    echo "ERROR: Invalid deployment state."
    exit 1
fi

compose() {
    docker compose -p prod -f docker-compose.bluegreen.yml "$@"
}

write_nginx_config() {
    local color="$1"

    cat > "$NGINX_DIR/active.conf.tmp" <<EOF
location / {
    proxy_pass http://frontend-${color}:3000;
}

location /api/ {
    proxy_pass http://backend-${color}:5000/;
}
EOF

    mv "$NGINX_DIR/active.conf.tmp" "$NGINX_DIR/active.conf"
}

switch_traffic() {
    write_nginx_config "$1" &&
        compose exec -T nginx nginx -t &&
        compose exec -T nginx nginx -s reload
}

save_state() {
    cat > "$STATE_FILE.tmp" <<EOF
ACTIVE_COLOR=$ACTIVE_COLOR
BLUE_TAG=$BLUE_TAG
GREEN_TAG=$GREEN_TAG
EOF

    mv "$STATE_FILE.tmp" "$STATE_FILE"
}

PREVIOUS_COLOR="$ACTIVE_COLOR"

if [[ "$ACTIVE_COLOR" == "blue" ]]; then
    TARGET_COLOR="green"
    TARGET_TAG="$GREEN_TAG"
    TEST_PORT=8082
elif [[ "$ACTIVE_COLOR" == "green" ]]; then
    TARGET_COLOR="blue"
    TARGET_TAG="$BLUE_TAG"
    TEST_PORT=8081
else
    echo "ERROR: Invalid active color."
    exit 1
fi

echo "Current active color: $ACTIVE_COLOR"
echo "Rollback target: $TARGET_COLOR"
echo "Rollback SHA: $TARGET_TAG"

echo "Validating rollback target..."

if ! ./scripts/smoke-test.sh "http://127.0.0.1:$TEST_PORT"; then
    echo "ERROR: Rollback target failed validation."
    echo "Production traffic remains unchanged."
    exit 1
fi

echo "Switching traffic to $TARGET_COLOR..."

if switch_traffic "$TARGET_COLOR" &&
    ./scripts/smoke-test.sh http://127.0.0.1; then

    ACTIVE_COLOR="$TARGET_COLOR"

    if save_state; then
        echo "SUCCESS: Production rollback completed."
        echo "Active color: $ACTIVE_COLOR"
        echo "Active SHA: $TARGET_TAG"
        exit 0
    fi
fi

echo "ERROR: Rollback failed."
echo "Restoring original active color..."

ACTIVE_COLOR="$PREVIOUS_COLOR"

if switch_traffic "$PREVIOUS_COLOR" &&
    ./scripts/smoke-test.sh http://127.0.0.1 &&
    save_state; then

    echo "SUCCESS: Original deployment restored."
else
    echo "CRITICAL: Manual intervention required."
fi

exit 1
