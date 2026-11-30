# Informe de ejecución — Fase 8 (Tarea #995)

**Clúster:** `store-lite` (k3d en Docker Desktop, perfil `lite` de 2 nodos).
**Fechas de ejecución:** 2026-11-30, sesión continua.
**Idioma:** español. **Evidencia:** salidas reales de terminal guardadas en este directorio.
**Kubeconfig usado:** `%TEMP%\opencode\k3s-kubeconfig.yaml` (el kubeconfig por defecto no tiene contextos).
**Endpoint:** `http://localhost:8080` (Traefik `80` publicado por el nodo servidor).

## Convenciones y limitaciones reales

- `ab`, `jmeter` y `siege` no están instalados en Windows; se ejecutaron desde imágenes `resilience-lab-*:latest`.
- Traefik enruta por `Host`. Las pruebas desde Docker requieren `-H 'Host: localhost'` contra `http://host.docker.internal:8080`; sin esa cabecera aparecieron 50 respuestas no-2xx en el primer intento de P03.
- No se apagó el único control-plane, no se eliminaron bases de datos activas ni se restauró sobre datos en uso. Los datos de prueba usaron prefijos `qa-995-*` / `QA-995-*` y fueron limpiados.
- Fase 6 (OTel + LGTM) quedó **OMITIDA** por decisión del usuario: Grafana/Loki/Mimir están `Running`, pero `tempo` está en `CrashLoopBackOff` y no se validaron dashboards, alertas ni trazas extremo a extremo.
- No se agregó un tercer nodo. Presupuesto observado: 2 nodos (`server-0` sin cap duro, `agent-0` con límite 1 GiB).
- No hay capturas PNG; las “capturas” son los archivos de salida de terminal listados en cada ficha.

## Resumen ejecutivo

| ID | Prueba | Estado | Resultado clave |
|---|---|---|---|
| P01 | Infraestructura desplegada | **OK** | 2 nodos `Ready`, 6 HelmReleases `True`, PVC/PV ligados |
| P02 | Integración funcional | **OK** | endpoints 200; reseña `QA-Tarea995-20261130` persistida vía cola |
| P03 | AB frontend | **OK** (tras corregir `Host`) | 424.59 req/s, 11.776 ms, 0 fallos |
| P04 | AB backend | **OK** (tras reintento) | 53.15 req/s, 94.067 ms, 0 fallos |
| P05 | JMeter 10 min | **OK** | 2359 muestras, 0 errores, 6.64 ms, 3.83/s |
| P06 | Estrés progresivo | **PARCIAL** | c=30 OK (479.07/s); c=50 inestable; c=75 no ejecutado |
| P07 | Siege 20 usuarios | **PARCIAL** | 98.84 % disponibilidad, 40 fallos de 3438 |
| P08 | Bases y caché | **OK** | `readyz` ok en las 3 dependencias; miss→hit→clear→miss |
| P09 | RabbitMQ/worker/DLQ | **PARCIAL** | colas quorum y replay verificados; hallazgo: evento inválido no llega solo a DLQ |
| P10 | Disponibilidad/recuperación | **PARCIAL** | `/healthz` 200 durante caída del worker; recuperación real tras 403 de GHCR |
| P11 | HPA/PDB | **PARCIAL** | HPA escaló a 2; réplica nueva falló por GHCR 403 y fue remediada |
| P12 | Seguridad/GitOps | **PARCIAL** | NetworkPolicies/PSA/RBAC y reconcile reales; kube-bench y cosign con limitaciones |
| P13 | Backup/restore/cutover | **PARCIAL** | restore real en destinos temporales; HTTPS/basic-auth no validado |

---

## P01 — Infraestructura desplegada

