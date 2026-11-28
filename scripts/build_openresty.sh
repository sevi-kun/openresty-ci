#!/bin/bash
set -euo pipefail

# --- Configuration (adjust if needed) ---
BUILD_DIR="${BUILD_DIR:-/tmp/openresty-build}"
OPENRESTY_VERSION="${OPENRESTY_VERSION:-1.31.9.1}"
MODSEC_VERSION="${MODSEC_VERSION:-v3.0.17}"
MODSEC_NGINX_VERSION="${MODSEC_NGINX_VERSION:-v1.0.4}"
NAXSI_VERSION="${NAXSI_VERSION:-1.7}"
# When set to 1, skip the systemd setup and produce a distributable tarball
# instead (used by CI).
PACKAGE="${PACKAGE:-0}"
OUTPUT_DIR="${OUTPUT_DIR:-/tmp}"
# --------------------------------------

# Cleanup and prep
rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"
cd "$BUILD_DIR"

# Install dependencies
echo "[1/5] Installing dependencies..."
apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    neovim git g++ perl libperl-dev apt-utils gzip curl ca-certificates \
    autoconf automake make build-essential dpkg-dev wget \
    zlib1g-dev libgd-dev libcurl4-openssl-dev libgeoip-dev \
    liblmdb-dev libxslt1-dev libpcre2-dev libssl-dev \
    libtool libxml2-dev libyajl-dev pkg-config

# Download sources
echo "[2/5] Downloading sources..."
wget -q https://openresty.org/download/openresty-$OPENRESTY_VERSION.tar.gz
wget -q https://github.com/owasp-modsecurity/ModSecurity-nginx/releases/download/$MODSEC_NGINX_VERSION/ModSecurity-nginx-$MODSEC_NGINX_VERSION.tar.gz
wget -q https://github.com/wargio/naxsi/releases/download/$NAXSI_VERSION/naxsi-$NAXSI_VERSION-src-with-deps.tar.gz
tar xzf openresty-$OPENRESTY_VERSION.tar.gz
tar xzf ModSecurity-nginx-$MODSEC_NGINX_VERSION.tar.gz
mkdir -p naxsi-$NAXSI_VERSION-src-with-deps
tar xzf naxsi-$NAXSI_VERSION-src-with-deps.tar.gz -C naxsi-$NAXSI_VERSION-src-with-deps

# Build ModSecurity
echo "[3/5] Building ModSecurity $MODSEC_VERSION..."
git clone --depth 1 --branch $MODSEC_VERSION https://github.com/owasp-modsecurity/ModSecurity.git
cd ModSecurity
git submodule update --init --recursive
./build.sh
./configure --with-pcre2
make -j"$(nproc)"
make install
cd ..

# Build OpenResty
echo "[4/5] Building OpenResty $OPENRESTY_VERSION with Naxsi and ModSecurity..."
cd openresty-$OPENRESTY_VERSION

./configure \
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
    --with-http_geoip_module \
    --with-http_secure_link_module \
    --with-http_slice_module \
    --with-http_ssl_module \
    --with-http_stub_status_module \
    --with-http_sub_module \
    --with-http_v2_module \
    --with-http_v3_module \
    --with-stream \
    --with-stream_realip_module \
    --with-stream_ssl_module \
    --with-stream_ssl_preread_module \
    --with-ipv6 \
    --with-pcre-jit \
    --with-http_iconv_module \
    --add-dynamic-module=../ModSecurity-nginx-$MODSEC_NGINX_VERSION/ \
    --add-dynamic-module=../naxsi-$NAXSI_VERSION-src-with-deps/naxsi_src/ \
    -j"$(nproc)"

make -j"$(nproc)"
make install

echo "[5/5] Finalizing..."
if [ "$PACKAGE" = "1" ]; then
    echo "Packaging build artifacts..."
    ldconfig
    mkdir -p "$OUTPUT_DIR"
    tar -C / -czf "$OUTPUT_DIR/openresty-$OPENRESTY_VERSION-linux-x86_64.tar.gz" \
        usr/local/openresty \
        usr/local/lib/libmodsecurity.so* \
        usr/local/lib/pkgconfig/modsecurity.pc \
        usr/local/include/modsecurity \
        2>/dev/null || \
    tar -C / -czf "$OUTPUT_DIR/openresty-$OPENRESTY_VERSION-linux-x86_64.tar.gz" \
        usr/local/openresty usr/local/lib/libmodsecurity.so*
    echo "Package written to $OUTPUT_DIR/openresty-$OPENRESTY_VERSION-linux-x86_64.tar.gz"
    echo "DONE (package mode)"
    exit 0
fi

echo "Installing systemd service..."
wget https://raw.githubusercontent.com/openresty/openresty-packaging/refs/heads/master/deb/openresty/debian/openresty.service -O /etc/systemd/system/openresty.service
systemctl daemon-reload

echo "DONE"
