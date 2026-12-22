# kamailio

[![ci](https://github.com/tidewire/kamailio/actions/workflows/ci.yml/badge.svg)](https://github.com/tidewire/kamailio/actions/workflows/ci.yml)

Kamailio SIP proxy built from source (with `tls`, `websocket`, `sctp`, `ruxc` and `db_postgres`), the SIP core of the [tidewire SIP server](https://github.com/tidewire/sip-server). Users, trunks (and their keepalives) and settings are read from the [postgres](https://github.com/tidewire/postgres) image, media of trunk calls is relayed by [rtpengine](https://github.com/tidewire/rtpengine), announcements and voicemail come from [media](https://github.com/tidewire/media).

Image: `ghcr.io/tidewire/kamailio` with tags `latest`, `sha-<commit>` and the Kamailio version (e.g. `6.1.6`).

## Configuration
`config/kamailio.cfg` is copied to `/usr/etc/kamailio/`. It is configured by environment variables:

| Variable | Description |
|---|---|
| `PUBLIC_IP` | LAN address of the host for phones (SIP and SDP of internal legs) |
| `EXTERNAL_IP` | public address towards trunks behind NAT (default `PUBLIC_IP`) |
| `SIP_REALM` | digest realm (must match setting `realm`), also the CN of the fallback TLS certificate |
| `DBURL` | `postgres://kamailio:<password>@127.0.0.1:5432/kamailio` |

Listens on UDP/TCP 5060 and TLS 5061 (host network). RPC sockets are in `/var/run/kamailio` (shared with [admin](https://github.com/tidewire/admin)).

## Image
Built on Arch Linux (glibc, OpenSSL 4.1 from the Arch repositories, pinned with the build arg `ARCH_SNAPSHOT`, an [Arch Linux Archive](https://archive.archlinux.org) date). The final image is distroless (`FROM scratch`): only kamailio, kamcmd, the modules `kamailio.cfg` loads, their shared libraries and [`tw`](https://github.com/tidewire/tools); no shell, no package manager. It runs as uid/gid **10060**, shared with [admin](https://github.com/tidewire/admin) (admin writes the TLS certificate with mode 0600 and talks to the RPC socket). Existing volumes `kamailio-run` and `kamailio-tls` need a one-time `chown -R 10060:10060`.

A module added to `kamailio.cfg` (`loadmodule`) is picked up at build time; a module outside the built set (`include_modules`) fails the build.

## SIP message log
`siptrace` mirrors every SIP message kamailio receives or sends (core events, `trace_mode` 1, TLS decrypted, no database) as HEPv3 to `127.0.0.1:9060`, where [admin](https://github.com/tidewire/admin) keeps the last 10 minutes for its **Logging** page. `event_route[siptrace:msg]` leaves out the docker healthcheck (User-Agent `tidewire-healthcheck`, Call-ID `hc-…@127.0.0.1`). Switch it off at runtime with `kamcmd siptrace.status off` (`on` / `check`).

## TCP/TLS clients
Requests and replies that arrive over TCP or TLS (except REGISTER) get the connection in their Contact as `;alias=<ip>~<port>~<proto>` (`nathelper` `set_contact_alias()`); in-dialog requests to such a Contact are sent back over that connection (`handle_ruri_alias()`). This also works for clients whose Contact names no transport (which would mean UDP). Towards trunks the Contact is replaced instead (`route[TRUNK_CONTACT]`), the phone's Contact with the alias is kept in its parameter `kct`. A message gets only one of the two rewrites: removing a Contact that `set_contact_alias()` has changed leaves a broken line that swallows the next header.

## SRTP and trunks
With `trunks.srtp = false` (default) a trunk always gets one plain `RTP/AVP` audio line without crypto or DTLS attributes; SRTP of the phone ends at rtpengine (`route[FORCERTP]`, `route[FORCERTP_REPLY]`). This works for phones that offer optional SRTP on one line (`a=crypto` on `RTP/AVP`) and for phones that offer the audio twice (`RTP/AVP` and `RTP/SAVP`): rtpengine uses the SRTP line and adds the refused line to the answer. With `srtp = true` the offer of the phone is passed on.

A reply that refuses all audio (`m=audio 0`) is logged as `audio refused: ...`, an SDP that rtpengine could not process as `rtpengine failed: ...`. Both are passed on unchanged.

## Keepalive
Keepalives to registered devices and trunks (SIP OPTIONS, TCP keepalive or double-CRLF ping, per subscriber and per trunk) are scheduled by the script itself: `rtimer` runs `route[KA_TICK]` every second, the state is kept in `htable` tables (`ka`, `kadue`, `kamiss`, `kaup`, `kacon`), trunks come from the view `keepalive_trunks` (htable `katrunk`, reload `kamcmd htable.reload katrunk`). The TCP keepalive of a connection is set with `tcpops`. Behaviour and modes are described in the [sip-server README](https://github.com/tidewire/sip-server#keepalive). Inspect the state with `kamcmd htable.dump ka` / `kaup`.

## Post-quantum key exchange
* TLS: OpenSSL reads the key exchange groups from `OPENSSL_CONF` (`/usr/etc/kamailio/tls/openssl.cnf`), which admin writes from the setting `tls_pqc`. Without the file OpenSSL uses its defaults (hybrid X25519MLKEM768 preferred). It is read on start only.
* DTLS-SRTP: `route[DTLS_PQC]` reads the setting `dtls_pqc` for every SDP and passes it to rtpengine (flag `DTLS-PQC=off|prefer|require`, needs the patched [rtpengine](https://github.com/tidewire/rtpengine)) and to [media](https://github.com/tidewire/media) (`X-Media-Crypto: dtls-classic`, `dtls` or `dtls-pqc`; `dtls-avp-classic`, `dtls-avp` or `dtls-avp-pqc` for optional DTLS-SRTP, `a=fingerprint` on `RTP/AVP`).

`patches/` holds changes on top of the kamailio source; the build fails if one no longer applies:
* `01-tls-list-group.patch`: `kamcmd tls.list` shows the key exchange group (`group`) of every connection.

## TLS certificate
The tls module reads certificate and private key (PEM) from `/usr/etc/kamailio/tls/kamailio.pem`. In the [sip-server](https://github.com/tidewire/sip-server) stack the certificate is stored in the database (setting `tls_certificate`, PKCS#12) and [admin](https://github.com/tidewire/admin) writes it into the volume `kamailio-tls`, mounted at `/usr/etc/kamailio/tls`. Kamailio starts only after admin is healthy, a changed certificate needs a kamailio restart.

Standalone, without that file, the entrypoint (`tw selfsigned`) generates a self-signed P-256 certificate for `CN=$SIP_REALM` on every container start.

## Health
`HEALTHCHECK` runs `tw sip-ping`: SIP OPTIONS over UDP to `SIP_HEALTHCHECK` (default `127.0.0.1:5060`), healthy on a 200 reply. `request_route` answers OPTIONS from 127.0.0.1 with User-Agent `tidewire-healthcheck` before request logging, so the checks do not fill the log.

## Build
`docker build -t ghcr.io/tidewire/kamailio .`

Other versions: `docker build --build-arg KAMAILIO_VERSION=6.1.6 .`

Config check: `docker run --rm -e PUBLIC_IP=127.0.0.1 -e SIP_REALM=kamailio -e DBURL=postgres://kamailio:x@127.0.0.1:5432/kamailio ghcr.io/tidewire/kamailio kamailio -c`

Routing, error replies and Reason headers are described in the [sip-server README](https://github.com/tidewire/sip-server#readme). Run the whole stack with [tidewire/sip-server](https://github.com/tidewire/sip-server).