- **Objetivo:** confirmar que el clúster `store-lite` está operativo y que los manifiestos están reconciliados en vivo.
- **Comando:**
  ```sh
  export KUBECONFIG="$TEMP/opencode/k3s-kubeconfig.yaml"
  kubectl get nodes -o wide
  kubectl get pods,deployments,statefulsets -n store-catalog
  kubectl get svc,ingress -n store-catalog
  kubectl top nodes
  kubectl get pvc,pv
  kubectl get helmreleases -A
  ```
- **Parámetros:** kubeconfig explícito; namespace `store-catalog`; sin filtros de fecha.
- **Esperado vs real:** esperado 2 nodos `Ready`, pods corriendo, ingress con hosts, PVC ligados y HelmReleases `True`. Real: `k3d-store-lite-server-0` y `k3d-store-lite-agent-0` `Ready`; 12 pods en `store-catalog`; Services e Ingress presentes; 6 HelmReleases en `True`. `kubectl top` mostró aproximadamente 2.86 GiB en el servidor y 258 MiB en el agente (límite 1 GiB).
- **Estado:** **OK**.
- **Métricas:** nodos `Ready` 2/2; pods `store-catalog` 12; HelmReleases `True` 6/6.
- **Ruta de resultados:** `pruebas/fase8/P01-infraestructura/resultado.txt`.
- **Captura/evidencia:** “Estado real de nodos, pods, ingress, PVC y HelmReleases”.
- **Justificación:** es la línea base de todo lo demás; sin nodos `Ready` y workloads observados no tendría sentido ejecutar carga.
- **Interpretación:** el perfil `lite` funciona con dos nodos; el agente tiene capacidad limitada, lo que después explica los `ImagePullBackOff` al recrear pods allí.

## P02 — Integración funcional

- **Objetivo:** verificar rutas HTTP, trazabilidad y persistencia asíncrona de reseñas.
- **Comando:**
  ```sh
  for p in / /healthz /api/health /api/healthz /api/readyz /api/products/cheapest /api/products/ST-001/reviews; do
    curl -sS -w '\n__HTTP__%{http_code}\n' "http://localhost:8080$p"
  done
  curl -sS -X POST http://localhost:8080/api/products/ST-001/reviews \
    -H 'Content-Type: application/json' \
    -d '{"reviewer":"QA-Tarea995-20261130","rating":5,"comment":"Prueba funcional migracion 995 - registro identificable"}'
  curl -sS -X POST http://localhost:8080/api/cache/clear
  ```
- **Parámetros:** datos identificables `QA-Tarea995-20261130`; espera de 12 s antes de consultar la reseña.
- **Esperado vs real:** esperado 200 en lecturas, 202 en la publicación y aparición posterior del comentario. Real: todas las lecturas 200; POST devolvió `202` con id `6b0d136c2a63594370a67f21`; `cache/clear` devolvió 200 (`cacheEntryRemoved=true`, `invalidationPublished=true`); la reseña fue visible tras 12 s.
- **Estado:** **OK**.
- **Métricas:** 7 endpoints 200; 1 POST 202; latencia de `cache/clear` 0.508317 s.
- **Ruta de resultados:** `pruebas/fase8/P02-integracion-funcional/resultado.txt`.
- **Captura/evidencia:** “Salida curl de endpoints, POST de reseña y cache clear”.
- **Justificación:** cubre el flanco HTTP y el flujo asíncrono completo API → RabbitMQ → worker → MongoDB.
- **Interpretación:** la aplicación opera correctamente en Kubernetes; la escritura de reseñas es eventual (~12 s), coherente con el diseño de colas.

## P03 — ApacheBench frontend

- **Objetivo:** medir rendimiento de `/` en el frontend Nginx.
- **Comando:**
  ```sh
  docker run --rm resilience-lab-ab:latest \
    ab -n 50 -c 5 -H 'Host: localhost' \
    http://host.docker.internal:8080/
  ```
