# Task Manager – Automated CI/CD & Blue-Green Deployment

A three-tier web application demonstrating an automated
software delivery lifecycle on AWS, from pull request
validation to controlled production deployment.

## Project Overview

The project implements:

- Automated code validation and unit testing.
- Docker image building and publishing to GHCR.
- Automated STAGE deployment and end-to-end testing.
- Manually triggered production promotion.
- Blue-Green deployment with Nginx traffic switching.
- Ten-minute post-switch health monitoring.
- Automatic and manual rollback.
- Infrastructure provisioning with Terraform.
- AWS authentication through OIDC.

## Architecture

```mermaid
flowchart TD
    DEV[Development Branch] --> PR[Pull Request]
    PR --> P1[Pipeline 1 - Code Validation]
    P1 --> MAIN[Main Branch]
    MAIN --> P2[Pipeline 2 - Build and Test]
    P2 --> GHCR[GitHub Container Registry]

    subgraph AWS["AWS Infrastructure - Terraform"]
        subgraph STAGE["EC2 - STAGE"]
            SN[Nginx] --> SF[React Frontend]
            SN --> SB[Express Backend]
            SB --> SD[(PostgreSQL)]
        end

        subgraph PROD["EC2 - PROD"]
            PN[Nginx - Traffic Switch]
            PN --> BF[Blue Frontend]
            PN --> BB[Blue Backend]
            PN --> GF[Green Frontend]
            PN --> GB[Green Backend]
            BB --> DB[(Shared PostgreSQL)]
            GB --> DB
        end
    end

    GHCR --> STAGE
    P2 -->|OIDC and SSM| STAGE
    STAGE --> E2E[Playwright E2E Tests]
    E2E --> P3[Pipeline 3 - Manual Promotion]
    GHCR --> PROD
    P3 -->|OIDC and SSM| PROD
    USERS[Application Users] --> PN
```

The infrastructure consists of two separate AWS EC2
instances in the eu-central-1 region.

- STAGE: Frontend, backend, PostgreSQL and Nginx.
- PROD: Blue and Green application environments,
  a shared PostgreSQL database and Nginx.

Both environments run independently using Docker Compose.

## Technology Stack

| Technology | Purpose |
|---|---|
| React | Frontend application |
| Node.js / Express | Backend REST API |
| PostgreSQL 15 | Persistent data storage |
| Docker | Application containerization |
| Docker Compose | Container orchestration |
| Nginx | Reverse proxy and traffic switching |
| GitHub Actions | CI/CD automation |
| GHCR | Docker image registry |
| Terraform | Infrastructure as Code |
| AWS EC2 | Application hosting |
| AWS IAM / OIDC | Temporary AWS authentication |
| AWS Systems Manager | Remote deployment execution |
| Playwright | Browser-based end-to-end testing |
| Bash | Deployment and rollback automation |

## Infrastructure as Code

Terraform provisions separate STAGE and PROD EC2
instances, security groups, IAM roles and policies.

Both instances use Ubuntu 24.04 and encrypted
EBS storage.

The EC2 user-data script automatically installs:

- Docker
- Docker Compose
- Git
- curl
- jq

Docker is enabled at system startup.

Terraform outputs provide instance identifiers,
public IP addresses, application URLs and SSH commands.

## CI/CD Pipelines

### Pipeline 1 – Pull Request Validation

Workflow: `.github/workflows/pr-checks.yml`

Triggered by pull requests targeting main.

Backend and frontend validation jobs run in parallel:

1. Checkout source code.
2. Configure Node.js 22.
3. Install dependencies using npm ci.
4. Execute linting.
5. Execute unit tests.
6. Build the frontend application.

If validation fails, a notification job attempts to
publish a comment on the pull request.

Required status checks protect the main branch.

### Pipeline 2 – Build, Publish and STAGE Deployment

Workflow: `.github/workflows/ci.yml`

Triggered by pushes to main or manual execution.

Build and test:

1. Prepare an isolated test environment.
2. Generate a temporary database password.
3. Build frontend and backend Docker images.
4. Start the application using Docker Compose.
5. Execute application smoke tests.
6. Authenticate to GHCR.
7. Tag and publish both Docker images.
8. Remove temporary containers and volumes.

Images receive two tags:

- Full Git commit SHA for version-specific deployments.
- latest for convenient access to the newest build.

STAGE deployment:

1. Authenticate to AWS using OIDC.
2. Execute the deployment script through AWS SSM.
3. Pull the SHA-tagged Docker images.
4. Start and validate the STAGE application.
5. Execute Playwright end-to-end tests.

Production promotion requires a successful Pipeline 2
run for the selected commit SHA.

### Pipeline 3 – Production Blue-Green Deployment

Workflow: `.github/workflows/deploy-blue-green.yml`

Manually triggered from the main branch.

Available operations:

- deploy: Promote a previously validated image SHA.
- rollback: Switch back to the previous environment.

Deployment workflow:

