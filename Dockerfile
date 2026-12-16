# syntax=docker/dockerfile:1@sha256:4edf897a3ffa55b89f906fc8cc78afdb3f1834cc9c7083565e611a8a7d5fe99e
# check=error=true

FROM node:24.24.0-alpine3.24@sha256:0a86784c21bbebb1d901d01fcfb06659da580c0d7e81a712d93e4fa2fb3a89f0 AS base

# Node uses its own bundled CA store. The OS store serves wget, apk and any
# tool that reads it. The base ships an older bundle; 20261020 removes the
# compromised eMudhra intermediates. The package floors fail the build if a
# vulnerable Alpine package returns.
RUN apk --no-cache upgrade \
 && apk --no-cache add tini 'ca-certificates-bundle>=20261020' \
    'busybox>=1.37.0-r32' 'libcrypto3>=3.5.10-r0' 'libssl3>=3.5.10-r0' 'zlib>=1.4-r0'

ENV HUSKY=0
WORKDIR /home/node/app

FROM base AS development
COPY package.json package-lock.json .npmrc ./
# uid 1000 is the base image's `node` user. The development image keeps the
# tree writable for it, as before, so nodemon and npm work inside it.
RUN chown -R 1000:1000 /home/node/app
USER 1000
RUN npm ci --no-audit --cache /tmp/.npm && rm -rf /tmp/.npm
COPY --chown=1000:1000 src ./src
EXPOSE 9091
# Node as PID 1 ignores SIGTERM, so tini runs as PID 1 and forwards it.
ENTRYPOINT ["/sbin/tini", "--"]
CMD ["node", "src/main.js"]

FROM base AS production
COPY package.json ./
# Mount package-lock.json and .npmrc so devDependency metadata stays out of
# the production layers. Drop npm, corepack, yarn and Node C headers afterward.
RUN --mount=type=bind,source=package-lock.json,target=package-lock.json \
    --mount=type=bind,source=.npmrc,target=.npmrc \
    npm ci --no-audit --omit=dev --cache /tmp/.npm \
 && rm -rf /tmp/.npm /root/.npm /usr/local/include/node \
    /usr/local/lib/node_modules/npm /usr/local/lib/node_modules/corepack \
    /usr/local/bin/npm /usr/local/bin/npx /usr/local/bin/corepack \
    /usr/local/bin/yarn /usr/local/bin/yarnpkg /opt/yarn*
COPY src ./src
# The app writes no files, so the production code stays root-owned.
USER 1000
EXPOSE 9091
ENTRYPOINT ["/sbin/tini", "--"]
CMD ["node", "src/main.js"]
