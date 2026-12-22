#!/bin/bash
# Genera certificados DE PRUEBA (no válidos legalmente). Clave de los .p12: prueba123
set -euo pipefail
OUT="$(cd "$(dirname "$0")/.." && pwd)/test/fixtures"; W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT; cd "$W"
cat > ext.cnf <<'E'
[ca]
basicConstraints=critical,CA:TRUE
keyUsage=critical,keyCertSign,cRLSign
subjectKeyIdentifier=hash
[user]
basicConstraints=CA:FALSE
keyUsage=critical,digitalSignature,nonRepudiation
subjectKeyIdentifier=hash
authorityKeyIdentifier=keyid
crlDistributionPoints=URI:http://crl.test/ca.crl
authorityInfoAccess=OCSP;URI:http://ocsp.test/
[crl_ca]
database=index.txt
default_md=sha256
default_crl_days=3650
E
openssl req -x509 -newkey rsa:4096 -nodes -keyout root.key -out root.pem -days 7300 -subj "/C=EC/O=Entidad de Prueba/CN=Raiz de Prueba" -config <(printf '[req]\ndistinguished_name=d\nx509_extensions=ca\n[d]\n'; cat ext.cnf) 2>/dev/null
mk() { # nombre, CN, cédula, emisor, sección, args de vigencia
  local n=$1 cn=$2 id=$3 iss=$4 sec=$5; shift 5
  openssl req -new -newkey rsa:2048 -nodes -keyout $n.key -out $n.csr -utf8 -subj "/C=EC/O=Entidad de Prueba/serialNumber=$id/CN=$cn" 2>/dev/null
  openssl x509 -req -in $n.csr -CA $iss.pem -CAkey $iss.key -set_serial "0x$(openssl rand -hex 8 | sed 's/^./1/')" -extfile ext.cnf -extensions $sec -out $n.pem "$@" 2>/dev/null; }
mk inter "Subordinada de Prueba" 0 root ca -days 7000
mk ana "ANA MARÍA PEÑA LÓPEZ" 1700000001 inter user -days 3650
mk luis "LUIS TORRES" 1700000002 inter user -days 3650
mk vencido "CERTIFICADO VENCIDO" 1700000003 inter user -not_before 20200101000000Z -not_after 20210101000000Z
mk revocado "CERTIFICADO REVOCADO" 1700000004 inter user -days 3650
cat inter.pem root.pem > chain.pem
p() { openssl pkcs12 -export -inkey $1.key -in $1.pem -certfile chain.pem -passout pass:prueba123 -out "$OUT/$2" "${@:3}"; }
p ana ana_moderno.p12; p ana ana_antiguo.p12 -legacy; p luis luis.p12 -legacy; p vencido vencido.p12 -legacy; p revocado revocado.p12 -legacy
: > index.txt
openssl ca -config ext.cnf -name crl_ca -valid ana.pem -keyfile inter.key -cert inter.pem 2>/dev/null
openssl ca -config ext.cnf -name crl_ca -revoke revocado.pem -keyfile inter.key -cert inter.pem 2>/dev/null
openssl ca -config ext.cnf -name crl_ca -gencrl -keyfile inter.key -cert inter.pem -out crl.pem 2>/dev/null
openssl crl -in crl.pem -outform DER -out "$OUT/ca.crl"
openssl x509 -in root.pem -outform DER -out "$OUT/raiz.cer"; openssl x509 -in inter.pem -outform DER -out "$OUT/subordinada.cer"
# Respuestas OCSP para ana (vigente) y revocado
for n in ana revocado; do
  openssl ocsp -issuer inter.pem -cert $n.pem -reqout $n.req -no_nonce
  openssl ocsp -index index.txt -CA inter.pem -rsigner inter.pem -rkey inter.key -reqin $n.req -respout "$OUT/ocsp_$n.der" -ndays 3650 >/dev/null 2>&1
done
echo OK
