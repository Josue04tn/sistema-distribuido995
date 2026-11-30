# Seguridad

Los controles se reparten entre
[`infrastructure/security`](../infrastructure/security),
[`k8s/base`](../k8s/base) y los workflows de GitHub Actions. Los secretos se
gestionan como se describe en [SECRETS.md](./SECRETS.md).

| Área | Control implementado | Perfil |
|---|---|---|
| Pod Security Admission | `store-catalog` y `security` con `baseline` en `enforce` y `restricted` en `audit`/`warn`; pods stateless con `runAsNonRoot`, `readOnlyRootFilesystem`, `allowPrivilegeEscalation: false`, `capabilities.drop: [ALL]` y `seccompProfile: RuntimeDefault` | todos |
| Red | `default-deny-ingress` y políticas explícitas web → API → datos/DNS/OTLP en [`network-policies.yaml`](../k8s/base/network-policies.yaml) | todos |
| Borde | Traefik con middleware `store-auth` (basic-auth, secreto `store-ingress-auth`) y `store-ratelimit` (`average: 20`, `burst: 40`) en [`middlewares.yaml`](../k8s/base/middlewares.yaml) | `lite`/`ha`; en `nano` solo OTLP StripPrefix (HTTP plano) |
| TLS | cert-manager crea `store-catalog-tls`; issuer self-signed en `lite`, ACME en `ha` | `lite`/`ha`; suspendido en `nano` |
| Datos | Usuario MariaDB least-privilege creado por [`application/init-db.js`](../application/init-db.js) cuando `DB_CREATE_APP_USER=true` (`SELECT/INSERT/UPDATE/DELETE` sobre `store.*`); usuario `catalog_mongo` con rol `readWrite` sobre `store`; Redis con `redis-password` y `sentinel-password` | todos |
| IDS | Wazuh manager + agentes DaemonSet, FIM/rootcheck y reenvío de alertas a Loki en [`infrastructure/security/wazuh`](../infrastructure/security/wazuh) | `lite`/`ha`; suspendido en `nano` |
| Benchmark | Job `kube-bench` para K3s en [`kube-bench.yaml`](../infrastructure/security/wazuh/kube-bench.yaml) | `lite`/`ha`; suspendido en `nano` |
| Cadena de suministro | Trivy, cosign y SBOM en CI/CD; política Kyverno `verifyImages` en [`kyverno-policy.yaml`](../infrastructure/security/supply-chain/kyverno-policy.yaml); Dependabot | Kyverno en `ha`, suspendido en `nano`/`lite` |

En `nano` los controles nativos de Kubernetes (PSA, NetworkPolicies, usuarios
least-privilege y secretos SOPS) siguen activos sin coste de pods adicionales;
Wazuh, kube-bench, TLS y Kyverno se suspend explícitamente para caber en 4 GB.

Los flujos consolidados son `.github/workflows/{ci.yml,release.yml,terraform.yml}`:
validan manifiestos y Terraform en PR, publican y firman imágenes desde `main`,
y generan SBOM/SBOM attestation con cosign. La **verificación en admisión** de la
firma solo está activa en el perfil `ha` (Kyverno `verifyImages`); en `nano` y
`lite` Kyverno está suspendido, por lo que la firma se comprueba de forma
manual con `cosign verify` antes de promocionar una imagen.

## Verificaciones

```sh
# Etiquetas PSA y políticas de red
kubectl get namespace store-catalog -o jsonpath='{.metadata.labels}'
kubectl -n store-catalog get networkpolicy

# Estado de Wazuh y ejecución manual del benchmark
kubectl -n security get pods
kubectl -n security apply -f infrastructure/security/wazuh/kube-bench.yaml
kubectl -n security logs job/kube-bench

# Verificación keyless de una imagen publicada (en el equipo del operador)
cosign verify ghcr.io/josue04tn/store-catalog-api:sha-<commit> \
  --certificate-identity-regexp '.*/.github/workflows/release.yml@refs/heads/main' \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com
```

## Pendencias conocidas

- `npm audit` informa **5 vulnerabilidades de severidad moderada**; no se afirma
  que esté limpio. Requieren triaje y actualización controlada de dependencias.
- Trivy detecta hallazgos **CRITICAL/HIGH** en las imágenes base
  `node:22-alpine` (~10 HIGH en el runtime de Node/npm) y
  `nginxinc/nginx-unprivileged:1.28-alpine` (~9 CRITICAL y ~89 HIGH en paquetes
  Alpine: pcre2, zlib, libtiff, entre otros). El job de CI los **informa con
  `::warning::` y no bloquea** (`exit-code: 0`) porque las correcciones dependen
  de nuevas imágenes base publicadas por los mantenedores. Triaje pendiente:
  actualizar las imágenes base y volver a activar `exit-code: 1` cuando no
  queden hallazgos.
- La sustitución completa de la UI heredada `X-Request-Trace` se documenta en
  [OBSERVABILITY.md](./OBSERVABILITY.md).
- La ejecución de kube-bench, cosign y los escenarios de caos queda pendiente en
  el clúster del usuario.

## Estado

Los manifiestos se validan estáticamente con `kubectl kustomize`; su aplicación
en un clúster real queda pendiente en la máquina del usuario.
