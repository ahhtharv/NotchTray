#!/usr/bin/env bash
set -euo pipefail

CERT_NAME="NotchDrawer Local Dev"
KEYCHAIN="$(security default-keychain -d user | tr -d '\"[:space:]')"

if security find-identity -v -p codesigning 2>/dev/null | grep -Fq "\"$CERT_NAME\""; then
    echo "Certificate '$CERT_NAME' already exists in $KEYCHAIN."
    exit 0
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

cat > "$TMP_DIR/cert.conf" <<EOF
[ req ]
default_bits       = 2048
distinguished_name = req_dn
x509_extensions    = codesign_ext
prompt             = no

[ req_dn ]
CN = $CERT_NAME

[ codesign_ext ]
keyUsage         = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
basicConstraints = critical, CA:FALSE
EOF

openssl req -x509 -newkey rsa:2048 -nodes \
    -keyout "$TMP_DIR/key.pem" \
    -out "$TMP_DIR/cert.pem" \
    -days 3650 \
    -config "$TMP_DIR/cert.conf" >/dev/null 2>&1

openssl pkcs12 -export \
    -inkey "$TMP_DIR/key.pem" \
    -in "$TMP_DIR/cert.pem" \
    -out "$TMP_DIR/cert.p12" \
    -passout pass:notchdrawer >/dev/null 2>&1

echo "Importing '$CERT_NAME' into your login keychain (macOS may ask for your login password to trust it for code signing)..."
security import "$TMP_DIR/cert.p12" -k "$KEYCHAIN" -P notchdrawer -T /usr/bin/codesign
security add-trusted-cert -d -r trustRoot -p codeSign -k "$KEYCHAIN" "$TMP_DIR/cert.pem"

echo "Done! Future ./scripts/build_app.sh builds will automatically sign with '$CERT_NAME' so macOS remembers permissions."
