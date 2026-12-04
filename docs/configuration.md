# Configuración

La configuración se concentra en YAML. Los scripts y las plantillas leen de ahí; no hay valores de red duplicados en el código. `build/<ENV>/` contiene artefactos generados y no se versiona.

## Archivos principales

| Archivo | Contenido | Por qué |
|---|---|---|
| `config/network.yaml` | Canal, versiones de Fabric/CA/CouchDB/builder, número y parámetros de orderers, organizaciones, grupos, políticas de canal e imágenes de terceros | Fuente única de la topología y las políticas; evita que despliegue, pruebas y documentación se desincronicen |
| `config/chaincodes.yaml` | Chaincodes, contrato, versión, secuencia, política, organizaciones de instalación, funciones e imagen/digest | La gobernanza del ciclo de vida queda revisada en la PR, no en un comando manual |
| `env/local.yaml` | Namespace, dominio, contexto, peers por organización, StorageClass, registro local, backend y ruta de compilación de chaincodes | Permite levantar un entorno de desarrollo reproducible en kind |
| `env/eks.yaml` | Namespace, dominio, contexto, StorageClass, ECR, S3, KMS, endurecimiento, recursos, cuotas y backend | Separa los valores de producción sin tocar la definición lógica |
| `config/fabric/core.yaml` | Configuración del peer: builders externos, CouchDB, ledger, operaciones y logs | El peer no ejecuta Docker; necesita el builder de Kubernetes |
| `config/fabric/fabric-ca-server-config.yaml` | Configuración de la Fabric CA: TLS, perfiles de firma, registro, base de datos | Define la vigencia de identidades y el bootstrap de cada CA |
| `crypto-config` / cryptogen | No se usa. Las identidades se generan con Fabric CA y los certificados TLS con cert-manager | Evita material criptográfico estático versionado y permite expiración y rotación declarativas |
| `templates/*.yaml` | Plantillas de Deployments, Services, PVC, certificados, IngressRouteTCP y RBAC | Separar forma de despliegue de valores de entorno |
| `infra-local/kind-config.yaml` | Cluster kind, mapeo de 80/443 y registro local en containerd | Permite usar Traefik y el registro local sin configuración manual |
| `infra-local/traefik-values.yaml` | Traefik en kind, un replica, hostPort 443 | Expone TLS por SNI en local sin depender de un balanceador externo |
| `mk/*.mk` | Targets de `make` por dominio: cluster, red, chaincode, backend, EKS, pruebas y lint | Mantener el flujo operativo dividido y legible |
| `build/env.<ENV>.mk` | Variables que Makefile obtiene de `env/<ENV>.yaml` | Evita duplicar los mismos valores entre make y los scripts |

## `config/network.yaml`

| Campo | Valor actual | Justificación |
|---|---|---|
| `network.channel` | `votium-channel` | Un único canal simplifica políticas y descubrimiento |
| `fabric.version` | 2.5.16 | Versión parcheada de la serie 2.5 con soporte de lifecycle y Gateway |
| `fabric.ca_version` | 1.5.17 | CA compatible con Fabric 2.5 |
| `fabric.couchdb_version` | 3.4.2 | State DB con consultas ricas para la aplicación |
| `fabric.builder_version` | 0.15.1 | Builder de Kubernetes que evita Docker dentro del peer |
| `orderer.msp_id` | `OrdererMSP` | Una sola organización de ordenación |
| `orderer.count` | 5 | Raft tolera 2 fallos y mantiene quórum con 3 |
| `orderer.raft.*` | tick 500 ms, election 10, heartbeat 1, inflight 5, snapshot 16 MB | Valores estables para 5 nodos y baja latencia |
| `orderer.batch.*` | timeout 2 s, 10 mensajes, 99 MB absoluto, 512 KB preferido | Lotes pequeños para votaciones con tráfico interactivo |
| `orgs[]` | org1 a org5 con MSP y nombre | Convención `org1..orgN` en orden; el orderer siempre es org0 |
| `groups.governors` | org1, org2, org3, org4 | Grupo de organizaciones con voz y endoso |
| `groups.administrative` | org1, org2 | Separa la gestión electoral de la operación técnica |
| `channel_policies.admins` | AND de admins de gobernadores | Cambiar la configuración exige acuerdo de las cuatro organizaciones |
| `channel_policies.lifecycle` | AND de peers de gobernadores | Aprobar una definición de chaincode exige las cuatro organizaciones |
| `channel_policies.endorsement` | AND de peers de gobernadores | Política por defecto coherente con lifecycle |
| `images[]` | peer, orderer, ca, couchdb, builder; ECR y tag | Permite replicar imágenes a ECR y fijar la etiqueta desde la versión de Fabric |

