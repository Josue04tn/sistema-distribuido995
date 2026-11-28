# Estrategia de imágenes y registro de contenedores

## Fase 0 — Platform Migration Plan

### Objetivo

Establecer una estrategia de construcción, almacenamiento,
seguridad y versionado de las imágenes Docker utilizadas
por el sistema distribuido.

## Registro de contenedores

Se seleccionó GitHub Container Registry (GHCR) como
registro de imágenes debido a su integración con GitHub
Actions y los procesos de CI/CD y GitOps.

Repositorio:

https://github.com/Josue04tn/sistema-distribuido995

## Imágenes

| Componente | Imagen local | Registro remoto propuesto |
|---|---|---|
| Frontend | store-catalog-web | ghcr.io/josue04tn/store-catalog-web |
| Backend | store-catalog-api | ghcr.io/josue04tn/store-catalog-api |

## Estrategia de versionado

Se utilizarán dos tipos de etiquetas:

- SemVer: MAJOR.MINOR.PATCH, por ejemplo 1.0.0.
- SHA: sha-<commit>, correspondiente al identificador
  del commit de Git utilizado para construir la imagen.

Las etiquetas SHA permitirán identificar el código fuente
asociado a cada construcción. Las etiquetas SemVer
identificarán las versiones publicadas de la aplicación.

### Ejemplos de etiquetas SemVer

- ghcr.io/josue04tn/store-catalog-web:1.0.0
- ghcr.io/josue04tn/store-catalog-api:1.0.0

### Ejemplos de etiquetas SHA

- ghcr.io/josue04tn/store-catalog-web:sha-<commit>
- ghcr.io/josue04tn/store-catalog-api:sha-<commit>

## Seguridad

- Utilizar imágenes base ligeras basadas en Alpine Linux.
- Ejecutar los contenedores sin privilegios de root.
- Mantener las credenciales fuera del código fuente.
- Configurar las aplicaciones mediante variables de entorno.
- Utilizar package-lock.json y npm ci para reproducir
  las dependencias del Backend.
- Mantener las credenciales del registro fuera del repositorio.

## Resultados iniciales

| Característica | Frontend | Backend |
|---|---|---|
| Versión | 1.0.0 | 1.0.0 |
| Tecnología | Nginx 1.28.2 | Node.js 22.23.5 |
| Sistema base | Alpine Linux | Alpine Linux |
| Usuario | nginx | node |
| UID | 101 | 1000 |
| Puerto | 8080 | 8080 |
| Uso de disco | 81.5 MB | 272 MB |
| Tamaño del contenido | 23 MB | 65.1 MB |
| Tiempo de construcción | 15 segundos | 15.3 segundos |
| Construcción | Exitosa | Exitosa |
| Validación non-root | Exitosa | Exitosa |

## Validaciones realizadas

### Frontend

- Construcción exitosa de la imagen Docker.
- Verificación de ejecución sin usuario root.
- Validación de la configuración de Nginx.
- Validación HTTP de la página principal.
- Validación del endpoint /healthz.
- Validación del endpoint /node-info.
- Validación de archivos CSS y JavaScript.
- Visualización de la interfaz mediante el navegador.

Las cinco pruebas HTTP realizadas obtuvieron un código
de respuesta 200, alcanzando una tasa de éxito del 100 %
en las pruebas independientes del Frontend.

### Backend

- Construcción exitosa de la imagen Docker.
- Generación del archivo package-lock.json.
- Instalación de dependencias mediante npm ci.
- Verificación de ejecución sin usuario root.
- Validación de la versión de Node.js.
- Validación sintáctica de index.js.
- Validación sintáctica de init-db.js.
- Implementación de los endpoints /healthz y /readyz.
- Externalización de las configuraciones de conexión
  mediante variables de entorno.

## Control de versiones

Los cambios correspondientes a la migración se realizan
en una rama independiente denominada platform-migration,
conservando la rama principal del proyecto original.

El archivo .env está excluido del seguimiento de Git
mediante las reglas establecidas en .gitignore.

## Estado de implementación

Las imágenes se encuentran construidas y verificadas
localmente.

La publicación en GHCR se realizará posteriormente
mediante el proceso de CI/CD.

Las siguientes actividades permanecen pendientes:

- Etiquetado de imágenes mediante SHA del commit.
- Publicación de imágenes en GHCR.
- Adaptación del DNS del Frontend a Kubernetes.
- Validación funcional de los endpoints del Backend.
- Integración entre Frontend, Backend y bases de datos.

## Conclusión

La estrategia de imágenes establece las bases para la
migración del sistema distribuido hacia Kubernetes,
incorporando principios de seguridad, portabilidad,
versionado y reproducibilidad de dependencias.

Las validaciones realizadas permiten comprobar la
construcción de ambas imágenes y su configuración
para ejecutarse sin privilegios de root, como parte
de los requisitos de la Fase 0 del Platform Migration Plan.