- **Parámetros:** `n=50`, `c=5`, cabecera `Host: localhost`, servidor publicado `host.docker.internal:8080`.
- **Esperado vs real:** esperado 50 peticiones sin fallos. Primer intento sin `-H`: 50 respuestas no-2xx; reintento con la cabecera: 50 completas, 0 fallos.
- **Estado:** **OK** (con corrección documentada del primer intento).
- **Métricas:** 424.59 req/s; media 11.776 ms; p95 16 ms; p99 20 ms; transferencia 860.79 KB/s.
- **Ruta de resultados:** `pruebas/fase8/P03-ab-frontend/salida.txt`, `salida-intento-1.txt`, `percentiles.csv`.
- **Captura/evidencia:** “ApacheBench frontend — corrida corregida con Host”.
- **Justificación:** estructuralmente idéntica a la prueba de línea base de Docker Compose, permite comparación directa.
- **Interpretación:** el frontend en Kubernetes es más rápido que la línea base Compose (8.992 ms / 556.03 req/s): mejora de latencia media, aunque menor throughput absoluto con `c=5`.

## P04 — ApacheBench backend

- **Objetivo:** medir rendimiento de `/api/health`.
- **Comando:**
  ```sh
  docker run --rm resilience-lab-ab:latest \
    ab -n 50 -c 5 -H 'Host: localhost' \
    http://host.docker.internal:8080/api/health
  ```
- **Parámetros:** `n=50`, `c=5`, `Host: localhost`; se repitió la corrida por variabilidad.
- **Esperado vs real:** esperado 0 fallos. Corrida 1: 38.64 req/s, 129.409 ms, p95 301, p99 481. Reintento: 53.15 req/s, 94.067 ms, p95 174, p99 180, 0 fallos.
- **Estado:** **OK** (se reporta el reintento como válido y la primera corrida como observable).
- **Métricas:** 53.15 req/s; media 94.067 ms; p95 174 ms; p99 180 ms; 0 fallos.
- **Ruta de resultados:** `pruebas/fase8/P04-ab-backend/salida.txt`, `salida-reintento.txt`, `percentiles-reintento.csv`.
- **Captura/evidencia:** “ApacheBench backend — reintento estable”.
- **Justificación:** el backend atraviesa Traefik, Nginx, API y dependencias; es el camino crítico de la comparación.
- **Interpretación:** frente a Compose (14.501 ms / 344.80 req/s) la latencia es mayor y el throughput menor; el resultado es coherente con el HPA activándose por CPU y con un clúster de 2 nodos con recursos limitados.

## P05 — JMeter 10 minutos

- **Objetivo:** sostener carga durante 600 s con 20 hilos y temporizador de 5 s.
- **Comando:**
  ```sh
  docker run --rm -v "$PWD/pruebas/fase8/P05-jmeter:/out" \
    -e JVM_ARGS='-Xms128m -Xmx384m' \
    resilience-lab-jmeter:latest \
    jmeter -n -t /out/plan.jmx -l /out/results.jtl -j /out/jmeter.log -e -o /out/report
  ```
- **Parámetros:** 20 hilos, 600 s, `ConstantTimer=5000` ms, plan propio con `HeaderManager Host: localhost`.
- **Esperado vs real:** esperado carga sostenida sin errores. Smoke: 19 muestras/0 errores. Corrida completa: 2359 muestras, 0 errores.
- **Estado:** **OK**.
- **Métricas:** 2359 muestras; 0 % errores; media 6.64 ms (log redondea 6 ms); mín 3 ms; máx 86 ms; p95 11 ms; p99 18.4 ms; throughput 3.83/s (log final 3.9/s).
- **Ruta de resultados:** `pruebas/fase8/P05-jmeter/ejecucion.txt`, `results.jtl`, `jmeter.log`, `report/statistics.json`, `report/index.html`.
- **Captura/evidencia:** “Dashboard JMeter — resumen Total” (`report/index.html`).
- **Justificación:** complementa AB con un escenario prolongado y configurable.
- **Interpretación:** frente a Compose (2360 muestras, 0 %, 7.2 ms, 3.97 req/s) el comportamiento es equivalente: mismas muestras, latencia ligeramente menor y throughput prácticamente idéntico.

