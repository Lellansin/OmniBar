#!/usr/bin/env bash
set -euo pipefail

CERT_NAME="${CERT_NAME:-OmniBar Local Signing}"
KEYCHAIN_PATH="${KEYCHAIN_PATH:-$HOME/Library/Keychains/OmniBarSigning.keychain-db}"
ENV_FILE="${ENV_FILE:-$HOME/.config/omnibar/signing.env}"
FORCE=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --force)
      FORCE=1
      shift
      ;;
    -h|--help)
      cat <<USAGE
Usage: ./scripts/setup-local-signing.sh [--force]

Creates a persistent 10-year self-signed Code Signing certificate in:
  $KEYCHAIN_PATH
and writes environment variables to:
  $ENV_FILE
USAGE
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 1
      ;;
  esac
done

if [[ "$FORCE" -eq 0 && -f "$ENV_FILE" && -f "$KEYCHAIN_PATH" ]]; then
  echo "Existing persistent signing config found at $ENV_FILE (use --force to regenerate)."
  grep -v "SIGN_KEYCHAIN_PASSWORD=" "$ENV_FILE" || true
  exit 0
fi

OPENSSL_BIN="$(command -v openssl || true)"
if [[ -z "$OPENSSL_BIN" ]]; then
  echo "Error: openssl is required to generate the signing certificate." >&2
  exit 1
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

KC_PASS="$("$OPENSSL_BIN" rand -hex 16)"
P12_PASS="$("$OPENSSL_BIN" rand -hex 16)"

cat <<CNF > "$TMP_DIR/openssl.cnf"
[req]
distinguished_name = dn
x509_extensions = codesign_ext
prompt = no

[dn]
CN = ${CERT_NAME}

[codesign_ext]
basicConstraints = critical, CA:FALSE
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
CNF

"$OPENSSL_BIN" req -x509 -newkey rsa:2048 -nodes \
  -keyout "$TMP_DIR/key.pem" \
  -out "$TMP_DIR/cert.pem" \
  -days 3650 \
  -config "$TMP_DIR/openssl.cnf" 2>/dev/null

SHA1_FP="$("$OPENSSL_BIN" x509 -in "$TMP_DIR/cert.pem" -noout -fingerprint -sha1 | sed 's/.*=//; s/://g')"

"$OPENSSL_BIN" pkcs12 -export -legacy \
  -out "$TMP_DIR/cert.p12" \
  -inkey "$TMP_DIR/key.pem" \
  -in "$TMP_DIR/cert.pem" \
  -name "$CERT_NAME" \
  -passout "pass:${P12_PASS}"

mkdir -p "$(dirname "$KEYCHAIN_PATH")" "$(dirname "$ENV_FILE")"
rm -f "$KEYCHAIN_PATH"

security create-keychain -p "$KC_PASS" "$KEYCHAIN_PATH"
security set-keychain-settings "$KEYCHAIN_PATH"
security unlock-keychain -p "$KC_PASS" "$KEYCHAIN_PATH"

security import "$TMP_DIR/cert.p12" \
  -k "$KEYCHAIN_PATH" \
  -P "$P12_PASS" \
  -T /usr/bin/codesign \
  -T /usr/bin/security

security set-key-partition-list \
  -S apple-tool:,apple:,codesign: \
  -s -k "$KC_PASS" \
  "$KEYCHAIN_PATH"

cat <<ENVEOF > "$ENV_FILE"
SIGN_KEYCHAIN="${KEYCHAIN_PATH}"
SIGN_KEYCHAIN_PASSWORD="${KC_PASS}"
SIGN_IDENTITY="${SHA1_FP}"
ENVEOF
chmod 600 "$ENV_FILE"

echo "Created persistent signing certificate: ${CERT_NAME} (${SHA1_FP})"
echo "Keychain: ${KEYCHAIN_PATH}"
echo "Env file: ${ENV_FILE}"
