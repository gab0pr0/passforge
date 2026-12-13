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

### 2. Certificado de pases (una sola vez)

Apple solo acepta en Wallet los pases firmados con un certificado **Pass Type ID**. Es distinto del certificado con el que firmas la app.

1. En el **Apple Developer Program**, ve a *Certificates, IDs & Profiles → Identifiers → +* y crea un **Pass Type ID** (ej. `pass.com.tunombre.passforge`).
2. Dentro de ese Pass Type ID, crea un **certificado**: sube un CSR generado con *Acceso a Llaveros → Asistente de certificados*.
3. Descárgalo, ábrelo en Llavero y exporta **certificado + clave privada** como `.p12` con contraseña.
4. Pásalo al iPhone (AirDrop o Archivos). En PassForge: **Ajustes → Firma de pases → Importar certificado (.p12)**.

La app detecta sola tu Pass Type ID y tu Team ID, valida el certificado y lo guarda cifrado en el Llavero del iPhone. **La firma se hace en el iPhone, sin servidor.**

### 3. Uso

**+** → elige plantilla → personaliza → **Guardar** → abre el pase → **Agregar a Apple Wallet**.

### Compilar en tu Mac (opcional)

```bash
brew install xcodegen
cd ios && xcodegen && open PassForge.xcodeproj
```

### Servidor de firma (opcional)

Si prefieres que la clave no esté en el iPhone, en **Ajustes → Firma de pases → Servidor propio** puedes usar `server/`:

```bash
cd server && npm install
cp .env.example .env      # PASS_TYPE_ID, TEAM_ID, P12_PASSWORD, API_KEY
npm start
```

## Pruebas

- `tests/linux/run.sh`: genera el pase, lo firma (PKCS#7) y lo empaqueta con `PassPackager.swift`; verifica manifest, firma y ZIP con OpenSSL. Se ejecuta en Docker: `docker run --rm -v $PWD:/src:ro swift:6.0-noble bash /src/tests/linux/run.sh`.
- `tests/macos/run.sh`: hace lo mismo con el framework **Security** real (importa el `.p12`, firma y verifica). Corre en CI antes de compilar la app.

## API del servidor

`POST /v1/passes` (header `x-api-key`) recibe el diseño en JSON y devuelve `application/vnd.apple.pkpass`. `GET /health` sirve para comprobar que está activo. Las imágenes solo se aceptan en PNG, hasta 2 MB cada una y con nombres de una lista permitida.
