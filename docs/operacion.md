# Operación

## Copias de seguridad

Lo irremplazable (ver `docs/arquitectura.md`):

| Qué | Cómo protegerlo | Estado |
|---|---|---|
| `build/eks/` (admins, génesis, contraseñas) | `make eks-state-push` tras cada cambio de identidades | Scripts hechos, sin ejecutar |
| PVC de las CAs (`data-<org>-ca`) | Snapshots EBS (AWS Backup) | **Sin implementar** |
| Secrets `<org>-tls-cert-issuer-secret` | Exportarlos cifrados | **Sin implementar** |
| Ledger (PVC de peers y orderers) | Snapshots EBS | **Sin implementar** |

La `StorageClass` con `reclaimPolicy: Retain` evita perder datos al borrar un PVC, pero deja volúmenes huérfanos al
desmontar el entorno.

Los MSP de nodo (`*-msp`) se pueden regenerar con `make identities`, mientras exista `build/<ENV>/secrets/` y la CA.
Aun así, haz copia del namespace antes de cambios grandes.

## Certificados

| Certificado | Duración | Nota |
|---|---|---|
| Issuers TLS por org | 10 años | Están incrustados en el MSP del canal |
| TLS de los orderers | 5 años | Su certificado está fijado en el génesis (`Consenters`) |
| TLS de peers, CAs y clientes | 1 año, renovación a los 11 meses | La clave no rota (`rotationPolicy: Never`) |
| Enrolamiento de Fabric CA | 1 año (valor por defecto) | |

**Tras una renovación hay que reiniciar los pods**: Fabric lee su certificado TLS solo al arrancar.
Para los peers: `make peers-restart`. Para los orderers, **uno a uno**: `make orderers-restart`.
No hay automatización (por ejemplo, Reloader).

**Rotación de los certificados de los orderers:** no existe procedimiento probado. Cambiar el certificado de un
consenter exige una actualización de la configuración del canal. Planifícala antes de que venzan.

## Actualizar un chaincode

1. Cambia el código en el repositorio de chaincodes y publica la imagen con una **versión nueva**
   (las etiquetas de ECR son inmutables).
2. Edita `config/chaincodes.yaml`: sube `version` y `sequence`. Si cambia la política, cámbiala ahí.
3. `make cc-up` (empaqueta, instala, aprueba y confirma con las orgs de LifecycleEndorsement).

Cambiar la política también exige subir la secuencia. Comprueba con `make cc-status`.

## Mantenimiento de nodos

- `PodDisruptionBudget` de los orderers (`minAvailable: n-1`): un drenaje de nodos nunca deja menos de 4 de 5.
- Reinicia orderers de uno en uno (`make orderers-restart` espera 15 s entre cada uno).
- Antes de drenar, `make channel-status`: los 5 orderers deben estar `active` con la misma altura.

## No automatizado

Añadir una organización o un orderer, rotar la contraseña de las CAs y restaurar desde copia. Hoy son tareas
manuales y requieren una actualización de la configuración del canal.
