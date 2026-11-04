# Pendientes y no verificado

## Bloqueantes para el primer despliegue en EKS

1. **Contratos y repos ECR.** `config/chaincodes.yaml` apunta a `cc-voting`, `cc-election-admin`, `cc-candidates`;
   Terraform crea `cc-ballot`, `cc-election`, `cc-eligibility`. Se resuelve al definir los contratos.
2. **Infraestructura sin aprovisionar o sin validar.** `make eks-preflight` es el primer control real.
3. **`aws.cluster_name` y `aws.state_bucket`** siguen como `CAMBIAR`.

## Diseño abierto

- **Anonimato del voto.** Hoy el voto se guarda en claro con un `voterHash`. Si el hash es predecible, se puede
  asociar votante y candidato. Sin cifrado ni datos privados, cualquier org lee los votos.
- **Padrón de votantes** (elegibilidad): chaincode nuevo, consultado solo en lectura desde el voto.
- **Org5 solo lectura** se garantiza en el chaincode. Valorar endurecerlo en la configuración del canal.
- **`chaincode/util.js`** lista a mano las orgs que escriben; debería salir de la configuración.
- **`FinalizeCount`** no verifica el resultado contra los votos.
- **Autorización por usuario** (atributos en certificados), hoy solo por MSP.

## Sin verificar en AWS

- `NetworkPolicy` frente a las sondas TCP de las CAs. Si las CAs no pasan a `Ready`, empezar por ahí.
- Que el NLB publique solo el puerto 443 con la configuración de Traefik.
- `skopeo copy --all` hacia ECR, y los límites de descarga de Docker Hub.
- Reparto en 3 zonas con PVC zonales, y reprogramación de pods tras perder un nodo.
- Elección de líder y gossip entre 2 peers por org (en local solo hay 1).
- Fabric Explorer con una identidad `client`: puede exigir permisos de admin.
- Recursos reales: los de `env/eks.yaml` son estimaciones. Falta la prueba de carga (400 usuarios concurrentes).

## Operación

- Copias de seguridad de PVC (CAs y ledger) y de los issuers TLS.
- Reinicio automático tras renovar certificados (por ejemplo, Reloader).
- Procedimiento de rotación de los certificados de los orderers (config update).
- Fabric CA con PostgreSQL (RDS): una base por CA. Solo se probaría en un entorno desechable.
- Rotación de la contraseña de bootstrap de las CAs.
