# Perfiles de despliegue

La fuente autoritativa es [PLATFORM-MIGRATION-PLAN.md](../PLATFORM-MIGRATION-PLAN.md).
**Docker Compose continúa siendo el entorno de desarrollo local**; Kubernetes es el
destino de la migración. El perfil **por defecto es `nano` (4 GB de RAM)**.

## Comparativa

| Aspecto | `nano` (por defecto) | `lite` | `ha` |
|---|---|---|---|
| Público | Equipo con **4 GB de RAM total**, incluidos Windows y Docker | Equipo con **6 GB de RAM total** | Hardware real con **≥16 GB de RAM total** |
| Clúster | **Un nodo K3s/k3d dentro de Docker** | **2 nodos K3s/k3d**: un servidor + un agente (1 GB de límite) | **3 nodos K3s** aprovisionados con Terraform/libvirt |
| Overlay | [`k8s/overlays/nano`](../k8s/overlays/nano) | [`k8s/overlays/dev`](../k8s/overlays/dev) | [`k8s/overlays/prod`](../k8s/overlays/prod) |
| Entrada Flux | [`clusters/nano`](../clusters/nano) | [`clusters/dev`](../clusters/dev) | [`clusters/prod`](../clusters/prod) |
| Terraform | `infra/terraform/envs/nano` | `infra/terraform/envs/lite` | `infra/terraform/envs/{dev,prod}` |
| MariaDB | 1 réplica Galera + MaxScale (32 M buffer pool) | 1 réplica Galera + MaxScale | 3 réplicas Galera + MaxScale |
| MongoDB | 1 miembro replica set, caché 0.12 GB | 1 miembro replica set | 3 miembros replica set |
| Redis | 1 nodo de datos + **3 votantes Sentinel pequeños** | 1 nodo de datos + Sentinel | 3 nodos de datos + Sentinel |
| RabbitMQ | 1 broker, colas quorum, plugins management + prometheus | 1 broker, colas quorum | 3 brokers, colas quorum |
| web / API / worker | 1 réplica fija, sin HPA/PDB | 1 réplica con HPA/PDB | réplicas superiores con HPA/PDB |
| Almacenamiento | `local-path`; **sin Longhorn** | `local-path`; sin Longhorn | Longhorn (replicado) |
| Red / VIP | Traefik incluido en K3s; **MetalLB suspendido** | Traefik; MetalLB suspendido | MetalLB con L2Advertisement |
| TLS | **HTTP plano**, cert-manager suspendido | cert-manager con **issuer self-signed** | cert-manager con **issuer ACME** |
| Seguridad | **Wazuh, cert-manager TLS y Kyverno suspendidos**; PSA y NetworkPolicies activos | Wazuh manager + agente; **Kyverno suspendido** | Kyverno con verificación cosign |
| Observabilidad | **Solo OTel collector** (señales a stdout vía exporter `debug`); LGTM suspendido | OTel collector + Loki/Tempo/Mimir/Grafana | Igual, con más recursos |

En `nano` se suspend explícitamente: MetalLB, cert-manager (el ingress sirve
HTTP plano), LGTM, Wazuh y Kyverno. OTel Collector permanece activo para que el
cableado de la Fase 6 sea verificable sin consumir los ~600 Mi del stack LGTM.
El presupuesto total es de ~1.3 Gi en requests y ~1.9 Gi en límites de pod,
más ~0.5 Gi del nodo K3s, dejando margen bajo el límite de 4 GB del host.

La cadena de dependencias de Flux es:
`namespace → operadores → datos → colas → aplicaciones → observabilidad/seguridad`
(ver [`clusters/nano/platform.yaml`](../clusters/nano/platform.yaml),
[`clusters/dev/platform.yaml`](../clusters/dev/platform.yaml) y
[`clusters/prod/platform.yaml`](../clusters/prod/platform.yaml)).

## Datos de la capa stateful

| Servicio | Configuración `lite` | Configuración `ha` |
|---|---|---|
| MariaDB | [`mariadb.yaml`](../infrastructure/mariadb/cluster/base/mariadb.yaml): `replicas: 1`, `storageClassName: local-path` | [`ha`](../infrastructure/mariadb/cluster/ha): 3 réplicas |
| MongoDB | [`mongodb.yaml`](../infrastructure/mongodb/cluster/base/mongodb.yaml): `members: 1` | [`ha`](../infrastructure/mongodb/cluster/ha): 3 miembros |
| Redis | [`helm.yaml`](../infrastructure/redis/cluster/base/helm.yaml): `clusterSize: 1`, `sentinel.size: 3` | [`ha`](../infrastructure/redis/cluster/ha): 3 nodos |
| RabbitMQ | [`rabbitmq.yaml`](../infrastructure/rabbitmq/cluster/base/rabbitmq.yaml): `replicas: 1` | [`ha`](../infrastructure/rabbitmq/cluster/ha): 3 réplicas, Longhorn |

Los manifiestos base están en [`k8s/base`](../k8s/base) y las infraestructuras en
`infrastructure/{namespace,mariadb,mongodb,redis,rabbitmq,observability,security}`.
El código de la aplicación está en `application`, `worker` y `web`.

## Comandos

```sh
# Validación estática de los tres perfiles (sin aplicar al clúster)
kubectl kustomize k8s/overlays/nano > /dev/null
kubectl kustomize k8s/overlays/dev > /dev/null
kubectl kustomize k8s/overlays/prod > /dev/null
kubectl kustomize clusters/nano > /dev/null

# Desarrollo local, sin Kubernetes
docker compose up --build

# Aprovisionamiento del perfil nano (4 GB; solo en la máquina del usuario)
terraform -chdir=infra/terraform/envs/nano init
terraform -chdir=infra/terraform/envs/nano validate
terraform -chdir=infra/terraform/envs/nano apply
TF_VAR_git_password=<token> terraform -chdir=infra/terraform/envs/nano-flux init
TF_VAR_git_password=<token> terraform -chdir=infra/terraform/envs/nano-flux apply
```

Los flujos de CI/CD están consolidados en
`.github/workflows/{ci.yml,release.yml,terraform.yml}`; los antiguos
`kubernetes-ci.yml`, `migration-images.yml` y `terraform-ci.yml` se retiraron.
Ver [SECURITY.md](./SECURITY.md) y [RUNBOOK.md](./RUNBOOK.md).

## Estado

Los manifiestos se validan estáticamente con `kubectl kustomize`; su aplicación
en un clúster real queda pendiente en la máquina del usuario.
