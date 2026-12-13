#!/usr/bin/env bash
# Ejecuta dentro del contenedor swift (docker run --rm -v $PWD:/src:ro swift:6.0-noble bash /src/tests/linux/run.sh)
set -euo pipefail
W=$(mktemp -d); cd "$W"
mkdir build && swiftc -O -o build/t /src/ios/PassForge/Services/PassPackager.swift /src/ios/PassForge/Services/DocumentLayout.swift \
  /src/ios/PassForge/Services/CertificateRequest.swift /src/tests/linux/main.swift
echo "== Medidas del póster"; ./build/t layout
echo "== Proporción real de una foto en ángulo"; ./build/t perspective

echo "== CSR (solicitud de certificado)"
openssl genrsa -out user.key 2048 2>/dev/null
openssl rsa -in user.key -RSAPublicKey_out -outform DER -out pub.der 2>/dev/null
./build/t csr user.key pub.der req.csr
openssl req -in req.csr -verify -noout -subject 2>&1
openssl req -in req.csr -noout -text | grep -E "Public-Key|Signature Algorithm" | head -2

echo "== Apple firma la CSR (simulado) y la app firma un póster"
openssl req -x509 -newkey rsa:2048 -nodes -keyout ca.key -out wwdr.pem -days 2 \
  -subj "/CN=Apple Worldwide Developer Relations Certification Authority/OU=G4/O=Apple Inc./C=US" 2>/dev/null
openssl x509 -req -in req.csr -CA wwdr.pem -CAkey ca.key -CAcreateserial -out signer.pem -days 2 \
  -subj "/UID=pass.com.ejemplo.passforge/CN=Pass Type ID: pass.com.ejemplo.passforge/OU=ABCDE12345/O=Ejemplo/C=MX" 2>/dev/null \
  || openssl x509 -req -in req.csr -CA wwdr.pem -CAkey ca.key -CAcreateserial -out signer.pem -days 2 2>/dev/null
# El subject del certificado lo pone Apple; si el openssl no admite -subj en x509 -req, se reemite.
if ! openssl x509 -in signer.pem -noout -subject | grep -q "UID"; then
  openssl req -new -key user.key -out r2.csr -subj "/UID=pass.com.ejemplo.passforge/CN=Pass Type ID: pass.com.ejemplo.passforge/OU=ABCDE12345/O=Ejemplo/C=MX"
  openssl x509 -req -in r2.csr -CA wwdr.pem -CAkey ca.key -CAcreateserial -out signer.pem -days 2 2>/dev/null
fi
printf '\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR' > img.png
IMG=$(base64 -w0 img.png)
cat > payload.json <<JSON
{"style":"posterGeneric","serialNumber":"DOC-1","organizationName":"INE","description":"Identificación personal",
 "backgroundColor":"#0B3D91","foregroundColor":"#FFFFFF","labelColor":"#BBDEFB",
 "fields":{"headerFields":[],"primaryFields":[],"secondaryFields":[],"auxiliaryFields":[],"backFields":[]},
 "barcode":null,"relevantDate":null,"expirationDate":null,"locations":[],"sharingProhibited":true,
 "images":{"icon.png":"$IMG","icon@2x.png":"$IMG","icon@3x.png":"$IMG","artwork.png":"$IMG","artwork@2x.png":"$IMG","artwork@3x.png":"$IMG","strip.png":"$IMG"}}
JSON
./build/t pass payload.json signer.pem wwdr.pem user.key out.pkpass
mkdir x && cd x && unzip -q ../out.pkpass && echo "Archivos: $(ls | tr '\n' ' ')"
python3 - <<'PY' 2>/dev/null || cat pass.json
import json; p=json.load(open("pass.json"))
print("Estilos:", [k for k in ("posterGeneric","generic") if k in p], "| barcodes:", "barcodes" in p, "| sharingProhibited:", p.get("sharingProhibited"))
print("Campos posterGeneric:", {k: len(v) for k, v in p["posterGeneric"].items()})
PY
grep -q '"posterGeneric"' pass.json && grep -q '"generic"' pass.json && echo "OK: posterGeneric + generic de respaldo"
! grep -q barcode pass.json && echo "OK: sin códigos"
for f in pass.json icon.png artwork.png artwork@2x.png artwork@3x.png; do
  exp=$(sha1sum $f | cut -d' ' -f1); got=$(grep -o "\"$f\":\"[0-9a-f]*\"" manifest.json | cut -d'"' -f4)
  [ "$exp" = "$got" ] || { echo "manifest MAL: $f"; exit 1; }
done; echo "OK: manifest correcto"
openssl cms -verify -binary -inform DER -in signature -content manifest.json -CAfile ../wwdr.pem -purpose any -out /dev/null && echo "OK: FIRMA CMS VERIFICADA"
unzip -tq ../out.pkpass
