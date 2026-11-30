# Mejoras del sistema distribuido

La fuente autoritativa es [PLATFORM-MIGRATION-PLAN.md](./PLATFORM-MIGRATION-PLAN.md).
`[x]` significa que el diseño, los manifiestos o la documentación están listos;
`[ ]` indica trabajo pendiente o validación que debe hacerse en la máquina del
usuario. Docker Compose permanece como entorno local.

## 1. Superar el Compose de un solo host

- [x] Definir el despliegue multi-nodo con Kubernetes en
  [PROFILES.md](./docs/PROFILES.md), `k8s/base` y
  `clusters/{nano,dev,prod}`. El perfil `nano` es el predeterminado para 4 GB
  de RAM.
- [x] Enrutar el tráfico externo mediante ingress y TLS en
  [`k8s/base/ingress.yaml`](./k8s/base/ingress.yaml) y
  [SECURITY.md](./docs/SECURITY.md).
- [x] Usar descubrimiento de servicios, health-based routing, reinicios
  automáticos y escalado en `k8s/base/{api-deployment,web-deployment,hpa,pdb}.yaml`.
- [x] Mantener Docker Compose como entorno de desarrollo local en
  [README.md](./README.md).
- [x] Documentar que los VIP de Keepalived no dan HA a nivel de host y su retiro
  en [CUTOVER.md](./docs/CUTOVER.md).

## 2. Eliminar dependencias de datos de instancia única

- [x] Definir el replica set de MongoDB con operador (1 miembro en `lite`, 3 en
  `ha`) en `infrastructure/mongodb/cluster` y [PROFILES.md](./docs/PROFILES.md).
- [x] Definir Redis con un nodo de datos y 3 votantes Sentinel en `lite`, con
  operador en `ha`, en [PROFILES.md](./docs/PROFILES.md).
- [x] Decidir que la caché del catálogo es renovable: clave, TTL e invalidación
  en [QUEUES.md](./docs/QUEUES.md).
- [x] Documentar monitorización y plan de backup/restore de MariaDB en
  [OBSERVABILITY.md](./docs/OBSERVABILITY.md) y [RUNBOOK.md](./docs/RUNBOOK.md).
- [ ] **Ejecutar y repetir** las pruebas de restauración en el entorno del
  usuario; no se han realizado aquí.

## 3. Enrutamiento de base de datos consciente del cluster

- [x] Dejar de apuntar la API a `galera1`: `DB_HOST=maxscale-galera` en
  [`k8s/base/configmap.yaml`](./k8s/base/configmap.yaml).
- [x] Añadir MaxScale como proxy de base de datos en
  [`infrastructure/mariadb/cluster/base/maxscale.yaml`](./infrastructure/mariadb/cluster/base/maxscale.yaml).
- [x] Definir comportamiento de lectura/escritura con el router
  `readwritesplit` del servicio `rw-router`.
- [ ] Revisar los límites del pool (`connectionLimit: 10` en
  [`application/index.js`](./application/index.js)) al aumentar las réplicas
  del HPA.

## 4. Mejorar el comportamiento de la caché

- [x] Definir clave `store:products:cheapest` y TTL de 60 s en
  [QUEUES.md](./docs/QUEUES.md) y `application-config`.
- [x] Invalidar las claves afectadas con `catalog.changed` en
  [QUEUES.md](./docs/QUEUES.md).
- [x] Añadir protección contra estampida: *single-flight* en la API y
  `catalog.refresh` en el worker.
- [x] Mantener `/api/cache/clear` limitado a las claves `store:` de la
  aplicación, con validación del prefijo en
  [`worker/events.js`](./worker/events.js).

## 5. Observabilidad de producción

- [x] Instrumentar API, worker y propagación desde Nginx/OpenTelemetry en
  [OBSERVABILITY.md](./docs/OBSERVABILITY.md) y
  `application/instrumentation.cjs`, `worker/instrumentation.cjs`.
- [x] Recoger logs, métricas y trazas de forma central con OTel + LGTM en
  `infrastructure/observability`.
- [x] Añadir dashboards y alertas de latencia, errores, saturación, salud de
  datos y caché en
  [`grafana.yaml`](./infrastructure/observability/lgtm/grafana.yaml).
- [ ] Retirar la UI y la cabecera `X-Request-Trace`: se conservan por
  compatibilidad mientras se completa la UI con trazas del navegador.
- [x] Revisar el cableado actual en
  [`web/catalog.js`](./web/catalog.js), [`application/index.js`](./application/index.js)
  y [`docker-compose.yml`](./docker-compose.yml), documentado en
  [OBSERVABILITY.md](./docs/OBSERVABILITY.md).

## 6. Seguridad y operaciones

- [x] Crear el usuario MongoDB least-privilege `catalog_mongo` en
  [`mongodb.yaml`](./infrastructure/mongodb/cluster/base/mongodb.yaml).
- [x] Proteger Redis con autenticación y NetworkPolicies en
  [SECURITY.md](./docs/SECURITY.md).
- [x] Gestionar secretos fuera de `.env` con SOPS/age en
  [SECRETS.md](./docs/SECRETS.md).
- [x] Añadir TLS en el ingress público mediante cert-manager en
  [SECURITY.md](./docs/SECURITY.md).
- [x] Añadir basic-auth y rate limit en el ingress con Traefik en
  [`k8s/base/middlewares.yaml`](./k8s/base/middlewares.yaml).
- [ ] Adoptar migraciones versionadas: `init-db.js` es idempotente, pero aún no
  hay un sistema de migraciones.
- [x] Documentar procedimientos operativos y de recuperación en
  [RUNBOOK.md](./docs/RUNBOOK.md) y [CUTOVER.md](./docs/CUTOVER.md).
- [ ] Triar las **5 vulnerabilidades moderadas** de `npm audit`; no se afirma
  que las dependencias estén limpias.

## Orden sugerido (estado)

1. [x] Imágenes, Terraform y decisión de perfiles —
   [PROFILES.md](./docs/PROFILES.md), `infra/terraform/envs/{lite,dev,prod}`.
2. [x] Bootstrap de Flux y sus dependencias — `clusters/{dev,prod}`.
3. [x] Aplicaciones stateless, datos y proxies — `k8s/base`,
   `infrastructure/{mariadb,mongodb,redis}`.
4. [x] CI/CD — `.github/workflows/{ci.yml,release.yml,terraform.yml}` y
   [SECURITY.md](./docs/SECURITY.md).
5. [x] Observabilidad antes de colas — [OBSERVABILITY.md](./docs/OBSERVABILITY.md).
6. [x] RabbitMQ, worker y caché — [QUEUES.md](./docs/QUEUES.md).
7. [x] Endurecimiento y plan de corte — [SECURITY.md](./docs/SECURITY.md),
   [CUTOVER.md](./docs/CUTOVER.md); ejecución pendiente en el usuario.

## Estado

Los manifiestos se validan estáticamente con `kubectl kustomize`; su aplicación
en un clúster real queda pendiente en la máquina del usuario.
