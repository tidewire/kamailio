#!/bin/sh
# TLS certificate for kamailio (tls module: certificate and private key in
# /usr/etc/kamailio/kamailio.pem). Mount your own certificate there to keep it
# across container updates; without one a self-signed certificate is generated.
set -e

PEM=/usr/etc/kamailio/kamailio.pem
if [ ! -s "$PEM" ]; then
    echo "no TLS certificate in $PEM, generating a self-signed one for CN=${SIP_REALM:-kamailio}" >&2
    umask 077
    openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 3650 \
        -subj "/CN=${SIP_REALM:-kamailio}" -keyout "$PEM.key" -out "$PEM.crt" 2>/dev/null
    cat "$PEM.crt" "$PEM.key" > "$PEM"
    rm -f "$PEM.crt" "$PEM.key"
fi

exec "$@"
