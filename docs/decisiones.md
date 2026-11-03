# Decisiones de diseño

| Decisión | Motivo |
|---|---|
| `Deployment` con `replicas: 1` y `Recreate`, no `StatefulSet` | Un PVC propio por pod da la misma garantía de almacenamiento y conserva los nombres `deploy/<nodo>` que usan los scripts |
| MSP de cada nodo en un Secret | Con un volumen por pod no se puede compartir un volumen de identidades. Los Secrets se cifran con KMS en EKS |
| CouchDB como sidecar de cada peer, con PVC propio | Sin volumen, un reinicio vaciaba el state DB mientras el ledger seguía |
| El chaincode se instala solo en `peer1` de cada org | Los demás peers replican el ledger; ahorra pods de chaincode |
| k8s builder con imágenes por digest | El peer no tiene Docker. El digest es lo que exige el builder |
| Traefik en lugar de ingress-nginx | El proyecto ingress-nginx se retiró en marzo de 2026: sin parches de seguridad |
| La config de cada CA va en un Secret | El arranque con `-b` no creó el usuario de bootstrap; así la contraseña es aleatoria y no sale en logs |
| Org5 (auditor) es de solo lectura **por el chaincode** | Las consultas también son propuestas y usan `/Channel/Application/Writers`. Restringirlo impediría leer. Endurecerlo en el canal queda pendiente |
| Un voto por clave `(elección, votante)` | Evita conflictos de concurrencia de un contador compartido |
| El voto solo lee de los otros chaincodes | Una transacción exige la política de **cada** chaincode donde escribe |
| `Admins` y `LifecycleEndorsement` exigen las 4 orgs | Quien cambia el código que cuenta los votos debe tener la misma exigencia que cerrar la votación |
| Certificados de hoja a 1 año, sin rotar claves | El valor por defecto (90 días) exigía reiniciar pods cada 2 meses |
| 1 peer por org en local | Límite de memoria. En EKS son 2 |
| Lo generado no se versiona (`build/`) | Se regenera desde plantillas y configuración |
| Una sola fuente de configuración en YAML | Evita que política, test y despliegue se desincronicen |
| Despliegue de EKS desde tags | Se sabe exactamente qué código está en producción |