## `config/chaincodes.yaml`

| Campo | Significado | Justificación |
|---|---|---|
| `defaults.repo_prefix` | `votium/cc-` | El pipeline publica una imagen por chaincode con nombre predecible |
| `name` | Nombre del chaincode en minúsculas | Se usa en lifecycle, ECR y etiquetas de Kubernetes |
| `contract` | Nombre del contrato dentro del paquete | `make test-chaincode` comprueba que existe |
| `version` | Versión del paquete | Visible en la definición confirmada |
| `sequence` | Secuencia de lifecycle | Debe subir en cada cambio de código, imagen o política |
| `policy` | Política de endorsement del chaincode | Se traduce a `AND`, `OR` u `OutOf` con `scripts/lib/policy.sh` |
| `install_on` | `all` o lista de organizaciones | Controla en qué organizaciones se instala el paquete |
| `functions` | Funciones esperadas | El test falla si el contrato desplegado expone otra cosa |
| `image_tag` | Tag inmutable en ECR | Por defecto se usa `version`, pero puede diferir |
| `image_digest` | Digest aprobado | En EKS fija exactamente la imagen revisada; se exige que coincida |

Formato de política:

```yaml
{type: all | any | n_of, n: <N>, role: peer | admin | member | client, group: <grupo>}
{type: all, role: peer, orgs: [org1, org2]}
```

`group` y `orgs` son alternativos. `n` solo aplica a `n_of`. El constructor está en `scripts/lib/policy.sh`.

## `env/local.yaml` y `env/eks.yaml`

| Campo | Local | EKS | Por qué |
|---|---|---|---|
| `namespace` | `fabric` | `fabric` | Aísla la red del resto de namespaces |
| `domain` | `localho.st` | `fabric.votium.click` | Entra en los SAN de todos los certificados; no se cambia después de generarlos |
| `kube_context` | `kind-votium-fabric` | `votium-prod` | Evita operar contra el cluster equivocado |
| `peers_per_org` | 1 | 2 | Local limitado por memoria; EKS con alta disponibilidad |
| `storage_class` | `standard` | `gp3` | `gp3` es la clase EBS con `WaitForFirstConsumer` |
| `images.registry` | `localhost:5000` | ECR de la cuenta | Origen de las imágenes de chaincode |
| `images.mirror` | `false` | `true` | En EKS se copian las imágenes de plataforma a ECR |
| `hardening.network_policies` | `false` | `true` | Local sin NetworkPolicy; EKS con denegación por defecto |
| `hardening.zone_spread` | `false` | `true` | Los nodos locales no tienen zonas |
| `hardening.orderer_pdb` | `false` | `true` | Evita drenar más de un orderer a la vez en EKS |
| `resources` | No definidos | CPU y memoria por CA, orderer, peer y CouchDB | Los valores locales usan los defaults de plantilla |
| `quota` | No definida | pods 150, requests 24 Gi, limits 54 Gi | Evita que la red agote el nodo |
| `aws.*` | No aplica | Región, cluster, bucket de estado, prefijo de secretos y KMS | Integración con la infraestructura Terraform |
| `backend.orgs` | org1, org5 | org1, org5 | Identidades que consume la aplicación |
| `backend.explorer` | No definido | org5 | Identidad separada para Explorer |
| `chaincodes.source` | `build` | `registry` | Local compila; EKS consume la imagen publicada |
| `chaincodes.build_path` | `../votium-chaincode/chaincodes/{name}` | No se usa | Ruta al checkout local de los contratos |

