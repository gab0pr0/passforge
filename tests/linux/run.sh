#!/usr/bin/env bash
# Ejecuta dentro del contenedor swift: genera certificados de prueba, compila, firma y verifica.
set -euo pipefail
W=$(mktemp -d); cd "$W"
openssl req -x509 -newkey rsa:2048 -nodes -keyout ca.key -out wwdr.pem -days 2 \
  -subj "/CN=Apple Worldwide Developer Relations Certification Authority/OU=G4/O=Apple Inc./C=US" 2>/dev/null
openssl req -newkey rsa:2048 -nodes -keyout key.pem -out s.csr \
  -subj "/UID=pass.com.ejemplo.passforge/CN=Pass Type ID: pass.com.ejemplo.passforge/OU=ABCDE12345/O=Ejemplo/C=MX" 2>/dev/null
openssl x509 -req -in s.csr -CA wwdr.pem -CAkey ca.key -CAcreateserial -set_serial 0x00f3a1b2c3d4e5 -out signer.pem -days 2 2>/dev/null
python3 - <<'PY' 2>/dev/null || printf '\x89PNG\r\n\x1a\nfake' > icon.png
PY
printf '\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR' > icon.png
ICON=$(base64 -w0 icon.png)
cat > payload.json <<JSON
{"style":"boardingPass","transitType":"PKTransitTypeAir","serialNumber":"ABC-123","organizationName":"Aerolínea Ñandú",
 "description":"Pase de abordar","logoText":"Vuelo 42","backgroundColor":"#0A84FF","foregroundColor":"#FFFFFF","labelColor":"#D6E8FF",
 "fields":{"headerFields":[{"label":"Vuelo","value":"PF42","alignment":"natural"}],
           "primaryFields":[{"label":"Ciudad de México","value":"MEX","alignment":"left"},{"label":"Madrid","value":"MAD","alignment":"right"}],
           "backFields":[{"label":"Teléfono","value":"+52 55 1234 5678","alignment":"natural"}]},
 "barcode":{"format":"pdf417","message":"M1PEREZ/GABRIEL","altText":"PF42"},
 "relevantDate":"2026-12-24T10:00:00Z","expirationDate":null,
 "locations":[{"latitude":19.4361,"longitude":-99.0719,"relevantText":"Bienvenido al AICM"}],
 "sharingProhibited":false,"images":{"icon.png":"$ICON","icon@2x.png":"$ICON","../evil.png":"$ICON"}}
JSON
mkdir build && swiftc -O -o build/test /src/ios/PassForge/Services/PassPackager.swift /src/tests/linux/main.swift
./build/test payload.json signer.pem wwdr.pem key.pem out.pkpass
mkdir x && cd x && unzip -q ../out.pkpass && echo "Archivos: $(ls | tr '\n' ' ')"
python3 -m json.tool pass.json 2>/dev/null || cat pass.json; echo
for f in pass.json icon.png icon@2x.png; do
  exp=$(sha1sum $f | cut -d' ' -f1); got=$(grep -o "\"$f\":\"[0-9a-f]*\"" manifest.json | cut -d'"' -f4)
  [ "$exp" = "$got" ] && echo "manifest OK: $f" || { echo "manifest MAL: $f"; exit 1; }
done
openssl cms -verify -binary -inform DER -in signature -content manifest.json -CAfile ../wwdr.pem -purpose any -out /dev/null && echo "FIRMA CMS VERIFICADA"
openssl cms -cmsout -print -inform DER -in signature | grep -E "signingTime|messageDigest|contentType|algorithm:" | head -12
openssl asn1parse -inform DER -in signature > /dev/null && echo "ASN.1 bien formado"
unzip -tq ../out.pkpass
