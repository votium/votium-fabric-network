# Arquitectura

## Topología

````mermaid
flowchart LR
  subgraph Fabric[namespace fabric]
    CA[6 Fabric CA: org0..org5]
    O[5 orderers Raft - org0]
    P[peers por org + sidecar CouchDB]
    CC[pods de chaincode - los lanza el peer]
  end
  T[Traefik - SNI passthrough] --> O
  T --> P
  B[backend - namespace backend] -->|gateway 7051 mTLS| P
  P --> CC
  P --> O
````

- **Orgs de peers:** Org1 Secretaría General, Org2 Vicerrectoría Académica, Org3 Representantes de Estudiantes,
  Org4 Representantes de Profesores, Org5 Auditor (solo lectura). **Orderer:** una sola organización (`OrdererMSP`).
- **Raft:** 5 consenters, quórum 3. Tolera la caída de 2 orderers. Validado en local (`make test-raft`).
- **Canal único:** `votium-channel`. **State DB:** CouchDB como sidecar de cada peer, con su PVC.
- **TLS y mTLS** en peers, orderers y puertos de administración. Los clientes presentan un certificado TLS emitido
  por la CA TLS de su org (`orgN-client-tls-cert`).

## Identidad y confianza

- Cada org tiene una **Fabric CA** (identidades) y un **issuer cert-manager** (TLS). Son cadenas de confianza distintas.
- NodeOUs activos: los roles `peer`, `orderer`, `admin` y `client` salen del certificado.
- El MSP de cada nodo vive en un Secret `<org>-<nodo>-msp`. La clave raíz de cada CA vive en su PVC `data-<org>-ca`.
- El backend usa una identidad `client` (`<org>-api`), no un administrador.

## Políticas

Se definen de forma estructurada en `config/network.yaml` y `config/chaincodes.yaml`; un solo constructor genera las
cadenas de Fabric. **La fuente de verdad es `make show-config`**, no esta tabla.

| Ámbito | Política |
|---|---|
| Admins del canal | AND de los admins de Org1 a Org4 |
| LifecycleEndorsement y Endorsement por defecto | AND de las peers de Org1 a Org4 |
| Cada chaincode | La suya, en `config/chaincodes.yaml` (la política es por chaincode, no por función) |

Org5 no figura en ninguna política de endorsement. **La escritura se le bloquea en el chaincode, no en la
configuración del canal** (ver `docs/decisiones.md`).

## Qué vive en cada repositorio

| Repositorio | Contenido |
|---|---|
| Infra (Terraform) | VPC, EKS, nodos, addons, StorageClass, cert-manager, Traefik y NLB, DNS, ECR, S3, KMS, bastión, RDS, namespaces |
| **Este (fabric)** | Red Fabric, configuración, políticas, gobernanza del ciclo de vida del chaincode, scripts |
| Chaincode | Código y pruebas de los contratos; publica imágenes en ECR |
| Backend y frontend | Aplicación. Consume los secretos que publica `make backend-export` |

Este repositorio **comprueba** lo que Terraform debe dejar (`make eks-preflight`), no lo instala.

## Dónde está lo irremplazable

| Elemento | Dónde | Por qué importa |
|---|---|---|
| Claves de admin, génesis, contraseñas | `build/<ENV>/` (en EKS, S3 cifrado) | No se regeneran: sin ellas no hay control administrativo del canal |
| Clave raíz de cada CA | PVC `data-<org>-ca` | Es la raíz de confianza de la org |
| CA TLS de cada org | Secret `<org>-tls-cert-issuer-secret` | Su certificado está incrustado en el MSP del canal |
| Ledger | PVC de peers y orderers | Es el dato |
