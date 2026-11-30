#!/usr/bin/env bash
set -euo pipefail

IMAGE_TAG="${1:?Commit SHA is required}"

if [[ ! "$IMAGE_TAG" =~ ^[a-f0-9]{40}$ ]]; then
    echo "Invalid commit SHA"
    exit 1
fi

cd /home/ubuntu/devops-project

export IMAGE_TAG

echo "Deploying STAGE version: $IMAGE_TAG"

test -f .env

docker compose -p stage -f docker-compose.stage.yml pull

docker compose -p stage -f docker-compose.stage.yml up -d --wait

docker compose -p stage -f docker-compose.stage.yml restart nginx

docker compose -p stage -f docker-compose.stage.yml ps

./scripts/smoke-test.sh http://localhost

echo "STAGE deployment successful: $IMAGE_TAG"
