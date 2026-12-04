# Arquitectura de la red

La red es una instancia de Hyperledger Fabric 2.5 desplegada sobre Kubernetes. La misma definición lógica se ejecuta en dos entornos: `local` (kind en Docker Desktop) y `eks` (Amazon EKS). La diferencia entre ambos es de escala, endurecimiento y origen de imágenes, no de topología funcional.

La fuente de verdad de organizaciones, políticas, versiones y parámetros del orderer es `config/network.yaml`. Los valores específicos de cada entorno están en `env/local.yaml` y `env/eks.yaml`. `make show-config` muestra la configuración resuelta.

## Entorno local

Entorno de desarrollo y validación funcional. Cluster kind de un solo nodo, namespace `fabric`, dominio `localho.st`, contexto `kind-votium-fabric`.

### Organizaciones y peers

| Organización | MSP | Peers | Rol |
|---|---|---|---|
| org1 - Secretaría General | Org1MSP | 1 (`org1-peer1`) | Endoso, administración del canal |
| org2 - Vicerrectoría Académica | Org2MSP | 1 (`org2-peer1`) | Endoso, administración del canal |
| org3 - Representantes de Estudiantes | Org3MSP | 1 (`org3-peer1`) | Endoso |
| org4 - Representantes de Profesores | Org4MSP | 1 (`org4-peer1`) | Endoso |
| org5 - Auditor (Testigos) | Org5MSP | 1 (`org5-peer1`) | Consulta y auditoría; sin endoso |
| org0 - Orderer | OrdererMSP | 0 | Servicio de ordenación |

- **Total de peers:** 5, uno por organización.
- **CA de identidades:** una Fabric CA por organización, `org0-ca` a `org5-ca`, expuesta en el puerto 443 vía Traefik.
- **TLS:** cada organización tiene además un issuer de cert-manager propio. La CA de identidades y la CA TLS son cadenas de confianza distintas.
- **State database:** CouchDB como sidecar de cada peer, con su propio PVC.
- **Backend:** consume las identidades de `org1` y `org5` (`backend.orgs` en `env/local.yaml`).

### Orderers y consenso

| Propiedad | Valor |
|---|---|
| Tipo | etcdraft (Raft) |
| Nodos | 5 (`org0-orderer1` a `org0-orderer5`) |
| Quórum | 3 de 5 |
| Tolerancia | caída de 2 orderers |
| `TickInterval` | 500 ms |
| `ElectionTick` | 10 |
| `HeartbeatTick` | 1 |
| `MaxInflightBlocks` | 5 |
| `SnapshotIntervalSize` | 16 MB |
| `BatchTimeout` | 2 s |
| `MaxMessageCount` | 10 |
| `AbsoluteMaxBytes` | 99 MB |
| `PreferredMaxBytes` | 512 KB |

Los cinco orderers pertenecen a una única organización de ordenación: `OrdererMSP` (org0). La tolerancia a fallos Raft se valida con `make test-raft`.

### Canales

| Canal | Participantes | Uso |
|---|---|---|
| `votium-channel` | org1 a org5 y org0 | Canal único de la aplicación Votium |

### Políticas de endorsement

Las políticas del canal se definen en `config/network.yaml` y se materializan en el bloque génesis.

| Ámbito | Política | Organizaciones |
|---|---|---|
| `Admins` | AND de administradores | org1, org2, org3, org4 |
| `LifecycleEndorsement` | AND de peers | org1, org2, org3, org4 |
| `Endorsement` por defecto | AND de peers | org1, org2, org3, org4 |

Las políticas por chaincode se definen en `config/chaincodes.yaml` y se detallan en `docs/chaincode.md`.

| Chaincode | Política | Organizaciones |
|---|---|---|
| `elections` | AND de peers | org1, org2, org3, org4 |
| `candidates` | AND de peers | org1, org2 |
| `voters` | AND de peers | org1, org2 |
| `voting` | 3 de 4 | org1, org2, org3, org4 |

org5 no pertenece al grupo `governors` ni al grupo `administrative`, por lo que no endosa ninguna transacción. La restricción de escritura del auditor se aplica en la lógica del chaincode, no en la configuración del canal. El canal usa `Writers: ANY Writers`, necesario para que org5 pueda emitir propuestas de consulta.

### Interconexión

- **Clientes y herramientas:** entran por Traefik en `https://<nodo>.localho.st:443`. Traefik hace passthrough SNI y no termina TLS.
- **Orderers:** reciben a los peers por el servicio interno `org0-ordererN:6050`. La administración (`osnadmin`) entra por `org0-ordererN-admin.localho.st:443`, redirigida al puerto 9443.
- **Peers:** escuchan gRPC en 7051 y chaincode en 7052. Cada organización tiene un Service gateway `orgN-peer-gateway-svc:7051` que balancea entre sus peers. Los clientes externos usan `orgN-peer1.localho.st:443`.
- **Gossip:** dentro de cada organización; `peer2` se inicializa contra `peer1` y hay elección de líder. Los peers de organizaciones distintas no se conectan por gossip: la comunicación pasa por el orderer.
- **CouchDB:** cada peer accede a su sidecar por `localhost:5984`.
- **Chaincode:** el peer lanza pods de chaincode en el mismo namespace mediante el builder de Kubernetes. El builder usa la ServiceAccount `default` y el Role `fabric-builder-role` para crear Jobs y Pods.
- **mTLS:** peers, orderers y puertos de administración exigen certificado de cliente. Cada organización usa su certificado `orgN-client-tls-cert` emitido por su CA TLS.

