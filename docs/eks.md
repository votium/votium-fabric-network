# Despliegue en EKS

> **Estado:** nada de este documento se ha ejecutado contra AWS. Es el contrato con la infraestructura (Terraform)
> y el procedimiento previsto. El primer despliegue real puede descubrir diferencias.

## 1. Lo que Terraform debe dejar

`make ENV=eks eks-preflight` comprueba esto y falla si falta algo obligatorio.

| Elemento | Requisito |
|---|---|
| Nodos | Al menos 3, `arm64`, en 3 zonas |
| StorageClass | `gp3` (el nombre sale de `env/eks.yaml`), `WaitForFirstConsumer`, driver `ebs.csi.aws.com` |
| cert-manager | Instalado con sus CRDs y disponible |
| Traefik | Con CRDs; el Service `traefik` con NLB interno y solo el puerto 443 expuesto |
| Namespaces | `fabric`, `backend`, `traefik`. Sin Pod Security `restricted` en `fabric` |
| ECR | Los repositorios de `config/network.yaml` (imágenes) y de `config/chaincodes.yaml` (chaincodes) |
| S3 | Bucket cifrado y versionado para `build/eks` (`aws.state_bucket`) |
| DNS | Zona privada de `fabric.votium.click` con wildcard hacia el NLB |
| Permisos | El rol del bastión puede crear secretos, deployments, PVC, certificados e IngressRouteTCP en `fabric` |
| vpc-cni | Con network policy activada (si no, las `NetworkPolicy` no se aplican) |

Avisos (no bloquean): AWS Load Balancer Controller, network-policy-agent, metrics-server, versionado del bucket.

**Pendiente de acordar:** hoy `config/chaincodes.yaml` usa los repos `votium/cc-voting`, `cc-election-admin` y
`cc-candidates`, y Terraform crea `cc-ballot`, `cc-election` y `cc-eligibility`. El preflight lo marcará como fallo
hasta definir los contratos (ver `docs/pendientes.md`).

## 2. Valores que hay que fijar en `env/eks.yaml`

`aws.cluster_name` y `aws.state_bucket` vienen como `CAMBIAR`; el preflight falla mientras sigan así.

## 3. Preparar el bastión (una vez)

Amazon Linux 2023 arm64, acceso por SSM, en subred privada.

    ./scripts/eks/bootstrap-bastion.sh <cluster> us-east-1 votium-eks

Instala Docker, `kubectl` (versión del cluster), `yq`, `skopeo` (si está disponible), los binarios de Fabric
`linux-arm64` y configura el contexto `votium-eks`. Cierra y abre la sesión para que aplique el grupo `docker`.
Para obtener el código: `git clone` con una *deploy key* de solo lectura (guardada en Secrets Manager) y
`git checkout vX.Y.Z`. Se despliega siempre desde un tag.

## 4. Despliegue

    export ENV=eks
    make eks-preflight
    make eks-mirror            # copia las imágenes de Fabric a ECR (eks-mirror-dry muestra el plan)
    make eks-state-pull        # restaura build/eks si ya existe
    make network-up
    make eks-state-push        # claves de admin a salvo ANTES de seguir
    make cc-up
    make backend-identities
    make backend-export
    make eks-state-push

`make up-eks` encadena todo lo anterior. Si se corta, relanza el target que falló: son idempotentes.

## 5. Secretos para el backend (Secrets Manager)

Prefijo `aws.secrets_prefix` (por defecto `votium/fabric`). `make backend-export-dry` valida la construcción sin AWS.

| Secreto | Campos |
|---|---|
| `<prefijo>/<org>/api-identity` | `mspId`, `certificate`, `privateKey` |
| `<prefijo>/<org>/client-tls` | `cert`, `key`, `peerTlsCa` |
| `<prefijo>/<org>/connection` | `endpoint`, `channel`, `mspId`, `chaincodes` |
| `<prefijo>/explorer/identity` | Igual que `api-identity`, con la identidad de Explorer |

Tu infraestructura los sincroniza con External Secrets hacia el namespace `backend`. El backend se conecta a
`endpoint` (nombre del Service dentro del cluster, que está en los SAN del certificado del peer). **No pasa por el NLB.**
Orgs del backend: `backend.orgs` en `env/eks.yaml`.

El secreto `connection` y su formato los propuse yo: confírmalos con el equipo del backend.

## 6. Pruebas específicas de EKS

| Prueba | Esperado |
|---|---|
| `make peers-status` | 10 peers con la misma altura y **un** líder por org |
| Orderers por nodo | En 3 nodos distintos (2/2/1) |
| `kubectl -n fabric get pdb` | `ALLOWED DISRUPTIONS 1` |
| Pod del namespace `backend` hacia `org1-peer-gateway-svc.fabric.svc.cluster.local:7051` | Conecta |
| El mismo hacia el puerto 7052, o desde otro namespace | Falla por timeout |
| Drenar un nodo | La red sigue; vuelven los pods en su zona |

Después, la prueba de carga con los 400 usuarios concurrentes previstos para calibrar recursos
(los de `env/eks.yaml` son estimaciones sin medir).
