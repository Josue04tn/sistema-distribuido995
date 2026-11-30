# Runbook operativo

Las rutinas aquí descritas se ejecutan en la máquina del usuario contra su
propio clúster. La autoridad de cambio es Git + Flux; evite `kubectl apply`
directo salvo en la verificación inicial de un secreto.

## 1. Validación y despliegue

```sh
# Validación estática antes de cualquier cambio
kubectl kustomize k8s/overlays/nano > /dev/null
kubectl kustomize clusters/nano > /dev/null
kubectl kustomize k8s/overlays/dev > /dev/null
kubectl kustomize k8s/overlays/prod > /dev/null

# Estado de la reconciliación
flux get kustomizations
flux get sources git

# Forzar reconciliación tras un merge o un cambio de secrets
flux reconcile kustomization flux-system --with-source
flux reconcile kustomization store-catalog --with-source
```

Orden de dependencias: `namespace → operadores → datos → colas → aplicaciones →
observabilidad/seguridad`, según [`clusters/nano/platform.yaml`](../clusters/nano/platform.yaml),
[`clusters/dev/platform.yaml`](../clusters/dev/platform.yaml) o
[`clusters/prod/platform.yaml`](../clusters/prod/platform.yaml). Comprobar
primero los CR de datos y el Job `rabbitmq-topology` antes de esperar que la API
esté Ready. En `nano`, los Kustomizations suspendidos (MetalLB, cert-manager,
LGTM, Wazuh, supply-chain) aparecen con `SUSPENDED=True` y es lo esperado.

## 2. Rollback

```sh
# Revertir el commit que introdujo el cambio y dejar que Flux reconcilie
git revert <sha>
git push origin <rama>
flux reconcile kustomization flux-system --with-source
flux get kustomizations
```

No revertir datos mediante Flux: los recursos stateful usan `prune: false`.
Para una reversión de datos, restaurar desde backup (sección 5) y después
sincronizar la configuración.

## 3. Pérdida de un nodo o pod

| Situación | Acción |
|---|---|
| Pod stateless caído | Kubernetes lo recrea; revisar `kubectl -n store-catalog get pods -o wide` y eventos |
| Nodo caído en `ha` | Comprobar `kubectl get nodes -o wide`; los pods se reprograman y Longhorn mantiene los volúmenes |
| Nodo caído en `nano`/`lite` | No hay HA: recuperar el nodo K3s/k3d y restaurar volúmenes `local-path` desde backup |
| Broker RabbitMQ caído | Las colas quorum mantienen el mensaje; esperar a que el operador restaure réplicas |

```sh
kubectl get nodes -o wide
kubectl -n store-catalog get pods -o wide
kubectl describe pod <pod>
```

## 4. Backlog de colas y DLQ

```sh
kubectl -n store-catalog logs deployment/catalog-worker -f
kubectl -n store-catalog exec -it <pod-rabbitmq> -- \
  rabbitmqctl list_queues name messages consumers

# Escalar temporalmente el consumidor (perfil ha)
kubectl -n store-catalog scale deployment/catalog-worker --replicas=3
```

Si aparecen mensajes en `reviews.dlq` o `catalog.dlq`, identificar el evento con
el `messageId`/`x-idempotency-key`, corregir la causa, republicar y vaciar la DLQ
solo después de verificar la idempotencia. Ver [QUEUES.md](./QUEUES.md).

## 5. Backup y restauración

| Sistema | Procedimiento |
|---|---|
| MariaDB | `mariadb-dump` desde el endpoint `maxscale-galera`; guardar fuera del clúster y probar restauración en entorno aislado |
| MongoDB | `mongodump` contra `mongodb-rs` con el usuario `catalog_mongo`; verificar el replica set antes de restaurar |
| RabbitMQ | Exportar `/api/definitions` con el usuario de `catalog-rabbitmq-default-user`; la topología versionada está en [`definitions.json`](../infrastructure/rabbitmq/topology/definitions.json) |
| Secretos | Conservar los manifiestos cifrados y la clave age fuera del repositorio; ver [SECRETS.md](./SECRETS.md) |

```sh
# Comando ilustrativo: sustituir <pod> y la ruta por el destino del operador
kubectl -n store-catalog exec <pod-mariadb> -- \
  mariadb-dump -u root -p store > backup-store.sql
```

Las pruebas de restauración y el corte completo se planifican en
[CUTOVER.md](./CUTOVER.md); **no se han ejecutado en este entrega**.

## 6. Rotación de secretos e incidente de seguridad

1. Actualizar y cifrar el manifiesto con SOPS; aplicarlo en el namespace correcto.
2. Reiniciar los consumidores (`rollout restart`) y comprobar los logs.
3. Ante una alerta de Wazuh, buscar el evento en Loki/Grafana, aislar el pod
   mediante NetworkPolicy y conservar los logs para el análisis.
4. Registrar hallazgos y acciones; no desactivar reglas de forma permanente.

## Referencias rápidas

| Necesidad | Documento |
|---|---|
| Elegir perfil | [PROFILES.md](./PROFILES.md) |
| Topología y caché | [QUEUES.md](./QUEUES.md) |
| Trazas, métricas y logs | [OBSERVABILITY.md](./OBSERVABILITY.md) |
| Endurecimiento | [SECURITY.md](./SECURITY.md) |
| Migración de tráfico | [CUTOVER.md](./CUTOVER.md) |

## Estado

Los manifiestos se validan estáticamente con `kubectl kustomize`; su aplicación
en un clúster real queda pendiente en la máquina del usuario.