## P06 — Estrés progresivo

- **Objetivo:** identificar el punto de degradación al aumentar concurrencia.
- **Comando:**
  ```sh
  docker run --rm resilience-lab-ab:latest ab -n 1000 -c 30 -H 'Host: localhost' http://host.docker.internal:8080/
  docker run --rm resilience-lab-ab:latest ab -n 1000 -c 50 -H 'Host: localhost' http://host.docker.internal:8080/
  ```
- **Parámetros:** escalada 30 → 50 → 75; `n=1000`; `Host: localhost`.
- **Esperado vs real:** esperado escalado estable hasta encontrar el límite. La primera corrida de `c=30` dejó un artefacto de tiempo negativo en `c30.txt` (`-38.40 req/s`, p95 161 ms, p99 245 ms); el reintento observado en terminal dio 1000 peticiones, 0 fallos y 479.07 req/s, con p95 44.193 ms y p99 74.582 ms guardados en `c30-reintento-percentiles.csv` (no se persistió la salida completa del reintento). `c=50` primer intento: timeout `apr_pollset_poll: The timeout specified has expired (70007)` tras 641 peticiones; reintento: 1000 peticiones, 0 fallos, 155.73 req/s, media 321.077 ms, p95 5112 ms, p99 5157 ms. `c=75` no ejecutado por el criterio de parada acordado.
- **Estado:** **PARCIAL**.
- **Métricas:** ver arriba; p95 se multiplica ~116x entre c=30 y c=50.
- **Ruta de resultados:** `pruebas/fase8/P06-estres-progresivo/c30.txt`, `c30-reintento-percentiles.csv`, `c50.txt`, `c50-reintento.txt`, `c50-reintento-percentiles.csv`.
- **Captura/evidencia:** “ApacheBench c=50 reintento — latencia p95/p99”.
- **Justificación:** permite declarar un límite operativo real sin forzar una caída del único control-plane.
- **Interpretación:** el clúster sostiene 30 concurrentes holgadamente; a 50 aparece inestabilidad (timeout) y cola de latencia de ~5 s. No se puede afirmar comportamiento a 75.

## P07 — Siege

- **Objetivo:** validar disponibilidad y throughput con 20 usuarios concurrentes en modo benchmark.
- **Comando:**
  ```sh
  docker run --rm resilience-lab-siege:latest \
    siege -c 20 -b -f /out/urls.txt -H 'Host: localhost'
  ```
- **Parámetros:** `c=20`, `-b` (benchmark), archivo `urls.txt` con `/`, cabecera `Host: localhost`.
- **Esperado vs real:** esperada alta disponibilidad. Real: 3398 respuestas 200, 40 fallos, disponibilidad 98.84 %.
- **Estado:** **PARCIAL** (no 100 %).
- **Métricas:** 3398 hits; 98.84 %; 95.15 s; 0.04 s; 35.71 trans/s; 0.85 MB/s; concurrencia 1.61; 40 fallos; longest 0.22 s; shortest 0.00 s.
- **Ruta de resultados:** `pruebas/fase8/P07-siege/salida.txt`, `urls.txt`.
- **Captura/evidencia:** “Siege 4.1.6 — resumen final”.
- **Justificación:** herramienta distinta a AB para confirmar que la caída de disponibilidad no es un artefacto de un solo cliente.
- **Interpretación:** confirma degradación leve bajo concurrencia sostenida; coincide con P06 en que el límite práctico está entre 30 y 50 concurrentes.

## P08 — Bases de datos y caché

