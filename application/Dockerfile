FROM node:22-alpine

LABEL org.opencontainers.image.title="Store Catalog API"
LABEL org.opencontainers.image.version="1.0.0"

ENV NODE_ENV=production

WORKDIR /app

COPY package.json package-lock.json ./

RUN npm ci --omit=dev && npm cache clean --force

COPY --chown=node:node index.js init-db.js ./

USER node

EXPOSE 8080

CMD ["node", "index.js"]