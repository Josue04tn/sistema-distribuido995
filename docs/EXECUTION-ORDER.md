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
| 2 | Fase 5 bootstrap: Flux como camino de reconciliación | EJECUTADO | `9551204`, `ce58dfd`, `clusters/{nano,dev,prod}` |
| 3 | Fase 2: apps *stateless*, capa de datos e init Job | EJECUTADO + parcheado | `ce58dfd` → `daa7c12`, `k8s/init/schema-job.yaml` |
| 4 | Fase 4: CI/CD junto a los workloads | EJECUTADO + corregido | `3671e0d`, `f76f7f5`; run `46356004452` ✅ |
| 5 | Fase 6: OTel + LGTM antes de colas | **OMITIDO** | Decisión del usuario; LGTM suspendido en `nano` |
| 6 | Fase 3: RabbitMQ, worker e invalidación/refresh de caché | PARCIAL | `infrastructure/rabbitmq/`, `worker/` |
| 7 | Fase 7: Wazuh y *hardening* | PARCIAL | `infrastructure/security/`, NetworkPolicies |
| 8 | Fase 8: *cutover* y validación en la máquina del usuario | PARCIAL | 2 nodos `Ready`, `localhost:8080` → 200, CI verde |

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

**Falta:** no ejecutamos `flux reconcile` ni verificamos image automation de extremo
a extremo. La rama `release` **no existe**, así que la automatización de imágenes
no tiene rama destino.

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

**Falta:** prueba funcional de consumo de eventos, DLQ e invalidación/refresh de
caché; correlación de trazas con RabbitMQ (depende de la Fase 6, omitida).

## 7. Fase 7 — Wazuh y *hardening*

**Estado: PARCIAL.**

- PSA y NetworkPolicies activos, incluidas reglas para probes del kubelet.
- Trivy visible en CI; Wazuh y Kyverno **suspendidos** en `nano`.

**Falta:** clave age real en `.sops.yaml` (hoy `age1REPLACE_WITH_YOUR_PUBLIC_KEY`),
rama `release`, verificación cosign, kube-bench, mitigación de CVEs y escenarios
de caos.

## 8. Fase 8 — *cutover* y validación en la máquina del usuario

**Estado: PARCIAL.**

- Evidencia actual:
  - 2 nodos `Ready`: `k3d-store-lite-server-0` y `k3d-store-lite-agent-0`.
  - `http://localhost:8080/`, `/api/products/cheapest` y `/healthz` → `200 OK`.
  - CI en verde y validación estática completa.

**Falta:** *cutover* formal, matriz de validación, `terraform apply`, `flux
reconcile`, pruebas de caos, verificación Nagios y retiro de HAProxy.

---

## Qué falta en este trabajo

Ordenado por prioridad:

1. **Confirmar por escrito que la Fase 6 queda omitida** y marcarla así en el
   plan, en lugar de dejarla como "pendiente de validar".
2. **Validar la Fase 3**: RabbitMQ + worker + invalidación/refresh de caché y DLQ.
3. **Cutover y matriz de validación** de la Fase 8: criterios de éxito, rollback y
   retiro del stack anterior.
4. **`terraform apply`** de `nano` y `nano-flux`; hasta ahora solo hay
   `validate`/`plan`.
5. **Secretos reales**: reemplazar `age1REPLACE_WITH_YOUR_PUBLIC_KEY` y proveer
   las claves SOPS/age.
6. **Rama `release`** o ajustar `release.yml`/image automation para que tenga un
   destino real.
7. **Tope duro de RAM**: el servidor sigue sin límite (usa ~2.79 GiB); el agente
   sí está capsado en 1 GB. Fijar el servidor a ~3 GB solo si se acepta el riesgo
   de OOM.
8. **`flux reconcile`** y verificación de image automation en vivo.
9. **Reparar `scripts/validate.sh`** para Windows/CRLF o documentar que solo se
   ejecuta en Linux/WSL.
10. **Conciliar el ingress de `lite`**: en vivo está HTTP plano, en Git sigue
    HTTPS + basic-auth.
11. **Triaje de seguridad**: CVEs de imágenes base (volver a `exit-code: 1` cuando
    estén corregidos), `npm audit`, kube-bench y cosign.
12. **HA real**: el perfil `ha` espera 3 nodos; en vivo solo hay 2.
