ARG ALPINE_VERSION=3.23

# ----------

FROM alpine:${ALPINE_VERSION} AS builder

ARG DNSMASQ_VERSION

RUN set -eu; \
    : "${DNSMASQ_VERSION:?DNSMASQ_VERSION is required}"

RUN apk add --no-cache \
    build-base \
    linux-headers \
    curl \
    ca-certificates \
    pkgconf \
    nettle-dev \
    gmp-dev

WORKDIR /build

RUN set -eux; \
    curl -fsSL --retry 3 -o source.tar.gz \
      "https://thekelleys.org.uk/dnsmasq/dnsmasq-${DNSMASQ_VERSION}.tar.gz"; \
    tar -xzf source.tar.gz; \
    cd "dnsmasq-${DNSMASQ_VERSION}"; \
    make -j"$(nproc)" COPTS="-DHAVE_DNSSEC"; \
    strip -o /build/dnsmasq src/dnsmasq

# ----------

FROM alpine:${ALPINE_VERSION}

ARG DNSMASQ_VERSION

LABEL org.opencontainers.image.source="https://github.com/xyzrlee/docker-dnsmasq" \
      org.opencontainers.image.version="${DNSMASQ_VERSION}"

COPY --from=builder /build/dnsmasq /usr/sbin/dnsmasq
COPY entrypoint.sh /entrypoint.sh

RUN set -ex \
 && apk add --no-cache $(scanelf --needed --nobanner /usr/sbin/dnsmasq | awk '{ gsub(/,/, "\nso:", $2); print "so:" $2 }' | sort -u) \
 && apk add bash \
 && mkdir -p /etc/dnsmasq.d \
 && touch /etc/dnsmasq.conf \
 && dnsmasq --version

ENTRYPOINT ["bash", "/entrypoint.sh", "--keep-in-foreground"]
