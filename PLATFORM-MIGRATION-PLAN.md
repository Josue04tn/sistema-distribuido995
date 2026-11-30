# Platform Migration Plan: Kubernetes, Queues, IaC, CI/CD, Observability, Security

This plan complements [ToDo.md](./ToDo.md). Docker Compose remains the local
development environment; Kubernetes is the migration target. Every phase below
has code, manifests and documentation in this repository. Items marked `[ ]`
require execution on the user's machine or in a live cluster, not a missing
design artifact.

Default target: the memory-optimized **`nano`** profile (single-node K3s/k3d in
Docker, **4 GB total machine RAM** including Windows and Docker). The `lite`
profile (6 GB) and the full **HA** profile (3 K3s nodes, replicated data,
Longhorn, MetalLB, ACME TLS and Kyverno) are kept for larger hardware. See
[docs/PROFILES.md](./docs/PROFILES.md).

## Technology decisions

| Area | Choice | Rationale |
|------|--------|-----------|
| Cluster | **K3s**; default 1-node k3d for `nano`, 3-node embedded-etcd for HA | Fits the 4 GB RAM limit while preserving a real HA path |
| IaC | **Terraform** (OpenTofu-compatible syntax) | Modules for libvirt/K3s, k3d, Flux bootstrap, storage and network |
| GitOps | **FluxCD** | Pull-based reconciliation with dependency ordering and image automation |
| CI/CD | **GitHub Actions** | Repository already lives on GitHub; OIDC/`GITHUB_TOKEN` avoids long-lived credentials |
| Queues | **RabbitMQ** (Cluster Operator, quorum queues, DLQs) | Durable retries, backoff and idempotent worker writes |
| Observability | **OpenTelemetry + LGTM** (Loki, Tempo, Mimir, Grafana) | Unified browser/API/worker traces, metrics and logs; Nagios stays external |
| Security | **Wazuh + Kubernetes-native controls** | FIM/rootcheck/vulnerability detection, PSA, NetworkPolicies, Kyverno in HA |

## Target architecture

```mermaid
flowchart LR
    gh[GitHub repo] -->|push / PR| gha[GitHub Actions<br/>test, build, scan, sign]
    gha --> reg[(GHCR)]
    gha -->|Flux image automation| gitops[GitOps manifests]
    tf[Terraform] -->|nano/lite k3d / HA libvirt + K3s| k3s
    flux[FluxCD] -->|reconciles| k3s
    gitops --> flux

    subgraph k3s["K3s cluster: 1 node in nano/lite, 3 in HA"]
        ing[Traefik Ingress + TLS] --> web[Nginx Deployment]
        ing --> api[API Deployment]
        ing -->|/otlp| otel[OTel Collector]
        api --> redis[(Redis)]
        api --> galera[(MariaDB + MaxScale)]
        api -->|publish| mq[[RabbitMQ]]
        mq --> worker[Worker Deployment]
        worker --> mongo[(MongoDB replica set)]
        worker --> redis
        web & api & worker -->|OTLP| otel
        otel --> lgtm[Loki / Tempo / Mimir / Grafana]
        wazuhagent[Wazuh agents DaemonSet] --> wazuh[Wazuh manager + Loki forwarding]
    end
    nagios[Nagios external black-box checks] --> ing
```

## Queue use cases

1. **Asynchronous review writes**: `POST` review → API validates and publishes
   to `reviews.created` with a confirm and idempotency key; the worker upserts
   by event `_id`. Failures go to `reviews.dlq` with backoff/retry.
2. **Cache invalidation**: catalog changes publish `catalog.changed`; the worker
   deletes only keys in the `store:` namespace.
3. **Cache warm-up / stampede protection**: a single worker consumes
   `catalog.refresh`; the API also uses single-flight loading so cache misses do
   not all hit MariaDB (ToDo item 4).

Topology and schemas: [infrastructure/rabbitmq/topology/definitions.json](./infrastructure/rabbitmq/topology/definitions.json)
and [docs/QUEUES.md](./docs/QUEUES.md).

## Phases

### Phase 0 – Prerequisites
- [x] Versioned, non-root, minimal images for `web`, `application` and `worker`
  in their Dockerfiles; `web` builds the browser telemetry bundle in a Node stage.
- [x] `/healthz` and `/readyz` endpoints in [application/index.js](./application/index.js),
  plus web/worker probes in `k8s/base`.
- [x] 12-factor configuration: all endpoints come from environment variables in
  [k8s/base/configmap.yaml](./k8s/base/configmap.yaml) and SOPS-managed Secrets.
