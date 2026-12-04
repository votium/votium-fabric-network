# Despliegue

Guía secuencial para local y producción. Todos los comandos se ejecutan desde la raíz del repositorio. Los targets son idempotentes: si un paso falla, se puede relanzar sin desmontar lo anterior, salvo que se indique lo contrario.

No se usan targets agregados como `make up`, `make network-up` o `make cc-up` en los pasos: cada fase se ejecuta por separado para poder verificar su resultado. `make up` existe como atajo, pero oculta el punto exacto de fallo.

## Despliegue local

Entorno por defecto (`ENV=local`), cluster kind, dominio `localho.st`, namespace `fabric`.

### 1. Verificar herramientas

- **Prerrequisitos:** Docker Desktop en ejecución; repositorio clonado.
- **Comando exacto:**

  ```bash
  make prereqs
  ```

- **Resultado esperado:** una línea `OK` por cada herramienta (`docker`, `kubectl`, `helm`, `jq`, `yq`, `envsubst`, `peer`, `osnadmin`, `configtxgen`, `fabric-ca-client`, `kind`), la versión de bash y una versión de `yq` que contenga `mikefarah`.
- **Troubleshooting:**
  - `yq: unknown flag` o consultas vacías: está instalado el `yq` de Python. Instala el de Mike Farah y comprueba `yq --version`.
  - `FALTA <herramienta>`: instala el binario que falta. Los binarios de Fabric (`peer`, `osnadmin`, `configtxgen`, `fabric-ca-client`) deben ser 2.5.16/1.5.17.
  - Docker Desktop con menos de 12 GB: el cluster y los peers no arrancarán; sube la memoria antes de continuar.

### 2. Revisar la configuración resuelta

- **Prerrequisitos:** paso 1 completado.
- **Comando exacto:**

  ```bash
  make show-config
  ```

- **Resultado esperado:** entorno, namespace, dominio, contexto, canal, número de organizaciones, peers y orderers, versiones, políticas de canal y políticas de cada chaincode. No contacta con el cluster.
- **Troubleshooting:**
  - Error de `yq` o de política: corrige `config/network.yaml` o `config/chaincodes.yaml`; este comando valida las políticas antes de generar artefactos.
  - Si en la terminal hay una variable `ECR_REGISTRY` exportada, puede aparecer un registro `ecr.null.amazonaws.com`. Ejecuta `unset ECR_REGISTRY` o usa un subshell para los comandos de EKS.

### 3. Crear el cluster kind

- **Prerrequisitos:** Docker en ejecución; paso 2 sin errores.
- **Comando exacto:**

  ```bash
  make kind-create
  ```

- **Resultado esperado:** `Creating cluster "votium-fabric" ...` o el aviso de que ya existe; al final, `kubectl get nodes` muestra el nodo `Ready` con el contexto `kind-votium-fabric`. Se configura el acceso al registro local en containerd.
- **Troubleshooting:**
  - El cluster queda `NotReady` o no se crea: Docker Desktop tiene poca memoria. Sube a 12 GB o más.
  - Conflicto de nombre: el target detecta un cluster existente y no lo recrea. Si quieres empezar de cero, usa `make cluster-reset`.
  - No edites `infra-local/kind-config.yaml` sin recrear el cluster.

### 4. Levantar el registro local

- **Prerrequisitos:** paso 3 completado.
- **Comando exacto:**

  ```bash
  make registry-up
  ```

- **Resultado esperado:** contenedor `kind-registry` en ejecución, conectado a la red `kind`, y ConfigMap `local-registry-hosting` en `kube-public`. El registro queda en `localhost:5000`.
- **Troubleshooting:**
  - `port is already allocated`: otro proceso usa el 5000. Libera el puerto o cambia `cluster.registry_port` en `env/local.yaml` y recrea el cluster.
  - El contenedor existe pero no arranca: `docker rm -f kind-registry` y relanza el target.
  - Sin este paso, `make cc-package` publica la imagen pero los nodos no pueden descargarla.

### 5. Instalar Traefik

- **Prerrequisitos:** paso 3 completado.
- **Comando exacto:**

  ```bash
  make traefik-up
  ```

- **Resultado esperado:** release `traefik` instalado en el namespace `traefik`, un pod `Running` y el Service escuchando en el 443 del nodo kind.
- **Troubleshooting:**
  - `helm repo add` o `helm repo update` falla por red: reintenta; el target tolera que el repo ya exista.
  - Timeout de `--wait`: revisa `kubectl --context kind-votium-fabric -n traefik get pods`. Puede ser falta de memoria o una versión de chart incompatible.

### 6. Instalar cert-manager

- **Prerrequisitos:** pasos 3 y 5 completados.
- **Comando exacto:**

  ```bash
  make cert-manager-up
  ```

- **Resultado esperado:** los deployments `cert-manager`, `cert-manager-cainjector` y `cert-manager-webhook` quedan con rollout completado en el namespace `cert-manager`. Los CRD `Certificate` e `Issuer` están disponibles.
- **Troubleshooting:**
  - El webhook tarda en estar listo y los siguientes pasos fallan al aplicar `Issuer`: espera a que termine este target; no apliques `stage-core` antes.
  - `no matches for kind "Certificate"`: cert-manager no terminó de instalar los CRD. Relanza el target.

### 7. Generar manifiestos y overlays

- **Prerrequisitos:** pasos 2 a 6 completados.
- **Comando exacto:**

  ```bash
  make generate
  ```

