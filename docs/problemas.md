# Problemas conocidos

Fallos reales encontrados durante la construcción, con su causa.

| Síntoma | Causa | Solución |
|---|---|---|
| `Authentication failure` al enrolar tras `make net-down` | `build/<ENV>` conservaba identidades de CAs anteriores | `make net-down` ya borra `build/local`. A mano: `rm -rf build/local` |
| `aws ... ecr.null.amazonaws.com` en local | Una variable `ECR_REGISTRY` exportada en la terminal | `unset ECR_REGISTRY`. Usa un subshell: `( export ECR_REGISTRY=...; make ENV=eks ... )` |
| Pods de peer en `CrashLoopBackOff` | CouchDB muere por `OOMKilled` (límite bajo) | Límite de CouchDB en 1 GiB |
| Peers sin arrancar con poca memoria | Docker Desktop con menos de 12 GB | Subir la memoria o reducir `peers_per_org` |
| `install` falla en el builder: la etiqueta debe ser RFC1035 | Etiqueta del paquete con `_` o `.` | Se usa `nombre-1-0`. `cc_validate` lo comprueba |
| Pod de chaincode en `Error`: falta `peer.address` | `fabric-chaincode-node start` no lee las variables de entorno | El `CMD` del Dockerfile pasa `--peer.address` y `--chaincode-id-name` |
| `._code.tar.gz` dentro del paquete | `tar` de macOS añade metadatos AppleDouble | `COPYFILE_DISABLE=1` y `--no-xattrs` |
| Un test "debe fallar" pasa | `peer chaincode invoke` no espera el commit por defecto | `--waitForEvent` |
| `fabric-ca-client`: no encuentra `tlsca-cert.pem` | Rutas relativas respecto a `~/.fabric-ca-client` | Usar rutas absolutas |
| La CA rechaza a `rcaadmin` | El arranque con `-b` no creó el usuario. Causa no determinada | La identidad va en la config de la CA, en un Secret (`<org>-ca-config`) |
| `jq: parse error` con `osnadmin channel list` | Imprime `Status: 200` antes del JSON | Se extrae la altura con `sed` |
| Recetas del Makefile ignoradas o error de `missing separator` | Espacios en lugar de tabulador | Tabuladores. `grep -n '^    ' Makefile mk/*.mk` |
| `yq: unknown flag` o consultas que no funcionan | `yq` de Python en lugar de Mike Farah | `brew install yq` y comprobar `yq --version` |
| Pods de chaincode sin lanzarse tras reanudar | Jobs viejos del builder | Borrarlos y repetir la consulta |

Para fallos nuevos, recoge: el comando, el error completo, `kubectl -n fabric get pods` y el log del pod
(`kubectl -n fabric logs deploy/<nombre> -c main`).
