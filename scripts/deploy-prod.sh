#!/usr/bin/env bash
set -euo pipefail

NEW_TAG="${1:-}"

if [[ ! "$NEW_TAG" =~ ^[a-f0-9]{40}$ ]]; then
    echo "ERROR: A valid commit SHA is required."
    exit 1
fi

cd "$(dirname "$0")/.."

RUNTIME_DIR="runtime"
STATE_FILE="$RUNTIME_DIR/deployment.env"
NGINX_DIR="$RUNTIME_DIR/nginx"

mkdir -p "$NGINX_DIR"

if [[ ! -f .env ]]; then
    echo "ERROR: Missing .env file."
    exit 1
fi

exec 9>"$RUNTIME_DIR/deploy.lock"
flock -n 9 || {
    echo "ERROR: Another deployment is running."
    exit 1
}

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

save_state() {
    cat > "$STATE_FILE.tmp" <<EOF
ACTIVE_COLOR=$ACTIVE_COLOR
BLUE_TAG=$BLUE_TAG
GREEN_TAG=$GREEN_TAG
EOF

    mv "$STATE_FILE.tmp" "$STATE_FILE"
}

switch_traffic() {
    write_nginx_config "$1" &&
        compose exec -T nginx nginx -t &&
        compose exec -T nginx nginx -s reload
}

monitor_production() {
    local deadline=$((SECONDS + 600))
    local remaining

    echo "Starting 10-minute post-switch monitoring..."

    while true; do
        if ! curl -fsS --max-time 10 http://127.0.0.1/ >/dev/null ||
           ! curl -fsS --max-time 10 http://127.0.0.1/api/tasks |
               jq -e 'type == "array"' >/dev/null; then
            echo "ERROR: Production health check failed."
            return 1
        fi

        echo "$(date -u '+%Y-%m-%d %H:%M:%S UTC') - Health check passed."

        remaining=$((deadline - SECONDS))

        if (( remaining <= 0 )); then
            break
        fi

        if (( remaining > 60 )); then
            sleep 60
        else
            sleep "$remaining"
        fi
    done

    echo "SUCCESS: Post-switch monitoring completed."
    return 0
}

# Initial deployment
if [[ ! -f "$STATE_FILE" ]]; then
    echo "Initializing Blue/Green environment..."

    export BLUE_TAG="$NEW_TAG"
    export GREEN_TAG="$NEW_TAG"
    ACTIVE_COLOR="blue"

    write_nginx_config "$ACTIVE_COLOR"

    compose pull
    compose up -d --wait --wait-timeout 180

    ./scripts/smoke-test.sh http://127.0.0.1:8081
    ./scripts/smoke-test.sh http://127.0.0.1:8082
    ./scripts/smoke-test.sh http://127.0.0.1

    save_state

    echo "SUCCESS: Initial deployment completed."
    echo "Active color: $ACTIVE_COLOR"
    echo "Deployed SHA: $NEW_TAG"
    exit 0
fi

# Load current deployment state
source "$STATE_FILE"
export BLUE_TAG GREEN_TAG

if [[ ! "$BLUE_TAG" =~ ^[a-f0-9]{40}$ ]] ||
   [[ ! "$GREEN_TAG" =~ ^[a-f0-9]{40}$ ]]; then
    echo "ERROR: Invalid deployment state."
    exit 1
fi

PREVIOUS_COLOR="$ACTIVE_COLOR"
PREVIOUS_BLUE_TAG="$BLUE_TAG"
PREVIOUS_GREEN_TAG="$GREEN_TAG"

if [[ "$ACTIVE_COLOR" == "blue" ]]; then
    TARGET_COLOR="green"
    export GREEN_TAG="$NEW_TAG"
    TEST_PORT=8082
elif [[ "$ACTIVE_COLOR" == "green" ]]; then
    TARGET_COLOR="blue"
    export BLUE_TAG="$NEW_TAG"
    TEST_PORT=8081
else
    echo "ERROR: Invalid active color."
    exit 1
fi

restore_previous() {
    echo "Restoring previous deployment state..."

    export BLUE_TAG="$PREVIOUS_BLUE_TAG"
    export GREEN_TAG="$PREVIOUS_GREEN_TAG"
    ACTIVE_COLOR="$PREVIOUS_COLOR"

    if ! switch_traffic "$PREVIOUS_COLOR"; then
        echo "WARNING: Immediate traffic restoration failed."
    fi

    if ! compose up -d --no-deps --wait --wait-timeout 180 \
        "backend-$TARGET_COLOR" \
        "frontend-$TARGET_COLOR"; then
        echo "CRITICAL: Failed to restore inactive environment."
        return 1
    fi

    if switch_traffic "$PREVIOUS_COLOR" &&
        ./scripts/smoke-test.sh http://127.0.0.1 &&
        ./scripts/smoke-test.sh "http://127.0.0.1:$TEST_PORT" &&
        save_state; then

        echo "SUCCESS: Previous deployment restored."
        echo "Active color: $ACTIVE_COLOR"
        return 0
    fi

    echo "CRITICAL: Rollback validation failed."
    return 1
}

deployment_failed() {
    echo "ERROR: Deployment failed."

    if ! restore_previous; then
        echo "CRITICAL: Manual intervention required."
    fi

    exit 1
}

echo "Active color: $ACTIVE_COLOR"
echo "Target color: $TARGET_COLOR"
echo "New image SHA: $NEW_TAG"

echo "Pulling target images..."

if ! compose pull \
    "frontend-$TARGET_COLOR" \
    "backend-$TARGET_COLOR"; then
    echo "ERROR: Image pull failed."
    echo "Existing deployment remains unchanged."
    exit 1
fi

echo "Updating inactive environment..."

if ! compose up -d --no-deps --wait --wait-timeout 180 \
    "backend-$TARGET_COLOR" \
    "frontend-$TARGET_COLOR"; then
    deployment_failed
fi

echo "Refreshing Nginx upstream addresses..."

if ! switch_traffic "$PREVIOUS_COLOR"; then
    deployment_failed
fi

echo "Testing inactive environment..."

if ! ./scripts/smoke-test.sh "http://127.0.0.1:$TEST_PORT"; then
    deployment_failed
fi

echo "Switching traffic to $TARGET_COLOR..."

if ! switch_traffic "$TARGET_COLOR"; then
    deployment_failed
fi

echo "Validating production endpoint..."

if ! ./scripts/smoke-test.sh http://127.0.0.1; then
    deployment_failed
fi

if ! monitor_production; then
    deployment_failed
fi

ACTIVE_COLOR="$TARGET_COLOR"

if ! save_state; then
    deployment_failed
fi

echo "SUCCESS: Production deployment completed."
echo "Active color: $ACTIVE_COLOR"
echo "Deployed SHA: $NEW_TAG"
