# SPDX-License-Identifier: BSD-2-Clause
# cover/openssl.sh -- OpenSSL 3.0 CLI (libcrypto, libssl, the legacy provider loaded with dlopen). binCFI's
# tests/apps has SHA-2/3 digests, AES/ChaCha20 enc, an RSA dump and a signature. These reach legacy and
# provider-loaded algorithms, MACs and KDFs, a CA with deterministic certificates and CRLs, PKCS#7/#8/#12, CMS,
# pkeyutl, EC/Ed25519/X25519/Ed448/DH, the speed loops (assembly paths), and TLS 1.2/1.3 handshakes between
# a protected and an original peer in both directions (groups, ciphers, client certs, PSK, resumption, ALPN).
CV_PROGS=(/usr/bin/openssl)
CV_FILTER='s/^[0-9A-F]{12,16}:error:/TID:error:/'   # OpenSSL error lines start with the thread id
CV_MANIFESTS=("/usr/lib/x86_64-linux-gnu/ossl-modules/*.so" "/usr/lib/x86_64-linux-gnu/engines-3/*.so")

cv_setup() {
  set -e
  openssl genrsa -out rsa.key 2048 2>/dev/null; openssl genpkey -algorithm ed25519 -out ed.key; openssl genpkey -algorithm x25519 -out x.key
  openssl genpkey -algorithm ed448 -out ed448.key; openssl ecparam -name secp384r1 -genkey -noout -out ec.key
  openssl genpkey -algorithm x25519 -out x2.key; openssl genpkey -genparam -algorithm DH -pkeyopt group:ffdhe2048 -out dh.param
  head -c 100000 /dev/urandom > data.bin; seq 1 5000 > data.txt
  mkdir -p ca/newcerts; : > ca/index.txt; echo 1000 > ca/serial; echo 1000 > ca/crlnumber
  cat > ca.cnf <<'EOF'
[ ca ]
default_ca = bce
[ bce ]
dir = ./ca
database = $dir/index.txt
new_certs_dir = $dir/newcerts
serial = $dir/serial
crlnumber = $dir/crlnumber
certificate = ./caw.crt
private_key = ./rsa.key
default_md = sha256
policy = pol
unique_subject = no
copy_extensions = copy
x509_extensions = leaf
[ pol ]
commonName = supplied
organizationName = optional
[ leaf ]
basicConstraints = CA:FALSE
keyUsage = digitalSignature, keyEncipherment
extendedKeyUsage = serverAuth, clientAuth
subjectAltName = DNS:leaf.test, IP:127.0.0.1, email:leaf@example.invalid
crlDistributionPoints = URI:http://crl.example.invalid/ca.crl
authorityInfoAccess = OCSP;URI:http://ocsp.example.invalid/
certificatePolicies = 1.2.3.4
[ req ]
distinguished_name = dn
prompt = no
[ dn ]
CN = leaf.test
O = bce
EOF
  openssl req -new -x509 -key rsa.key -out caw.crt -subj "/CN=bce work CA" -days 3650 -set_serial 1 2>/dev/null
  openssl req -new -key ed.key -config ca.cnf -out leaf.csr
  printf 'secret-psk-identity' > psk.id; set +e
}
O() { x openssl "$@"; local rc=$?; [ $rc = 0 ] || echo "[openssl $1 rc=$rc]"; return $rc; }

sc_digests_legacy() {
  local d; for d in md5 sha1 sha224 sha256 sha384 sha512 sha512-224 sha512-256 sha3-224 sha3-256 sha3-384 sha3-512 shake128 shake256 \
                    blake2s256 blake2b512 sm3 ripemd160; do O dgst -$d data.bin | sed 's/.*= //'; done
  for d in md4 whirlpool; do O dgst -provider legacy -provider default -$d data.bin | sed 's/.*= //'; done
  O dgst -sha256 -hmac key data.bin; O dgst -sha256 -mac HMAC -macopt hexkey:00112233 data.txt; O dgst -shake256 -xoflen 64 data.txt
  O list -digest-algorithms | wc -l; O list -providers -provider legacy -provider default; }