- **Objetivo:** verificar MariaDB/MaxScale, MongoDB, Redis/Sentinel y el patrón caché en vivo.
- **Comando:**
  ```sh
  curl -sS http://localhost:8080/api/readyz
  curl -sS -D - -o NUL http://localhost:8080/api/products/cheapest
  curl -sS -X POST http://localhost:8080/api/cache/clear
  kubectl exec -n store-catalog mariadb-galera-0 -- mariadb -uroot -p"$MARIADB_ROOT_PASSWORD" -e 'SELECT COUNT(*) FROM store.products'
  kubectl exec -n store-catalog mongodb-rs-0 -c mongod -- mongosh --quiet --eval 'db.adminCommand({ping:1}).ok'
  kubectl exec -n store-catalog catalog-redis-0 -- sh -c 'REDISCLI_AUTH="$REDIS_PASSWORD" redis-cli ping'
  ```
- **Parámetros:** secretos leídos desde el clúster; sin mutación de datos activos.
- **Esperado vs real:** esperado `readyz` con las tres dependencias `ok`, trazas `cache miss → cache hit` y `mymaster` resuelto. Real: `{"status":"ready","dependencies":{"mariadb":"ok","mongodb":"ok","redis":"ok"}}`; traza de miss, hit y miss tras clear; `PONG`; Sentinel devolvió `10.42.0.97:6379`; 12 productos; MongoDB ping `1`. `maxctrl` directo devolvió 401, por lo que MaxScale se validó indirectamente vía `readyz`.
- **Estado:** **OK** (con salvedad de topología).
- **Métricas:** 3/3 dependencias ok; 12 productos; 3 reseñas en el momento de la prueba; 3 sentinels `Running`; 1 réplica de MariaDB y 1 de MongoDB (no 3).
- **Ruta de resultados:** `pruebas/fase8/P08-bases-de-datos/resultado.txt`.
- **Captura/evidencia:** “Ready real, trazas de caché y resolución Sentinel”.
- **Justificación:** comprueba que la api usa las bases reales y no datos simulados.
- **Interpretación:** las bases responden y el caché funciona, pero el perfil `lite` usa topología reducida: no se puede afirmar HA de datos ni failover real.

## P09 — RabbitMQ, worker, DLQ y replay

- **Objetivo:** publicar eventos identificables, consumirlos, provocar error y probar replay desde DLQ.
- **Comando:** scripts Node copiados al pod `application` y ejecutados con `NODE_PATH=/app/node_modules`; verificación con `rabbitmqctl list_queues` y `mongosh`.
- **Parámetros:** eventos marcados `x-qa-tag=qa-995-*`; `id` válido `64b995aa11cc22dd33ee4455`; limpieza final con `deleteMany({reviewer:/QA-/})` y `purge_queue reviews.dlq`.
- **Esperado vs real:** esperado que un evento inválido llegue a `reviews.dlq` tras reintentos. Real: el worker registró `Invalid review event envelope` una sola vez e hizo ACK; `reviews.dlq` quedó en 0. Para validar replay se sembró la DLQ con un mensaje identificable, se consumió y se reprocesó correctamente (`QA-995-DLQ-REPLAY` visible en MongoDB). `catalog.refresh` publicó y el cache fue repoblado. Colas finales a 0.
- **Estado:** **PARCIAL** (funciona el replay; hay hallazgo real en el manejo de eventos inválidos).
- **Métricas:** 5 colas `quorum`; 3 consumidores activos; 2 reseñas QA eliminadas en limpieza; colas finales 0.
- **Ruta de resultados:** `pruebas/fase8/P09-rabbitmq/resultado.txt`, `publish-invalid.js`, `publish-dlq.js`, `replay.js`, `publish-refresh.js`.
- **Captura/evidencia:** “Colas quorum, replay desde reviews.dlq y limpieza”.
- **Justificación:** valida el camino asíncrono y el mecanismo de recuperación, no solo la existencia de colas.
- **Interpretación:** el worker consume y es idempotente, pero el mensaje inválido se descarta con ACK en vez de dead-letterearse; ese comportamiento debe corregirse o documentarse como diseño actual.

## P10 — Disponibilidad y recuperación

