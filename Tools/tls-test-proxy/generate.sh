#!/usr/bin/env bash
# Generates the certificates of the local mTLS test proxy (dev only, see README.md).
# Works with the LibreSSL of macOS and with OpenSSL. Output: ./certs (ignored by git).
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
OUT="$HERE/certs"
PASSWORD="${P12_PASSWORD:-jellyfin}"
# Addresses of the proxy: the simulator reaches the Mac as localhost, a device by its LAN address
LAN_IP="${LAN_IP:-$(ipconfig getifaddr en0 2>/dev/null || true)}"

rm -rf "$OUT" && mkdir -p "$OUT/public"
cd "$OUT"


# Root CA that issued the server certificate (the "custom CA" to import in the app)
cat > ca.ext <<CONF
basicConstraints=critical,CA:true
keyUsage=critical,keyCertSign,cRLSign
subjectKeyIdentifier=hash
CONF
openssl req -x509 -newkey rsa:2048 -nodes -sha256 -days 3650 -keyout ca.key -out ca.pem \
	-subj "/CN=Jellyfin Test Root CA/O=Jellyfin TLS Test" -extensions v3_ca \
	-config <(printf '[req]\ndistinguished_name=dn\n[dn]\n[v3_ca]\n'; cat ca.ext) 2>/dev/null

# Server certificate. iOS requires a SAN, serverAuth and a validity of at most 825 days.
SAN="DNS:localhost,IP:127.0.0.1"
[ -n "$LAN_IP" ] && SAN="$SAN,IP:$LAN_IP"
cat > server.ext <<CONF
basicConstraints=critical,CA:false
keyUsage=critical,digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth
subjectAltName=$SAN
CONF
openssl req -new -newkey rsa:2048 -nodes -sha256 -keyout server.key -out server.csr \
	-subj "/CN=localhost/O=Jellyfin TLS Test" 2>/dev/null
openssl x509 -req -sha256 -days 397 -in server.csr -CA ca.pem -CAkey ca.key -CAcreateserial \
	-extfile server.ext -out server.pem 2>/dev/null

# Broken server certificates from the same CA, to test the error messages of the app
broken_server() { # name, subject CN, SAN, extra x509 args...
	local name=$1 cn=$2 san=$3; shift 3
	printf 'basicConstraints=critical,CA:false\nkeyUsage=critical,digitalSignature,keyEncipherment\nextendedKeyUsage=serverAuth\nsubjectAltName=%s\n' "$san" > "$name.ext"
	openssl req -new -newkey rsa:2048 -nodes -sha256 -keyout "$name.key" -out "$name.csr" -subj "/CN=$cn/O=Jellyfin TLS Test" 2>/dev/null
	openssl x509 -req -sha256 -in "$name.csr" -CA ca.pem -CAkey ca.key -CAcreateserial -extfile "$name.ext" -out "$name.pem" "$@" 2>/dev/null
}
# Expired: signed with "openssl ca", which can set dates in the past
mkdir -p ca-db && : > ca-db/index.txt && echo 1000 > ca-db/serial
broken_server server-wrong-host wrong.example "DNS:wrong.example" -days 397
broken_server server-too-long localhost "$SAN" -days 3650
printf 'basicConstraints=critical,CA:false\nkeyUsage=critical,digitalSignature,keyEncipherment\nextendedKeyUsage=serverAuth\nsubjectAltName=%s\n' "$SAN" > server-expired.ext
openssl req -new -newkey rsa:2048 -nodes -sha256 -keyout server-expired.key -out server-expired.csr -subj "/CN=localhost/O=Jellyfin TLS Test" 2>/dev/null
openssl ca -batch -notext -md sha256 -keyfile ca.key -cert ca.pem -in server-expired.csr -out server-expired.pem \
	-startdate 200101000000Z -enddate 200201000000Z -extfile server-expired.ext \
	-config <(printf '[ca]\ndefault_ca=d\n[d]\ndatabase=ca-db/index.txt\nserial=ca-db/serial\nnew_certs_dir=ca-db\npolicy=p\n[p]\ncommonName=supplied\norganizationName=optional\n') 2>/dev/null
