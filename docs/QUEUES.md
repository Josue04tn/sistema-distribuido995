# Colas y caché

La topología se declara en
[`infrastructure/rabbitmq/topology/definitions.json`](../infrastructure/rabbitmq/topology/definitions.json)
y se importa con el Job
[`infrastructure/rabbitmq/topology/job.yaml`](../infrastructure/rabbitmq/topology/job.yaml).

## Topología

| Recurso | Nombre | Tipo / argumentos | Enrutamiento |
|---|---|---|---|
| Exchange | `catalog.events` | `topic`, `durable: true` | Claves de routing por caso de uso |
| Cola | `reviews.created` | quorum, `x-delivery-limit: 5` | `reviews.created` → `reviews.dlq` |
| Cola | `catalog.changed` | quorum, `x-delivery-limit: 5` | `catalog.changed` → `catalog.dlq` |
| Cola | `catalog.refresh` | quorum, `x-delivery-limit: 5` | `catalog.refresh` → `catalog.dlq` |
| DLQ | `reviews.dlq` | quorum, durable | Mensajes agotados de reseñas |
| DLQ | `catalog.dlq` | quorum, durable | Mensajes agotados de catálogo |

Todas las colas son duraderas. El API crea un *confirm channel* y espera
`waitForConfirms()`; los mensajes se publican con `persistent: true`. El worker
usa `prefetch: 1`, backoff exponencial y realiza `nack` sin requeue al agotar los
5 intentos, de modo que RabbitMQ aplica el dead-lettering.

## Casos de uso

| Caso | Productor | Consumidor | Resultado |
|---|---|---|---|
| Reseñas asíncronas | `POST /api/products/:sku/reviews` publica `reviews.created` | `worker` | Upsert idempotente por `_id` = event id; respuesta `202 queued` |
| Invalidación de caché | `POST /api/cache/clear` publica `catalog.changed` | `worker` | Borra solo claves con prefijo `store:` recibidas en `event.keys` |
| Calentamiento / *stampede* | Productor de `catalog.refresh` | `worker` | Recarga `store:products:cheapest` desde MariaDB |

El sobre de evento incluye `version: 1`. Para reseñas, `id` es un hexadecimal de
24 caracteres y `review` contiene `sku`, `reviewer`, `rating`, `comment` y
`createdAt` en ISO 8601. La API inyecta `traceparent`/`tracestate` en las
cabeceras junto con `x-idempotency-key`; el worker extrae el contexto y continúa
el span. El mensaje se publica con `messageId` igual al id del evento, y el
worker usa `updateOne(..., { upsert: true })` para que un redelivery no duplique
la reseña.

## Caché

| Parámetro | Valor |
|---|---|
| Clave | `store:products:cheapest` |
| TTL | 60 s (`EX: 60`) |
| Protección | *single-flight* en la API: los misses concurrentes comparten una consulta a MariaDB |
| Invalidación | `catalog.changed` elimina claves **scoped**, nunca claves arbitrarias |
| Calentamiento | `catalog.refresh` repuebla la clave desde MariaDB |

## Compose frente a Kubernetes

El API publica eventos **solo cuando `RABBITMQ_HOST` está definido**, como ocurre
en [`k8s/base/configmap.yaml`](../k8s/base/configmap.yaml). Sin RabbitMQ,
`docker compose up` conserva la escritura directa a MongoDB, por lo que el
entorno local sigue funcionando sin cambios.

## Comandos de verificación

```sh
# Estado del Job que importa la topología
kubectl -n store-catalog get job rabbitmq-topology
kubectl -n store-catalog logs job/rabbitmq-topology

# Revisar colas y profundidad (sustituir <pod> por el pod del broker)
kubectl -n store-catalog get pods | grep catalog-rabbitmq
kubectl -n store-catalog exec -it <pod> -- \
  rabbitmqctl list_queues name messages messages_ready consumers

# Seguir los eventos desde el worker
kubectl -n store-catalog logs deployment/catalog-worker -f
```

Las alertas de profundidad y DLQ están definidas en
[OBSERVABILITY.md](./OBSERVABILITY.md).

## Estado

Los manifiestos se validan estáticamente con `kubectl kustomize`; su aplicación
en un clúster real queda pendiente en la máquina del usuario.
