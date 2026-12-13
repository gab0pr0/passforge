# PassForge: crea cualquier pase para Apple Wallet

App de iPhone (SwiftUI, iOS 17+) para diseñar credenciales, membresías, seguros, entradas, pases de abordar, cupones, tarjetas de regalo, tarjetas de presentación, fichas médicas y más, y agregarlos a **Apple Wallet**, la misma app donde están tus tarjetas bancarias.

```
PassForge/
├── ios/        App de iPhone (SwiftUI + SwiftData)
└── server/     Servidor de firma de pases (Node.js)
```

## Qué puede hacer

- **24 plantillas**: identificación, licencia, pasaporte, credencial de empleado o estudiante, seguro médico, ficha médica, vacunación, gimnasio, puntos, biblioteca, club, tarjeta de regalo, cupón, vuelo, tren o autobús, hotel, concierto, cine, estacionamiento, Wi-Fi, tarjeta de presentación y una en blanco.
- **Los 5 tipos de pase de Wallet**: genérico, tienda, evento, abordar (avión, tren, autobús, barco) y cupón.
- **Vista previa en vivo, igual a Wallet**, con frente y reverso. En el detalle, la tarjeta se voltea con una animación 3D.
- **Personalización completa**: 12 paletas, colores libres, degradados, contraste automático, logo, banda, foto, fondo, pie e icono. Las imágenes se ajustan solas a @1x, @2x y @3x.
- **Campos ilimitados** en cada sección (encabezado, principal, secundario, auxiliar y reverso), hasta el máximo que muestra Wallet. Se pueden reordenar.
- **Escáner**: copia el código de tu tarjeta física con la cámara (QR, PDF417, Aztec, Code128, EAN, UPC…) o desde una foto o captura de pantalla.
- **Escaneo de texto (OCR)**: llena un campo apuntando la cámara a un documento o leyendo una foto.
- **Fecha y ubicación**: el pase aparece en la pantalla bloqueada cerca de una fecha o al llegar a un lugar (búsqueda en Mapas).
- **Privacidad**: bloqueo de la app con Face ID, pases privados que piden Face ID para verse, opción para impedir que se compartan y notas privadas que no van a Wallet.
- **Biblioteca con pila estilo Wallet**: búsqueda, filtros por categoría, favoritos, duplicar y compartir el `.pkpass`.
- **Brillo al máximo** al mostrar un código, para que los lectores lo escaneen sin problema.
- **Actualización de pases**: si editas uno que ya está en Wallet, se reemplaza (mismo número de serie).

## Documentos con foto → Apple Wallet (iOS 27)

Plantillas de documentos: Identificación personal (INE), Licencia, Pasaporte, Credencial de empleado, Credencial de estudiante, Seguro médico y Certificado de vacunación.

1. **Tomar foto** (cámara de documentos de Apple) o **Elegir de la galería**.
2. La app detecta el documento, lo endereza y quita el fondo. Puedes **ajustar las esquinas** o **girarlo**.
3. **Agregar a Apple Wallet**.

En Wallet el pase usa el estilo **Poster Generic** (iOS 27). La foto va en `artwork.png` (358 × 448 pt, @1x/@2x/@3x):
- A todo el ancho y en su proporción real: tarjeta de 85.6 × 54 mm, pasaporte de 125 × 88 mm.
- Color liso arriba y abajo, fuera de la cabecera y de la franja inferior de Wallet.
- Sin campos, sin códigos y sin datos extraídos del documento.
- Incluye el estilo `generic` de respaldo para iOS 26 y anteriores.

**Privacidad:** las fotos se procesan y guardan solo en el iPhone. Los datos de la app se excluyen de la copia de iCloud. Si usas el servidor opcional, solo recibe `manifest.json` (huellas SHA-1), nunca imágenes. Ten en cuenta que, si tienes **Wallet** activado en iCloud, Apple sincroniza tus pases con tus otros dispositivos.

## Límites de Apple (aplican a cualquier app)