sc_ciphers() {
  local c; for c in aes-128-cbc aes-256-ctr aes-192-ofb aes-256-cfb8 camellia-256-cbc aria-128-ctr sm4-cbc chacha20 des-ede3-cbc aria-256-cfb1; do
    O enc -$c -K 000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f -iv 0f0e0d0c0b0a09080706050403020100 -in data.txt -out ct.$c
    sha256sum < ct.$c | cut -c1-16; O enc -d -$c -K 000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f -iv 0f0e0d0c0b0a09080706050403020100 -in ct.$c | cmp - data.txt && echo "$c ok"; done
  for c in bf-cbc cast5-cbc des-cbc rc4 seed-cbc rc2-cbc; do O enc -provider legacy -provider default -$c -K 00112233445566778899aabbccddeeff -iv 0011223344556677 -in data.txt | sha256sum | cut -c1-16; done
  O enc -aes-256-cbc -pbkdf2 -iter 10000 -S 0011223344556677 -pass pass:pw -in data.txt -a | md5sum; O enc -aes-256-cbc -pbkdf2 -iter 10000 -pass pass:pw -in data.txt -out p.enc
  O enc -d -aes-256-cbc -pbkdf2 -iter 10000 -pass pass:pw -in p.enc | cmp - data.txt && echo pbkdf2 ok; O base64 -in data.bin | O base64 -d | cmp - data.bin && echo b64 ok; rm -f ct.* p.enc; }
sc_mac_kdf() {
  O mac -digest SHA256 -macopt key:k -in data.txt HMAC; O mac -cipher AES-128-CBC -macopt hexkey:000102030405060708090a0b0c0d0e0f -in data.txt CMAC
  O mac -cipher AES-128-GCM -macopt hexkey:000102030405060708090a0b0c0d0e0f -macopt hexiv:000102030405060708090a0b -in data.txt GMAC
  O mac -macopt key:0123456789abcdef0123456789abcdef -in data.txt KMAC128; O mac -macopt hexkey:000102030405060708090a0b0c0d0e0f -in data.txt SIPHASH
  O mac -macopt hexkey:000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f -in data.txt POLY1305
  O kdf -keylen 32 -kdfopt digest:SHA256 -kdfopt pass:pw -kdfopt salt:salt -kdfopt iter:5000 PBKDF2; O kdf -keylen 32 -kdfopt digest:SHA256 -kdfopt key:k -kdfopt salt:s -kdfopt info:i HKDF
  O kdf -keylen 32 -kdfopt pass:pw -kdfopt salt:s -kdfopt n:1024 -kdfopt r:8 -kdfopt p:1 SCRYPT; O kdf -keylen 16 -kdfopt digest:SHA256 -kdfopt secret:s -kdfopt seed:x TLS1-PRF
  O kdf -keylen 16 -kdfopt digest:SHA256 -kdfopt key:k -kdfopt xcghash:h -kdfopt session_id:s -kdfopt type:A SSHKDF; O kdf -keylen 24 -kdfopt mac:HMAC -kdfopt digest:SHA256 -kdfopt key:k -kdfopt salt:label -kdfopt info:ctx KBKDF
  O passwd -6 -salt saltsalt pw; O passwd -5 -salt saltsalt pw; O passwd -1 -salt saltsalt pw; O passwd -apr1 -salt saltsalt pw; O passwd -aixmd5 -salt saltsalt pw; }
sc_keys_text() {
  O rsa -in rsa.key -noout -text | md5sum; O pkey -in rsa.key -pubout | md5sum; O pkey -in ed.key -text -noout; O pkey -in ed448.key -pubout
  O ec -in ec.key -noout -text 2>/dev/null | md5sum; O ec -in ec.key -param_enc explicit -pubout 2>/dev/null | md5sum; O pkey -in x.key -pubout
  O pkeyparam -in dh.param -text -noout | head -4; O ecparam -list_curves | wc -l; O ecparam -name brainpoolP512t1 -param_enc explicit -text -noout | md5sum
  O pkey -in rsa.key -outform DER | O pkey -inform DER -pubout | md5sum; O rsa -in rsa.key -RSAPublicKey_out | md5sum; O asn1parse -in rsa.key | wc -l; O prime 2305843009213693951; O prime -hex ff; }
sc_sign_verify() {
  O dgst -sha256 -sign rsa.key -out s1 data.bin; sha256sum < s1 | cut -c1-16; O dgst -sha256 -verify <(openssl pkey -in rsa.key -pubout) -signature s1 data.bin
  O dgst -sha256 -sigopt rsa_padding_mode:pss -sigopt rsa_pss_saltlen:-1 -sign rsa.key -out s2 data.bin; O dgst -sha256 -sigopt rsa_padding_mode:pss -prverify rsa.key -signature s2 data.bin
  O pkeyutl -sign -inkey ed.key -rawin -in data.txt -out s3; sha256sum < s3 | cut -c1-16; O pkeyutl -verify -inkey ed.key -rawin -in data.txt -sigfile s3
  O pkeyutl -sign -inkey ed448.key -rawin -in data.txt | sha256sum | cut -c1-16; O dgst -sha384 -sign ec.key -out s4 data.txt; O dgst -sha384 -prverify ec.key -signature s4 data.txt
  O pkeyutl -derive -inkey x.key -peerkey <(openssl pkey -in x2.key -pubout) | od -An -tx1 | tr -d ' \n'; echo
  head -c 100 data.bin > m; O pkeyutl -encrypt -inkey rsa.key -pkeyopt rsa_padding_mode:oaep -pkeyopt rsa_oaep_md:sha256 -in m -out e; O pkeyutl -decrypt -inkey rsa.key -pkeyopt rsa_padding_mode:oaep -pkeyopt rsa_oaep_md:sha256 -in e | cmp - m && echo oaep ok
  O rsautl -sign -inkey rsa.key -in m 2>/dev/null | sha256sum | cut -c1-16; rm -f s1 s2 s3 s4 m e; }