## Entorno de producción

Entorno previsto sobre Amazon EKS. La infraestructura base (VPC, cluster, nodos, StorageClass, cert-manager, Traefik, NLB, DNS, ECR, S3, KMS, bastión, RDS, namespaces) la provee el repositorio de Terraform. Este repositorio comprueba esos requisitos con `make ENV=eks eks-preflight`; no los instala.

Valores de referencia: dominio `fabric.votium.click`, namespace `fabric`, contexto `votium-prod`, StorageClass `gp3`, nodos Graviton `arm64` en al menos 3 zonas.

### Organizaciones y peers

| Organización | MSP | Peers | Rol |
|---|---|---|---|
| org1 - Secretaría General | Org1MSP | 2 (`org1-peer1`, `org1-peer2`) | Endoso, administración del canal |
| org2 - Vicerrectoría Académica | Org2MSP | 2 (`org2-peer1`, `org2-peer2`) | Endoso, administración del canal |
| org3 - Representantes de Estudiantes | Org3MSP | 2 (`org3-peer1`, `org3-peer2`) | Endoso |
| org4 - Representantes de Profesores | Org4MSP | 2 (`org4-peer1`, `org4-peer2`) | Endoso |
| org5 - Auditor (Testigos) | Org5MSP | 2 (`org5-peer1`, `org5-peer2`) | Consulta y auditoría; sin endoso |
| org0 - Orderer | OrdererMSP | 0 | Servicio de ordenación |

- **Total de peers:** 10, dos por organización.
- **Distribución:** los pods se reparten entre zonas mediante `topologySpreadConstraints` cuando `hardening.zone_spread` está activo.
- **State database:** CouchDB sidecar con PVC propio y límite de 2 GiB por defecto; el mínimo operativo recomendado es 1 GiB.
- **Imágenes de plataforma:** se copian a ECR (`images.mirror: true`); los nodos no dependen de ghcr.io ni de Docker Hub.
- **Chaincodes:** se consumen desde ECR (`chaincodes.source: registry`) y el digest queda fijado en `config/chaincodes.yaml`.
- **Backend:** identidades de `org1` y `org5`, más una identidad de Explorer en `org5`.

### Orderers y consenso

La topología de ordenación es idéntica a local: 5 orderers etcdraft de `OrdererMSP`, quórum 3 de 5 y los mismos parámetros de Raft y de lote. En EKS se añade:

| Protección | Implementación |
|---|---|
| Alta disponibilidad | `PodDisruptionBudget` con `minAvailable: 4` |
| Reparto por zona | `topologySpreadConstraints` con `whenUnsatisfiable: DoNotSchedule` |
| Recursos | peticiones y límites por contenedor desde `env/eks.yaml` |
| Aislamiento | `NetworkPolicy` de denegación por defecto y permitidas explícitas |
| Cuotas | `ResourceQuota` y `LimitRange` en el namespace |

### Canales

Igual que en local: un único canal, `votium-channel`, con org0 a org5. No hay canales separados por entorno ni por organización.

### Políticas de endorsement

Se mantienen las mismas políticas que en local: `Admins`, `LifecycleEndorsement` y `Endorsement` por defecto exigen AND de org1 a org4; los chaincodes aplican sus propias políticas. org5 sigue fuera de endoso y escritura.

### Interconexión

- **Acceso interno:** Traefik se publica con un NLB interno que solo expone el puerto 443. El DNS privado `*.fabric.votium.click` apunta al NLB.
- **Acceso del backend:** el backend vive en el namespace `backend` y se conecta a `orgN-peer-gateway-svc.fabric.svc.cluster.local:7051` con mTLS. No pasa por el NLB ni por Traefik.
- **Aislamiento de red:** `default-deny-ingress`, tráfico permitido dentro del namespace `fabric`, desde `traefik` y desde `backend` hacia peers en el puerto 7051.
- **Orderers:** los peers los alcanzan por los Services internos. La administración usa el endpoint `org0-ordererN-admin.fabric.votium.click:443` a través de Traefik.
- **Secretos del backend:** `make ENV=eks backend-export` publica las credenciales en Secrets Manager; la infraestructura las sincroniza con External Secrets hacia el namespace `backend`.
- **Estado irremplazable:** claves de administración, génesis y contraseñas se respaldan en S3 cifrado con `make ENV=eks eks-state-push`.

## Elementos irremplazables

| Elemento | Ubicación | Por qué importa |
|---|---|---|
| Claves de admin, génesis y contraseñas | `build/<ENV>/`; en EKS, S3 cifrado | Sin ellas no hay control administrativo del canal |
| Clave raíz de cada Fabric CA | PVC `data-orgN-ca` | Es la raíz de confianza de identidades de la organización |
| CA TLS de cada organización | Secret `orgN-tls-cert-issuer-secret` | Su certificado está incrustado en el MSP del canal |
| Ledger | PVC de peers y orderers | Es el dato de la red |
