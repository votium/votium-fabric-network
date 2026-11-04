# Referencia de configuración

## `config/network.yaml`

| Campo | Significado |
|---|---|
| `network.channel` | Nombre del canal |
| `fabric.*` | Versiones de Fabric, CA, CouchDB y builder |
| `orderer.msp_id`, `orderer.count` | MSP del orderer; número de nodos (impar, 3 o más) |
| `orderer.raft.*`, `orderer.batch.*` | Parámetros de Raft y de bloques |
| `orgs[]` | `id` (`org1..orgN`, en orden), `msp`, `name`. El orderer es siempre `org0` |
| `groups` | Grupos de orgs reutilizables en políticas |
| `channel_policies.{admins,lifecycle,endorsement}` | Políticas del canal |
| `images[]` | Imágenes de terceros: `match` (texto en `templates/`), `source`, `repo` (ECR), `tag_from` |

## `config/chaincodes.yaml`

| Campo | Significado |
|---|---|
| `name` | Nombre del chaincode (minúsculas, dígitos y `-`) |
| `source` | Carpeta del código (temporal) |
| `image_repo` | Repositorio ECR de la imagen |
| `version`, `sequence` | Se suben juntos en cada actualización |
| `policy` | Política de endorsement (ver abajo) |
| `install_on` | `all` o lista de orgs |

## Políticas

    {type: all | any | n_of, n: <N>, role: peer | admin | member | client, group: <grupo>}
    {type: all, role: peer, orgs: [org1, org2]}

`group` y `orgs` son alternativos. `n` solo se usa con `n_of`. Se construyen en `scripts/lib/policy.sh`:
`all` → `AND(...)`, `any` → `OR(...)`, `n_of` → `OutOf(n, ...)`.

## `env/<ENV>.yaml`

| Campo | Significado |
|---|---|
| `namespace`, `domain`, `https_port`, `kube_context` | Destino y nombres. `domain` entra en los SAN de todos los certificados: no se cambia tras generar |
| `peers_per_org` | Peers por organización |
| `storage_class` | StorageClass de todos los PVC |
| `cluster.*` | Solo local: kind, registro y versiones de Traefik y cert-manager |
| `images.registry` | `localhost:5000` o `auto` (cuenta AWS, o la variable `ECR_REGISTRY`) |
| `images.mirror` | `true`: las imágenes de terceros se reescriben a tu ECR |
| `hardening.*` | `network_policies`, `zone_spread`, `orderer_pdb` |
| `resources`, `quota` | Recursos y cuotas (solo si se definen) |
| `aws.*` | Región, cluster, bucket de estado, prefijo de secretos, clave KMS |
| `backend.orgs`, `backend.explorer` | Identidades para el backend y Explorer |

Para añadir un valor: defínelo en el YAML y léelo con `net`/`envc` en `scripts/lib/config.sh`. No lo escribas en un script.