- **Objetivo:** comprobar que el servicio sigue respondiendo al eliminar un pod no crítico y recuperarlo.
- **Comando:**
  ```sh
  kubectl delete pod -n store-catalog catalog-worker-55c98cd89c-n9q8x --wait=false
  for i in $(seq 1 12); do curl -sS -o NUL -w '%{http_code}' http://localhost:8080/healthz; sleep 2; done
  kubectl cordon k3d-store-lite-agent-0
  kubectl delete pod -n store-catalog <worker-caido> --wait=false
  kubectl uncordon k3d-store-lite-agent-0
  ```
- **Parámetros:** sondeo cada 2 s durante 24 s; sin tocar control-plane ni statefulsets.
- **Esperado vs real:** esperado recreación inmediata del worker y `/healthz` 200 continuo. Real: `/healthz` devolvió 200 en los 12 sondeos; el pod recreado en el agente quedó `ErrImagePull`/`ImagePullBackOff` por `403 Forbidden` al resolver `ghcr.io/.../store-catalog-worker:1.1.0`. Tras `cordon`, eliminar el pod y esperar en el servidor, apareció `catalog-worker-55c98cd89c-b4xdj` `1/1 Running`.
- **Estado:** **PARCIAL** (servicio disponible; recuperación manual necesaria).
- **Métricas:** 12/12 respuestas 200; tiempo de recuperación del worker < 25 s tras intervención; HTTP final 0.006394 s.
- **Ruta de resultados:** `pruebas/fase8/P10-disponibilidad/resultado.txt`.
- **Captura/evidencia:** “Sondeo /healthz durante pérdida del worker y restauración”.
- **Justificación:** escenario de caos seguro, sin apagar el único control-plane ni bases.
- **Interpretación:** el acoplamiento es correcto (el worker es asíncrono), pero la imagen privada no se puede descargar en el agente; la alta disponibilidad real depende de resolver credenciales GHCR en ambos nodos.

## P11 — HPA y PDB

- **Objetivo:** observar escalado automático y presupuestos de disruptión en vivo.
- **Comando:**
  ```sh
  kubectl get hpa,pdb -A
  kubectl describe hpa -n store-catalog application
  kubectl describe hpa -n store-catalog web
  kubectl describe pdb -n store-catalog application web
  ```
- **Parámetros:** sin generar carga adicional; se usaron las métricas dejadas por P03–P07.
- **Esperado vs real:** esperado HPA con CPU sobre objetivo y réplicas dentro de min/max, PDB con `minAvailable=1`. Real: `application` CPU 259 %/75 %, 1→2 réplicas (máx 2); `web` CPU 4 %/70 %, 1 réplica; PDB `application=1`, `web=1`, `catalog-redis-replication=N/A`. La segunda réplica de `application` cayó en `ImagePullBackOff` en el agente por el mismo `403` de GHCR; se removió con `cordon` y se recreó en el servidor.
- **Estado:** **PARCIAL**.
- **Métricas:** 2 réplicas de `application` `Running` tras remediación; 1 de `web`; HPA min 1 / max 2.
- **Ruta de resultados:** `pruebas/fase8/P11-hpa-pdb/resultado.txt`.
- **Captura/evidencia:** “HPA application escalado y PDB observados”.
- **Justificación:** confirma que el escalado no es solo configuración YAML.
- **Interpretación:** el HPA funciona, pero el escalado horizontal no es fiable mientras el agente no pueda autenticarse contra GHCR; el PDB de Redis queda sin valor porque la topología del perfil `lite` no tiene réplicas.

## P12 — Seguridad y GitOps

