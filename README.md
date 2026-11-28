# openresty-ci

CI pipeline that builds a personal OpenResty bundle (OpenResty + Naxsi + ModSecurity v3) on **Debian 13 (trixie)** and publishes it to GitHub.

- `scripts/build_openresty.sh` — the build script. Set `PACKAGE=1` to produce a redistributable tarball instead of installing locally.
- `.github/workflows/build-openresty.yml` — GitHub Actions workflow that runs the build in a `debian:trixie` container.

## How the workflow works

- On every push/PR to `main` (or manual dispatch), the build runs in a Debian 13 container and the resulting tarball is uploaded as a workflow artifact named `openresty-<version>-linux-x86_64`.
- On a pushed tag `v*` (e.g. `v1.31.9.1`), a GitHub Release is created automatically with the tarball and its `.sha256` checksum attached.

Publish a release:

```bash
git tag v1.31.9.1
git push origin v1.31.9.1
```

## Deploying the build on a Debian 13 server

The tarball contains `/usr/local/openresty` plus the ModSecurity v3 library (installed under `/usr/local/modsecurity/lib`), built on Debian 13. These steps assume a clean Debian 13 (trixie) installation.

### 1. Install runtime dependencies

```bash
apt-get update
apt-get install -y --no-install-recommends \
    ca-certificates curl libssl3 zlib1g libpcre2-8-0 \
    libxml2 libcurl4t64 libyajl2 liblmdb0 libgeoip1 libxslt1.1 libgd3
```

### 2. Download the build

From a GitHub release (recommended):

```bash
curl -LO https://github.com/sevi-kun/openresty-ci/releases/download/v1.31.9.1/openresty-1.31.9.1-linux-x86_64.tar.gz
curl -LO https://github.com/sevi-kun/openresty-ci/releases/download/v1.31.9.1/openresty-1.31.9.1-linux-x86_64.tar.gz.sha256
sha256sum -c openresty-1.31.9.1-linux-x86_64.tar.gz.sha256
```

(Or download the artifact from a successful workflow run: *Actions → Build OpenResty → latest run → Artifacts*.)

### 3. Extract to `/`

The tarball has paths relative to `/`, so extract it as root:

```bash
tar -C / -xzf openresty-1.31.9.1-linux-x86_64.tar.gz
```

### 4. Register the ModSecurity library

```bash
echo "/usr/local/modsecurity/lib" > /etc/ld.so.conf.d/modsecurity.conf
ldconfig
```

Verify: `ldconfig -p | grep modsecurity`

### 5. Create the openresty user and directories

```bash
adduser --system --no-create-home --group --shell /usr/sbin/nologin openresty
mkdir -p /usr/local/openresty/nginx/logs /var/log/openresty /var/cache/openresty
chown -R openresty:openresty /var/log/openresty /var/cache/openresty
```

### 6. Install the systemd service

```bash
curl -Lo /etc/systemd/system/openresty.service \
    https://raw.githubusercontent.com/openresty/openresty-packaging/master/deb/openresty/debian/openresty.service
systemctl daemon-reload
systemctl enable --now openresty
systemctl status openresty
```

### 7. Verify

```bash
/usr/local/openresty/bin/openresty -V          # build info, loaded modules
curl -s -o /dev/null -w "%{http_code}\n" http://127.0.0.1/  # 200/403/404 = serving
```

### 8. Enable Naxsi and ModSecurity (optional)

Both are built as dynamic modules under `/usr/local/openresty/nginx/modules/`. To load them, add to the top of `/usr/local/openresty/nginx/conf/nginx.conf`:

```nginx
load_module modules/ngx_http_naxsi_module.so;
load_module modules/ngx_http_modsecurity_module.so;
```

Basic ModSecurity enabling in a server block:

```nginx
modsecurity on;
modsecurity_rules_file /usr/local/openresty/nginx/conf/modsecurity.conf;
```

The OWASP Core Rule Set can be downloaded from [coreruleset.org](https://coreruleset.org/) and referenced from `modsecurity.conf`.

## Upgrading

Re-download the new tarball, then:

```bash
systemctl stop openresty
tar -C / -xzf openresty-<newversion>-linux-x86_64.tar.gz
/usr/local/openresty/bin/openresty -t
systemctl start openresty
```
