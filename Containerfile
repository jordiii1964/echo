# Stage 1: upstream image — used only to extract configs and entrypoint scripts
FROM nginx:1.25-bookworm AS upstream

# Stage 2: build nginx from source and produce a .deb
FROM debian:bookworm-slim AS builder

ARG NGINX_VERSION=1.25.5
ENV NGINX_VERSION=${NGINX_VERSION}
ENV DEBIAN_FRONTEND=noninteractive

# bookworm-security gives us libssl-dev 3.0.20 (fixes CVE-2024-5535, CVE-2024-6119)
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
COPY build/build.sh /build/build.sh
COPY build/patches/ /build/patches/
RUN chmod +x /build/build.sh && /build/build.sh

# Stage 3: minimal runtime image
FROM debian:bookworm-slim

ARG NGINX_VERSION=1.25.5
ENV NGINX_VERSION=${NGINX_VERSION}

LABEL maintainer="NGINX Docker Maintainers <docker-maint@nginx.com>"

# Install libssl3 from bookworm-security so the runtime links against 3.0.20
RUN echo 'deb http://security.debian.org/debian-security bookworm-security main' \
        > /etc/apt/sources.list.d/security.list \
    && apt-get update \
    && apt-get install -y --no-install-recommends \
        libssl3 \
        libpcre3 \
        zlib1g \
        gettext-base \
    && rm -rf /var/lib/apt/lists/*

COPY --from=builder /build/out/nginx_*.deb /tmp/nginx.deb
RUN dpkg -i /tmp/nginx.deb && rm /tmp/nginx.deb

RUN groupadd --system --gid 101 nginx 2>/dev/null || true \
    && useradd --system --uid 101 --gid nginx \
        --no-create-home --home /nonexistent \
        --shell /bin/false nginx 2>/dev/null || true

RUN mkdir -p \
        /var/cache/nginx/client_temp \
        /var/cache/nginx/proxy_temp \
        /var/cache/nginx/fastcgi_temp \
        /var/cache/nginx/uwsgi_temp \
        /var/cache/nginx/scgi_temp \
        /var/log/nginx \
        /usr/share/nginx/html \
        /docker-entrypoint.d \
    && ln -sf /dev/stdout /var/log/nginx/access.log \
    && ln -sf /dev/stderr /var/log/nginx/error.log \
    && chown -R nginx:nginx /var/cache/nginx

COPY --from=upstream /etc/nginx/ /etc/nginx/
COPY --from=upstream /usr/share/nginx/html/ /usr/share/nginx/html/
COPY --from=upstream /docker-entrypoint.sh /docker-entrypoint.sh
COPY --from=upstream /docker-entrypoint.d/ /docker-entrypoint.d/

RUN nginx -t

EXPOSE 80
STOPSIGNAL SIGQUIT
ENTRYPOINT ["/docker-entrypoint.sh"]
CMD ["nginx", "-g", "daemon off;"]