- **Resultado esperado:** mensajes de `scripts/generate/manifests.sh` y `scripts/generate/overlays.sh` con el número de archivos generados en `build/local/manifests/base` y `build/local/manifests/overlay`.
- **Troubleshooting:**
  - `Falta yq` o error de versión: revisa el paso 1.
  - No edites los archivos de `build/local/manifests/`: se regeneran y se pierde el cambio. Ajusta `templates/`, `config/` o `env/`.

### 8. Validar que kustomize renderiza

- **Prerrequisitos:** paso 7 completado.
- **Comando exacto:**

  ```bash
  make render-check
  ```

- **Resultado esperado:** cuatro líneas `OK core`, `OK cas`, `OK orderers`, `OK peers`.
- **Troubleshooting:**
  - `ERROR <etapa>`: el mensaje de kustomize indica el recurso o el patch inválido. Corrige la plantilla o el overlay y repite `make generate`.
  - Si falta un directorio base, vuelve al paso 7.

### 9. Aplicar los recursos base

- **Prerrequisitos:** paso 8 completado.
- **Comando exacto:**

  ```bash
  make stage-core
  ```

- **Resultado esperado:** `kubectl apply` de los issuers TLS, el RBAC del builder y los ConfigMap de configuración de CA y peer. Se crean los Secrets `couchdb-credentials` y el namespace si no existe.
- **Troubleshooting:**
  - `no matches for kind "Issuer"`: cert-manager no está listo; repite el paso 6.
  - `configmap "orgN-config" ...`: revisa que `make generate` haya creado `build/local/manifests/base/core/config/orgN/`.

### 10. Desplegar las Fabric CA

- **Prerrequisitos:** paso 9 completado.
- **Comando exacto:**

  ```bash
  make ca-up
  ```

- **Resultado esperado:** los seis issuers por organización quedan `Ready`; se crean los Secrets `org0-ca-config` a `org5-ca-config`; las seis CAs (`org0-ca` a `org5-ca`) completan su rollout y quedan `Running`. Los pods usan TLS emitido por cert-manager.
- **Troubleshooting:**
  - La CA rechaza a `rcaadmin` o el bootstrap no existe: la identidad va en el Secret `<org>-ca-config`. Borra el Secret y relanza; no uses el arranque con `-b`.
  - Timeout esperando issuers: cert-manager no está listo o el `root-tls-cert-issuer` no se aplicó. Revisa los pods de cert-manager y el paso 9.
  - `PVC pending`: la StorageClass `standard` de kind debe existir.

### 11. Enrolar identidades y MSP de canal

- **Prerrequisitos:** paso 10 completado; las seis CAs responden por Traefik.
- **Comando exacto:**

  ```bash
  make identities
  ```

- **Resultado esperado:** logs de bootstrap enrolado para org0 a org5, creación de los Secrets `<org>-<nodo>-msp`, enrolamiento de `orgNadmin`, y generación de `build/local/channel-msp` con `cacerts`, `tlscacerts` y `config.yaml` por organización.
- **Troubleshooting:**
  - `Authentication failure` tras un `make net-down` anterior: `build/local` conserva identidades de CAs viejas. `make net-down` ya borra `build/local`; si lo hiciste a mano, ejecuta `rm -rf build/local` y repite desde el paso 7.
  - `fabric-ca-client` no encuentra `tlsca-cert.pem`: el cliente resuelve rutas relativas respecto a `~/.fabric-ca-client`. Los scripts usan rutas absolutas; si ejecutas comandos a mano, usa también rutas absolutas.
  - `rcaadmin` rechazado: la CA no arrancó con la configuración del Secret `<org>-ca-config`. Revisa el Secret y el log de la CA.
  - El enrolamiento falla por DNS/TLS: comprueba que `orgN-ca.localho.st` resuelve y que Traefik está en el 443.

### 12. Desplegar los orderers

- **Prerrequisitos:** paso 11 completado; los Secrets `org0-ordererN-msp` existen.
- **Comando exacto:**

  ```bash
  make orderers-up
  ```

- **Resultado esperado:** los cinco Deployments `org0-orderer1` a `org0-orderer5` quedan con rollout completado. Se crean los certificados TLS `org0-ordererN-tls-cert` y los pods quedan `Running` con `ORDERER_GENERAL_BOOTSTRAPMETHOD=none`.
- **Troubleshooting:**
  - El pod queda `Pending`: el PVC `data-org0-ordererN` no enlaza. Revisa la StorageClass y los eventos.
  - `ImagePullBackOff`: no se puede descargar `ghcr.io/hyperledger/fabric-orderer`. Comprueba conectividad o usa el mirror de EKS.
  - El rollout espera certificados que no llegan: cert-manager o el issuer `org0-tls-cert-issuer` no están listos.

### 13. Generar el bloque génesis

- **Prerrequisitos:** paso 12 completado; existen los Secrets TLS de los cinco orderers.
- **Comando exacto:**

  ```bash
  make channel-genesis
  ```

- **Resultado esperado:** extracción del certificado TLS de cada orderer (se muestra el `subject`), generación de `build/local/genesis_block.pb` y su inspección en `build/local/genesis_block.json`.
- **Troubleshooting:**
  - `Falta el Secret org0-ordererN-tls-cert`: los orderers no se desplegaron o cert-manager no emitió. Repite el paso 12.
  - `configtxgen: command not found`: instala los binarios de Fabric 2.5.16.
  - Error al leer `configtx.yaml`: vuelve a ejecutar `make generate`; el perfil `VotiumGenesis` sale de `config/network.yaml`.

### 14. Unir los orderers al canal

- **Prerrequisitos:** paso 13 completado; `build/local/genesis_block.pb` existe.
- **Comando exacto:**

