# Crenel website. Build context: the repository root, so the release notes in
# docs/releases are part of the build (Dokploy: Dockerfile "website/Dockerfile",
# context path ".").
FROM node:24-alpine AS build
WORKDIR /repo
COPY website/package.json website/package-lock.json website/
RUN cd website && npm ci
COPY docs/releases docs/releases
COPY website website
ARG SITE_URL
ENV SITE_URL=${SITE_URL}
# "Latest" and "Coming soon" come from GitHub Releases. Docker re-downloads this file on
# every build and reuses the cached build only when it is unchanged, so publishing a release
# always rebuilds the pages; a RUN step would be cached and keep "Coming soon" after a redeploy.
ADD https://api.github.com/repos/ayhangad/Crenel/releases?per_page=100 /repo/github-releases.json
ENV GITHUB_RELEASES_FILE=/repo/github-releases.json
RUN cd website && npm run build

# Dokploy routes traffic to port 80 by default (see website/README.md).
FROM nginx:1.29-alpine
RUN apk add --no-cache nodejs
COPY website/nginx.conf /etc/nginx/conf.d/default.conf
COPY website/security_headers.conf /etc/nginx/security_headers.conf
COPY --from=build /repo/website/dist /usr/share/nginx/html
COPY --from=build /repo/website/server /opt/pocket
COPY website/server/start.sh /docker-entrypoint.d/50-pocket.sh
EXPOSE 80
HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 \
  CMD wget -qO- http://127.0.0.1/ >/dev/null || exit 1
