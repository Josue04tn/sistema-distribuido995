# Orden sugerido de ejecución: trazabilidad y estado real

> **Nota de honestidad:** este documento organiza el trabajo **según el orden
> sugerido** en [`PLATFORM-MIGRATION-PLAN.md`](../PLATFORM-MIGRATION-PLAN.md).
> No afirma que las fases se ejecutaron cronológicamente en ese orden: se adoptó
> la base ya migrada `6b88619` y después se parcheó. **La Fase 6 se omitió por
> decisión del usuario.** Los estados son `EJECUTADO`, `PARCIAL`, `OMITIDO` y
> `PENDIENTE`.

## Resumen

| # | Paso sugerido | Estado | Evidencia |
|---|---|---|---|
| 1 | Fases 0 y 1: imágenes, Terraform y decisión `nano`/`lite`/`HA` | EJECUTADO + adaptado | `610638c`, `377bb9f`, `5641893`, `infra/terraform/envs/` |
| 2 | Fase 5 bootstrap: Flux como camino de reconciliación | EJECUTADO | `9551204`, `ce58dfd`, `clusters/{nano,dev,prod}`; reconcile real en `P12` |
| 3 | Fase 2: apps *stateless*, capa de datos e init Job | EJECUTADO + parcheado | `ce58dfd` → `daa7c12`, `k8s/init/schema-job.yaml`; `P01`, `P08` |
| 4 | Fase 4: CI/CD junto a los workloads | EJECUTADO + corregido | `3671e0d`, `f76f7f5`; run `46356928097` ✅ en `bc1b3b7` |
| 5 | Fase 6: OTel + LGTM antes de colas | **OMITIDO** | Decisión del usuario; `tempo` en `CrashLoopBackOff` |
| 6 | Fase 3: RabbitMQ, worker e invalidación/refresh de caché | EJECUTADO + hallazgo | `P08`, `P09`: colas quorum, replay y caché verificados |
| 7 | Fase 7: Wazuh y *hardening* | PARCIAL | `P12`: NetworkPolicies/PSA/RBAC + kube-bench y cosign con limitaciones |
| 8 | Fase 8: *cutover* y validación en la máquina del usuario | PARCIAL | `P01`–`P13` en [`INFORME-FASE8.md`](../pruebas/fase8/INFORME-FASE8.md) |

---

## 1. Fases 0 y 1 — imágenes, Terraform y decisión de perfil

**Estado: EJECUTADO + adaptado a 4 GB.**

- Imágenes: `application/Dockerfile`, `worker/Dockerfile` y `web/Dockerfile`.
  El commit `f76f7f5` movió `NODE_OPTIONS` después del `COPY` de
  `instrumentation.cjs` y añadió `application/database/catalog.sql`, necesario
  para `init-db.js`.
- Terraform: `infra/terraform/envs/{nano,nano-flux,lite,dev,prod}`. Se ejecutaron
  `fmt`, `validate` y `plan`; **`apply` no fue ejecutado**.
- Decisión de perfil (ver [`PROFILES.md`](./PROFILES.md)):
  - `nano`: por defecto, 4 GB, **1 nodo**, componentes pesados suspendidos.
  - `lite`: **2 nodos** (1 servidor + 1 agente con límite de 1 GB), `scripts/lite-up.sh`.
  - `ha`: 3 nodos aprovisionados con Terraform/libvirt.

**Falta:** `terraform apply` real y fijar un tope duro al contenedor servidor si
el límite de 4 GB debe estar garantizado y no solo observado.

## 2. Fase 5 — Flux como camino de reconciliación

**Estado: EJECUTADO.**

- Entradas Flux: `clusters/nano`, `clusters/dev` y `clusters/prod`.
- `gotk-components.yaml` declara los controladores `image-reflector-controller` e
  `image-automation-controller`, que están `Running` en el clúster en vivo.
- Los pods de `flux-system` están activos; el agente se unió al cluster sin
  problema (`k3d-store-lite-agent-0`, `Ready`).

**Avance posterior:** se disparó un `flux reconcile` real sobre
`helmrelease/catalog-redis` y terminó en `Ready=True` con
`Helm upgrade succeeded ... redis-replication@0.17.1` (`P12`). La verificación de
imagen de extremo a extremo sigue pendiente porque la rama `release` **no existe**.

## 3. Fase 2 — apps *stateless*, datos e init Job

**Estado: EJECUTADO + parcheado.**

- Workloads en `k8s/base`: API, web y worker, con `/readyz` y probes `exec`.
- Capa de datos: MariaDB Galera + MaxScale, MongoDB *replica set*, Redis +
  Sentinel, todos vía operadores/HelmReleases.
- Init Job: `k8s/init/schema-job.yaml` ejecuta `node init-db.js`.

**Falta:** validar el init Job y la persistencia desde cero en un cluster limpio;
los pods actuales ya existían cuando adoptamos la base.

## 4. Fase 4 — CI/CD junto a los workloads

**Estado: EJECUTADO + corregido.**

- Workflows: `.github/workflows/{ci.yml,terraform.yml,release.yml}`.
- Correcciones publicadas:
  - `3671e0d`: `sha256sum --directory` inválido, `trivy-action` actualizado a
    `v0.36.0` y escaneo Trivy informativo (`exit-code: 0`).
  - `f76f7f5`: builds de api y worker reparados.