```bash
make channel-orderers
```

- **Resultado esperado:** cada orderer responde `join` o `already joined`; la fase de estado muestra `consensusRelation`/`active` y la última línea de líder Raft por orderer. Debe haber un único líder.
- **Troubleshooting:**
  - `jq: parse error` con `osnadmin channel list`: la salida imprime `Status: 200` antes del JSON. El script ya extrae la altura con `sed`; no parsees esa salida con `jq` a mano.
  - Error de conexión al puerto admin: `org0-ordererN-admin.localho.st:443` debe resolver y Traefik debe enrutar al 9443. Revisa el IngressRouteTCP y el certificado de cliente `org0admin`.
  - Algún orderer no aparece: repite `make channel-orderers`; es idempotente y salta los ya unidos.

### 15. Desplegar los peers

- **Prerrequisitos:** paso 12 completado; los MSP de nodo existen.
- **Comando exacto:**

  ```bash
  make peers-up
  ```

- **Resultado esperado:** los cinco Deployments `orgN-peer1` quedan con rollout completado. Cada pod tiene dos contenedores `main` (peer) y `couchdb`. Se crean los PVC `data-orgN-peer1` y `couchdb-orgN-peer1`.
- **Troubleshooting:**
  - `CrashLoopBackOff` del peer: CouchDB suele estar en `OOMKilled` porque el límite es bajo. Sube el límite de CouchDB a 1 GiB como mínimo.
  - Docker Desktop con menos de 12 GB: los peers y CouchDB no caben. Sube la memoria o reduce `peers_per_org`.
  - PVC `Pending`: revisa la StorageClass `standard`.
  - `ImagePullBackOff`: sin conectividad a ghcr.io o a CouchDB.

### 16. Unir los peers al canal

- **Prerrequisitos:** paso 15 completado; génesis y orderers ya en el canal.
- **Comando exacto:**

  ```bash
  make peers-join
  ```

- **Resultado esperado:** descarga de certificados de cliente TLS en `build/local/tls-clients/orgN/` y un mensaje `orgN-peer1: unido` por cada peer. `peer channel list` muestra `votium-channel` en los cinco.
- **Troubleshooting:**
  - `Falta el génesis`: ejecuta `make channel-genesis` antes.
  - Error TLS al conectar al peer: `orgN-peer1.localho.st:443` debe resolver y Traefik debe enrutar al 7051. Revisa `orgN-client-tls-cert`.
  - `peer channel join` falla repetidamente: comprueba que el peer está `Running` y que el orderer del canal tiene quórum.

### 17. Resolver las imágenes de chaincode

- **Prerrequisitos:** pasos 1, 4 y 16 completados; checkout de `votium-chaincode` en la ruta de `chaincodes.build_path`.
- **Comando exacto:**

  ```bash
  make cc-resolve
  ```

- **Resultado esperado:** tabla con chaincode, repositorio, tag y digest o la ruta de compilación local. En local aparece que el digest se calcula al construir.
- **Troubleshooting:**
  - `images.registry` o `ECR_REGISTRY`: en local debe ser `localhost:5000`. Si una variable `ECR_REGISTRY` exportada desvía el registro, ejecuta `unset ECR_REGISTRY`.
  - Etiqueta o política inválida: `cc_validate` falla antes de continuar; revisa `config/chaincodes.yaml`.

### 18. Empaquetar los chaincodes

- **Prerrequisitos:** paso 17 completado; registro local en ejecución; Docker con soporte `linux/arm64`.
- **Comando exacto:**

  ```bash
  make cc-package
  ```

- **Resultado esperado:** construcción de las imágenes, `docker push` a `localhost:5000` y creación de `build/local/chaincode/<nombre>/<nombre>.tgz` con `image.json` y `metadata.json`.
- **Troubleshooting:**
  - `No hay Dockerfile en ...`: `chaincodes.build_path` no apunta al checkout de `votium-chaincode`. Ajusta `env/local.yaml`.
  - `La etiqueta ... no es RFC1035`: la etiqueta del paquete no admite `_` ni `.`. Se usa `<nombre>-<version-con-guiones>`; `cc_validate` lo comprueba.
  - Aparece `._code.tar.gz` dentro del paquete: `tar` de macOS añadió metadatos AppleDouble. El script usa `COPYFILE_DISABLE=1` y `--no-xattrs`; si empaquetas a mano, aplica lo mismo.
  - Aviso de que el arranque no menciona `--peer.address`: el `CMD` del Dockerfile debe pasar `--peer.address` y `--chaincode-id-name`, o el pod fallará al arrancar.
  - `docker push` falla: el registro local no está levantado o el nodo kind no tiene configurado `localhost:5000`.
  - En Apple Silicon, la construcción `linux/arm64` requiere el builder de Docker; espera a que termine la primera compilación.

### 19. Precheck del ciclo de vida

- **Prerrequisitos:** paso 18 completado.
- **Comando exacto:**

  ```bash
  make cc-precheck
  ```

- **Resultado esperado:** por cada chaincode, el digest válido y la confirmación de que el nodo kind puede descargar la imagen (`crictl pull`). Se muestra el resultado de `RBAC create pods` y `RBAC create secrets` (debe ser `yes`).
- **Troubleshooting:**
  - `el nodo de kind NO puede descargar`: el registro local no está accesible desde el nodo. Revisa el paso 4 y la configuración de containerd.
  - `Falta .../<nombre>.tgz`: ejecuta `make cc-package`.
  - `RBAC create pods: no`: el Role del builder no se aplicó. Repite `make stage-core`.