Para añadir un valor, se define en el YAML y se lee con `net` o `envc` desde `scripts/lib/config.sh`. No se escribe directamente en un script.

## Fabric CA

`config/fabric/fabric-ca-server-config.yaml` se genera por organización sustituyendo `org0-ca` por `orgN-ca`:

| Ajuste | Valor | Justificación |
|---|---|---|
| Puerto | 443 | Traefik publica cada CA por SNI en el 443 estándar |
| TLS | Habilitado | El tráfico de enrolamiento no viaja en claro |
| `ca.name` | `orgN-ca` | Nombre estable por organización |
| `registry.maxenrollments` | -1 | Las identidades de nodo se re-enrolan sin agotar el secreto |
| `signing.default.expiry` | 8760h (1 año) | Evita reiniciar pods cada 90 días |
| `signing.profiles.ca.expiry` | 43800h (5 años) | CA intermedia de larga vida |
| `signing.profiles.tls.expiry` | 8760h (1 año) | Certificados TLS de nodo y cliente |
| `csr.ca.expiry` | 131400h (15 años) | Raíz de la CA |
| `db.type` | sqlite3 | Una CA por organización, sin necesidad de base de datos compartida |
| `affiliations` | org1/org2 de ejemplo | No se usan para la jerarquía real; el registro es plano |

La identidad `rcaadmin` no se crea con el flag `-b`. Su contraseña y su registro se inyectan en el Secret `<org>-ca-config`, que la CA monta al arrancar. Así la contraseña es aleatoria y no aparece en logs.

## Peer

`config/fabric/core.yaml` fija lo siguiente:

| Ajuste | Valor | Justificación |
|---|---|---|
| `chaincode.externalBuilders` | `ccaas_builder` y `k8s_builder` | El peer no tiene Docker; los pods de chaincode los crea Kubernetes |
| `chaincode.mode` | `net` | Modo de red estándar |
| `ledger.state.stateDatabase` | CouchDB | Permite consultas por selector usadas por la aplicación |
| `ledger.state.couchDBConfig.couchDBAddress` | `127.0.0.1:5984` | CouchDB es sidecar del peer |
| `ledger.state.couchDBConfig.warmIndexesAfterNBlocks` | 1 | Índices calientes tras cada bloque para consultas rápidas |
| `ledger.history.enableHistoryDatabase` | true | Trazabilidad de cambios de clave |
| `chaincode.installTimeout` | 300 s | Margen para el builder de Kubernetes |
| `chaincode.startuptimeout` | 300 s | Margen para arrancar el pod del chaincode |
| `operations.listenAddress` | `127.0.0.1:9443` | Métricas y operaciones no expuestas fuera del pod |

## TLS y certificados

- **Raíz TLS:** issuer autofirmado `root-tls-cert-issuer`.
- **CA TLS por organización:** `orgN-tls-cert-issuer`, certificado `isCA` de 10 años. Está incrustado en el MSP del canal; no se rota sin actualizar la configuración.
- **Certificados de nodo:** peers, CAs y clientes a 1 año; orderers a 5 años porque su certificado está fijado en el génesis (`Consenters`).
- **Renovación:** `renewBefore: 720h` y `rotationPolicy: Never` para no cambiar la clave. Fabric lee su certificado TLS solo al arrancar, así que tras renovar hay que reiniciar los pods (`make peers-restart` y `make orderers-restart`).
- **mTLS:** activo en peers (7051), orderers (6050), operaciones y puertos de administración. Los clientes usan `orgN-client-tls-cert`.
- **SAN:** incluyen `localhost`, el nombre corto, el Service interno, el nombre con dominio y las IPs locales. El dominio forma parte de los certificados: cambiarlo obliga a regenerarlos.

## Endurecimiento en EKS

Se activa con los flags de `env/eks.yaml`:

| Componente | Efecto |
|---|---|
| `NetworkPolicy` | Denegación de ingress por defecto; permite mismo namespace, Traefik y backend hacia peers en 7051 |
| `LimitRange` | Límites por defecto para contenedores sin recursos declarados |
| `ResourceQuota` | Techo de pods y memoria en el namespace |
| `topologySpreadConstraints` | Reparte CA, orderers y peers entre zonas |
| `PodDisruptionBudget` | Mantiene al menos 4 de 5 orderers durante un drenaje |

