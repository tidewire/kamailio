# kamailio

[![ci](https://github.com/tidewire/kamailio/actions/workflows/ci.yml/badge.svg)](https://github.com/tidewire/kamailio/actions/workflows/ci.yml)

Kamailio SIP proxy built from source (with `tls`, `websocket`, `sctp`, `ruxc` and `db_postgres`), the SIP core of the [tidewire SIP server](https://github.com/tidewire/sip-server). Users, trunks and settings are read from the [postgres](https://github.com/tidewire/postgres) image, media of trunk calls is relayed by [rtpengine](https://github.com/tidewire/rtpengine), announcements and voicemail come from [media](https://github.com/tidewire/media).

Image: `ghcr.io/tidewire/kamailio` with tags `latest`, `sha-<commit>` and the Kamailio version (e.g. `6.1.6`).

## Configuration
`config/kamailio.cfg` is copied to `/usr/etc/kamailio/`. It is configured by environment variables:

| Variable | Description |
|---|---|
| `PUBLIC_IP` | LAN address of the host for phones (SIP and SDP of internal legs) |
| `EXTERNAL_IP` | public address towards trunks behind NAT (default `PUBLIC_IP`) |
| `SIP_REALM` | digest realm, also the CN of the generated TLS certificate |
| `DBURL` | `postgres://kamailio:<password>@127.0.0.1:5432/kamailio` |

Listens on UDP/TCP 5060 and TLS 5061 (host network). RPC sockets are in `/var/run/kamailio` (shared with [admin](https://github.com/tidewire/admin)).

## TLS certificate
The tls module reads certificate and private key from `/usr/etc/kamailio/kamailio.pem`. Mount your own (PEM, certificate followed by key):

`-v ./certs/kamailio.pem:/usr/etc/kamailio/kamailio.pem:ro`

Without a mounted file the entrypoint generates a self-signed EC certificate for `CN=$SIP_REALM` on every container start.

## Build
`docker build -t ghcr.io/tidewire/kamailio .`

Other versions: `docker build --build-arg KAMAILIO_VERSION=6.1.6 .`

Config check: `docker run --rm -e PUBLIC_IP=127.0.0.1 -e SIP_REALM=kamailio -e DBURL=postgres://kamailio:x@127.0.0.1:5432/kamailio ghcr.io/tidewire/kamailio kamailio -c`

Routing, error replies and Reason headers are described in the [sip-server README](https://github.com/tidewire/sip-server#readme). Run the whole stack with [tidewire/sip-server](https://github.com/tidewire/sip-server).
