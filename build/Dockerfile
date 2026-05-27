# build/Dockerfile
# Builds nginx 1.25.5 from upstream source on debian:bookworm-slim.
# Applies two CVE fixes:
#   - CVE-2024-7347: backport patch in ngx_http_mp4_module (see patches/)
#   - OpenSSL version bump: compiles against libssl-dev from bookworm-security,
#     which fixes CVE-2024-5535 (CRITICAL) and CVE-2024-6119 (HIGH).
#
# Output: /build/out/nginx_1.25.5-echo1_amd64.deb

FROM debian:bookworm-slim AS builder

ARG NGINX_VERSION=1.25.5
ENV NGINX_VERSION=${NGINX_VERSION}
ENV DEBIAN_FRONTEND=noninteractive

# Add bookworm-security so apt can see updated OpenSSL packages.
# fixing CVE-2024-5535 (CRITICAL) and CVE-2024-6119 (HIGH).
RUN echo 'deb http://security.debian.org/debian-security bookworm-security main' \
        > /etc/apt/sources.list.d/security.list \
    && apt-get update \
    && apt-get install -y --no-install-recommends \
        build-essential \
        curl \
        ca-certificates \
        libpcre3-dev \
        zlib1g-dev \
        libssl-dev \
        dpkg-dev \
        fakeroot \
        patch \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /build

# Copy build script and patches
COPY build.sh /build/build.sh
COPY patches/ /build/patches/
RUN chmod +x /build/build.sh

# Run the build: fetch source, apply CVE-2024-7347 patch, compile, package .deb
RUN /build/build.sh

# Export stage: copy the .deb to /out so `docker build --output` can extract it.
FROM scratch AS export
COPY --from=builder /build/out/ /
