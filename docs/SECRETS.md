# Secretos

Ningún valor real se guarda en Git. Se esperan manifiestos cifrados con
**SOPS/age** y su descifrado en el momento de aplicarlos. El archivo `.env` solo
pertenece al desarrollo local con Compose.

## Inventario esperado

| Secreto | Namespace | Claves | Consumidor | Uso |
|---|---|---|---|---|
| `application-secrets` | `store-catalog` | `DB_ADMIN_USER`, `DB_ADMIN_PASSWORD` (opcionales) | API y worker (`envFrom`) | Credenciales administrativas para inicialización |
| `mariadb-app-credentials` | `store-catalog` | `username`, `password` | API y worker | Usuario least-privilege de MariaDB (`DB_USER`, `DB_PASSWORD`) |
| `mariadb-root-secret` | `store-catalog` | `password` | MariaDB Operator | Contraseña root del CR `MariaDB` |
| `catalog-mongo-credentials` | `store-catalog` | `password` | API y worker | Contraseña del usuario de aplicación MongoDB (`MONGO_PASSWORD`) |
| `catalog-mongo-password` | `store-catalog` | `password` | MongoDB Community Operator | Contraseña del usuario `catalog_mongo` creado por el operador |
| `catalog-redis-auth` | `store-catalog` | `redis-password`, `sentinel-password` | HelmRelease Redis, API y worker | Autenticación de Redis y Sentinel |
| `catalog-rabbitmq-default-user` | `store-catalog` | `username`, `password` | API, worker y Job de topología | Usuario del cluster RabbitMQ |
| `grafana-admin` | `observability` | `admin-user`, `admin-password` | Deployment de Grafana | Acceso administrativo local |
| `store-ingress-auth` | `store-catalog` | `auth` | Middleware `store-auth` de Traefik | htpasswd para basic-auth en el ingress |
| `flux-system` | `flux-system` | credenciales Git | `ImageUpdateAutomation` | Escrituras de actualización de tags en Git |

Además, los Deployments referencian `ghcr-secret` en `store-catalog` para el
pull de imágenes; debe gestionarse fuera del repositorio. Los manifiestos
públicos solo contienen `secretKeyRef`, nunca valores.

El perfil `nano` (4 GB) consume los mismos secretos que `lite`/`ha`; la única
diferencia es que no necesita `grafana-admin` ni `store-ingress-auth` porque
LGTM y el middleware de basic-auth están suspendidos. Los secretos de datos y
`ghcr-secret` siguen siendo obligatorios para que los pods arranquen.

## Flujo recomendado

```sh
# La clave privada age permanece fuera del repositorio
age-keygen -o "$HOME/.config/sops/age/keys.txt"

# Cifrar y aplicar un manifiesto (ruta local del operador, no versionada)
sops -e -i secrets/mariadb-app-credentials.yaml
sops -d secrets/mariadb-app-credentials.yaml | kubectl apply -f -

# Verificar referencias sin imprimir valores
kubectl -n store-catalog get deployment application \
  -o jsonpath='{.spec.template.spec.containers[0].envFrom}'
```

## Rotación

1. Actualizar el valor en el manifiesto cifrado y volver a cifrarlo con SOPS.
2. Aplicar el secreto descifrado en el namespace correspondiente.
3. Reiniciar solo los consumidores afectados:

```sh
kubectl -n store-catalog rollout restart deployment/application deployment/catalog-worker
kubectl -n observability rollout restart deployment/grafana
```

4. Confirmar que Flux no reintroduce un valor anterior y registrar la rotación.

`flux-system` requiere permisos de escritura sobre el repositorio solo para la
automatización de imágenes; no debe reutilizarse para `terraform apply`. La
autenticación a GHCR en CI usa OIDC/`GITHUB_TOKEN`, sin credenciales de larga
duración en el repositorio.

## Estado

Los manifiestos se validan estáticamente con `kubectl kustomize`; su aplicación
en un clúster real queda pendiente en la máquina del usuario.