sc_ca_crl() {   # deterministic certificates: fixed dates, RSA PKCS#1 signatures
  O ca -batch -config ca.cnf -in leaf.csr -out leaf.crt -startdate 20260101000000Z -enddate 20360101000000Z -notext 2>&1 | grep -v '^Using'
  O x509 -in leaf.crt -noout -text; O x509 -in leaf.crt -noout -fingerprint -sha256 -serial -subject -issuer -dates -ext subjectAltName,keyUsage
  O verify -CAfile caw.crt leaf.crt; O verify -CAfile caw.crt -purpose sslserver -x509_strict leaf.crt; O verify caw.crt 2>&1 | tail -1
  O ca -batch -config ca.cnf -revoke leaf.crt -crl_reason keyCompromise 2>&1 | grep -v '^Using'; sed -i -E 's/^(R\t[0-9]+Z\t)[0-9]+Z/\1260101120000Z/' ca/index.txt   # the revocation time is now: pinned
  O ca -batch -config ca.cnf -gencrl -crl_lastupdate 20260102000000Z -crl_nextupdate 20260201000000Z -out ca.crl 2>&1 | grep -v '^Using'
  O crl -in ca.crl -noout -text; O verify -crl_check -CAfile caw.crt -CRLfile ca.crl leaf.crt; O crl2pkcs7 -nocrl -certfile leaf.crt -certfile caw.crt | O pkcs7 -print_certs -noout
  O x509 -in leaf.crt -outform DER | O asn1parse -inform DER -i | wc -l; O storeutl -noout -text leaf.crt | head -5; O x509 -in caw.crt -checkend 0 -noout; cat ca/index.txt | cut -f1,3,4,6; }
sc_pkcs8_12_cms() {
  O pkcs8 -topk8 -in rsa.key -v2 aes-256-cbc -passout pass:pw -out "$TMPDIR/k8"; O pkcs8 -in "$TMPDIR/k8" -passin pass:pw | cmp - <(openssl pkey -in rsa.key) && echo pkcs8 ok
  O pkcs12 -export -inkey rsa.key -in caw.crt -name bce -passout pass:pw -out "$TMPDIR/p12"; O pkcs12 -in "$TMPDIR/p12" -passin pass:pw -info -nokeys -noout 2>&1
  O pkcs12 -in "$TMPDIR/p12" -passin pass:pw -nocerts -nodes | openssl pkey | cmp - <(openssl pkey -in rsa.key) && echo p12 key ok
  O cms -sign -signer caw.crt -inkey rsa.key -in data.txt -noattr -nodetach -outform DER -out s.p7; sha256sum < s.p7 | cut -c1-16
  O cms -verify -CAfile caw.crt -in s.p7 -inform DER -out v.txt 2>&1; cmp v.txt data.txt && echo cms verified
  O cms -encrypt -aes256 -recip caw.crt -in data.txt -out "$TMPDIR/e.p7"; O cms -decrypt -recip caw.crt -inkey rsa.key -in "$TMPDIR/e.p7" | cmp - data.txt && echo cms decrypt ok
  O smime -sign -signer caw.crt -inkey rsa.key -in data.txt -noattr -text | grep -v -E -- '----|boundary' | md5sum; O cms -cmsout -print -in s.p7 -inform DER | grep -c .; rm -f s.p7 v.txt; }
sc_speed() {     # assembly code paths (AES-NI, SHA-NI, AVX2 ChaCha/Poly); only the exit codes are compared
  local a; for a in aes-128-gcm chacha20-poly1305 sha256 sha512 aes-256-cbc; do O speed -evp $a -seconds 1 -bytes 1024 > /dev/null 2>&1; done
  O speed -seconds 1 rsa2048 > /dev/null 2>&1; O speed -seconds 1 ecdsap256 ed25519 x25519 > /dev/null 2>&1; O speed -seconds 1 -multi 2 -evp sha1 > /dev/null 2>&1; }
