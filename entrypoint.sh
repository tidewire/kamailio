#!/bin/sh
# TLS certificate for kamailio (tls module: certificate and private key in
# /usr/etc/kamailio/tls/kamailio.pem). In the sip-server stack admin writes it
# from the setting tls_certificate (database) into the shared volume kamailio-tls
# before kamailio starts. Standalone, without that file, a self-signed
# certificate is generated.
set -e

PEM=/usr/etc/kamailio/tls/kamailio.pem
if [ ! -s "$PEM" ]; then
    echo "no TLS certificate in $PEM (normally written by admin), generating a self-signed one for CN=${SIP_REALM:-kamailio}" >&2
    umask 077
    mkdir -p "$(dirname "$PEM")"
    openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 3650 \
        -subj "/CN=${SIP_REALM:-kamailio}" -keyout "$PEM.key" -out "$PEM.crt" 2>/dev/null
    cat "$PEM.crt" "$PEM.key" > "$PEM"
    rm -f "$PEM.crt" "$PEM.key"
fi

exec "$@"