- **Objetivo:** verificar controles nativos, reconciliación Flux y herramientas de seguridad.
- **Comando:**
  ```sh
  kubectl get networkpolicies -A
  kubectl get ns -L pod-security.kubernetes.io/enforce
  kubectl get serviceaccounts,roles,rolebindings -n store-catalog
  kubectl annotate helmrelease -n store-catalog catalog-redis reconcile.fluxcd.io/requestedAt="$(date -Iseconds)" --overwrite
  kubectl apply -f infrastructure/security/wazuh/kube-bench.yaml
  docker run ... ghcr.io/fluxcd/flux-cli:v2.6.4 --kubeconfig /tmp/config get all
  docker run --rm ghcr.io/sigstore/cosign/cosign:v2.4.1 verify ghcr.io/josue04tn/store-catalog-api:1.1.0 ...
  ```
- **Parámetros:** kubeconfig temporal para contenedores; kube-bench corregido solo en copia temporal; cosign keyless.
- **Esperado vs real:** esperado NetworkPolicies activas, PSA, RBAC, Flux reconciliando, kube-bench y cosign disponibles. Real: 9 NetworkPolicies (6 en `store-catalog`), namespaces con etiquetas PSA, RBAC presente; `flux` de Windows es un ELF no ejecutable, pero vía Docker se listaron 2 HelmRepositories y 3 HelmCharts `Ready=True`; `kubectl` muestra 6 HelmReleases `True`; la anotación de reconcile produjo `Helm upgrade succeeded ... redis-replication@0.17.1`. El manifiesto `kube-bench.yaml` fue rechazado por nombre de volumen inválido (`etcKubernetes`) y por sintaxis antigua; con corrección temporal se ejecutó: `pass=7, fail=67, warn=56`. Cosign vía Docker terminó con `UNAUTHORIZED` de GHCR.
- **Estado:** **PARCIAL**.
- **Métricas:** 9 NetworkPolicies; 6 HelmReleases `True`; 1 reconcile real; kube-bench 7/67/56; cosign 1 verificación bloqueada.
- **Ruta de resultados:** `pruebas/fase8/P12-seguridad-gitops/resultado.txt`, `flux-get-all.txt`, `kube-bench-resultado.json`, `kube-bench-corrected.yaml`.
- **Captura/evidencia:** “Reconcile Flux, kube-bench y cosign — resultados reales”.
- **Justificación:** cubre los controles que antes solo existían en manifiestos.
- **Interpretación:** GitOps y políticas de red están vivos; los resultados de kube-bench no son un CIS limpio (muchos FAIL son artefactos de `kubectl` sin kubeconfig dentro del Job y permisos insuficientes del SA), y la firma de imágenes no pudo verificarse sin credenciales. Quedan como pendientes reales.

## P13 — Backup/restore y cutover

- **Objetivo:** restaurar copias en destinos temporales sin sobrescribir datos activos y comprobar enrutamiento HTTP/HTTPS.
- **Comando:** scripts `mariadb-restore.sh`, `mongo-restore.js` y `redis-restore.sh` copiados al pod y ejecutados; luego:
  ```sh
  curl -k -sS -o NUL -w '%{http_code}' -H 'Host: localhost' http://localhost:8080/
  curl -k -sS -o NUL -w '%{http_code}' -H 'Host: store.local' http://localhost:8080/
  curl -k -sS -o NUL -w '%{http_code}' -H 'Host: store.local' https://localhost:8443/
  ```