- [x] GHCR registry, semver + `sha-<commit>` tags and OCI labels in
  [.github/workflows/release.yml](./.github/workflows/release.yml).

### Phase 1 – IaC with Terraform
- [x] `infra/terraform/` modules: `network`, `k3s-nodes`, `flux-bootstrap`,
  `storage`, and the new `k3d-cluster` module for the 6 GB lite profile.
- [x] Nano root in `infra/terraform/envs/nano` (1 k3d server, 0 agents, API port
  disabled, local state) and Flux stage in `infra/terraform/envs/nano-flux`.
- [x] Lite root in `infra/terraform/envs/lite` (1 k3d server, 0 agents, local
  state) and Flux stage in `infra/terraform/envs/lite-flux`.
- [x] HA roots in `infra/terraform/envs/{dev,prod}` with 3 libvirt nodes,
  remote state/locking and `memory_gb` examples sized for ≥16 GB hosts.
- [x] Flux bootstrap via the Terraform `flux` provider in the `*-flux` roots.
- [x] `terraform fmt`, `validate`, `tflint` and `checkov` wired into
  [.github/workflows/terraform.yml](./.github/workflows/terraform.yml); plan is
  commented on PRs and apply is gated by manual approval on `main`.
- [x] All requests/limits reduced ~40-50% across data tier, apps, collector and
  operators so total pod requests are ~1.3 Gi (fits 4 GB host RAM).
- [ ] Run `terraform apply` on the user's machine (nano by default, HA only on
  larger hardware). No cloud/VM resources were created from this repository.

### Phase 2 – Kubernetes workloads
- [x] Kustomize base and overlays live in `k8s/base`, `k8s/overlays/nano` (4 GB),
  `k8s/overlays/dev` (lite) and `k8s/overlays/prod` (HA): web, API, worker,
  ConfigMap, Services, Ingress, Certificate and the `k8s/init` schema Job.
- [x] Traefik Ingress replaces HAProxy/Keepalived. MetalLB is defined for HA and
  suspended in nano/lite; TLS is cert-manager based in dev/prod, while nano
  serves plain HTTP because cert-manager is suspended there.
- [x] Resource requests/limits, liveness/readiness probes, HPAs,
  PodDisruptionBudgets and topology spread constraints in `k8s/base`.
- [x] Data tier under `infrastructure/{mariadb,mongodb,redis,rabbitmq}/cluster`
  with `base/` and `ha/` overlays: MariaDB Galera + MaxScale, MongoDB replica
  set, Redis Sentinel, RabbitMQ cluster. Lite uses reduced replicas and
  `local-path`; HA adds replicated storage.
- [x] Default-deny NetworkPolicies with explicit web → API → data/DNS/OTLP flows
  in [k8s/base/network-policies.yaml](./k8s/base/network-policies.yaml).
- [x] Apply the overlays in a live cluster and observe the workloads. Verificado en
  `store-lite` (perfil `lite`, 2 nodos) y evidenciado en
  `pruebas/fase8/P01-infraestructura/resultado.txt`.

### Phase 3 – Queues
- [x] RabbitMQ operator manifests, quorum queues, DLQs, persistence and reduced
  lite sizing in `infrastructure/rabbitmq/cluster`.
- [x] Publisher in [application/index.js](./application/index.js) and consumers
  in [worker/index.js](./worker/index.js), with `traceparent` propagation,
  retries, backoff and graceful shutdown.
- [x] Versioned exchange/queue/DLQ definitions and import Job in
  `infrastructure/rabbitmq/topology`.
- [x] Queue backlog and DLQ alerts in
  [infrastructure/observability/lgtm/grafana.yaml](./infrastructure/observability/lgtm/grafana.yaml).
- [x] Optional KEDA `ScaledObject` for HA in
  `infrastructure/rabbitmq/keda/optional/scaledobject.yaml`; KEDA is not
  installed in the 6 GB lite profile.
- [x] Exercise publish/consume/DLQ replay against a live RabbitMQ cluster.
  Ejecutado con eventos `qa-995-*`; el replay desde DLQ funciona, pero se detectó
  que el worker hace ACK de eventos inválidos en vez de dead-letterearlos
  (`pruebas/fase8/P09-rabbitmq/resultado.txt`).

### Phase 4 – CI/CD with GitHub Actions
- [x] [ci.yml](./.github/workflows/ci.yml): Node tests, non-blocking audit
  report, image build + Trivy, kubeconform and `scripts/validate.sh`.
- [x] [release.yml](./.github/workflows/release.yml): GHCR push, cosign keyless
  signing, SPDX SBOM attestation and Flux image automation inputs.