_tls() {  # server-side-program client-side-program extra-server-args -- extra-client-args : one handshake, "olleh" back
  local sp=$1 cp=$2; shift 2; local sa=() ca=(); while [ "$1" != -- ]; do sa+=("$1"); shift; done; shift; ca=("$@")
  local P=$CV_PORT; ${sp} openssl s_server -accept $P -naccept 1 -rev -quiet -cert "$CV_FX/server.crt" -key "$CV_FX/server.key" "${sa[@]}" > srv.out 2>&1 &
  local pid=$!; cv_wait_port $P
  # input held open 2 s after the line: s_client closes at end of input, and the server's reversed echo arriving
  # before that was a race (a slower client got it, a faster one did not)
  { echo "hello tls"; sleep 2; } | ${cp} openssl s_client -connect 127.0.0.1:$P -servername localhost -CAfile "$CV_FX/ca.crt" -verify_return_error -quiet -no_ign_eof "${ca[@]}" 2>&1 | grep -v '^depth='
  echo "client rc=${PIPESTATUS[1]}"; wait $pid; echo "server rc=$?"; grep -v -E "^(ACCEPT|-----|DONE)" srv.out; sed -E 's/^[0-9A-F]{12,16}:/TID:/' srv.out >> srv.all; rm -f srv.out; }
sc_tls_server_protected() { local g; for g in X25519 P-256 P-384 ffdhe2048; do step "group $g"; _tls x o -groups $g -- -groups $g; done
  step tls12; _tls x o -tls1_2 -cipher ECDHE-RSA-AES256-GCM-SHA384 -- -tls1_2; step chacha; _tls x o -ciphersuites TLS_CHACHA20_POLY1305_SHA256 -- -ciphersuites TLS_CHACHA20_POLY1305_SHA256
  step clientcert; _tls x o -Verify 1 -CAfile "$CV_FX/ca.crt" -- -cert "$CV_FX/client.crt" -key "$CV_FX/client.key"
  step alpn; _tls x o -alpn h2,http/1.1 -- -alpn http/1.1; step psk-tls12; _tls x o -tls1_2 -psk 0102030405060708 -psk_identity id -nocert -cipher PSK-AES128-GCM-SHA256 -- -tls1_2 -psk 0102030405060708 -psk_identity id -cipher PSK-AES128-GCM-SHA256; }
sc_tls_client_protected() { local g; for g in X25519 P-521; do step "group $g"; _tls o x -groups $g -- -groups $g; done
  step tls12-ecdsa; _tls o x -tls1_2 -cert "$CV_FX/ec.crt" -key "$CV_FX/ec.key" -cipher ECDHE-ECDSA-AES128-SHA256 -- -tls1_2 -CAfile "$CV_FX/ec.crt"
  step aes128ccm; _tls o x -ciphersuites TLS_AES_128_CCM_SHA256 -- -ciphersuites TLS_AES_128_CCM_SHA256
  step resume; local P=$CV_PORT; openssl s_server -accept $P -naccept 2 -quiet -cert "$CV_FX/server.crt" -key "$CV_FX/server.key" -tls1_2 > /dev/null 2>&1 & local pid=$!; cv_wait_port $P
  echo | x openssl s_client -connect 127.0.0.1:$P -CAfile "$CV_FX/ca.crt" -sess_out sess.pem -tls1_2 2>&1 | grep -E '^(New|Reused|    Protocol|    Cipher|Verify return)'
  echo | x openssl s_client -connect 127.0.0.1:$P -CAfile "$CV_FX/ca.crt" -sess_in sess.pem -tls1_2 2>&1 | grep -E '^(New|Reused|    Protocol|    Cipher|Verify return)'; wait $pid; rm -f sess.pem
  step verify-fail; echo | x openssl s_client -connect 127.0.0.1:1 2>&1 | grep -c -i -E 'connect|errno'; }
sc_req_misc() {
  O req -new -key rsa.key -subj "/C=US/ST=CA/O=bce/CN=req.test" -addext "subjectAltName=DNS:a.test,DNS:b.test" -out r.csr; O req -in r.csr -noout -text -verify 2>&1 | md5sum
  O req -in r.csr -noout -subject -nameopt RFC2253,utf8; O x509 -in caw.crt -noout -text -certopt no_pubkey,no_sigdump; O rand -hex 16 | wc -c
  O errstr 0x0480006C; O version -a | grep -v -E 'built on|OPENSSLDIR|MODULESDIR|ENGINESDIR'; O list -cipher-commands | wc -l; O list -public-key-algorithms | grep -c .; O ciphers -v 'ECDHE+AESGCM:!aNULL' | wc -l
  O enc -list | wc -l; O x509 -in leaf.crt -noout 2>&1 | head -1; O nonexistentcmd 2>&1 | head -1; rm -f r.csr; }
