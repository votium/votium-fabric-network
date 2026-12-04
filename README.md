# votium-fabric-network

Configuración, gobernanza y despliegue de la red Hyperledger Fabric 2.5 de Votium. Este repositorio define la topología de la red, las organizaciones, las políticas de endorsement, el ciclo de vida de los chaincodes y los scripts de despliegue sobre Kubernetes.

El código de los contratos y sus pruebas vive en el repositorio externo `votium-chaincode`. Aquí se gobierna qué imagen, versión, secuencia, política y organizaciones se despliegan.

La red se puede ejecutar en dos entornos:

| Entorno | Plataforma | Organizaciones | Peers | Orderers |
|---|---|---|---|---|
| `local` | kind sobre Docker Desktop | org1 a org5 | 1 por organización (5) | 5 Raft |
| `eks` | Amazon EKS | org1 a org5 | 2 por organización (10) | 5 Raft |

En ambos casos hay una única organización de ordenación (`OrdererMSP`, org0) y un único canal, `votium-channel`.

## Prerrequisitos

| Herramienta | Uso | Nota |
|---|---|---|
| Docker Desktop | Cluster kind, registro local y construcción de chaincodes | Asigna al menos 12 GB de memoria para el entorno local |
| `make` y `bash` | Ejecución de targets y scripts | macOS/Linux |
| `kubectl` | Operación del cluster | Versión compatible con el cluster |
| `kind` | Cluster Kubernetes local | Solo entorno local |
| `helm` | Traefik y cert-manager en local | |
| `jq` | Procesamiento de JSON en scripts | |
| `yq` | Lectura de YAML | Debe ser el `yq` de Mike Farah v4, no el de Python |
| `envsubst` | Renderizado de plantillas | Paquete `gettext` |
| `openssl` | Certificados y secretos | |
| `peer`, `osnadmin`, `configtxgen`, `fabric-ca-client` | Operación de Fabric | Fabric 2.5.16 y Fabric CA 1.5.17 |
| AWS CLI v2 | EKS, ECR, S3 y Secrets Manager | Solo producción |
| `skopeo` o `docker buildx` | Mirror de imágenes a ECR | Solo producción |

Comprobación rápida de herramientas locales:

```bash
make prereqs
```

Los binarios de Fabric se pueden instalar con el script oficial de Hyperledger o con el bootstrap del bastión. En macOS, `yq` y `jq` suelen instalarse con Homebrew; verifica siempre `yq --version` antes de ejecutar los scripts.

## Estructura del repositorio

| Ruta | Contenido |
|---|---|
| `Makefile` | Punto de entrada; selecciona `ENV=local` o `ENV=eks` y delega en `mk/` |
| `config/network.yaml` | Fuente única de canal, versiones, organizaciones, grupos, políticas e imágenes |
| `config/chaincodes.yaml` | Chaincodes, contratos, versiones, secuencias, políticas, funciones e imágenes/digests |
| `config/fabric/` | `core.yaml` del peer y plantilla de configuración de Fabric CA |
| `env/local.yaml`, `env/eks.yaml` | Valores específicos de cada entorno |
| `mk/` | Targets de `make` por dominio: cluster, red, chaincode, backend, EKS, pruebas y lint |
| `scripts/` | Implementación de generación, red, chaincode, backend, EKS, pruebas y utilidades |
| `templates/` | Plantillas Kubernetes de CAs, orderers, peers, TLS y RBAC |
| `infra-local/` | Configuración de kind y valores de Traefik para local |
| `build/<ENV>/` | Artefactos generados (manifiestos, génesis, identidades, paquetes). No se versiona |
| `docs/` | Documentación técnica |

Las rutas principales dentro de `scripts/`:

| Ruta | Contenido |
|---|---|
| `scripts/lib/` | Carga de configuración, políticas, helpers de peer, chaincode y pruebas |
| `scripts/generate/` | Generación de `configtx.yaml`, manifiestos y overlays |
| `scripts/network/` | Secrets de CA, identidades, orderers, peers, canal y rollouts |
| `scripts/chaincode/` | Empaquetado y ciclo de vida del chaincode |
| `scripts/backend/` | Identidades y exportación de credenciales para el backend |
| `scripts/eks/` | Preflight, mirror de imágenes, estado en S3 y bootstrap del bastión |
| `scripts/test/` | Pruebas de chaincode, mTLS y Raft |

## Documentación

| Documento | Contenido |
|---|---|
| [Arquitectura](docs/architecture.md) | Topología local y de producción: organizaciones, peers, orderers, consenso, canales, políticas e interconexión |
| [Chaincodes](docs/chaincode.md) | Rol de los chaincodes, contratos desplegados, políticas, imágenes y ciclo de vida |
| [Configuración](docs/configuration.md) | Archivos de configuración, TLS, secretos, endurecimiento, variables y artefactos generados |
| [Despliegue](docs/deployment.md) | Guía paso a paso para local y EKS, con prerrequisitos, comandos, resultados y troubleshooting |

## Flujo de trabajo

| Objetivo | Comando |
|---|---|
| Ver la configuración resuelta sin cluster | `make show-config` |
| Validar scripts y documentación | `make lint` |
| Comprobar que la documentación cita targets existentes | `make docs-check` |
| Despliegue local completo (atajo) | `make up` |
| Desmontar el entorno local | `make net-down` |

Para el despliegue real, sigue la secuencia detallada en [docs/deployment.md](docs/deployment.md). Los targets individuales permiten identificar exactamente en qué fase falla el entorno.

## Contribución

Antes de abrir una PR:

```bash
make lint
```

Si el cambio toca scripts, plantillas o `mk/`, valida el flujo local completo. Los cambios de configuración de red o de chaincode deben actualizar la documentación de `docs/` y, cuando aplique, subir la `sequence` del chaincode correspondiente.