### 20. Instalar, aprobar y confirmar chaincodes

- **Prerrequisitos:** paso 19 completado; orderers y peers en el canal.
- **Comando exacto:**

  ```bash
  make cc-deploy
  ```

- **Resultado esperado:** instalación en todos los peers de cada organización, `approveformyorg` por organización, `checkcommitreadiness` con todas las aprobaciones en `true`, `commit` y consulta de las definiciones confirmadas. Los pods de chaincode se crean en la primera invocación, no aquí.
- **Troubleshooting:**
  - `already successfully installed`: es éxito. El script lo trata así cuando `queryinstalled` falla de forma transitoria y el paquete ya estaba instalado.
  - `checkcommitreadiness` no llega a todas las aprobaciones: falta aprobar alguna organización. Revisa `cc_orgs` y la política de lifecycle.
  - Un upgrade no se confirma: el script compara la secuencia confirmada con la solicitada; sube `sequence` en `config/chaincodes.yaml`.
  - El pod de chaincode queda en `Error` con falta de `peer.address`: el `fabric-chaincode-node start` del Dockerfile no lee las variables de entorno; pasa `--peer.address` y `--chaincode-id-name` explícitos.
  - Tras reanudar el entorno no aparecen pods de chaincode: quedan Jobs viejos del builder. Bórralos y repite la consulta o el test.

### 21. Consultar el estado del ciclo de vida

- **Prerrequisitos:** paso 20 completado.
- **Comando exacto:**

  ```bash
  make cc-status
  ```

- **Resultado esperado:** definiciones confirmadas con versión y secuencia para los cuatro chaincodes. La sección de pods puede decir `(todavía ninguno)` hasta la primera invocación.
- **Troubleshooting:**
  - Una definición no aparece: repite `make cc-deploy` y revisa las aprobaciones.
  - Un `sequence` no coincide con `config/chaincodes.yaml`: el commit no se aplicó; revisa el paso 20.

### 22. Probar los chaincodes

- **Prerrequisitos:** paso 20 completado.
- **Comando exacto:**

```bash
make test-chaincode
```

- **Resultado esperado:** una línea `OK` por chaincode y organización comprobada, el listado de firmas desplegadas y `Chaincodes: TODO OK`. La primera llamada puede tardar porque lanza el pod del chaincode.
- **Troubleshooting:**
  - `no respondió`: el pod de chaincode no arranca. Revisa `kubectl -n fabric get pods | grep <chaincode>` y el log del pod.
  - `funciones distintas`: el contrato desplegado no coincide con `functions` de `config/chaincodes.yaml`; publica la versión correcta o corrige la configuración.
  - El pod queda en `Error` por `peer.address`: corrige el `CMD` de la imagen en `votium-chaincode`.

### 23. Probar mTLS en peers

- **Prerrequisitos:** paso 16 completado.
- **Comando exacto:**

```bash
make test-mtls-peers
```

- **Resultado esperado:** tres casos `OK`: acepta certificado válido, rechaza sin certificado y rechaza certificado de una CA ajena. Al final, `mTLS de peers: TODO OK`.
- **Troubleshooting:**
  - El caso válido falla: faltan `build/local/tls-clients/org1/`; vuelve a `make peers-join`.
  - El peer acepta un cliente sin certificado: revisa `CORE_PEER_TLS_CLIENTAUTHREQUIRED` y que el pod se haya reiniciado con la configuración correcta.

### 24. Probar mTLS en orderers

- **Prerrequisitos:** paso 14 completado; certificados de cliente TLS descargados.
- **Comando exacto:**

```bash
make test-mtls-orderers
```

- **Resultado esperado:** `OK` en los cinco orderers con certificado válido y `OK` en los rechazos sin certificado y con certificado de CA ajena. Al final, `mTLS de orderers: TODO OK`.
- **Troubleshooting:**
  - Error TLS en todos los orderers: el orderer no arrancó con `ORDERER_GENERAL_TLS_CLIENTAUTHREQUIRED=true`. Revisa el ConfigMap del orderer.
  - Falla solo un orderer: el certificado de cliente o el endpoint admin de ese nodo no está listo.

### 25. Probar tolerancia a fallos Raft (opcional)

- **Prerrequisitos:** pasos 14 y 20 completados; chaincode `candidates` operativo.
- **Comando exacto:**

```bash
make test-raft
```

- **Resultado esperado:** cinco fases con transacciones aceptadas con 5 y 3 orderers, una transacción rechazada con 2 orderers, recuperación y la comprobación final de que los cinco orderers tienen la misma altura. Tarda unos 5 minutos.
- **Troubleshooting:**
  - Un test "debe fallar" pasa: `peer chaincode invoke` no espera el commit por defecto; el script usa `--waitForEvent` y timeout. No quites esos flags.
  - Tras recuperar los orderers la altura no converge: espera más tiempo y revisa el líder Raft con `make channel-status`.
  - Consumo alto de memoria: el test apaga y enciende pods; ciérralo si Docker está justo de recursos.

### 26. Crear identidades del backend

- **Prerrequisitos:** paso 11 completado (bootstrap y admins).
- **Comando exacto:**

```bash
make backend-identities
```

- **Resultado esperado:** enrolamiento de `org1-api`, `org5-api` y usuarios adicionales de `backend.orgs`; los certificados quedan en `build/local/enrollments/`.
- **Troubleshooting:**
  - `Falta el bootstrap`: ejecuta `make identities` antes.
  - `already registered`: es normal; el target es idempotente.
  - La CA rechaza la identidad: revisa que la CA esté viva y que el Secret de bootstrap sea el vigente.

