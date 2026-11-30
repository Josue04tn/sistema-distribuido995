# Observabilidad

La pila sigue el plan de **OpenTelemetry + LGTM** (Loki, Tempo, Mimir y Grafana).
El colector se despliega en el namespace `observability` mediante
[`infrastructure/observability/collector`](../infrastructure/observability/collector)
y los backends mediante
[`infrastructure/observability/lgtm`](../infrastructure/observability/lgtm).

**Perfil `nano` (4 GB, por defecto):** el colector OTel permanece activo, pero
los backends LGTM están suspendidos para ahorrar ~600 Mi. Las señales se
exportan y pueden verificarse en los logs del colector (`stdout`), y el stack
completo se activa cambiando `suspend: false` en el Kustomization `lgtm` de
[`clusters/nano/platform.yaml`](../clusters/nano/platform.yaml) en equipos con
más RAM. La cadena Fase 6 queda así cableada y comprobable incluso en 4 GB.

## Flujo de señales

| Señal | Origen | Transporte | Destino |
|---|---|---|---|
| Trazas | API y worker (`application/instrumentation.cjs`, `worker/instrumentation.cjs`) y bundle de navegador `web/telemetry` | OTLP HTTP a `http://otel-collector.observability:4318` (`/v1/traces`) | Tempo |
| Métricas | SDK de Node y receiver `prometheus` del colector (scrape de RabbitMQ `:15692`) | OTLP HTTP `/v1/metrics` y remote write | Mimir |
| Logs | Agente OTel DaemonSet (`filelog`) y logs de Wazuh | OTLP gRPC al gateway / OTLP HTTP a Loki | Loki |

El gateway es un Deployment con el procesador `k8sattributes` (con RBAC de solo
lectura sobre pods, namespaces, nodos y workloads) que añade namespace,
deployment, pod y nodo a las señales. El agente es un DaemonSet que lee
`/var/log/pods` y envía los logs al gateway. `memory_limiter` y `batch` protegen
el perfil `lite`.

## Instrumentación de aplicaciones

- `application/instrumentation.cjs` carga `@opentelemetry/sdk-node` antes de
  `index.js` y exporta trazas y métricas cada 15 s. Añade atributos de servicio,
  versión y entorno desde `application-config`.
- `worker/instrumentation.cjs` hace lo mismo para `catalog-worker` y continúa el
  span del productor a partir de las cabeceras de RabbitMQ (ver
  [QUEUES.md](./QUEUES.md)).
- El proxy de Nginx en [`web/nginx-k8s.conf`](../web/nginx-k8s.conf) propaga
  `traceparent` y `tracestate` hacia la API.
- El bundle de navegador `web/telemetry` publica trazas del cliente en
  `/otlp/v1/traces`.
- La cabecera heredada `X-Request-Trace` se conserva **solo por compatibilidad**
  con la UI actual de [`web/catalog.js`](../web/catalog.js).

## Grafana

Los datasources y el dashboard se aprovisionan desde
[`infrastructure/observability/lgtm/grafana.yaml`](../infrastructure/observability/lgtm/grafana.yaml):

| Panel / alerta | Consulta clave | Umbral |
|---|---|---|
| RED: tasa de peticiones | `rate(http_server_request_duration_seconds_count{service_name="store-catalog-api"}[5m])` | — |
| Ratio 5xx | misma métrica filtrada por `http_response_status_code=~"5.."` | > 5 % durante 5 min |
| Latencia p95 | `histogram_quantile(0.95, ...)` | SLO por definir en el corte |
| Profundidad de colas | `rabbitmq_queue_messages{queue=~"reviews.created|catalog.changed|catalog.refresh"}` | > 100 en `reviews.created` durante 10 min |
| Mensajes en DLQ | `rabbitmq_queue_messages{queue=~".*dlq"}` | > 0 durante 5 min |

El panel de SLO cubre disponibilidad y p95; Nagios permanece como monitor
*black-box* externo, sin duplicar la alertización interna.

## Comandos

```sh
# Estado de la pila
kubectl -n observability get deploy,ds,svc

# Acceso local a Grafana (en la máquina del usuario)
kubectl -n observability port-forward svc/grafana 3000:3000
# Abrir http://localhost:3000

# Comprobar el endpoint OTLP del gateway desde un pod de la aplicación
kubectl -n store-catalog exec deployment/application -- \
  node -e 'fetch("http://otel-collector.observability:4318/").then(r=>console.log(r.status))'
```

## Estado

Los manifiestos se validan estáticamente con `kubectl kustomize`; su aplicación
en un clúster real queda pendiente en la máquina del usuario.
