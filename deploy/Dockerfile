FROM oven/bun:1.3 AS build
WORKDIR /app
COPY package.json bun.lock tsconfig.base.json ./
COPY schema/package.json schema/
COPY shared/package.json shared/
COPY server/package.json server/
COPY web/package.json web/
RUN bun install --frozen-lockfile --ignore-scripts
COPY schema schema
COPY shared shared
COPY spec spec
COPY server server
COPY rules rules
COPY web web
RUN bun run --cwd web build

FROM oven/bun:1.3-slim
WORKDIR /app
COPY --from=build /app/node_modules node_modules
COPY --from=build /app/schema schema
COPY --from=build /app/shared shared
COPY --from=build /app/server server
COPY --from=build /app/rules rules
COPY --from=build /app/web/dist web/dist
COPY package.json ./
# `tabula user add <email>` inside the container.
RUN printf '#!/bin/sh\nexec bun /app/server/src/cli.ts "$@"\n' > /usr/local/bin/tabula && chmod +x /usr/local/bin/tabula
ENV NODE_ENV=production WEB_DIST=/app/web/dist PORT=8788
RUN mkdir -p /data && chown bun:bun /data
USER bun
EXPOSE 8788
CMD ["bun", "server/src/index.ts"]
