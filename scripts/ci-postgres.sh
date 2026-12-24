#!/usr/bin/env bash
# Starts the throwaway Postgres 17 that ci.yml's integration tests use, on port 5432. It asks two public mirrors of the
# official image in turn, because each sometimes refuses GitHub's shared machines (Docker Hub with 429 on 2026-12-16,
# Amazon with "Data limit exceeded" on 2026-12-23), and a "services:" container can only name one.
set -euo pipefail

image=public.ecr.aws/docker/library/postgres:17-alpine
pull() { docker pull --quiet "$image" || { docker pull --quiet mirror.gcr.io/library/postgres:17-alpine && docker tag mirror.gcr.io/library/postgres:17-alpine "$image"; }; }
for wait in 5 15 0; do
  # Under Amazon's name either way, so ops/staging/test-agent-role.sh finds it here instead of downloading it again.
  pull && break
  [ "$wait" -eq 0 ] && { echo "::error::Neither Amazon nor Google would give us the Postgres image."; exit 1; }
  sleep "$wait"
done

# GitHub's machines sometimes stall disk writes for seconds, and Postgres waits for the disk on every save, so tests
# timed out at random (PR #461's run, 2026-12-16). This database is thrown away after the run, so it needn't survive a
# crash: it doesn't wait for the disk.
docker run -d --name nudge-ci-postgres -p 5432:5432 \
  -e POSTGRES_DB=nudge_test -e POSTGRES_USER=nudge -e POSTGRES_PASSWORD=nudge-ci-only \
  "$image" -c fsync=off -c synchronous_commit=off -c full_page_writes=off >/dev/null
# Over TCP: while the image initialises, a temporary server listens on the socket only, then restarts.
for _ in $(seq 1 120); do
  docker exec nudge-ci-postgres pg_isready -h 127.0.0.1 -U nudge -d nudge_test -q && exit 0
  sleep 0.5
done
echo "::error::Postgres didn't start within 60 seconds."
docker logs nudge-ci-postgres
exit 1
