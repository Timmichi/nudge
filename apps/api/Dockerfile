# The API image Railway builds (spec 001, step 6). Build from the repo root:
#   docker build -f apps/api/Dockerfile -t nudge-api .
# Railway runs `node_modules/.bin/prisma migrate deploy` as the pre-deploy command, then this image's CMD,
# and sends traffic once /health/ready answers 200 (settings in RUNBOOK.md).

FROM node:22-slim@sha256:be979e5523c76fa4d5ca4ebd3099078f220aa47ec39c48ad5b5df9314debd6eb AS build
ENV COREPACK_ENABLE_DOWNLOAD_PROMPT=0
RUN corepack enable pnpm
WORKDIR /repo
COPY package.json pnpm-lock.yaml pnpm-workspace.yaml .nvmrc ./
COPY apps/api/package.json apps/api/
RUN pnpm install --frozen-lockfile --filter @nudge/api...
COPY apps/api apps/api
RUN pnpm --filter @nudge/api build \
 && pnpm --filter @nudge/api deploy --prod --legacy /out \
 && cp -r apps/api/dist apps/api/prisma apps/api/prisma.config.ts /out/

FROM node:22-slim@sha256:be979e5523c76fa4d5ca4ebd3099078f220aa47ec39c48ad5b5df9314debd6eb
ENV NODE_ENV=production
WORKDIR /app
COPY --from=build --chown=node:node /out ./
USER node
EXPOSE 3000
CMD ["node", "dist/server.js"]
