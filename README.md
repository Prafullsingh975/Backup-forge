# 🔥 Backup-Forge

A containerized **MongoDB → S3 backup utility** designed to run as an AWS ECS scheduled task. It discovers all tenant databases automatically, dumps them with `mongodump` (gzip-compressed), uploads to S3, and reports any failures.

---

## Features

- ✅ Auto-discovers all non-system MongoDB databases
- ✅ Parallel backups (configurable concurrency)
- ✅ Retry logic per database (configurable attempts)
- ✅ Full structured logging (log file uploaded to S3 alongside backups)
- ✅ Failure reporting with non-zero exit on any error
- ✅ Packaged as a Docker image — no host dependencies needed

---

## Architecture

```
ECS Scheduled Task
      │
      ▼
 Docker Container (backup-forge)
      │
      ├── mongodump ──► MongoDB Atlas / Instance
      │                  (all non-system DBs, parallel, with retry)
      │
      └── aws s3 cp ──► s3://<S3_BUCKET>/<DATE>/
                         ├── <db1>/
                         ├── <db2>/
                         └── backup.log
```

---

## Prerequisites

- Docker
- AWS ECR repository (for image hosting)
- AWS ECS (for scheduling)
- MongoDB instance accessible from ECS
- S3 bucket for storing backups

---

## Environment Variables

| Variable | Description |
|---|---|
| `MONGO_URI` | Full MongoDB connection URI (e.g. `mongodb+srv://...`) |
| `S3_BUCKET` | Target S3 bucket name |
| `AWS_ACCESS_KEY_ID` | AWS access key (inject via ECS task secrets) |
| `AWS_SECRET_ACCESS_KEY` | AWS secret key (inject via ECS task secrets) |

> **Never commit credentials to source control.** Use ECS Task Definition secrets or AWS Secrets Manager.

---

## Backup Script Behavior (`backup.sh`)

| Setting | Default | Description |
|---|---|---|
| `MAX_PARALLEL` | `2` | Max concurrent `mongodump` jobs |
| `RETRIES` | `3` | Retry attempts per database |
| `SLEEP_BETWEEN` | `5s` | Delay between retries |

**Excluded databases:** `admin`, `local`, `config`, `sample_mflix`

---

## Build & Push to ECR

```bash
# Authenticate with ECR
aws ecr get-login-password --region ap-south-1 | \
  docker login --username AWS --password-stdin \
  708791793065.dkr.ecr.ap-south-1.amazonaws.com

# Build
docker build -t backup-forge .

# Tag
docker tag backup-forge:latest \
  708791793065.dkr.ecr.ap-south-1.amazonaws.com/backup-forge:latest

# Push
docker push \
  708791793065.dkr.ecr.ap-south-1.amazonaws.com/backup-forge:latest
```

---

## Running Locally (for testing)

```bash
docker run --rm \
  -e MONGO_URI="mongodb+srv://user:pass@cluster.mongodb.net" \
  -e S3_BUCKET="your-backup-bucket" \
  -e AWS_ACCESS_KEY_ID="..." \
  -e AWS_SECRET_ACCESS_KEY="..." \
  backup-forge
```

---

## S3 Backup Structure

```
s3://<S3_BUCKET>/
└── 2026-03-27/
    ├── tenant_abc/
    │   └── tenant_abc/ (mongodump output, gzipped)
    ├── tenant_xyz/
    │   └── tenant_xyz/
    └── backup.log
```

---

## ECS Setup (Summary)

1. Push the image to ECR (see above)
2. Create an ECS Task Definition:
   - Container image: ECR URI
   - Environment variables: inject `MONGO_URI`, `S3_BUCKET` via Secrets Manager
   - IAM Role: attach a policy with `s3:PutObject` on your backup bucket
3. Create an ECS Scheduled Task using EventBridge (e.g., daily at midnight)

---

## Files

| File | Description |
|---|---|
| `backup.sh` | Main backup script (parallel, with retry) |
| `sequential_backup.sh` | Alternative sequential script (tenant DBs only) |
| `Dockerfile` | Container definition |
| `.dockerignore` | Excludes credentials and dev files from image |

---
