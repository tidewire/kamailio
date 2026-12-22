ARG KAMAILIO_VERSION=6.1.6
ARG TOOLS_IMAGE=ghcr.io/tidewire/tools:0.1.0
FROM ${TOOLS_IMAGE} AS tools

# build: Arch Linux (glibc, OpenSSL 4.1), pinned to an Arch Linux Archive snapshot
FROM archlinux:base-devel AS build
ARG KAMAILIO_VERSION
ARG ARCH_SNAPSHOT=2026/12/20
RUN echo "Server=https://archive.archlinux.org/repos/${ARCH_SNAPSHOT}/\$repo/os/\$arch" > /etc/pacman.d/mirrorlist && \
    pacman -Syu --noconfirm --needed git pax-utils bison flex rust openssl libunistring lksctp-tools postgresql-libs && \
    pacman -Scc --noconfirm
# patches/: changes on top of KAMAILIO_VERSION, drop them once upstream includes them
COPY patches/ /tmp/patches/
RUN git -C /tmp clone --depth 1 https://github.com/miconda/ruxc && \
    git -C /tmp clone --depth 1 --branch $KAMAILIO_VERSION https://github.com/kamailio/kamailio && \
    for p in /tmp/patches/*.patch; do patch -d /tmp/kamailio -p1 --forward < "$p" || exit 1; done && \
    cargo build --release --manifest-path=/tmp/ruxc/Cargo.toml && \
    cp /tmp/ruxc/include/ruxc.h /tmp/ruxc/target/release/libruxc.a /tmp/kamailio/src/modules/ruxc/ && \
    make -C /tmp/kamailio PREFIX="/usr" include_modules="tls websocket sctp ruxc db_postgres" cfg && \
    make -C /tmp/kamailio -j$(nproc) all && \
    make -C /tmp/kamailio install && \
    kamailio -v

FROM build AS rootfs
# runtime rootfs: kamailio, kamcmd and only the modules kamailio.cfg loads (they
# are dlopen'ed, so they are listed explicitly), plus their shared-library closure
COPY --from=tools /usr/local/bin/ /usr/local/bin/
COPY config/ /usr/etc/kamailio/
RUN mods=$(sed -nE 's/^loadmodule "([a-z0-9_]+)\.so"/\/usr\/lib64\/kamailio\/modules\/\1.so/p' /usr/etc/kamailio/kamailio.cfg) && \
    for m in $mods; do test -f "$m" || { echo "missing module $m"; exit 1; }; done && \
    mkrootfs.sh --user kamailio:10060 --root /rootfs \
        /usr/sbin/kamailio /usr/sbin/kamcmd /usr/local/bin/tw $mods /usr/etc/kamailio && \
    install -d -o 10060 -g 10060 /rootfs/var/run/kamailio /rootfs/usr/etc/kamailio/tls

FROM scratch
LABEL org.opencontainers.image.source="https://github.com/tidewire/kamailio" \
      org.opencontainers.image.description="Kamailio SIP proxy, built from source on Arch Linux (glibc, OpenSSL 4.1), distroless" \
      org.opencontainers.image.licenses="MIT"
COPY --from=rootfs /rootfs/ /
ENV PATH=/usr/local/bin:/usr/sbin:/usr/bin
# key exchange groups of TLS, written by admin from the setting tls_pqc; without
# the file OpenSSL uses its defaults
ENV OPENSSL_CONF=/usr/etc/kamailio/tls/openssl.cnf
USER 10060:10060

# healthy = a SIP worker answers OPTIONS on 127.0.0.1:5060 (see request_route)
HEALTHCHECK --interval=30s --timeout=5s --start-period=30s --start-interval=2s --retries=3 \
    CMD ["/usr/local/bin/tw", "sip-ping"]

# TLS certificate: normally written by admin into the volume kamailio-tls;
# standalone, tw generates a self-signed one for CN=$SIP_REALM when it is missing
ENTRYPOINT ["/usr/local/bin/tw", "selfsigned", "/usr/etc/kamailio/tls/kamailio.pem", "--"]
CMD ["/usr/sbin/kamailio", "-DD"]
