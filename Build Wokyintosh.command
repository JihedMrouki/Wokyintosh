#!/bin/zsh
set -euo pipefail

cd "$(dirname "$0")"
ROOT="$PWD"
SRC="$ROOT/Wokyintosh"
OUT="$ROOT/build"
APP="$OUT/Wokyintosh.app"
CONTENTS="$APP/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

echo ""
echo "Wokyintosh — Native macOS build"
echo "=================================="
echo ""

if ! command -v xcrun >/dev/null 2>&1; then
  echo "Apple Command Line Tools are required."
  xcode-select --install || true
  exit 1
fi

SWIFTC="$(xcrun --find swiftc 2>/dev/null || true)"
SDK="$(xcrun --sdk macosx --show-sdk-path 2>/dev/null || true)"

if [ -z "$SWIFTC" ] || [ ! -x "$SWIFTC" ]; then
  echo "Swift compiler was not found."
  echo "Install/update Apple's Command Line Tools, then try again."
  exit 1
fi

if [ -z "$SDK" ] || [ ! -d "$SDK" ]; then
  echo "macOS SDK was not found in the active Command Line Tools."
  echo "Run: xcode-select --install"
  exit 1
fi

echo "Swift compiler: $SWIFTC"
echo "SDK: $SDK"
echo ""

rm -rf "$OUT"
mkdir -p "$MACOS" "$RESOURCES/Resources"

echo "Compiling native Wokyintosh…"

# Package.swift describes the targets; the bundle is assembled below.
swift build -c release --product Wokyintosh
BIN_DIR="$(swift build -c release --show-bin-path)"
cp "$BIN_DIR/Wokyintosh" "$MACOS/Wokyintosh"

chmod +x "$MACOS/Wokyintosh"

echo "Assembling app bundle…"

cp "$SRC/Info.plist" "$CONTENTS/Info.plist"
cp "$SRC/Resources/AppIcon.icns" "$RESOURCES/AppIcon.icns"
# MIT requires the license notice to travel with every copy of the app.
cp "$ROOT/LICENSE" "$RESOURCES/LICENSE"
cp "$SRC/Resources/index.html" "$RESOURCES/Resources/index.html"
cp "$SRC/Resources/style.css" "$RESOURCES/Resources/style.css"
cp "$SRC/Resources/app.js" "$RESOURCES/Resources/app.js"

# Remove Finder metadata/resource forks before signing.
# These can be added when files are copied/extracted in Finder and cause
# codesign to fail with "resource fork, Finder information, or similar
# detritus not allowed".
echo "Cleaning macOS metadata…"
/usr/bin/xattr -cr "$APP" 2>/dev/null || true
/usr/bin/find "$APP" -name '._*' -delete 2>/dev/null || true
/usr/bin/dot_clean -m "$APP" 2>/dev/null || true

# Sign with a stable identity so macOS keeps Automation, Accessibility,
# Location and audio permissions across rebuilds. An ad-hoc signature is
# identified by the binary's hash, so every rebuild looked like a new app and
# the permissions were lost.
#
# Set WOKY_SIGN_IDENTITY to use your own certificate (e.g. a Developer ID).
# Otherwise a self-signed "Wokyintosh Local Signing" certificate is created
# once, in its own keychain, so signing never prompts for your login password.
SIGN_NAME="Wokyintosh Local Signing"
SIGN_DIR="$HOME/Library/Application Support/Wokyintosh/dev-signing"
SIGN_KEYCHAIN="$HOME/Library/Keychains/wokyintosh-dev-signing.keychain-db"
SIGN_PASSWORD_FILE="$SIGN_DIR/keychain-password"

ensure_local_identity() {
  if [ -f "$SIGN_KEYCHAIN" ] && [ -f "$SIGN_PASSWORD_FILE" ]; then
    security unlock-keychain -p "$(cat "$SIGN_PASSWORD_FILE")" "$SIGN_KEYCHAIN" >/dev/null 2>&1 || return 1
    security find-identity -p codesigning "$SIGN_KEYCHAIN" 2>/dev/null | grep -q "$SIGN_NAME" && return 0
  fi

  echo "Creating local signing certificate (one time)…"
  command -v openssl >/dev/null 2>&1 || return 1
  mkdir -p "$SIGN_DIR"
  chmod 700 "$SIGN_DIR"
  local work
  work="$(mktemp -d)"
  local password
  password="$(openssl rand -hex 24)"
  printf '%s' "$password" > "$SIGN_PASSWORD_FILE"
  chmod 600 "$SIGN_PASSWORD_FILE"

  cat > "$work/cert.cnf" <<CNF
[req]
distinguished_name=dn
x509_extensions=ext
prompt=no
[dn]
CN=$SIGN_NAME
[ext]
basicConstraints=critical,CA:false
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
CNF

  local p12pass
  p12pass="$(openssl rand -hex 16)"
  openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
    -keyout "$work/key.pem" -out "$work/cert.pem" -config "$work/cert.cnf" >/dev/null 2>&1 &&
  # Legacy PKCS#12 encryption: macOS cannot import OpenSSL 3's default.
  openssl pkcs12 -export -inkey "$work/key.pem" -in "$work/cert.pem" \
    -out "$work/identity.p12" -passout "pass:$p12pass" -name "$SIGN_NAME" \
    -keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES -macalg sha1 >/dev/null 2>&1 &&
  { [ -f "$SIGN_KEYCHAIN" ] && security delete-keychain "$SIGN_KEYCHAIN" >/dev/null 2>&1; true; } &&
  security create-keychain -p "$password" "$SIGN_KEYCHAIN" &&
  security set-keychain-settings "$SIGN_KEYCHAIN" &&
  security unlock-keychain -p "$password" "$SIGN_KEYCHAIN" &&
  security import "$work/identity.p12" -k "$SIGN_KEYCHAIN" -P "$p12pass" -T /usr/bin/codesign >/dev/null &&
  security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$password" "$SIGN_KEYCHAIN" >/dev/null
  local rc=$?
  rm -rf "$work"
  return $rc
}

if command -v codesign >/dev/null 2>&1; then
  echo "Signing Wokyintosh…"
  if [ -n "${WOKY_SIGN_IDENTITY:-}" ]; then
    codesign --force --deep --sign "$WOKY_SIGN_IDENTITY" \
      --entitlements "$SRC/Wokyintosh.entitlements" "$APP"
  elif ensure_local_identity; then
    codesign --force --deep --sign "$SIGN_NAME" --keychain "$SIGN_KEYCHAIN" \
      --entitlements "$SRC/Wokyintosh.entitlements" "$APP"
  else
    echo "Could not set up the local signing certificate; signing ad-hoc."
    echo "macOS will ask for permissions again after each rebuild."
    codesign --force --deep --sign - \
      --entitlements "$SRC/Wokyintosh.entitlements" "$APP"
  fi
fi

# Remove quarantine once more after assembly/signing.
xattr -dr com.apple.quarantine "$APP" 2>/dev/null || true

echo ""
echo "Build successful:"
echo "$APP"
echo ""
echo "Opening Wokyintosh…"
pkill -x Wokyintosh 2>/dev/null || true
sleep 1
open -n "$APP"
sleep 3
if pgrep -x Wokyintosh >/dev/null 2>&1; then
  echo "Wokyintosh launched."
  echo ""
else
  echo "Wokyintosh exited immediately."
  echo "Run:"
  echo "$APP/Contents/MacOS/Wokyintosh"
fi