1. Validate the selected commit SHA.
2. Confirm successful Pipeline 2 execution.
3. Authenticate using the dedicated PROD IAM role.
4. Execute the production deployment script via SSM.
5. Identify the inactive application environment.
6. Pull and deploy the selected Docker images.
7. Execute smoke tests against the inactive environment.
8. Switch Nginx traffic to the new environment.
9. Validate the production endpoint.
10. Monitor application health for ten minutes.
11. Save the successful deployment state.

The production pipeline reuses existing Docker images
instead of rebuilding the application.

## Blue-Green Deployment

Production maintains two application environments:

| Environment | Components |
|---|---|
| Blue | Frontend and backend |
| Green | Frontend and backend |

Nginx routes public traffic to the active environment.

The inactive environment can be updated and tested
without replacing the currently active application.

Internal validation endpoints:

- Blue: 127.0.0.1:8081
- Green: 127.0.0.1:8082

Both environments use the same PostgreSQL database
and persistent Docker volume.

Deployment state is maintained in:

- runtime/deployment.env
- runtime/nginx/active.conf

Runtime files are excluded from Git.

## Monitoring and Rollback

After traffic switching, the deployment script
monitors the frontend and backend for 600 seconds.

Health checks run approximately every 60 seconds.

If validation fails, the script attempts to restore
the previous Nginx routing, image versions and
deployment state.

Manual rollback is available through Pipeline 3.

Deployment operations are protected against concurrent
execution using GitHub Actions concurrency controls
and a server-side flock lock.

Automated rollback tests cover two failure scenarios:

- Failure before traffic switching.
- Failure during post-switch monitoring.

Run the isolated mock tests with:

    bash tests/deployment/test-auto-rollback.sh pre-switch
    bash tests/deployment/test-auto-rollback.sh post-switch

These tests simulate failures without modifying
the live AWS production environment.

## Security

GitHub Container Registry authentication uses the
GitHub-provided GITHUB_TOKEN with packages: write
permission.

AWS authentication uses GitHub OIDC and temporary
credentials obtained through dedicated IAM roles.

STAGE and PROD have separate deployment roles.

AWS Systems Manager executes deployment commands
without requiring SSH private keys in GitHub Actions.

Additional security measures include:

- Restricted SSH access through security groups.
- Encrypted EBS volumes.
- IMDSv2 enforcement.
- Database credentials excluded from Git.
- Restricted permissions on environment files.
- Internal-only application and database container ports.

## Getting Started

### Local application

Prerequisites:

- Docker and Docker Compose
- Git
- Bash, curl and jq

Clone the repository:

    git clone https://github.com/vladc04/devops-project.git
    cd devops-project

Prepare the environment:

    cp .env.example .env
    chmod 600 .env

Replace the example database password before startup.

Start the application:

    docker compose up -d --build --wait

Execute smoke tests:

    bash scripts/smoke-test.sh

Stop the application:

    docker compose down

### AWS infrastructure

Prerequisites:

- Terraform
- AWS credentials with provisioning permissions
- An SSH key pair
- Required Terraform variable values

Review the infrastructure before applying:

    terraform -chdir=terraform init
    terraform -chdir=terraform validate
    terraform -chdir=terraform plan
    terraform -chdir=terraform apply

Additional setup includes cloning the repository
on each EC2 instance, creating environment files,
configuring GitHub environments and ensuring
access to the published container images.

Terraform provisioning alone does not complete
all application and GitHub configuration.

### GitHub Environments

STAGE variables:

- AWS_REGION
- AWS_ROLE_ARN
- EC2_INSTANCE_ID
- STAGE_URL

PROD variables:

- AWS_REGION
- AWS_ROLE_ARN
- EC2_INSTANCE_ID

Deployment environments are restricted to main.

## Repository Structure

    .github/workflows/   CI/CD workflows
    backend/             Express API and unit tests
    frontend/            React application and unit tests
    e2e/                 Playwright tests
    nginx/               Reverse proxy configuration
    scripts/             Deployment and rollback scripts
    terraform/           AWS infrastructure definitions
    tests/deployment/    Automated rollback mock tests
    docs/                Project documentation

Active deployment configurations:

- docker-compose.yml
- docker-compose.stage.yml
- docker-compose.bluegreen.yml

Legacy Compose configurations and placeholder
Jenkins and Kubernetes directories are retained
from earlier development stages.

They are not part of the active deployment architecture.

## Limitations and Future Improvements

This project is an educational DevOps implementation.

Current limitations:

- Blue and Green share one PostgreSQL database instead
  of replicating data between separate databases.
- Database schema changes must remain compatible with
  both application versions.
- Production uses a single EC2 instance and database.
- HTTPS and domain-based access are not configured.
- Production promotion is manually triggered without
  a separate required-reviewer approval gate.
- Automatic rollback failure scenarios are validated
  using mock tests rather than live AWS fault injection.
- Post-switch monitoring is limited to the deployment
  validation window.
- Zero downtime has not been formally benchmarked.

Potential future improvements:

- Continuous monitoring and automated self-healing.
- Prometheus and Grafana integration.
- HTTPS and certificate management.
- Database backups and disaster recovery.
- High-availability infrastructure.
- Automated rollback tests integrated into CI.
