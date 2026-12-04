# Chaincodes

## Rol en la red

Los chaincodes son los contratos que implementan la lógica de Votium: elecciones, candidatos, votantes y votos. Se ejecutan en pods que el peer lanza con el builder de Kubernetes y se comunican con el peer por gRPC (puerto 7052). El estado validado se escribe en el ledger y en CouchDB.

Este repositorio no contiene el código de los contratos. El código fuente, las pruebas unitarias y el pipeline de publicación de imágenes viven en el repositorio externo `votium-chaincode`. Aquí solo se gobierna el despliegue: qué chaincode se instala, en qué organizaciones, con qué versión, secuencia, imagen y política de endorsement.

## Chaincodes desplegados

La definición está en `config/chaincodes.yaml`; `make show-config` muestra la versión resuelta.

| Chaincode | Contrato | Versión | Secuencia | Política | Instalación |
|---|---|---|---|---|---|
| `elections` | `Elections` | 1.2.0 | 2 | AND de peers de org1, org2, org3, org4 | Todas las organizaciones |
| `candidates` | `Candidates` | 1.1.0 | 2 | AND de peers de org1 y org2 | Todas las organizaciones |
| `voters` | `Voters` | 1.1.0 | 2 | AND de peers de org1 y org2 | Todas las organizaciones |
| `voting` | `Voting` | 1.1.0 | 2 | `OutOf(3)` de peers de org1, org2, org3, org4 | Todas las organizaciones |

Funciones que debe exponer cada contrato según `config/chaincodes.yaml`:

| Chaincode | Funciones |
|---|---|
| `elections` | `CreateElection`, `StartElection`, `CancelElection`, `CloseElection`, `PublishElection`, `GetElection`, `ListElections` |
| `candidates` | `RegisterCandidate`, `GetCandidate`, `ListCandidates` |
| `voters` | `RegisterVoters`, `GetVoterStatus`, `IssueToken`, `MarkVoted`, `MarkVotedBatch` |
| `voting` | `CastVote`, `GetVotesByElection`, `GetTally` |

`make test-chaincode` verifica que el contrato y las funciones desplegadas coinciden exactamente con esta configuración.

## Interacción con la red

1. La aplicación envía una propuesta a un peer (`orgN-peer-gateway-svc:7051`) con la función y los argumentos.
2. El peer ejecuta el chaincode en simulación, sin escribir en el ledger, y devuelve una respuesta endosada.
3. La aplicación reúne los endosos que exige la política del chaincode y envía la transacción al orderer.
4. El orderer la incluye en un bloque; los peers validan la política y confirman el bloque.
5. El estado se actualiza en CouchDB y el bloque se añade al ledger.

Reglas de interacción relevantes:

- Una transacción debe cumplir la política de **cada** chaincode en el que escribe. Un chaincode que solo lee de otro no exige la política del otro.
- Los peers que endosan un voto deben tener instalados todos los chaincodes que `voting` consulta.
- La política es por chaincode, no por función. No se puede aplicar una política distinta a `CastVote` que a `GetTally`.
- org5 (auditor) tiene instalados los chaincodes y puede consultar, pero no pertenece a ninguna política de endoso. La restricción de escritura se aplica en la lógica del contrato.

## Ciclo de vida

El ciclo de vida se ejecuta con `make cc-up`, que encadena empaquetado y despliegue, o paso a paso con los targets individuales.

| Fase | Target | Qué hace |
|---|---|---|
| Resolver imagen | `make cc-resolve` | Muestra repositorio, tag y digest sin empaquetar |
| Empaquetar | `make cc-package` | Genera `build/<ENV>/chaincode/<nombre>/<nombre>.tgz` |
| Precheck | `make cc-precheck` | Comprueba paquete, digest y capacidad de descarga de la imagen |
| Instalar | `make cc-deploy` | Instala en todos los peers de cada organización, aprueba y confirma |
| Estado | `make cc-status` | Definiciones confirmadas y pods de chaincode |

El paquete usa el formato del builder de Kubernetes: `metadata.json` con `type: k8s` y una etiqueta RFC1035, e `image.json` con la imagen y el digest. La etiqueta se construye como `<nombre>-<version-con-guiones>`, por ejemplo `elections-1-2-0`.

## Imágenes y origen

| Entorno | `chaincodes.source` | Comportamiento de `make cc-package` |
|---|---|---|
| Local | `build` | Construye desde `chaincodes.build_path` (checkout local de `votium-chaincode`) y publica en `localhost:5000` |
| EKS | `registry` | Busca `votium/cc-<nombre>:<tag>` en ECR, resuelve el digest, lo compara con `image_digest` y verifica que la imagen incluya `linux/arm64` |

La imagen debe cumplir este contrato o el pod del chaincode falla:

- Arrancar con `fabric-chaincode-node start --peer.address "$CORE_PEER_ADDRESS" --chaincode-id-name "$CORE_CHAINCODE_ID_NAME"`.
- Usar `fabric-shim` y `fabric-contract-api` de la serie 2.5.
- Ser `linux/arm64` (nodos Graviton), idealmente multiarquitectura.
- Publicarse con un tag inmutable.
- Exponer exactamente las funciones declaradas en `config/chaincodes.yaml`.

En EKS conviene fijar `image_digest` en `config/chaincodes.yaml`: así el digest aprobado queda revisado en la PR y `make cc-package` falla si ECR devuelve otro.

## Publicar una versión nueva

1. El pipeline de `votium-chaincode` publica la imagen con un tag nuevo.
2. Edita `config/chaincodes.yaml`: sube `version` y `sequence`, ajusta `image_tag` si difiere y fija `image_digest` (valor de `make cc-resolve`).
3. Abre la PR con el cambio de configuración.
4. Ejecuta `make cc-up` y luego `make test-chaincode`.

Cambiar solo la imagen, o cambiar la política, también exige subir `sequence`. El commit compara la secuencia confirmada con la solicitada; no basta con que el chaincode exista.