### 27. Validar la exportación para el backend

- **Prerrequisitos:** pasos 16 y 26 completados.
- **Comando exacto:**

```bash
make backend-export-dry
```

- **Resultado esperado:** líneas `[dry-run]` con las claves de cada JSON (`mspId`, `certificate`, `privateKey`, `cert`, `key`, `peerTlsCa`, `endpoint`, `channel`, `chaincodes`). No escribe nada.
- **Troubleshooting:**
  - `Falta la identidad`: ejecuta `make backend-identities`.
  - `Faltan los certificados TLS de cliente`: se descargan al unir peers; ejecuta `make peers-join`.

### 28. Exportar credenciales a archivos

- **Prerrequisitos:** paso 27 completado.
- **Comando exacto:**

```bash
make backend-export-files OUT_DIR=/ruta/absoluta/fabric
```

- **Resultado esperado:** tres JSON por organización en `OUT_DIR/<org>/`: `api-identity.json`, `client-tls.json` y `connection.json`. En local el endpoint es `orgN-peer1.localho.st:443`.
- **Troubleshooting:**
  - `En local usa OUT_DIR`: el target de exportación a Secrets Manager no aplica a local; usa este target o `make backend-export-dry`.
  - El directorio queda con permisos incorrectos: el script crea `OUT_DIR` con `700` y los archivos con `600`.

### 29. Desmontar el entorno local

- **Prerrequisitos:** ninguno; se pierde el ledger.
- **Comando exacto:**

```bash
make net-down
```

- **Resultado esperado:** eliminación del namespace `fabric` y de `build/local`.
- **Troubleshooting:**
  - Si después vuelves a desplegar y aparece `Authentication failure`, comprueba que `build/local` se borró. `make net-down` ya lo hace; si lo eliminaste a mano, usa `rm -rf build/local`.
  - El registro local y el cluster kind no se borran. Para eliminar el cluster, usa `make cluster-down`.

## Despliegue en producción (EKS)

Producción asume que Terraform ya creó la VPC, el cluster EKS, los nodos arm64 en tres zonas, la StorageClass `gp3`, cert-manager, Traefik con NLB interno, los namespaces, ECR, S3, KMS, DNS privado y el bastión. Este repositorio comprueba esos requisitos, no los instala.

### Prerrequisitos del despliegue en producción

- `env/eks.yaml` con `aws.cluster_name`, `aws.state_bucket` y `aws.region` reales; no pueden quedar en `CAMBIAR`.
- Acceso al clúster desde el bastión con el contexto `votium-prod`.
- Credenciales AWS con permisos sobre ECR, S3, Secrets Manager y EKS.
- Bastión preparado una vez con `./scripts/eks/bootstrap-bastion.sh <cluster> us-east-1 votium-prod`. El alias debe coincidir con `kube_context` de `env/eks.yaml` (`votium-prod`). Instala Docker, kubectl, yq, skopeo, los binarios de Fabric y el contexto de kubectl. Cierra y abre la sesión para aplicar el grupo `docker`.
- Imágenes de chaincode publicadas por el pipeline de `votium-chaincode` en ECR.

### 1. Comprobar la infraestructura

- **Prerrequisitos:** bastión preparado; `env/eks.yaml` completo.
- **Comando exacto:**

```bash
make ENV=eks eks-preflight
```

- **Resultado esperado:** líneas `OK` para configuración, herramientas, credenciales AWS, al menos 3 nodos `Ready` arm64 en 3 zonas, StorageClass `gp3` con `WaitForFirstConsumer`, driver EBS, CRD y pods de cert-manager, CRD y pods de Traefik con NLB, namespaces, permisos, repositorios ECR, bucket S3 y Secrets Manager. Termina con `Resultado: 0 fallo(s), N aviso(s)`.
- **Troubleshooting:**
  - `aws.cluster_name` o `aws.state_bucket` sin definir: edita `env/eks.yaml`; el preflight falla mientras digan `CAMBIAR`.
  - `no son arm64` o menos de 3 zonas: la infraestructura no cumple el contrato; corrige Terraform. Las imágenes de chaincode son arm64.
  - `Pod Security 'restricted'`: el namespace `fabric` no debe aplicar `restricted`; peers y CouchDB no lo cumplen.
  - Repositorio ECR inexistente: Terraform debe crear los repos de `config/network.yaml` y los de `config/chaincodes.yaml` (`votium/cc-elections`, `votium/cc-candidates`, `votium/cc-voters`, `votium/cc-voting`).
  - `Service 'traefik' no tiene hostname de NLB`: revisa el release y el Service en el namespace `traefik`.
  - DNS `org1-ca.fabric.votium.click` solo resuelve desde la VPC; ejecuta el preflight desde el bastión.
  - Un `AVISO` no bloquea, pero conviene revisarlo (AWS Load Balancer Controller, network-policy-agent, metrics-server).

### 2. Simular el mirror de imágenes

- **Prerrequisitos:** paso 1 completado; `images.mirror: true`.
- **Comando exacto:**

```bash
make ENV=eks eks-mirror-dry
```

- **Resultado esperado:** una línea `[dry-run]` por imagen de plataforma con origen, destino ECR y tag. No usa AWS.
- **Troubleshooting:**
  - `images.mirror=false`: no hay nada que copiar; revisa `env/eks.yaml`.
  - Si el registro destino es `null`, hay una variable de entorno que pisa la configuración; ejecuta el comando en un subshell limpio.

### 3. Copiar imágenes de plataforma a ECR