- Evidencia: run [`46356004452`](https://github.com/Josue04tn/sistema-distribuido995/actions/runs/46356004452)
  en `f377929` → **success**. `kustomize` 45/45, `kubeconform` 499 recursos, 0 inválidos.

**Falta:** CVEs CRITICAL/HIGH en imágenes base (Trivy avisa, no bloquea), 5
vulnerabilidades moderadas de `npm audit` y `scripts/validate.sh` con problemas de
CRLF/`pipefail` en Windows.

## 5. Fase 6 — OTel + LGTM antes de colas

**Estado: OMITIDO por decisión del usuario.**

- Los manifiestos de LGTM existen en la base, pero en `nano` están **suspendidos**.
- El OTel Collector permanece activo con `exporters: [debug]` solo para que el
  cableado no se rompa y no supere los 4 GB.
- No se validaron dashboards, entrega de alertas ni continuidad de trazas.

**Consecuencia:** la trazabilidad del trabajo en colas (paso 6 de la lista) no
puede verificarse de extremo a extremo. Si la fase se reactiva, hay que validar
Nagios black-box, dashboards, alertas y `traceparent` Nginx → RabbitMQ → worker.

## 6. Fase 3 — RabbitMQ, worker e invalidación/refresh de caché

**Estado: PARCIAL.**

- RabbitMQ: `replicas: 1`, colas quorum y plugins `rabbitmq_management` +
  `rabbitmq_prometheus` habilitados.
- Worker: imagen corregida en `f76f7f5` e instrumentación presente.
- Caché: Redis con Sentinel declarado.

**Validado en `P08`/`P09`:** consumo de eventos, colas quorum, replay desde DLQ,
invalidación y refresh de caché con datos `qa-995-*` limpiados después. **Hallazgo:**
el worker hace ACK de eventos inválidos en vez de enviarlos solos a la DLQ. La
correlación de trazas con RabbitMQ sigue sin validarse porque depende de la Fase 6
(omitida).

## 7. Fase 7 — Wazuh y *hardening*

**Estado: PARCIAL.**

- PSA y NetworkPolicies activos, incluidas reglas para probes del kubelet.
- Trivy visible en CI; Wazuh y Kyverno **suspendidos** en `nano`.

**Avance en `P12`:** network policies, PSA, RBAC, middlewares y un reconcile real
de Flux están verificados. Se ejecutó kube-bench con un manifiesto corregido en
copia temporal: `pass=7, fail=67, warn=56` (resultados no limpios por permisos y
`kubectl` sin kubeconfig dentro del Job). `cosign verify` terminó con
`UNAUTHORIZED` de GHCR. Siguen pendientes la clave age real en `.sops.yaml`
(hoy `age1REPLACE_WITH_YOUR_PUBLIC_KEY`), la rama `release`, la mitigación de CVEs
y el escenario de caos completo.

## 8. Fase 8 — *cutover* y validación en la máquina del usuario

**Estado: PARCIAL.**

- Evidencia actual:
  - 2 nodos `Ready`: `k3d-store-lite-server-0` y `k3d-store-lite-agent-0`.
  - `http://localhost:8080/`, `/api/products/cheapest` y `/healthz` → `200 OK`.
  - CI en verde y validación estática completa.

**Cobertura real:** matriz P01–P13 con comandos, parámetros, esperado vs real,
estado, métricas y evidencia en [`INFORME-FASE8.md`](../pruebas/fase8/INFORME-FASE8.md).
Incluye carga AB/JMeter/Siege, estrés, DB/caché, colas, caída segura del worker,
HPA/PDB, seguridad/GitOps y restores en destinos temporales. **Falta:** `terraform
apply`, verificación Nagios, corte HTTPS/basic-auth y retiro de HAProxy.

---

## Qué falta en este trabajo

Ordenado por prioridad tras ejecutar P01–P13:

1. **Acceso a GHCR en el agente**: los pods recreados en
   `k3d-store-lite-agent-0` fallan con `403 Forbidden`; el HPA y la recuperación
   requirieron `cordon` manual (`P10`, `P11`). Es el bloqueo operativo más alto.
2. **Worker y DLQ**: hacer que los eventos inválidos se dead-letteren en vez de
   hacer ACK tras el reintento (`P09`).
3. **Ingress Git vs vivo**: decidir y aplicar si `websecure`, TLS y basic-auth
   deben estar activos; en vivo el entrypoint efectivo es `web` y HTTPS devuelve
   404 (`P13`).
4. **Fase 6**: mantenerla formalmente **OMITIDA**; no afirmar dashboards, alertas
   ni trazas hasta reparar `tempo`.
5. **`terraform apply`** de `nano` y `nano-flux`; hasta ahora solo hay
   `validate`/`plan` (el clúster se levantó con `scripts/lite-up.sh`).
6. **Secretos reales**: reemplazar `age1REPLACE_WITH_YOUR_PUBLIC_KEY`, proveer
   claves SOPS/age y credenciales GHCR para cosign.
7. **Rama `release`** o ajustar `release.yml`/image automation para que tenga un
   destino real y verificar image automation de extremo a extremo.
8. **Seguridad**: corregir `kube-bench.yaml` (`etc-kubernetes` y `run --json`),
   repetirlo con RBAC/kubeconfig adecuado y triajar CVEs de imágenes base y
   `npm audit`.
9. **Tope duro de RAM**: el servidor sigue sin límite; el agente sí está capsado
   en 1 GB. Fijar el servidor solo si se acepta el riesgo de OOM.
10. **Reparar `scripts/validate.sh`** para Windows/CRLF o documentar que solo se
    ejecuta en Linux/WSL.
11. **HA real**: el perfil `ha` espera 3 nodos y datos replicados; en vivo solo
    hay 2 nodos y MariaDB/MongoDB de 1 réplica.

**Cierre de datos QA:** la reseña `QA-Tarea995-20261130` y el replay
`QA-995-DLQ-REPLAY` fueron eliminados en la limpieza de `P09`; al final de la
sesión la API mostró solo la reseña semilla `Alex` en `ST-001`. Los objetos
temporales de `P13` y la DLQ también quedaron vacíos.
