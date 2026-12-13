#!/usr/bin/env bash
# Firma real con Security.framework en macOS + verificación con OpenSSL.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
W=$(mktemp -d); cd "$W"
OSSL=$(command -v /opt/homebrew/opt/openssl@3/bin/openssl || command -v /usr/local/opt/openssl@3/bin/openssl || command -v openssl)
echo "Usando $($OSSL version)"
$OSSL req -x509 -newkey rsa:2048 -nodes -keyout ca.key -out wwdr.pem -days 2 \
  -subj "/CN=Apple Worldwide Developer Relations Certification Authority/OU=G4/O=Apple Inc./C=US"
$OSSL req -newkey rsa:2048 -nodes -keyout key.pem -out s.csr \
  -subj "/UID=pass.com.ejemplo.passforge/CN=Pass Type ID: pass.com.ejemplo.passforge/OU=ABCDE12345/O=Ejemplo/C=US"
$OSSL x509 -req -in s.csr -CA wwdr.pem -CAkey ca.key -CAcreateserial -out signer.pem -days 2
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
swiftc -O -target "$(uname -m)-apple-macos13" -o t "$ROOT/ios/PassForge/Services/PassPackager.swift" "$ROOT/ios/PassForge/Services/PassCrypto.swift" "$ROOT/tests/macos/main.swift"
./t payload.json pass.p12 secreto wwdr.pem out.pkpass
mkdir x && cd x && unzip -q ../out.pkpass && ls
$OSSL cms -verify -binary -inform DER -in signature -content manifest.json -CAfile ../wwdr.pem -purpose any -out /dev/null
echo "FIRMA VERIFICADA (Security.framework)"
