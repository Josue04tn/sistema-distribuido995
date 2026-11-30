# Corte a Kubernetes

El corte se hace **en paralelo**: Docker Compose sigue disponible como entorno
local y de respaldo mientras se valida K3s. Este documento es un plan; **no
registra pruebas en un clúster real**.

## Fases y compuertas

| Fase | Acción | Compuerta para avanzar |
|---|---|---|
| 0. Preparación | Validar manifiestos, secretos SOPS/age, imágenes firmadas y SLO definidos | `kubectl kustomize` limpio en `dev` y `prod`; secretos presentes |
| 1. Paralelo | Ejecutar Compose y K3s (`nano`) a la vez; comparar `/api/products/cheapest` y reseñas | Misma respuesta funcional en ambos caminos |
| 2. DNS | Desplazar pesos 5 % → 25 % → 50 % → 100 % hacia el ingress | Sin cambio en tasa de error ni p95 entre escalones |
| 3. SLO | Observar RED, 5xx, p95, profundidad de colas y DLQ en Grafana | 5xx < 5 %, p95 dentro del objetivo, DLQ sin mensajes nuevos |
| 4. Respaldo | Verificar backup/restore de MariaDB, MongoDB y `definitions.json` de RabbitMQ | Restauración correcta en entorno aislado |
| 5. Caos | Portar los escenarios de [`resilience-lab`](../resilience-lab/README.md): matar pod y nodo | SLO sostenido durante el escenario |
| 6. Retiro | Retirar HAProxy/Keepalived del camino productivo | Solo después de las fases 3-5 |
| 7. Rollback | `git revert` + reconciliación de Flux | Servicio estable en la revisión anterior |

## 1. Comparación de caminos

```sh
# Camino Compose (desarrollo / fuente de verdad anterior)
curl -fsS http://localhost/api/products/cheapest
curl -fsS http://localhost/api/products/ST-001/reviews

# Camino Kubernetes (en la máquina del usuario)
kubectl -n store-catalog port-forward svc/web 8080:80
curl -fsS http://localhost:8080/api/products/cheapest
curl -fsS http://localhost:8080/api/products/ST-001/reviews
```

Comprobar además que el API con `RABBITMQ_HOST` responde `202` al publicar una
reseña y que el worker la persiste una sola vez. Sin RabbitMQ, Compose mantiene
la escritura directa (ver [QUEUES.md](./QUEUES.md)).

## 2. DNS y SLO

- Los pesos se aplican en el proveedor DNS del usuario; el ingress de K3s
  termina TLS con el secreto `store-catalog-tls`.
- Cada escalón debe permanecer el tiempo suficiente para observar la ventana de
  5-10 min de las alertas de Grafana.
- Referencia: [OBSERVABILITY.md](./OBSERVABILITY.md). Si sube el ratio 5xx, la
  profundidad de `reviews.created` o los mensajes en DLQ, se detiene el cambio.

## 3. Respaldo y restauración

```sh
# Inventario de la topología antes del corte
curl -fsS -u "$RABBITMQ_USERNAME:$RABBITMQ_PASSWORD" \
  http://catalog-rabbitmq:15672/api/definitions > rabbitmq-definitions.json

# Restauración ilustrativa en entorno aislado
curl -fsS -u "$RABBITMQ_USERNAME:$RABBITMQ_PASSWORD" \
  -H 'content-type: application/json' -X PUT \
  --data-binary @rabbitmq-definitions.json \
  http://catalog-rabbitmq:15672/api/definitions
```

Para MariaDB y MongoDB, seguir el procedimiento de
[RUNBOOK.md](./RUNBOOK.md) y conservar los artefactos fuera del clúster.

## 4. Caos y retiro

1. Matar un pod `web`, `application` y `catalog-worker`; verificar recreación y
   continuidad de trazas.
2. En `ha`, apagar un nodo y comprobar reprogramación y volúmenes Longhorn. En
   `nano`/`lite`, documentar que no existe HA de nodo.
3. Solo tras superar las compuertas, quitar HAProxy/Keepalived del camino
   productivo; Compose puede conservarlos para desarrollo local.

## 5. Rollback

```sh
git revert <sha-del-cambio>
git push origin <rama>
flux reconcile kustomization flux-system --with-source
flux get kustomizations
```

Si el problema está en datos, restaurar el backup correspondiente antes de
reconciliar la configuración. Los CR stateful tienen `prune: false`.

## Estado

Los manifiestos se validan estáticamente con `kubectl kustomize`; su aplicación
en un clúster real queda pendiente en la máquina del usuario.