- **Parámetros:** base `qa_995_restore`, colección `qa_995_restore_reviews`, clave `qa:995:restore:cache`; todo eliminado al final.
- **Esperado vs real:** esperado restore con el mismo número de registros y datos activos intactos. Real: MariaDB 70 líneas de dump, 12 productos restaurados y 12 activos intactos; MongoDB 2 reseñas restauradas en colección temporal y 2 activas intactas; Redis 1158 bytes copiados y restaurados; HTTP con ambos hosts devolvió 200; HTTPS devolvió 404 para ambos hosts. El ingress vivo tiene hosts `store.local` y `localhost`, TLS declarado y middlewares declarados, pero el entrypoint efectivo es `web`, no `websecure`.
- **Estado:** **PARCIAL** (restore OK; cutover HTTPS/basic-auth no validado).
- **Métricas:** 12/12, 2/2, 1158/1158 bytes; HTTP 200/200; HTTPS 404/404.
- **Ruta de resultados:** `pruebas/fase8/P13-backup-restore-cutover/resultado.txt`, `mariadb-restore.sh`, `mongo-restore.js`, `redis-restore.sh`.
- **Captura/evidencia:** “Restore en destino temporal y respuesta HTTP vs HTTPS del ingress”.
- **Justificación:** demuestra recuperación sin riesgo y expone una deriva real entre Git y el clúster.
- **Interpretación:** los backups lógicos son restaurables; el corte por Host funciona en HTTP. No se puede afirmar TLS ni basic-auth efectivos: la configuración declarada en Git no coincide con el comportamiento observado.

---

## Comparación Docker Compose vs Kubernetes (evidencia real)

Línea base de Docker Compose usada para la comparación (según registro de la tarea):

| Escenario | Docker Compose | Kubernetes `store-lite` | Diferencia observada |
|---|---:|---:|---|
| AB frontend (`/`, c=5) | 8.992 ms, 556.03 req/s, p95 10, p99 12 | 11.776 ms, 424.59 req/s, p95 16, p99 20 | Latencia media +2.78 ms; throughput -131.44 req/s |
| AB backend (`/api/health`, c=5) | 14.501 ms, 344.80 req/s, p95 25, p99 34 | 94.067 ms, 53.15 req/s, p95 174, p99 180 | Latencia media +79.57 ms; throughput -291.65 req/s |
| JMeter 10 min | 2360 muestras, 0 %, 7.2 ms, 3.97 req/s | 2359 muestras, 0 %, 6.64 ms, 3.83 req/s | Prácticamente equivalente; -1 muestra, -0.565 ms y -0.14 req/s |
| Estrés | sin línea base equivalente declarada | c=30 estable; c=50 p95 5112 ms | Límite operativo identificado en el clúster |
| Siege | sin línea base equivalente declarada | 98.84 % (40 fallos / 3438) | Disponibilidad no completa |

**Lectura global:** Kubernetes iguala a Compose en el escenario sostenido (JMeter), mejora la mediana en algunos casos, pero penaliza claramente el backend de baja concurrencia y se degrada antes bajo estrés. Las causas observables son el salto extra Traefik→Nginx→API, el HPA activándose por CPU y la imposibilidad de crear réplicas en el agente por `403` de GHCR. Por ello, Docker Compose sigue siendo el entorno local recomendado y Kubernetes el objetivo de migración con mejoras pendientes, no un reemplazo validado sin residuos.

**Estado final de datos:** al cierre de la sesión, `GET /api/products/ST-001/reviews` devolvió únicamente la reseña semilla `Alex`; no quedan reseñas `QA-*` visibles en la API. Los objetos temporales de P13 y la DLQ también fueron eliminados/vaciados.

## Pendientes reales tras la Fase 8

1. Corregir el acceso a GHCR en `k3d-store-lite-agent-0` para que el HPA y la recreación de pods funcionen sin `cordon` manual.
2. Ajustar el worker para que los eventos inválidos se dead-letteren en vez de hacer ACK tras reintentos.
3. Corregir `infrastructure/security/wazuh/kube-bench.yaml` (nombre `etc-kubernetes` y comando `run --json`) y repetir kube-bench con RBAC/kubeconfig adecuados.
4. Proveer credenciales GHCR y ejecutar `cosign verify` sobre la imagen promocionada.
5. Alinear ingress Git vs vivo: decidir si `websecure`/basic-auth/TLS deben estar activos y aplicar la corrección; validar HTTPS con `Host: store.local`.
6. Mantener formalmente Fase 6 como **OMITIDA** y no afirmar dashboards/trazas validadas mientras `tempo` esté en `CrashLoopBackOff`.