- **Prerrequisitos:** paso 2 revisado; credenciales AWS válidas.
- **Comando exacto:**

```bash
make ENV=eks eks-mirror
```

- **Resultado esperado:** login en ECR y copia de peer, orderer, CA, CouchDB y builder. Las etiquetas ya publicadas se saltan.
- **Troubleshooting:**
  - `Hace falta skopeo o docker buildx`: instala `skopeo` en el bastión o usa Docker con buildx.
  - Error de autenticación ECR: revisa el rol de instancia del bastión y la región `us-east-1`.
  - Una imagen concreta falla: su repositorio ECR no existe en Terraform o la etiqueta de versión no está publicada.

### 4. Restaurar el estado previo

- **Prerrequisitos:** paso 1 completado; bucket S3 accesible.
- **Comando exacto:**

```bash
make ENV=eks eks-state-pull
```

- **Resultado esperado:** `No hay estado remoto todavía (primer despliegue)` o `Estado restaurado en build/eks`. Restaura claves de admin, génesis y contraseñas si ya existían.
- **Troubleshooting:**
  - `build/eks ya tiene contenido`: no se sobrescribe. Usa `FORCE=1 make ENV=eks eks-state-pull` solo si estás seguro de que quieres descartar el estado local.
  - `Define aws.state_bucket`: corrige `env/eks.yaml`.
  - Error S3: revisa permisos, región y cifrado KMS del bucket.

### 5. Generar manifiestos y overlays de EKS

- **Prerrequisitos:** pasos 1 y 4 completados.
- **Comando exacto:**

```bash
make ENV=eks generate
```

- **Resultado esperado:** artefactos en `build/eks/manifests/base` y `build/eks/manifests/overlay`; los overlays incluyen StorageClass `gp3`, imágenes ECR, recursos, reparto por zona, PDB y NetworkPolicy.
- **Troubleshooting:**
  - `Falta yq`: usa el yq de Mike Farah.
  - Si `images.mirror` es `true` pero el registro está vacío, el overlay no podrá reescribir las imágenes; corrige `images.registry` o la variable de entorno.

### 6. Validar que kustomize renderiza en EKS

- **Prerrequisitos:** paso 5 completado.
- **Comando exacto:**

```bash
make ENV=eks render-check
```

- **Resultado esperado:** `OK core`, `OK cas`, `OK orderers`, `OK peers`.
- **Troubleshooting:**
  - `ERROR <etapa>`: corrige la plantilla o el overlay; no apliques manifiestos inválidos.
  - Si faltan CRD de Traefik o cert-manager en el render, el problema es del clúster; kustomize no los valida.

### 7. Aplicar los recursos base en EKS

- **Prerrequisitos:** paso 6 completado.
- **Comando exacto:**

```bash
make ENV=eks stage-core
```

- **Resultado esperado:** issuers TLS, RBAC del builder, ConfigMaps y namespace listos. Se crea `couchdb-credentials` si no existe.
- **Troubleshooting:**
  - `Falta el namespace`: Terraform debe crearlo; el target no lo crea en EKS.
  - `no matches for kind`: faltan CRD de cert-manager o Traefik; revisa el preflight.

### 8. Desplegar las CA en EKS

- **Prerrequisitos:** paso 7 completado.
- **Comando exacto:**

```bash
make ENV=eks ca-up
```

- **Resultado esperado:** seis CAs con TLS, Secrets `<org>-ca-config` y rollout completado.
- **Troubleshooting:**
  - PVC `Pending` en `gp3`: debe usar `WaitForFirstConsumer`; el pod debe existir para que se aprovisione.
  - Pod rechazado por Pod Security: el namespace no debe ser `restricted`.
  - La CA rechaza a `rcaadmin`: revisa el Secret de configuración y el log de la CA.

### 9. Enrolar identidades en EKS

- **Prerrequisitos:** paso 8 completado.
- **Comando exacto:**

```bash
make ENV=eks identities
```

- **Resultado esperado:** bootstrap, MSP de los diez peers y cinco orderers, admins y MSP de canal. Se crean los Secrets de identidad.
- **Troubleshooting:**
  - `Authentication failure` por estado viejo: no reutilices un `build/eks` de una red anterior sin `make ENV=eks eks-state-pull` correcto.
  - DNS o TLS: ejecuta desde el bastión y comprueba que `orgN-ca.fabric.votium.click` resuelve.
  - La CA rechaza `rcaadmin`: corrige el Secret `<org>-ca-config`.

### 10. Desplegar los orderers en EKS

- **Prerrequisitos:** paso 9 completado.
- **Comando exacto:**

```bash
make ENV=eks orderers-up
```

- **Resultado esperado:** cinco orderers `Running`, certificados TLS emitidos y pods repartidos entre zonas (cuando `zone_spread` está activo).
- **Troubleshooting:**
  - Pod `Pending` por reparto de zona: los nodos deben cubrir tres zonas; revisa el preflight.
  - `ImagePullBackOff`: la imagen debe estar en ECR y el nodo debe tener permiso de pull.
  - El PDB no debe impedir el despliegue inicial; se aplica con el overlay de orderers.

### 11. Generar el génesis en EKS

- **Prerrequisitos:** paso 10 completado.
- **Comando exacto:**

```bash
make ENV=eks channel-genesis
```

- **Resultado esperado:** `build/eks/genesis_block.pb` y `build/eks/genesis_block.json`; se muestran los `subject` de los cinco certificados TLS.
- **Troubleshooting:**
  - Falta un Secret TLS de orderer: repite el paso 10.
  - `configtxgen` no instalado: usa los binarios del bastión.
  - Configuración inválida: vuelve a `make ENV=eks generate`.

