# GitOps - Bootstrap de FluxCD

## Entorno de desarrollo

- Kubernetes: K3s v1.31.2+k3s1.
- Nodos: 3 servidores con control-plane y etcd.
- FluxCD: v2.6.0.
- Provider Terraform Flux: v1.9.6.
- Rama: platform-migration.
- Ruta GitOps: clusters/dev.
- Intervalo de sincronizacion: 1 minuto.

## Administracion de Terraform

FluxCD se administra exclusivamente desde:

infra/terraform/envs/dev-flux/

Se utiliza un estado remoto independiente:

dev/flux-bootstrap.tfstate

El estado original de infraestructura permanece en:

dev/terraform.tfstate

No ejecutar el modulo Flux del entorno dev original.
Debe deshabilitarse su gestion duplicada antes de volver
a aplicar la configuracion de infraestructura original.

## Justificacion

El primer plan de Terraform proponia crear FluxCD
y modificar cuatro recursos existentes.

Para evitar cambios en los nodos K3s y la red,
se separo la instalacion de FluxCD en otro estado.

## Resultados

- Recursos agregados: 1.
- Recursos modificados: 0.
- Recursos destruidos: 0.
- Tiempo de instalacion: 8 minutos y 18 segundos.
- Controladores disponibles: 4 de 4.
- Reinicios de controladores: 0.
- Nodos disponibles: 3 de 3.
- GitRepository: Ready True.
- Kustomization: Ready True.
- Revision validada: e7096a4.

## Pendientes

- Deshabilitar la gestion duplicada de Flux en dev.
- Automatizacion de imagenes.
- Promocion entre ambientes.
- Gestion segura de secretos.
- Validacion de rollback y drift.
- Persistencia del backend Terraform.
- Actualizacion de K3s y Flux a versiones soportadas.
- Incorporar dev-flux a la validacion CI.

El bootstrap inicial se encuentra operativo.
Los requisitos restantes de GitOps se integraran
durante las siguientes etapas de la migracion.