| Quiero agregar… | ¿Se puede? |
|---|---|
| Membresías, credenciales, seguros, entradas, boletos, cupones, etc. | ✅ Sí, como pases reales de Wallet |
| Copia de INE, licencia o pasaporte | ✅ Como **pase de referencia** (no tiene validez legal) |
| Tarjeta de crédito o débito | ❌ Solo la puede agregar tu banco (Apple Pay) |
| "ID en Wallet" oficial | ❌ Solo la emiten los gobiernos con acuerdo con Apple |

## Instalación

### 1. Instala la app (.ipa)

Descarga `PassForge.ipa` desde la sección **Releases** del repositorio. Viene **sin firmar**: fírmala e instálala con tu certificado usando la herramienta que prefieras (Sideloadly, ESign, AltStore, Xcode → *Devices*…).

Cada `git push` a `main` vuelve a compilar la app en un Mac de GitHub Actions (`.github/workflows/build-ipa.yml`) y publica un release nuevo.

### 2. Certificado de pases (una sola vez, sin Mac)

Apple solo acepta en Wallet los pases firmados con un certificado **Pass Type ID** de tu propia cuenta de Apple Developer (99 USD al año). Es distinto del certificado con el que se instala la app.

En PassForge: **Ajustes → Firma de pases → No tengo Mac**. La app te guía:
1. Inscríbete en el Apple Developer Program (developer.apple.com/programs/enroll o la app "Apple Developer").
2. Crea un **Pass Type ID** (*Identifiers → + → Pass Type IDs*).
3. **Crear solicitud (CSR)**: la clave privada se crea en el Llavero del iPhone y nunca sale de él. Guarda el archivo en "Archivos".
4. En tu Pass Type ID: *Create Certificate* → sube la CSR → *Download* (`pass.cer`).
5. **Importar certificado (.cer)**.

¿Tienes Mac? También puedes exportar un `.p12` desde Llavero e importarlo.

### 3. Uso

**+** → elige plantilla → personaliza → **Guardar** → abre el pase → **Agregar a Apple Wallet**.

### Compilar en tu Mac (opcional)

```bash
brew install xcodegen
cd ios && xcodegen && open PassForge.xcodeproj
```

### Servidor de firma (opcional)

No hace falta. Si aun así prefieres que la clave no esté en el iPhone, en **Ajustes → Firma de pases → Servidor propio** usa `server/`. **Solo recibe `manifest.json`**: rechaza cualquier petición de más de 16 KB, exige `API_KEY` (32+ caracteres) y limita las peticiones por IP. Ponlo detrás de HTTPS.

```bash
cd server && npm install
cp .env.example .env      # PASS_TYPE_ID, TEAM_ID, P12_PASSWORD, API_KEY=$(openssl rand -hex 32)
npm start                 # GET /v1/identity, POST /v1/sign {manifest}
```

## Pruebas

- `tests/linux/run.sh`: genera el pase, lo firma (PKCS#7) y lo empaqueta con `PassPackager.swift`; verifica manifest, firma y ZIP con OpenSSL. Se ejecuta en Docker: `docker run --rm -v $PWD:/src:ro swift:6.0-noble bash /src/tests/linux/run.sh`.
- `tests/macos/run.sh`: usa los frameworks reales de Apple: importa el `.p12`, crea la clave y la CSR, empareja el `.cer`, recorta la foto ficticia `tests/fixtures/documento-prueba.jpg` con Vision, compone el póster y firma el pase. Corre en CI antes de compilar la app; las imágenes resultantes se publican en cada release.

## API del servidor

Todas las rutas (salvo `/health`) exigen el header `x-api-key`.

- `GET /v1/identity` → `{passTypeIdentifier, teamIdentifier}`.
- `POST /v1/sign` con `{"manifest": "<manifest.json en base64>"}` → firma PKCS#7 (`application/pkcs7-signature`). El manifest solo puede contener nombres de archivo de un pase y huellas SHA-1.
- `GET /health` comprueba que el servidor está activo.
