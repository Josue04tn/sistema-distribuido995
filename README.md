# Tienda distribuida de tres capas

Demo de una tienda estática servida por Nginx. El API Node.js consulta MariaDB
Galera para obtener los diez productos más baratos, cachea el resultado en Redis
y guarda reseñas en MongoDB. **Docker Compose continúa siendo el entorno de
desarrollo local**; la migración a Kubernetes se describe en
[PLATFORM-MIGRATION-PLAN.md](./PLATFORM-MIGRATION-PLAN.md).

## Arquitectura local (Compose)

```mermaid
flowchart LR
    browser[ Navegador ]
    subgraph edge["Capa de presentación"]
      plb["HAProxy + Keepalived<br/>VIP 172.30.0.250"]
      web1["Nginx webnode1"]
      web2["Nginx webnode2"]
      web3["Nginx webnode3"]
      plb --> web1 & web2 & web3
    end
    subgraph appnet["Capa de aplicación"]
      alb["HAProxy + Keepalived<br/>VIP 172.31.0.250"]
      app1["API app1"]
      app2["API app2"]
      app3["API app3"]
      alb --> app1 & app2 & app3
    end
    subgraph data["Capa de datos"]
      redis[("Redis caché")]
      galera[("MariaDB Galera")]
      mongo[("MongoDB reseñas")]
    end
    browser -->|HTTP :80| plb
    web1 & web2 & web3 --> alb
    app1 & app2 & app3 --> redis
    app1 & app2 & app3 --> galera
    app1 & app2 & app3 --> mongo
```

En un solo host, Compose publica el puerto 80 en el HAProxy maestro: el VIP no
mueve el mapeo de puerto durante un failover. Por eso es solo desarrollo local,
no una solución de HA a nivel de host.

## Ejecutar en local

```sh
cp .env.example .env      # sustituir las contraseñas de ejemplo
docker compose up --build
```

- Tienda: `http://localhost/`
- Nagios: `http://localhost:8088/`
- Productos: `http://localhost/api/products/cheapest`
- Reseñas: `GET|POST http://localhost/api/products/ST-001/reviews`
- Limpieza de caché: `POST http://localhost/api/cache/clear`

El iniciador `catalog-init` crea el esquema y los datos de ejemplo de forma
idempotente. La UI muestra la cabecera heredada `X-Request-Trace`, que se
conserva por compatibilidad junto a las trazas OpenTelemetry.

## Perfiles de Kubernetes

| Perfil | Uso | Clúster | RAM total | Configuración |
|---|---|---|---|---|
| `nano` (por defecto) | Equipo con 4 GB de RAM | K3s/k3d de un nodo; LGTM, Wazuh, cert-manager TLS, MetalLB y Kyverno suspendidos; OTel collector activo | 4 GB | [`k8s/overlays/nano`](./k8s/overlays/nano), [`clusters/nano`](./clusters/nano) |
| `lite` | Pruebas en equipo reducido | K3s/k3d de un nodo dentro de Docker, incluye Windows/Docker en el presupuesto | 6 GB | [`k8s/overlays/dev`](./k8s/overlays/dev), [`clusters/dev`](./clusters/dev) |
| `ha` | Hardware real | 3 nodos K3s con Terraform/libvirt, Longhorn, MetalLB, ACME y Kyverno | ≥16 GB | [`k8s/overlays/prod`](./k8s/overlays/prod), [`clusters/prod`](./clusters/prod) |

Detalles en [PROFILES.md](./docs/PROFILES.md).

Con `scripts/lite-up.sh EXPOSE_PORTS=yes`, la tienda del perfil `lite` queda en
`https://localhost:8443/` (el Ingress admite `store.local` y `localhost`) y el
OTLP/HTTP del collector en `https://localhost:4318/otlp`. El Ingress usa
basic-auth local; las credenciales se generan dentro del clúster y se documentan
en [SECRETS.md](./docs/SECRETS.md), nunca en el repositorio. Grafana se alcanza
con `kubectl -n observability port-forward svc/grafana 13000:3000`.

## Mapa del repositorio

| Ruta | Contenido |
|---|---|
| `k8s/base`, `k8s/overlays/{nano,dev,prod}` | Manifiestos de la aplicación (web, API, worker, ingress, HPA, PDB y NetworkPolicies) |
| `infrastructure/{namespace,mariadb,mongodb,redis,rabbitmq,observability,security}` | Infraestructura de clúster: operadores, datos, colas, telemetría y seguridad |
| `clusters/{nano,dev,prod}` | Entrypoints de Flux, image automation y notificaciones |
| `application`, `worker`, `web` | API, consumidor de colas y frontend, con arranque OpenTelemetry |
| `infra/terraform/envs/{nano,nano-flux,lite,lite-flux,dev,dev-flux,prod}` | Entornos Terraform para los perfiles |
| `.github/workflows/{ci.yml,release.yml,terraform.yml}` | CI/CD: pruebas/escaneo, publicación firmada y Terraform |
| `scripts/`, `nagios/` | Validación, arranque lite, backup/restore, caos y checks externos |
| `docs/` | Runbooks y guías de la migración |
| `pruebas/fase8/` | Evidencias reales de terminal de las pruebas P01–P13 |

## Validación estática

```sh
kubectl kustomize k8s/overlays/nano > /dev/null
kubectl kustomize clusters/nano > /dev/null
kubectl kustomize k8s/overlays/dev > /dev/null
kubectl kustomize k8s/overlays/prod > /dev/null
```

Los manifiestos ya fueron aplicados y probados en el clúster real `store-lite`
(perfil `lite`, 2 nodos) durante la Tarea #995. Las evidencias y resultados se
recogen en [INFORME-FASE8.md](./pruebas/fase8/INFORME-FASE8.md). Sigue pendiente
`terraform apply` porque el clúster se levantó con `scripts/lite-up.sh`.

## Documentación

| Guía | Contenido |
|---|---|
| [PROFILES.md](./docs/PROFILES.md) | Perfiles `nano`, `lite` y `ha`, tamaños y rutas |
| [SECRETS.md](./docs/SECRETS.md) | Secretos SOPS/age y sus claves |
| [QUEUES.md](./docs/QUEUES.md) | RabbitMQ, colas, DLQ y caché |
| [OBSERVABILITY.md](./docs/OBSERVABILITY.md) | OTel, LGTM, dashboards y alertas |
| [SECURITY.md](./docs/SECURITY.md) | PSA, redes, TLS, Wazuh y cadena de suministro |
| [RUNBOOK.md](./docs/RUNBOOK.md) | Despliegue, rollback, incidentes y respaldo |
| [CUTOVER.md](./docs/CUTOVER.md) | Corte paralelo, DNS, SLO y retiro de HAProxy |
| [EXECUTION-ORDER.md](./docs/EXECUTION-ORDER.md) | Orden sugerido, estado real de cada fase y pendientes |
| [INFORME-FASE8.md](./pruebas/fase8/INFORME-FASE8.md) | Pruebas P01–P13: comandos, métricas, evidencias y comparación Compose vs Kubernetes |

`npm audit` informa 5 vulnerabilidades de severidad moderada; están pendientes
de triaje y no se afirma que el árbol esté limpio.

## Estado

Los manifiestos se validan estáticamente con `kubectl kustomize` y ya fueron
aplicados y probados en el clúster real `store-lite` (2 nodos). Las evidencias
P01–P13 están en [INFORME-FASE8.md](./pruebas/fase8/INFORME-FASE8.md);
`terraform apply` sigue pendiente porque el clúster se levantó con
`scripts/lite-up.sh`.
