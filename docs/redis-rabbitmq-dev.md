# Redis y RabbitMQ en desarrollo

Flux reconcilia Redis después de Redis Operator y RabbitMQ después de RabbitMQ Cluster Operator. Los dos clústeres dependen también de la Kustomization que crea el namespace store-catalog.

## Redis Sentinel

Redis usa tres réplicas con un volumen por pod y tres instancias de Sentinel. La API usa el grupo mymaster y los DNS de los tres pods Sentinel. El Secret catalog-redis-auth del namespace store-catalog debe contener las claves redis-password y sentinel-password, con credenciales suministradas por el mecanismo de secretos del entorno. Los valores no se almacenan en Git.

Antes de habilitar la API, comprobar que los tres nodos estén Ready, que ambos HelmRelease de Redis estén Ready y que un cliente autenticado descubra al primario mediante Sentinel. Publicar la API actualizada y fijar su referencia de imagen antes de subir las réplicas.

## RabbitMQ y worker

El manifiesto de RabbitMQ Cluster Operator de desarrollo proviene del release oficial v2.19.0. Se usa esa versión para el clúster actual, que aún no declara cert-manager. El clúster de RabbitMQ solicita tres réplicas y un volumen de 1 GiB por réplica. Revisar StorageClass y recursos disponibles antes del despliegue.

El worker usa el Secret de usuario generado por el operador y las credenciales MongoDB de application-secrets. Declara el exchange catalog.events y las colas quorum reviews.created y reviews.dlq. Un mensaje de reseña usa version 1, un id hexadecimal de 24 caracteres y un objeto review con sku, reviewer, rating, comment y createdAt en ISO 8601. El id identifica el documento en MongoDB y permite reintentar sin insertar duplicados.

El Deployment del worker permanece a cero réplicas hasta publicar la imagen y comprobar RabbitMQ y MongoDB. La API continúa con escritura directa de reseñas. Publicar eventos desde la API y validar entrega, reintentos y DLQ forman parte de la Fase 3.
