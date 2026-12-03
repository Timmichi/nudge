# The API image CI builds once per merge and pushes to ghcr.io/timmichi/nudge-api; staging and production run
# the same image by digest, and Railway never builds (plan.md, "Build once"). Build from the repo root:
#   docker build -f apps/api/Dockerfile --build-arg GIT_SHA=$(git rev-parse HEAD)$(git diff --quiet HEAD || echo -dirty) -t nudge-api .
# (The full SHA, as CI uses; "-dirty" marks uncommitted changes, so a local release never claims a clean commit.)
# Railway runs `node_modules/.bin/prisma migrate deploy` as the pre-deploy command, then this image's CMD,
# and sends traffic once /health/ready answers 200. Each deploy sets those service settings itself
# (scripts/railway-deploy.sh; plan.md, "The Railway service").

FROM node:22-slim@sha256:be979e5523c76fa4d5ca4ebd3099078f220aa47ec39c48ad5b5df9314debd6eb AS build
# Prisma reads the OpenSSL version to pick the matching schema engine.
RUN apt-get update && apt-get install -y --no-install-recommends openssl && rm -rf /var/lib/apt/lists/*
ENV COREPACK_ENABLE_DOWNLOAD_PROMPT=0
RUN corepack enable pnpm
WORKDIR /repo
COPY package.json pnpm-lock.yaml pnpm-workspace.yaml .nvmrc ./
COPY apps/api/package.json apps/api/
RUN pnpm install --frozen-lockfile --filter @nudge/api...
COPY apps/api apps/api
# Only dist/, prisma/ and prisma.config.ts ship (the "files" list in package.json), with production dependencies.
RUN pnpm --filter @nudge/api build \
 && pnpm --filter @nudge/api deploy --prod --legacy /out
# Fetch Prisma's schema engine now, so deploys never download a binary from the internet.
# prisma.config.ts requires DATABASE_URL; this placeholder is never connected to.
RUN cd /out && DATABASE_URL=postgresql://build-only@localhost/none node_modules/.bin/prisma version

FROM node:22-slim@sha256:be979e5523c76fa4d5ca4ebd3099078f220aa47ec39c48ad5b5df9314debd6eb
RUN apt-get update && apt-get install -y --no-install-recommends openssl && rm -rf /var/lib/apt/lists/*
# The commit this image was built from. CI passes it (deploy-staging.yml); a local build without it says "unknown".
# The label lets anyone read it from the image; RELEASE is what the API reports (Sentry's release, task 25).
ARG GIT_SHA=unknown
LABEL org.opencontainers.image.revision=$GIT_SHA \
      org.opencontainers.image.source=https://github.com/Timmichi/nudge
ENV NODE_ENV=production RELEASE=$GIT_SHA
WORKDIR /app
# Owned by root and read-only to the node user that runs the server: it can't rewrite its own code.
COPY --from=build /out ./
USER node
EXPOSE 3000
CMD ["node", "dist/server.js"]
