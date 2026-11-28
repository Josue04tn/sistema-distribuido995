# Fase 1 — Validación de Infrastructure as Code

## Objetivo

Validar la calidad, consistencia y seguridad del código Terraform utilizado para administrar la infraestructura del sistema distribuido, siguiendo el Platform Migration Plan.

## Resultados

| Herramienta | Resultado |
|---|---|
| Terraform fmt | Código de salida 0 |
| Terraform validate DEV | Código de salida 0 |
| Terraform validate PROD | Código de salida 0 |
| Terraform validate Bootstrap | Código de salida 0 |
| TFLint | Código de salida 0 |
| Checkov | 13 comprobaciones aprobadas y 6 fallidas |

## Hallazgos de Checkov

| Identificador | Hallazgo | Tratamiento |
|---|---|---|
| CKV_AWS_119 | Cifrado DynamoDB mediante KMS | Evaluar cifrado compatible con el entorno local y KMS para AWS productivo. |
| CKV_AWS_28 | Recuperación DynamoDB a un punto en el tiempo | Implementar persistencia local y evaluar PITR para AWS productivo. |
| CKV2_AWS_61 | Ciclo de vida del bucket | Evaluar política de retención de versiones del estado. |
| CKV2_AWS_62 | Notificaciones de eventos S3 | Evaluar mecanismo de notificación según el entorno. |
| CKV_AWS_144 | Replicación entre regiones | Pendiente para una arquitectura productiva multirregión. |
| CKV_AWS_18 | Registro de accesos S3 | Evaluar mecanismos de auditoría compatibles con el backend. |

## Consideraciones del entorno

El entorno de desarrollo utiliza MinIO y DynamoDB Local como servicios compatibles con las interfaces de AWS.

Los seis hallazgos corresponden al módulo bootstrap. No se consideran corregidos ni se excluyen del análisis de seguridad.

Se realizó un respaldo preventivo de MinIO y se recuperó el acceso al estado remoto, identificando 21 entradas administradas o consultadas por Terraform.

## Pendientes

- Configurar persistencia durable del backend.
- Verificar el mecanismo efectivo de bloqueo de estado.
- Restringir la exposición de los puertos administrativos.
- Evaluar y corregir los hallazgos de seguridad aplicables.
- Verificar la ejecución de las validaciones automatizadas en GitHub Actions.

## Conclusión

Las configuraciones Terraform superaron las validaciones de formato, consistencia interna y análisis TFLint. Checkov identificó oportunidades de mejora que deberán atenderse según las características del entorno local y productivo.