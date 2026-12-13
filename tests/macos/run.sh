#!/usr/bin/env bash
# Pruebas con los frameworks reales de Apple + verificación con OpenSSL. Resultados en $OUT (por defecto ./test-output).
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
OUT=${OUT:-$ROOT/test-output}; rm -rf "$OUT"; mkdir -p "$OUT"
W=$(mktemp -d); cd "$W"
OSSL=$(command -v /opt/homebrew/opt/openssl@3/bin/openssl || command -v /usr/local/opt/openssl@3/bin/openssl || command -v openssl)
echo "Usando $($OSSL version)"
S="$ROOT/ios/PassForge/Services"
swiftc -O -target "$(uname -m)-apple-macos13" -o t "$S/PassPackager.swift" "$S/PassCrypto.swift" "$S/CertificateRequest.swift" \
  "$S/DocumentLayout.swift" "$S/DocumentProcessor.swift" "$ROOT/tests/macos/main.swift"

$OSSL req -x509 -newkey rsa:2048 -nodes -keyout ca.key -out wwdr.pem -days 2 \
  -subj "/CN=Apple Worldwide Developer Relations Certification Authority/OU=G4/O=Apple Inc./C=US" 2>/dev/null
SUBJ="/UID=pass.com.ejemplo.passforge/CN=Pass Type ID: pass.com.ejemplo.passforge/OU=ABCDE12345/O=Ejemplo/C=US"

echo "== 1. Certificado .p12 (exportado de un Mac)"
$OSSL req -newkey rsa:2048 -nodes -keyout key.pem -out s.csr -subj "$SUBJ" 2>/dev/null
$OSSL x509 -req -in s.csr -CA wwdr.pem -CAkey ca.key -CAcreateserial -out signer.pem -days 2 2>/dev/null
LEGACY=""; $OSSL version | grep -q "^OpenSSL 3" && LEGACY="-legacy"
$OSSL pkcs12 -export $LEGACY -inkey key.pem -in signer.pem -out pass.p12 -passout pass:secreto
printf '\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR' > icon.png
ICON=$(base64 < icon.png | tr -d '\n')
cat > payload.json <<JSON
{"style":"storeCard","serialNumber":"T-1","organizationName":"Gimnasio","description":"Membresía","backgroundColor":"#111111",
 "foregroundColor":"#FFFFFF","labelColor":"#FFD60A","fields":{"primaryFields":[{"label":"Socio","value":"Ana","alignment":"natural"}]},
 "barcode":{"format":"qr","message":"123","altText":null},"relevantDate":null,"expirationDate":null,"locations":[],
 "sharingProhibited":false,"images":{"icon.png":"$ICON"}}
JSON
./t p12 payload.json pass.p12 secreto wwdr.pem p12.pkpass
mkdir p && (cd p && unzip -q ../p12.pkpass && $OSSL cms -verify -binary -inform DER -in signature -content manifest.json -CAfile ../wwdr.pem -purpose any -out /dev/null)
echo "OK: firma verificada (.p12)"

echo "== 2. Sin Mac: clave + CSR en el dispositivo → Apple emite el .cer"
./t newkey device.csr
$OSSL req -in device.csr -verify -noout 2>&1 | grep -i "verify ok" && echo "OK: CSR válida"
# Simula a Apple: emite el certificado de pases para la CSR (el subject lo pone Apple).
$OSSL x509 -req -in device.csr -CA wwdr.pem -CAkey ca.key -CAcreateserial -days 2 -outform DER -out pass.cer \
  -set_subject "$SUBJ" 2>/dev/null || $OSSL x509 -req -in device.csr -CA wwdr.pem -CAkey ca.key -CAcreateserial -days 2 -outform DER -out pass.cer -subj "$SUBJ"
$OSSL x509 -inform DER -in pass.cer -noout -subject
$OSSL x509 -req -in s.csr -CA wwdr.pem -CAkey ca.key -CAcreateserial -days 2 -outform DER -out otra.cer 2>/dev/null

echo "== 3. Foto → recorte automático → póster → pase firmado"
./t poster "$ROOT/tests/fixtures/documento-prueba.jpg" device.csr.key pass.cer wwdr.pem otra.cer "$OUT"
mkdir d && cd d && unzip -q "$OUT/documento.pkpass" && ls
$OSSL cms -verify -binary -inform DER -in signature -content manifest.json -CAfile ../wwdr.pem -purpose any -out /dev/null
grep -q '"posterGeneric"' pass.json && grep -q '"generic"' pass.json && ! grep -q barcode pass.json && echo "OK: posterGeneric, sin códigos ni campos"
echo "TODAS LAS PRUEBAS PASARON"
