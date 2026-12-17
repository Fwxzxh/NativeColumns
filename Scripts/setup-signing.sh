#!/bin/bash
set -euo pipefail
umask 077
name='NativeColumns Development'
keychain="$HOME/Library/Keychains/login.keychain-db"
[[ -f "$keychain" ]] || { echo "No se encontró $keychain" >&2; exit 1; }

valid_identity() {
    /usr/bin/security find-identity -v -p codesigning "$keychain" | grep -F "\"$name\""
}

if valid_identity; then
    echo "La identidad ya está disponible."
    exit 0
fi

dir=$(mktemp -d "${TMPDIR:-/tmp}/nativecolumns-sign.XXXXXXXX")
trap 'rm -f "$dir"/{key.pem,cert.pem,identity.p12,request.cnf}; rmdir "$dir"' EXIT
if /usr/bin/security find-certificate -c "$name" -p "$keychain" > "$dir/cert.pem" 2>/dev/null; then
    echo "Ya existe un certificado sin identidad válida. Revisa su confianza, caducidad y clave privada en Acceso a Llaveros." >&2
    exit 1
fi

cat > "$dir/request.cnf" <<'CONF'
[req]
distinguished_name = dn
prompt = no
x509_extensions = signing
[dn]
CN = NativeColumns Development
[signing]
basicConstraints = critical,CA:FALSE
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
subjectKeyIdentifier = hash
CONF
/usr/bin/openssl req -new -newkey rsa:3072 -nodes -x509 -sha256 -days 3652 \
    -config "$dir/request.cnf" -keyout "$dir/key.pem" -out "$dir/cert.pem"
# The temporary files are private to this user. Never write keys into the project.
password=$(/usr/bin/openssl rand -hex 32)
/usr/bin/openssl pkcs12 -export -inkey "$dir/key.pem" -in "$dir/cert.pem" \
    -name "$name" -passout stdin -out "$dir/identity.p12" <<<"$password"
/usr/bin/security import "$dir/identity.p12" -k "$keychain" -f pkcs12 -P "$password" -x -T /usr/bin/codesign
unset password
rm -f "$dir/key.pem" "$dir/identity.p12"
/usr/bin/openssl x509 -in "$dir/cert.pem" -noout -subject -dates -fingerprint -sha256
/usr/bin/security add-trusted-cert -r trustRoot -p codeSign -k "$keychain" "$dir/cert.pem"
valid_identity