rm -rf ca-db

# Separate CA for client certificates, as a real mTLS proxy usually has
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -pkeyopt ec_param_enc:named_curve -nodes -sha256 -days 3650 \
	-keyout client-ca.key -out client-ca.pem -subj "/CN=Jellyfin Test Client CA/O=Jellyfin TLS Test" \
	-extensions v3_ca -config <(printf '[req]\ndistinguished_name=dn\n[dn]\n[v3_ca]\n'; cat ca.ext) 2>/dev/null

cat > client.ext <<CONF
basicConstraints=critical,CA:false
keyUsage=critical,digitalSignature
extendedKeyUsage=clientAuth
CONF
openssl req -new -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -pkeyopt ec_param_enc:named_curve -nodes -sha256 -keyout client.key \
	-out client.csr -subj "/CN=jellyfin-ios-test/O=Jellyfin TLS Test" 2>/dev/null
openssl x509 -req -sha256 -days 825 -in client.csr -CA client-ca.pem -CAkey client-ca.key -CAcreateserial \
	-extfile client.ext -out client.pem 2>/dev/null

# PKCS#12 with 3DES/SHA-1, readable by every iOS version. Contains the client CA to test the "contained CA" prompt.
openssl pkcs12 -export -inkey client.key -in client.pem -certfile client-ca.pem -name "jellyfin-ios-test" \
	-keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES -macalg sha1 -passout "pass:$PASSWORD" -out client.p12

# A client certificate from the server CA, in one file with that CA. The app offers to trust the CA of the chain,
# so this file alone is enough to connect.
openssl req -new -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -pkeyopt ec_param_enc:named_curve -nodes -sha256 \
	-keyout client-one-file.key -out client-one-file.csr -subj "/CN=jellyfin-ios-one-file/O=Jellyfin TLS Test" 2>/dev/null
openssl x509 -req -sha256 -days 825 -in client-one-file.csr -CA ca.pem -CAkey ca.key -CAcreateserial \
	-extfile client.ext -out client-one-file.pem 2>/dev/null
openssl pkcs12 -export -inkey client-one-file.key -in client-one-file.pem -certfile ca.pem -name "jellyfin-ios-one-file" \
	-keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES -macalg sha1 -passout "pass:$PASSWORD" -out client-with-ca.p12

# Expired client certificate from the same client CA (password also $PASSWORD)
mkdir -p ca-db && : > ca-db/index.txt && echo 2000 > ca-db/serial
openssl req -new -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -pkeyopt ec_param_enc:named_curve -nodes -sha256 \
	-keyout client-expired.key -out client-expired.csr -subj "/CN=jellyfin-ios-expired/O=Jellyfin TLS Test" 2>/dev/null
openssl ca -batch -notext -md sha256 -keyfile client-ca.key -cert client-ca.pem -in client-expired.csr -out client-expired.pem \
	-startdate 200101000000Z -enddate 200201000000Z -extfile client.ext \
	-config <(printf '[ca]\ndefault_ca=d\n[d]\ndatabase=ca-db/index.txt\nserial=ca-db/serial\nnew_certs_dir=ca-db\npolicy=p\n[p]\ncommonName=supplied\norganizationName=optional\n') 2>/dev/null
rm -rf ca-db
openssl pkcs12 -export -inkey client-expired.key -in client-expired.pem -name "jellyfin-ios-expired" \
	-keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES -macalg sha1 -passout "pass:$PASSWORD" -out client-expired.p12

rm -f ./*.csr ./*.ext ./*.srl
cp ca.pem client.p12 client-with-ca.p12 client-expired.p12 public/

# A short AAC file to test players behind the proxy (https://localhost:8920/tls-test/test.m4a), macOS only
if command -v say >/dev/null && command -v afconvert >/dev/null; then
	mkdir -p media
	say -o media/test.aiff "This is the Jellyfin TLS test. The client certificate works. One, two, three, four, five, six, seven, eight, nine, ten."
	afconvert -f m4af -d aac media/test.aiff media/test.m4a && rm media/test.aiff
fi

echo "Certificates in $OUT (server SAN: $SAN, client.p12 password: $PASSWORD)"
