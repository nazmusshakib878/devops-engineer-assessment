FROM node:22.24.0-alpine3.24 AS build
WORKDIR /app
COPY app/ ./
RUN node --check server.js && node --test server.test.js

FROM alpine:3.24.4 AS runtime
LABEL org.opencontainers.image.title="DevOps assessment service" \
      org.opencontainers.image.version="1.0.0"
ENV NODE_ENV=production PORT=8080
WORKDIR /app
COPY --from=build /usr/local/bin/node /usr/local/bin/node
COPY --from=build /usr/lib/libstdc++.so.6* /usr/lib/
COPY --from=build /usr/lib/libgcc_s.so.1 /usr/lib/
COPY --from=build --chown=1000:1000 /app/server.js /app/server.js
USER 1000:1000
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 CMD node -e "require('http').get('http://127.0.0.1:'+process.env.PORT+'/health',r=>process.exit(r.statusCode===200?0:1)).on('error',()=>process.exit(1))"
CMD ["node", "server.js"]
