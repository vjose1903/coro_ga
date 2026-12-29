# Coro Games

Aplicación Flutter para registrar partidas.

## Publicación con GitHub Actions

El script actualiza la versión, hace commit de los cambios pendientes y envía un tag a GitHub. El workflow valida el tag y las dependencias, y compila y firma en GitHub Actions. La prueba de contador incluida en `test/widget_test.dart` es la plantilla de Flutter y aún no está integrada como control de publicación.

- Android: genera el AAB, guarda el artefacto y lo publica en **Producción** de Google Play.
- iOS: genera el IPA firmado, guarda el artefacto y lo carga en App Store Connect para procesamiento. La revisión y publicación de la versión se gestionan desde App Store Connect.
- Los símbolos de las compilaciones ofuscadas quedan como artefactos separados.

### Configuración inicial

En el repositorio de GitHub, abre **Settings → Secrets and variables → Actions → New repository secret**. Crea estos secretos:

| Secreto | Contenido |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | Keystore de subida de Coro Games, codificado en Base64 |
| `ANDROID_STORE_PASSWORD` | Contraseña del keystore |
| `ANDROID_KEY_ALIAS` | Alias de la clave |
| `ANDROID_KEY_PASSWORD` | Contraseña de la clave |
| `IOS_CERTIFICATE_BASE64` | Certificado Apple Distribution exportado como P12 con su clave privada, en Base64 |
| `IOS_CERTIFICATE_PASSWORD` | Contraseña del P12 |
| `IOS_PROFILE_BASE64` | Perfil de distribución App Store para `com.inSpot.corogames`, en Base64 |
| `ASC_KEY_ID`, `ASC_ISSUER_ID` | ID y emisor de una clave de equipo de App Store Connect |
| `ASC_KEY_BASE64` | Archivo privado `.p8` de esa clave, en Base64 |

Para Google Play se usa Workload Identity Federation (OIDC), sin clave JSON. Configura la identidad como se indica abajo. Usa la clave de subida que ya registraste en Play.

### Google Play sin claves JSON

1. En Google Cloud, crea o reutiliza la cuenta de servicio de Coro Games. En **Play Console → Usuarios y permisos**, dale acceso solo a Coro Games y permiso para publicar en producción.
2. En la terminal, define estos valores con los datos reales. `REPO_ID` es el ID numérico del repositorio de GitHub (`gh api repos/OWNER/REPO --jq .id`).

```bash
PROJECT_ID="ID_DEL_PROYECTO_GOOGLE"
SA="CORREO_DE_LA_CUENTA_DE_SERVICIO"
REPO_ID="ID_NUMERICO_DEL_REPOSITORIO"
POOL="github-coro-games"
PROVIDER="github"
PROJECT_NUMBER=$(gcloud projects describe "$PROJECT_ID" --format='value(projectNumber)')

gcloud services enable iam.googleapis.com iamcredentials.googleapis.com sts.googleapis.com androidpublisher.googleapis.com --project="$PROJECT_ID"
gcloud iam workload-identity-pools create "$POOL" --project="$PROJECT_ID" --location=global --display-name="GitHub Coro Games"
gcloud iam workload-identity-pools providers create-oidc "$PROVIDER" \
  --project="$PROJECT_ID" --location=global --workload-identity-pool="$POOL" \
  --issuer-uri="https://token.actions.githubusercontent.com" \
  --attribute-mapping="google.subject=assertion.sub,attribute.repository_id=assertion.repository_id" \
  --attribute-condition="assertion.repository_id == '$REPO_ID' && assertion.ref.startsWith('refs/tags/')"
gcloud iam service-accounts add-iam-policy-binding "$SA" --project="$PROJECT_ID" \
  --role=roles/iam.workloadIdentityUser \
  --member="principalSet://iam.googleapis.com/projects/$PROJECT_NUMBER/locations/global/workloadIdentityPools/$POOL/attribute.repository_id/$REPO_ID"
```

3. En el repositorio de GitHub, abre **Settings → Secrets and variables → Actions → Variables**. Crea estas dos **variables**:

   - `GOOGLE_WORKLOAD_IDENTITY_PROVIDER`: `projects/NUMERO_PROYECTO/locations/global/workloadIdentityPools/github-coro-games/providers/github`.
   - `GOOGLE_PLAY_SERVICE_ACCOUNT`: correo de la cuenta de servicio (`SA`).

Protege los tags de release con reglas de GitHub. La condición del proveedor admite únicamente tags del repositorio indicado. No necesitas `GOOGLE_PLAY_SERVICE_ACCOUNT_JSON`; si ya creaste una clave JSON, revócala en Google Cloud cuando confirmes que la publicación funciona con OIDC.

Guía: [Workload Identity Federation con GitHub Actions](https://github.com/google-github-actions/auth#setting-up-workload-identity-federation).

### Configuración de Apple

En Apple Developer, crea o recupera un certificado **Apple Distribution** con su clave privada y un perfil **App Store** asociado al identificador `com.inSpot.corogames` y al mismo equipo. Exporta el certificado y su clave desde Acceso a Llaveros a un P12 protegido por contraseña. En App Store Connect → **Users and Access → Integrations**, crea una clave de equipo con permiso para cargar builds y descarga su `.p8`. Guarda estos archivos en un lugar seguro fuera del repositorio.

Puedes configurar los secretos con GitHub CLI. Primero verifica el repositorio destino:

```bash
gh repo view --json nameWithOwner,url
```

Desde zsh en macOS, sustituye las rutas por las de tus archivos. Las contraseñas se solicitan de forma interactiva:

```bash
base64 -i /ruta/keystore.jks | tr -d '\n' | gh secret set ANDROID_KEYSTORE_BASE64
base64 -i /ruta/distribution.p12 | tr -d '\n' | gh secret set IOS_CERTIFICATE_BASE64
base64 -i /ruta/profile.mobileprovision | tr -d '\n' | gh secret set IOS_PROFILE_BASE64
base64 -i /ruta/AuthKey_KEYID.p8 | tr -d '\n' | gh secret set ASC_KEY_BASE64
gh secret set ANDROID_STORE_PASSWORD
gh secret set ANDROID_KEY_ALIAS
gh secret set ANDROID_KEY_PASSWORD
gh secret set IOS_CERTIFICATE_PASSWORD
gh secret set ASC_KEY_ID
gh secret set ASC_ISSUER_ID
gh secret list
```

No subas claves privadas ni contraseñas al repositorio. Los secretos de GitHub son independientes del Llavero local.

### Publicar

Desde `main`, con Node.js y Git configurados:

```bash
node scripts/release.js
```

Elige mayor, menor, parche o conservar versión, selecciona plataformas y escribe el mensaje del commit. Confirma para enviar el commit y el tag a `origin`. **Ese envío inicia la publicación** de las plataformas seleccionadas. Para una versión ya enviada a una tienda, incrementa el número de compilación antes de publicar.

El tag tiene formato `X.Y.Z+N` para ambos, o `X.Y.Z+N-android` / `X.Y.Z+N-ios` para una plataforma. Sigue el resultado en **GitHub → Actions → Publicar Coro Games**. Si falla un job, corrige la causa y reintenta el job del tag existente. Antes de repetir una carga, revisa si la tienda ya recibió el build.

También puedes ejecutar el workflow manualmente sobre un tag de release existente. El tag debe coincidir con `pubspec.yaml`. El flujo no necesita compilar en el Mac ni usar `upload-app`.
