FROM node:22-alpine

LABEL org.opencontainers.image.title="Store Catalog API" \
      org.opencontainers.image.version="1.1.0" \
      org.opencontainers.image.source="https://github.com/Josue04tn/sistema-distribuido995"

ENV NODE_ENV=production \
    NODE_OPTIONS="--require ./instrumentation.cjs"

WORKDIR /app

COPY package.json package-lock.json ./
RUN npm ci --omit=dev && npm cache clean --force

COPY --chown=node:node index.js init-db.js instrumentation.cjs ./
COPY --chown=node:node database ./database

USER node

EXPOSE 8080

CMD ["node", "index.js"]