## Artefactos generados

| Ruta | Generado por | Contenido |
|---|---|---|
| `build/<ENV>/env.<ENV>.mk` | `scripts/lib/envmk.sh` | Variables de `make` leídas de `env/<ENV>.yaml` |
| `build/<ENV>/configtx.yaml` | `scripts/generate/configtx.sh` | Organizaciones, políticas, Raft y perfil `VotiumGenesis` |
| `build/<ENV>/manifests/base/` | `scripts/generate/manifests.sh` | Manifiestos de CA, orderers, peers y core |
| `build/<ENV>/manifests/overlay/` | `scripts/generate/overlays.sh` | StorageClass, imágenes ECR, recursos, zonas, PDB y NetworkPolicy |
| `build/<ENV>/genesis_block.pb` | `scripts/network/channel.sh` | Bloque génesis del canal |
| `build/<ENV>/channel-msp/` | `scripts/network/identities.sh` | MSP de canal para orderers y peers |
| `build/<ENV>/enrollments/` | `scripts/network/identities.sh` | Identidades de admin, bootstrap y clientes |
| `build/<ENV>/secrets/` | Scripts de red | Contraseñas estables por identidad |
| `build/<ENV>/chaincode/` | `scripts/chaincode/package.sh` | Paquetes `.tgz` e imágenes/digests |

`build/` está en `.gitignore`. En EKS, `make ENV=eks eks-state-push` lo respalda en S3.

## Variables de entorno relevantes

| Variable | Origen | Uso |
|---|---|---|
| `NS`, `DOMAIN`, `HTTPS_PORT` | `env/<ENV>.yaml` | Namespace, dominio y puerto público |
| `KUBE_CONTEXT` | `env/<ENV>.yaml` | Contexto de kubectl de todas las operaciones |
| `PEERS_PER_ORG`, `NUM_ORGS`, `NUM_ORDERERS` | Configuración | Bucles de generación y despliegue |
| `FABRIC_CFG_PATH` | Scripts | Ruta a `core.yaml` o al `configtx.yaml` generado |
| `CORE_PEER_*` | `scripts/lib/peer.sh` | MSP, dirección, TLS y certificado de cliente del peer |
| `ORDERER_GENERAL_*` | Plantilla del orderer | MSP, TLS, bootstrap, ledger, operaciones y admin |
| `CHAINCODE_AS_A_SERVICE_BUILDER_CONFIG` | Plantilla del peer | Nombre lógico del peer para el builder |
| `FABRIC_K8S_BUILDER_OBJECT_NAME_PREFIX` | Plantilla del peer | Prefijo de pods y Jobs de chaincode |
| `COUCHDB_*` | Secret `couchdb-credentials` | Usuario y contraseña del sidecar |

## Secretos de Kubernetes

| Secret | Contenido | Por qué |
|---|---|---|
| `couchdb-credentials` | Usuario y contraseña | Evita credenciales fijas en los manifiestos |
| `orgN-ca-config` | Configuración de la CA con la identidad `rcaadmin` | El arranque con `-b` no creó el usuario; así la contraseña es aleatoria |
| `orgN-ca-tls-cert` | Certificado TLS de la CA | Servidor TLS de enrolamiento |
| `orgN-tls-cert-issuer-secret` | Clave y certificado de la CA TLS | Firma los certificados de nodo y cliente |
| `orgN-<nodo>-msp` | `cert.pem`, `key.pem`, `ca.pem`, `config.yaml` | Identidad de cada peer u orderer sin compartir volúmenes |
| `orgN-client-tls-cert` | Certificado y clave de cliente | mTLS de clientes y del backend |

## Registro de imágenes

En EKS, `make ENV=eks eks-mirror` copia a ECR las imágenes declaradas en `config/network.yaml` y reescribe los manifiestos para usar `<registro>/<repo>:<tag>`. Esto evita depender de ghcr.io/Docker Hub, facilita el escaneo y usa una etiqueta inmutable. El builder de chaincode también se copia porque el peer lo necesita para lanzar pods.
