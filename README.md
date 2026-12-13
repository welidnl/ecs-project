# Genea on AWS ECS Fargate

[![Terraform workflow](https://github.com/welidnl/ecs-project/actions/workflows/terraform.yml/badge.svg)](https://github.com/welidnl/ecs-project/actions/workflows/terraform.yml)
[![Docker workflow](https://github.com/welidnl/ecs-project/actions/workflows/docker.yml/badge.svg)](https://github.com/welidnl/ecs-project/actions/workflows/docker.yml)

Hosting the [Genea](https://github.com/genea-app/genea-app) app (a static, browser-based family tree builder that reads and saves GEDCOM files) on AWS ECS Fargate. The aim is a fully automated, reproducible deployment: infrastructure as code, a containerised app, and CI/CD with no long-lived AWS credentials.

**Status:** I deploy the stack on demand and tear it down between demos, so I'm not paying for it while it sits idle. When it is up, it runs at `tm.welidnl.com`. The screenshot below is from a live deployment.

![Live app screenshot](docs/Images/ecs-project-webpage-access.png)

## Contents

- [Architecture](#architecture)
- [How it works](#how-it-works)
- [Repo structure](#repo-structure)
- [CI/CD](#cicd)
- [Setup](#setup)
- [Teardown](#teardown)
- [Design decisions](#design-decisions)
- [What I learned](#what-i-learned)
- [Tech stack](#tech-stack)

## Architecture

![Architecture diagram](docs/Images/ecs-project-architecture.drawio.png)

A request takes this path:

1. Route 53 resolves `tm.welidnl.com` to the Application Load Balancer through an alias record.
2. Requests on port 80 get a 301 redirect to HTTPS. On port 443 the ALB terminates TLS using the ACM certificate, which is validated with DNS records in the same hosted zone.
3. The ALB forwards to the Fargate task on port 8080. The task runs in a private subnet, with no public IP, and only accepts traffic from the ALB's security group.
4. Outbound calls from the task, such as pulling the image from ECR, go through a NAT gateway.

## How it works

- **Container:** a multi-stage Dockerfile builds the image. nginx (`nginx-unprivileged`) serves the static Genea app on port 8080 using `nginx.conf`, which also has a `/health` endpoint.
- **Network:** one VPC with two public and two private subnets across `eu-west-2a` and `eu-west-2b`. Public subnets route out through an internet gateway, and private subnets route out through a NAT gateway.
- **Compute:** an ECS cluster that only uses the Fargate capacity provider. The service runs one task (1 vCPU, 3 GB) and can place it in either private subnet.
- **Load balancing:** the ALB sits in both public subnets. Its health check requests `/` every 30 seconds and expects a 200. A target is healthy after 2 passes and unhealthy after 3 failures.
- **DNS and TLS:** the `domain` module requests an ACM certificate for `tm.<domain>`, creates the DNS validation records, waits for validation, and adds the Route 53 alias record pointing at the ALB.
- **Logging:** the task sends its logs to a CloudWatch log group (`/ecs/ecs-project-genea`) with 30 days retention.
- **Images:** the ECR repository scans images on push. CI pushes each image with the commit SHA and `latest` tags.
- **IAM:** the task execution role (with `AmazonECSTaskExecutionRolePolicy`) lets ECS pull the image and write logs. A separate GitHub Actions role, created in `bootstrap/`, is assumed through OIDC.
- **State:** Terraform state is stored in S3 with state locking.

## Repo structure

```
.
├── .github/workflows/        # docker.yml, terraform.yml, destroy.yml
├── app/                      # Genea app source
├── docker/                   # Dockerfile
├── docs/Images/              # diagrams, screenshots
├── infrastructure/
│   ├── bootstrap/
│   │   ├── main.tf           # GitHub Actions OIDC role and its permissions
│   │   └── provider.tf
│   ├── modules/
│   │   ├── alb/              # Load balancer, target group, listeners, ALB security group
│   │   ├── domain/           # ACM certificate and Route 53 records
│   │   ├── ecr/              # Container registry for the app image
│   │   ├── ecs/              # Cluster, task definition, service, log group, task security group
│   │   ├── iam/              # Task execution role
│   │   └── vpc/              # Subnets, route tables, internet gateway, NAT gateway
│   ├── main.tf               # Wires the modules together
│   ├── provider.tf           # AWS provider and S3 backend
│   └── variables.tf
└── nginx.conf
```

## CI/CD

![CI/CD pipeline](docs/Images/ecs-project-successful-workflows.png)

| Workflow | What it does | Trigger |
|---|---|---|
| `docker.yml` | Lints the app with ESLint, builds the image, and pushes it to ECR tagged with the commit SHA and `latest` | Push to `main` that changes `app/`, `docker/`, `nginx.conf` or the workflow file, or run manually |
| `terraform.yml` | Runs TFLint, `terraform init`, `validate`, `plan` and `apply` | Push to `main` or pull request to `main` that changes `infrastructure/` or the workflow file, or run manually |
| `destroy.yml` | Runs `terraform destroy` | Run manually only |

**Authentication:** the workflows authenticate to AWS with GitHub's OIDC provider and `aws-actions/configure-aws-credentials`. Each run assumes an IAM role for the length of the run, so there are no access keys stored in GitHub secrets.

## Setup

### Prerequisites

- An AWS account.
- A domain with a public Route 53 hosted zone.
- The GitHub OIDC identity provider (`token.actions.githubusercontent.com`) already added to your AWS account. `bootstrap/` looks it up but does not create it.
- An S3 bucket for Terraform state. The code uses `terraform-state-welid` in `us-east-1`, set in both `provider.tf` files. Create your own and change the name if you fork this.
- Terraform 1.11 and AWS credentials, for running locally. The workflows use 1.11.0.

### 1. Bootstrap

Apply `infrastructure/bootstrap/` first, from your own machine:

```bash
cd infrastructure/bootstrap
terraform init
terraform apply
```

This creates the `ecs-project-github-actions` role that the workflows assume. The workflows can't authenticate to AWS until it exists, which is why it can't be part of the main pipeline. Once it has applied, copy the role's ARN into the `ROLE_ARN` repository variable (see step 2). The workflows read it from there.

### 2. Set the repository variables

In GitHub, go to Settings → Secrets and variables → Actions → Variables:

| Variable | Example | Used for |
|---|---|---|
| `REGION` | `eu-west-2` | AWS region. Keep it as `eu-west-2`, because the VPC module hard-codes the availability zones. |
| `DOMAIN_NAME` | `example.com` | Your base domain. The site is served at `tm.` plus this. |
| `PROJECT_NAME` | `ecs-project-genea` | Passed to Terraform as `project-name`. The modules currently fall back to their own default of the same value. |
| `AWS_ROLE_ARN` | `arn:aws:iam::123456789012:role/ecs-project-github-actions` | ARN of the role created by `bootstrap/`. The workflows assume it through OIDC. |
| `ECR_REPOSITORY` | `ecs-project-genea-ecr` | ECR repository name that `docker.yml` tags and pushes to. |

### 3. Deploy

Run the **Infra build workflow** from the Actions tab, or run Terraform locally:

```bash
cd infrastructure
terraform init
terraform apply -var="domain_name=example.com"
```

Then run the **ECR image workflow** to push the first image. The service starts with an empty ECR repository, so the task can't start until the image is there. ECS keeps retrying and starts the task once `latest` exists.

### 4. Check it worked

- In the ECS console, the service shows one running task and the target group shows the target as healthy.
- `curl -I http://tm.example.com` returns a 301 to HTTPS, and `curl -I https://tm.example.com` returns a 200.
- The app loads in the browser with a valid certificate.
- Logs appear in the CloudWatch log group `/ecs/ecs-project-genea`.

![Running healthchecks in terminal](docs/Images/ecs-project-healthcheck.png)
![ECS service with running tasks](docs/Images/ecs-project-running-service.png)

## Teardown

Run the **Destroy infra workflow** from the Actions tab, or run `terraform destroy` in `infrastructure/`. The ECR repository is set to force delete, so its images are removed with it. The bootstrap role and the state bucket stay in place. Run `terraform destroy` in `infrastructure/bootstrap/` if you want the role gone too.

## Design decisions

- **Fargate over EC2:** there are no instances to patch or scale, which suits a small static app.
- **Modular Terraform:** each part (VPC, ALB, ECS, ECR, IAM, domain) is its own module, wired together in the root `main.tf` with outputs and variables.
- **OIDC over stored access keys:** the workflows assume a role for each run, so there is nothing long-lived to rotate or leak.
- **Commit SHA image tags:** every image is pushed with its commit SHA as well as `latest`, so each image traces back to the commit that built it. The task definition still points at `latest` for now.

## What I learned

**A certificate belongs on the HTTPS listener only.** I first set the ACM `certificate_arn` on the HTTP listener, and that broke the Terraform apply. The HTTP listener only redirects to 443, so I moved the certificate to the HTTPS listener and left it off the HTTP one.

**OIDC failures can be intermittent.** One commit failed to assume the AWS role, then passed on a manual re-run a few minutes later. Nothing in the code had changed between the two runs, so it looked like a transient problem rather than a wrong trust policy. I added a debug step to `docker.yml` that prints the token's `sub` and `aud` claims, so I can check what AWS is being sent when it happens.

**Tag images with the commit SHA.** Tagging with the SHA as well as `latest` means I can always tell which commit an image came from, and roll back to an earlier one. Because the task definition uses `latest`, a new image is only picked up when the task restarts. The next step would be pointing the task definition at the SHA tag.

## Tech stack

- **Cloud:** AWS (ECS Fargate, ECR, ALB, VPC, Route 53, ACM, CloudWatch, IAM, S3 for Terraform state)
- **IaC:** Terraform (modular)
- **Containers:** Docker, nginx
- **CI/CD:** GitHub Actions with OIDC authentication
- **Linting:** TFLint, ESLint