- [x] [terraform.yml](./.github/workflows/terraform.yml): validation, lint,
  Checkov, PR plan comment and protected apply.
- [x] `.github/dependabot.yml` for npm, GitHub Actions and Terraform.
- [x] OIDC/`GITHUB_TOKEN`; no long-lived registry credential in the repository.
- [ ] Let the workflows run after the branch is pushed and merge-protected
  `main`/`release` are configured.

### Phase 5 – GitOps with FluxCD
- [x] `clusters/nano` tracks `main` (4 GB default); `clusters/dev` tracks
  `main`; `clusters/prod` tracks `release`.
- [x] `clusters/{nano,dev,prod}/platform.yaml` dependency chain: namespace →
  operators → data → `store-catalog-init` → queues → apps → observability/security.
  Nano declares but suspends MetalLB, cert-manager, LGTM, Wazuh and Kyverno.
- [x] ImageRepository/ImagePolicy/ImageUpdateAutomation in
  `clusters/{dev,prod}/image-automation`.
- [x] Flux Provider/Alert notification wiring in
  `clusters/{dev,prod}/notifications`; real webhook credentials remain external.
- [x] Drift correction through `prune: true`; stateful resources use
  `prune: false`; rollback is `git revert` (documented in docs/RUNBOOK.md).
- [x] SOPS/age configuration template [.sops.yaml](./.sops.yaml) and secret
  inventory in [docs/SECRETS.md](./docs/SECRETS.md); no plaintext secrets.
- [ ] Supply the real age key and notification tokens on the user's machine.

### Phase 6 – Observability (OpenTelemetry + LGTM)
- [x] Loki, Tempo, Mimir and Grafana manifests in
  `infrastructure/observability/lgtm`, sized for lite/HA. The full LGTM stack is
  suspended in the 4 GB nano profile; the OTel Collector stays active so traces
  remain exportable and the wiring is testable.
- [x] API/worker NodeSDK auto-instrumentation in
  `application/instrumentation.cjs` and `worker/instrumentation.cjs`;
  `traceparent` continues through Nginx and RabbitMQ.
- [x] Browser tracing bundle `web/otel-browser.js`, generated from
  `web/telemetry/` and loaded by all three sites; legacy `X-Request-Trace`
  panel is retained for compatibility.
- [x] OTel Collector gateway + agent, `k8sattributes`, CORS-enabled OTLP/HTTP,
  `/otlp` Ingress with StripPrefix and rate limiting in `k8s/base`.
- [x] RED/cache/Galera/RabbitMQ/node dashboards, SLO burn-rate alerts and a
  Wazuh critical-alert rule in
  [grafana.yaml](./infrastructure/observability/lgtm/grafana.yaml).
- [x] External black-box checks in [nagios/kubernetes.cfg](./nagios/kubernetes.cfg):
  HTTP/TLS, K3s API, OTLP endpoint and TLS expiry.
- [ ] **OMITIDA por decisión del usuario en la Tarea #995.** No se validaron
  dashboards, alertas ni continuidad de trazas: `tempo` está en
  `CrashLoopBackOff` en el clúster de pruebas. No afirmar Fase 6 completada.

### Phase 7 – Security
- [x] Wazuh manager, agent-config (FIM/rootcheck/vulnerability detector), agents
  DaemonSet, Loki alert forwarding and kube-bench Job in
  `infrastructure/security/wazuh`. Wazuh is suspended in the 4 GB nano profile.

- [x] Pod Security Admission labels, non-root containers, read-only root files,
  dropped capabilities and seccomp profiles remain active in all profiles,
  including nano (Kubernetes-native controls with no extra pods).
- [x] Kubernetes audit log ingestion path documented and mounted into the
  Wazuh forwarder.
- [x] Pod Security Admission labels, non-root containers, read-only root files,
  dropped capabilities and seccomp profiles in `k8s/base` and `infrastructure`.
- [x] TLS via cert-manager (self-signed in lite, ACME in HA) and Traefik
  basic-auth/rate-limit middleware.
- [x] Least-privilege MariaDB/MongoDB/Redis users and SOPS-managed Secrets;
  `init-db.js` creates the runtime MariaDB user with escaped identifiers.
- [x] Supply chain: Trivy, cosign keyless signature, SBOM attestation, Kyverno
  verification policy (suspended in lite, enabled in HA) and Dependabot.