### 12. Unir los orderers al canal en EKS

- **Prerrequisitos:** paso 11 completado.
- **Comando exacto:**

```bash
make ENV=eks channel-orderers
```

- **Resultado esperado:** los cinco orderers unidos, estado del canal y un único líder Raft.
- **Troubleshooting:**
  - Error de conexión al endpoint admin: el DNS privado y el NLB interno deben estar operativos; el preflight lo avisa.
  - `jq: parse error`: no parsees `osnadmin channel list` a mano; el script extrae la altura con `sed`.
  - Quórum insuficiente: revisa que los cinco pods estén `Running`.

### 13. Desplegar los peers en EKS

- **Prerrequisitos:** paso 10 completado.
- **Comando exacto:**

```bash
make ENV=eks peers-up
```

- **Resultado esperado:** diez peers con sus diez CouchDB, todos `Running`, con PVC `gp3`, reparto por zona y límites de `env/eks.yaml`.
- **Troubleshooting:**
  - CouchDB `OOMKilled`: sube el límite (mínimo recomendado 1 GiB; por defecto 2 GiB).
  - `Pending` por cuota: revisa `ResourceQuota` y la capacidad de los nodos.
  - `ImagePullBackOff`: las imágenes deben estar en ECR y el nodo debe poder descargarlas.

### 14. Unir los peers al canal en EKS

- **Prerrequisitos:** paso 13 completado; génesis y orderers listos.
- **Comando exacto:**

```bash
make ENV=eks peers-join
```

- **Resultado esperado:** certificados de cliente TLS en `build/eks/tls-clients/orgN/` y los diez peers unidos a `votium-channel`.
- **Troubleshooting:**
  - Error TLS: el endpoint público interno del peer debe resolver y Traefik debe enrutar al 7051.
  - Faltan certificados de cliente: vuelve a ejecutar el target; es idempotente.
  - Un peer no une: revisa su log y que el orderer tenga quórum.

### 15. Respaldar el estado irremplazable

- **Prerrequisitos:** pasos 9, 11 y 14 completados.
- **Comando exacto:**

```bash
make ENV=eks eks-state-push
```

- **Resultado esperado:** `Estado guardado en s3://<bucket>/fabric/eks/build.tgz`, cifrado con KMS. Incluye admins, génesis y contraseñas.
- **Troubleshooting:**
  - Error de permisos S3 o KMS: revisa el rol del bastión.
  - No continúes sin este paso: las claves de admin y el génesis no se regeneran.
  - El bucket debe tener versionado; el preflight lo marca como aviso.

### 16. Resolver las imágenes de chaincode en ECR

- **Prerrequisitos:** pipeline de `votium-chaincode` ejecutado; repos ECR creados.
- **Comando exacto:**

```bash
make ENV=eks cc-resolve
```

- **Resultado esperado:** tabla con repositorio, tag, digest y estado de `image_digest` (`fijado OK`, `sin fijar` o `NO COINCIDE`).
- **Troubleshooting:**
  - `No se encontró votium/cc-<nombre>:<tag>`: el pipeline no publicó esa etiqueta o el repo no existe en ECR.
  - `NO COINCIDE`: actualiza `image_digest` en `config/chaincodes.yaml` con el valor real o publica la imagen correcta.
  - Credenciales AWS: `aws ecr describe-images` debe funcionar desde el bastión.

### 17. Empaquetar los chaincodes en EKS

- **Prerrequisitos:** paso 16 completado.
- **Comando exacto:**

```bash
make ENV=eks cc-package
```

- **Resultado esperado:** paquetes en `build/eks/chaincode/<nombre>/<nombre>.tgz` con el digest de ECR. Si `image_digest` está fijado, debe coincidir. Se exige `linux/arm64`.
- **Troubleshooting:**
  - `la imagen no incluye linux/arm64`: reconstruye y publica la imagen multiarquitectura o arm64.
  - `sin image_digest fijado`: se usa el digest actual; para producción, fíjalo en `config/chaincodes.yaml`.
  - `source=build solo es para registros locales`: en EKS usa `chaincodes.source: registry`.
  - Etiqueta no RFC1035: revisa `name` y `version`; la etiqueta se compone con guiones.

### 18. Precheck del ciclo de vida en EKS

- **Prerrequisitos:** paso 17 completado.
- **Comando exacto:**

```bash
make ENV=eks cc-precheck
```

- **Resultado esperado:** paquete y digest válidos; se informa de que la descarga real se comprueba al lanzar el chaincode. `RBAC create pods` y `RBAC create secrets` deben ser `yes`.
- **Troubleshooting:**
  - `RBAC ... no`: el Role del builder no está aplicado; repite `make ENV=eks stage-core`.
  - Falta el paquete: repite el paso 17.
  - Digest inválido: revisa `image.json`; se regenera con `make ENV=eks cc-package`.

### 19. Instalar, aprobar y confirmar chaincodes en EKS

- **Prerrequisitos:** paso 18 completado.
- **Comando exacto:**

```bash
make ENV=eks cc-deploy
```

- **Resultado esperado:** instalación en todos los peers de cada organización, aprobaciones completas, `commit` y definiciones confirmadas.
- **Troubleshooting:**
  - El pod de chaincode no puede descargar la imagen: el rol de los nodos EKS necesita permiso de pull sobre los repos `votium/cc-*` y `votium/*`.
  - `already successfully installed`: éxito, no error.
  - No se confirma un upgrade: sube `sequence`; el script compara la secuencia confirmada.
  - Pod en `Error` sin `peer.address`: corrige el `CMD` de la imagen en `votium-chaincode`.
  - No aparecen pods tras una reanudación: borra los Jobs viejos del builder y repite.

