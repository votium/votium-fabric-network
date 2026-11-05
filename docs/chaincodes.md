# Chaincodes

El código vive en `votium-chaincode`. Su pipeline publica una imagen por chaincode en ECR (`votium/cc-<nombre>`, tag
inmutable). Este repositorio **gobierna** el despliegue: política, versión, secuencia y orgs, en `config/chaincodes.yaml`.

| Chaincode | Contrato | Política |
|---|---|---|
| `elections` | `Elections` | AND de Org1 a Org4 |
| `candidates` | `Candidates` | AND de Org1 y Org2 |
| `voters` | `Voters` | AND de Org1 y Org2 |
| `voting` | `Voting` | 3 de Org1 a Org4 |

La fuente de verdad de políticas y funciones es `config/chaincodes.yaml` y `make show-config`.

## Contrato de la imagen

La imagen debe cumplir esto, o el pod del chaincode falla al arrancar:

- Arrancar con `fabric-chaincode-node start --peer.address "$CORE_PEER_ADDRESS" --chaincode-id-name "$CORE_CHAINCODE_ID_NAME"`.
- `fabric-shim` y `fabric-contract-api` en la serie 2.5.
- Ser `linux/arm64` (los nodos son Graviton), idealmente multi-arch.
- Tag inmutable. El digest se fija en el paquete.
- El contrato debe exponer exactamente las funciones de `config/chaincodes.yaml`.

## Cómo llega una imagen a la red

| Entorno | `chaincodes.source` | Qué hace `make cc-package` |
|---|---|---|
| EKS | `registry` | Busca `votium/cc-<nombre>:<tag>` en ECR, resuelve su digest, lo compara con `image_digest` (si está fijado) y comprueba `linux/arm64` |
| Local | `build` | Construye desde `chaincodes.build_path` (checkout de `votium-chaincode`) y publica en `localhost:5000` |

`make cc-resolve` muestra repo, tag y digest sin empaquetar. En EKS conviene **fijar `image_digest`** en la configuración:
así el digest aprobado queda en la revisión de la PR.

## Publicar una versión nueva

1. El pipeline de `votium-chaincode` publica la imagen con un tag nuevo.
2. Edita `config/chaincodes.yaml`: sube `version` **y** `sequence`, pon `image_tag` si difiere y `image_digest` (de `make cc-resolve`).
   Cambiar solo la imagen también exige subir la secuencia. Cambiar la política también.
3. PR, `make cc-up`, `make test-chaincode`.

## Reglas de diseño

- Una transacción debe cumplir la política **de cada chaincode en el que escribe**. Un chaincode que solo lee de otro no le exige su política.
- Los peers que endosan un voto necesitan instalados todos los chaincodes que `voting` consulta.
- Un chaincode no puede tener dos políticas: la política es por chaincode, no por función.
