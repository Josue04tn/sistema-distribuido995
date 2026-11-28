FROM nginxinc/nginx-unprivileged:1.28-alpine

LABEL org.opencontainers.image.title="Store Catalog Web"
LABEL org.opencontainers.image.version="1.0.0"

COPY site1/index.html /usr/share/nginx/html/index.html
COPY catalog.css /usr/share/nginx/html/catalog.css
COPY catalog.js /usr/share/nginx/html/catalog.js

COPY nginx-k8s.conf /etc/nginx/conf.d/default.conf

USER 101

EXPOSE 8080

CMD ["nginx", "-g", "daemon off;"]