FROM node:22-alpine AS telemetry-builder

WORKDIR /telemetry
COPY telemetry/package.json telemetry/package-lock.json ./
RUN npm ci --ignore-scripts
COPY telemetry/index.js ./
RUN npm run build

FROM nginxinc/nginx-unprivileged:1.28-alpine

LABEL org.opencontainers.image.title="Store Catalog Web" \
      org.opencontainers.image.version="1.1.0" \
      org.opencontainers.image.source="https://github.com/Josue04tn/sistema-distribuido995"

COPY site1/index.html /usr/share/nginx/html/index.html
COPY catalog.css /usr/share/nginx/html/catalog.css
COPY catalog.js /usr/share/nginx/html/catalog.js
COPY --from=telemetry-builder /otel-browser.js /usr/share/nginx/html/otel-browser.js
COPY --from=telemetry-builder /otel-browser.js /usr/share/nginx/otel-browser.js
COPY nginx-k8s.conf /etc/nginx/conf.d/default.conf

USER 101

EXPOSE 8080

CMD ["nginx", "-g", "daemon off;"]