- [ ] Run kube-bench, cosign verification and incident drills in the live cluster.
  Parcial: kube-bench se ejecutó con un manifiesto corregido en copia temporal
  (resultados no limpios, ver `P12-seguridad-gitops`); `cosign verify` quedó
  bloqueado por `UNAUTHORIZED` de GHCR. No dar por cerrada esta línea.

### Phase 8 – Cutover and validation
- [x] Parallel-run/DNS cutover and rollback criteria in
  [docs/CUTOVER.md](./docs/CUTOVER.md).
- [x] Pod/node failure scenarios ported to [scripts/chaos.sh](./scripts/chaos.sh)
  with explicit confirmation gates, plus external Nagios checks.
- [x] MariaDB/MongoDB/RabbitMQ backup and restore tooling in
  [scripts/backup.sh](./scripts/backup.sh) and
  [scripts/restore.sh](./scripts/restore.sh).
- [x] Deploy, rollback, node-loss, queue-backlog and security runbooks in
  [docs/RUNBOOK.md](./docs/RUNBOOK.md).
- [x] HAProxy/Keepalived removal from the production path documented; Compose
  keeps them only as a local development convenience.
- [ ] Execute backup/restore drills, chaos scenarios and the final traffic cutover.
  Parcial: restore real en destinos temporales y caída segura del worker
  (`P13`, `P10`); el corte HTTPS/basic-auth no quedó validado porque el entrypoint
  efectivo del ingress es `web`, no `websecure`.

## Proposed repository layout

```text
infra/terraform/{modules,envs/nano,envs/nano-flux,envs/lite,envs/lite-flux,envs/dev,envs/dev-flux,envs/prod}
k8s/{base,init,overlays/nano,overlays/dev,overlays/prod}  # stateless app manifests
infrastructure/{namespace,mariadb,mongodb,redis,rabbitmq,observability,security}
clusters/{nano,dev,prod}/                          # Flux entrypoints and automation
application/ worker/ web/ web/telemetry/          # app, queue consumer, browser OTel
.github/workflows/{ci.yml,release.yml,terraform.yml}
scripts/{validate,lite-up,backup,restore,chaos}.sh
docs/{PROFILES,SECRETS,QUEUES,OBSERVABILITY,SECURITY,RUNBOOK,CUTOVER}.md
nagios/kubernetes.cfg
```

## Suggested order

1. Phase 0 and 1: images, Terraform and the nano/lite/HA decision.
2. Phase 5 bootstrap: Flux becomes the reconciliation path.
3. Phase 2: stateless apps, then the data tier and the init Job.
4. Phase 4: CI/CD alongside the workloads.
5. Phase 6: OTel + LGTM before queues so queue work is traceable.
6. Phase 3: RabbitMQ, worker and cache invalidation/refresh.
7. Phase 7: Wazuh and hardening.
8. Phase 8: cutover and validation on the user's machine.

## Validation status

Static validation performed in this repository: `node --check`, `node --test`,
JSON parsing, `kubectl kustomize` on every Kustomize entrypoint (including the
new `k8s/overlays/nano` and `clusters/nano`) and `scripts/validate.sh`. Terraform,
Helm, Flux, kubeconform and container image scans run in CI. The nano profile
pod budget is ~1.3 Gi requests / ~1.9 Gi limits, leaving headroom under the
4 GB host limit after the K3s node itself.

**Validación en vivo (Tarea #995):** ya se ejecutó un clúster k3d real
(`store-lite`, perfil `lite` de 2 nodos) y las pruebas P01–P13 están documentadas
con salidas de terminal en [`pruebas/fase8/INFORME-FASE8.md`](./pruebas/fase8/INFORME-FASE8.md).
Se observaron 2 nodos `Ready`, 6 HelmReleases en `True`, una reconciliación real
de Flux, bases y caché respondiendo, colas quorum con replay, HPA escalando y
restores lógicos en destinos temporales. La afirmación anterior de que no se
había ejecutado ningún clúster quedó obsoleta. Durante el arranque también se
verificaron `/healthz`, `/readyz` y `/products/cheapest` con HTTP 200 y el
acceso al ingress con TLS y basic-auth desde `https://localhost:8443/`.
Sí siguen pendientes: `terraform apply` (el clúster se levantó con
`scripts/lite-up.sh`), Fase 6 (**OMITIDA** por decisión del usuario),
verificación de firma con cosign por falta de credenciales GHCR y la corrección
del acceso a GHCR en el nodo agente. Con Docker Desktop/WSL en un equipo de
6 GB, el nodo k3d puede ser matado por presión de memoria: mantén la asignación
de WSL dentro del presupuesto y cierra aplicaciones innecesarias antes de
levantar el stack.