### 20. Consultar el estado en EKS

- **Prerrequisitos:** paso 19 completado.
- **Comando exacto:**

```bash
make ENV=eks cc-status
```

- **Resultado esperado:** definiciones confirmadas con versión y secuencia; pods `peerN-cc-*` si ya hubo invocaciones.
- **Troubleshooting:**
  - Falta una definición: revisa el commit y las aprobaciones en el paso 19.
  - El pod no aparece hasta la primera invocación; es normal.

### 21. Probar los chaincodes en EKS

- **Prerrequisitos:** paso 19 completado.
- **Comando exacto:**

```bash
make ENV=eks test-chaincode
```

- **Resultado esperado:** `OK` por chaincode y organización, firmas desplegadas y `Chaincodes: TODO OK`.
- **Troubleshooting:**
  - El pod no arranca: revisa los eventos del pod y el permiso ECR del nodo.
  - Funciones distintas: publica la imagen correcta o corrige `config/chaincodes.yaml`.
  - Sin respuesta en el primer intento: el test reintenta mientras el pod arranca.

### 22. Probar mTLS en peers en EKS

- **Prerrequisitos:** paso 14 completado.
- **Comando exacto:**

```bash
make ENV=eks test-mtls-peers
```

- **Resultado esperado:** acepta certificado válido, rechaza sin certificado y rechaza CA ajena; `mTLS de peers: TODO OK`.
- **Troubleshooting:**
  - Faltan certificados de cliente: repite `make ENV=eks peers-join`.
  - Un peer acepta conexiones sin certificado: revisa su ConfigMap y reinícialo.

### 23. Probar mTLS en orderers en EKS

- **Prerrequisitos:** paso 12 completado.
- **Comando exacto:**

```bash
make ENV=eks test-mtls-orderers
```

- **Resultado esperado:** los cinco orderers aceptan certificado válido y rechazan sin certificado o con CA ajena; `mTLS de orderers: TODO OK`.
- **Troubleshooting:**
  - Error de conexión: revisa el NLB interno, el DNS privado y Traefik.
  - Falla un nodo: su pod o su certificado no está listo.

### 24. Probar Raft en EKS (opcional)

- **Prerrequisitos:** pasos 12 y 19 completados; ventana de mantenimiento.
- **Comando exacto:**

```bash
make ENV=eks test-raft
```

- **Resultado esperado:** tolerancia con 3 de 5, fallo sin quórum y convergencia de altura al recuperar. Tarda unos 5 minutos y apaga orderers.
- **Troubleshooting:**
  - Un test que debe fallar pasa: revisa que el script conserve `--waitForEvent`.
  - El PDB puede bloquear el escalado a cero; el test escala Deployments y espera. Ejecútalo en una ventana controlada.

### 25. Crear identidades del backend en EKS

- **Prerrequisitos:** paso 9 completado.
- **Comando exacto:**

```bash
make ENV=eks backend-identities
```

- **Resultado esperado:** `org1-api`, `org5-api` y `org5-explorer` enrolados en `build/eks/enrollments/`.
- **Troubleshooting:**
  - Falta bootstrap: repite `make ENV=eks identities`.
  - La CA rechaza la identidad: revisa el Secret de configuración de la CA.

### 26. Publicar credenciales en Secrets Manager

- **Prerrequisitos:** pasos 14 y 25 completados; prefijo `aws.secrets_prefix` definido.
- **Comando exacto:**

```bash
make ENV=eks backend-export
```

- **Resultado esperado:** secretos `<prefijo>/<org>/api-identity`, `client-tls`, `connection` y `<prefijo>/explorer/identity` creados o actualizados en Secrets Manager, cifrados con KMS si se configuró.
- **Troubleshooting:**
  - `Falta la identidad`: ejecuta el paso 25.
  - Faltan certificados TLS de cliente: repite `make ENV=eks peers-join`.
  - Permisos: el rol del bastión necesita `secretsmanager:CreateSecret` y `PutSecretValue`.
  - Valida el formato antes con `make ENV=eks backend-export-dry`.

### 27. Respaldar el estado final

- **Prerrequisitos:** pasos 15 y 26 completados.
- **Comando exacto:**

```bash
make ENV=eks eks-state-push
```

- **Resultado esperado:** nueva versión del estado en S3 con las identidades del backend y los cambios de chaincode.
- **Troubleshooting:**
  - Repite el push tras cualquier cambio de identidades o de configuración del canal; es la única copia de las claves de admin.

### 28. Verificación final en EKS

- **Prerrequisitos:** todos los pasos anteriores completados.
- **Comando exacto:**

```bash
make ENV=eks channel-status
make ENV=eks peers-status
```

- **Resultado esperado:** los cinco orderers con la misma altura y un líder; los diez peers con la misma altura y un líder de gossip por organización; CouchDB responde en el peer1 de cada organización.
- **Troubleshooting:**
  - Alturas distintas: espera la sincronización y revisa el orderer líder.
  - Un peer sin líder: revisa `CORE_PEER_GOSSIP_BOOTSTRAP` y la conectividad interna.
  - CouchDB no responde: revisa el sidecar y el PVC.
  - Comprobaciones adicionales: `kubectl --context votium-prod -n fabric get pdb` debe mostrar `ALLOWED DISRUPTIONS 1`, y el backend debe conectar a `orgN-peer-gateway-svc.fabric.svc.cluster.local:7051` sin pasar por el NLB.
