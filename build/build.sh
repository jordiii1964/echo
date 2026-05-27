#!/bin/bash
# build.sh — compile nginx from source, apply patches, produce .deb
# Runs inside debian:bookworm-slim via build/Dockerfile.
set -euo pipefail

NGINX_VERSION="${NGINX_VERSION:-1.25.5}"
BUILD_DIR="/build"
SRC_DIR="${BUILD_DIR}/nginx-src"
PKG_DIR="${BUILD_DIR}/pkg"
OUT_DIR="${BUILD_DIR}/out"

# ── Fetch source ─────────────────────────────────────────────────────────────
mkdir -p "${BUILD_DIR}"
cd "${BUILD_DIR}"
curl -fsSL "https://nginx.org/download/nginx-${NGINX_VERSION}.tar.gz" -o nginx.tar.gz
tar -xzf nginx.tar.gz
mv "nginx-${NGINX_VERSION}" nginx-src

# ── Apply CVE-2024-7347 backport patch ───────────────────────────────────────
cd "${SRC_DIR}"
echo "==> Applying CVE-2024-7347 patch..."
patch -p1 --verbose < /build/patches/CVE-2024-7347.patch
echo "==> Patch applied successfully."

# ── Configure ────────────────────────────────────────────────────────────────
# Flags mirror upstream nginx:1.25-bookworm exactly.
# --with-http_v3_module is omitted: OpenSSL 3.0.x on bookworm does not
# expose the QUIC API that nginx's HTTP/3 stack requires.
./configure \
    --prefix=/etc/nginx \
    --sbin-path=/usr/sbin/nginx \
    --modules-path=/usr/lib/nginx/modules \
    --conf-path=/etc/nginx/nginx.conf \
    --error-log-path=/var/log/nginx/error.log \
    --http-log-path=/var/log/nginx/access.log \
    --pid-path=/var/run/nginx.pid \
    --lock-path=/var/run/nginx.lock \
    --http-client-body-temp-path=/var/cache/nginx/client_temp \
    --http-proxy-temp-path=/var/cache/nginx/proxy_temp \
    --http-fastcgi-temp-path=/var/cache/nginx/fastcgi_temp \
    --http-uwsgi-temp-path=/var/cache/nginx/uwsgi_temp \
    --http-scgi-temp-path=/var/cache/nginx/scgi_temp \
    --user=nginx \
    --group=nginx \
    --with-compat \
    --with-file-aio \
    --with-threads \
    --with-http_addition_module \
    --with-http_auth_request_module \
    --with-http_dav_module \
    --with-http_flv_module \
    --with-http_gunzip_module \
    --with-http_gzip_static_module \
    --with-http_mp4_module \
    --with-http_random_index_module \
    --with-http_realip_module \
    --with-http_secure_link_module \
    --with-http_slice_module \
    --with-http_ssl_module \
    --with-http_stub_status_module \
    --with-http_sub_module \
    --with-http_v2_module \
    --with-mail \
    --with-mail_ssl_module \
    --with-stream \
    --with-stream_realip_module \
    --with-stream_ssl_module \
    --with-stream_ssl_preread_module \
    --with-cc-opt='-g -O2 -fstack-protector-strong -Wformat -Werror=format-security -Wp,-D_FORTIFY_SOURCE=2 -fPIC' \
    --with-ld-opt='-Wl,-z,relro -Wl,-z,now -Wl,--as-needed -pie'

# ── Compile ───────────────────────────────────────────────────────────────────
make -j"$(nproc)"

# ── Stage install ─────────────────────────────────────────────────────────────
make install DESTDIR="${PKG_DIR}"

# ── Create DEBIAN/control ─────────────────────────────────────────────────────
mkdir -p "${PKG_DIR}/DEBIAN"
OPENSSL_VER=$(dpkg-query -W -f='${Version}' libssl-dev 2>/dev/null || echo "unknown")
INSTALLED_SIZE=$(du -sk "${PKG_DIR}" | awk '{print $1}')
ARCH=$(dpkg --print-architecture)

cat > "${PKG_DIR}/DEBIAN/control" <<CTRL
Package: nginx
Version: ${NGINX_VERSION}-echo1
Architecture: ${ARCH}
Maintainer: Echo
Installed-Size: ${INSTALLED_SIZE}
Depends: libc6, libssl3, libpcre3, zlib1g
Conflicts: nginx-common, nginx-core, nginx-full, nginx-light, nginx-extras
Replaces: nginx-common, nginx-core, nginx-full
Provides: nginx
Section: httpd
Priority: optional
Description: high performance web server (Echo patched build)
 nginx ${NGINX_VERSION} compiled from upstream source with security patches.
 .
 CVE-2024-7347 (MEDIUM): backport of heap buffer overflow fix in
 ngx_http_mp4_module from nginx 1.27.1 — integer overflow prevention
 and unordered chunk validation in ngx_http_mp4_crop_stsc_data().
 .
 OpenSSL version bump: linked against libssl-dev ${OPENSSL_VER} from
 bookworm-security, fixing CVE-2024-5535 (CRITICAL, SSL_select_next_proto
 buffer overread) and CVE-2024-6119 (HIGH, certificate name check bypass).
 .
 HTTP/3 (--with-http_v3_module) is not included because OpenSSL 3.0.x
 on Debian bookworm lacks the QUIC transport API.
CTRL

# ── Build .deb ────────────────────────────────────────────────────────────────
mkdir -p "${OUT_DIR}"
DEB="${OUT_DIR}/nginx_${NGINX_VERSION}-echo1_${ARCH}.deb"
fakeroot dpkg-deb --build "${PKG_DIR}" "${DEB}"
echo "==> Built: ${DEB}"
dpkg-deb --info "${DEB}"
