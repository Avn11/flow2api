#!/usr/bin/env bash
# ============================================================
# Flow2API entrypoint for Altare Docker Apps ("free captcha" variant).
#
# Altare keeps only the folder you configure as "Data folder" (here: /app/data)
# between redeploys; the rest of the container filesystem is recreated.
# So this script regenerates config/setting.toml from the example on every start,
# taking secrets and options from environment variables set in the Altare console:
#
#   F2A_API_KEY           API key clients must send (Bearer ...)   [required in practice]
#   F2A_ADMIN_PASSWORD    password for the /admin panel             [recommended]
#   F2A_ADMIN_USERNAME    admin login (default: admin)
#   F2A_PORT              port to listen on (default: 8000 — must match the Altare app port)
#   F2A_CAPTCHA_METHOD    browser (default, free headless Chromium) | personal | remote_browser | yescaptcha | ...
#   F2A_BROWSER_HEADLESS  true (default) | false
# ============================================================
set -euo pipefail

APP_DIR="${APP_DIR:-/app}"
cd "$APP_DIR"

f2a_config_dir="$APP_DIR/config"
mkdir -p "$f2a_config_dir" "$APP_DIR/data" "$APP_DIR/tmp"

f2a_api_key="${F2A_API_KEY:-}"
f2a_admin_password="${F2A_ADMIN_PASSWORD:-}"
f2a_admin_username="${F2A_ADMIN_USERNAME:-admin}"
f2a_port="${F2A_PORT:-8000}"
f2a_captcha_method="${F2A_CAPTCHA_METHOD:-browser}"
f2a_browser_headless="${F2A_BROWSER_HEADLESS:-true}"

if [ -z "$f2a_api_key" ]; then
  f2a_api_key="$(openssl rand -hex 24)"
  echo "[entrypoint] F2A_API_KEY is not set; generated a random one for this start: $f2a_api_key"
  echo "[entrypoint] Set F2A_API_KEY in the Altare app variables to keep it stable across redeploys."
fi
if [ -z "$f2a_admin_password" ]; then
  f2a_admin_password="$(openssl rand -base64 24 | tr -d '/+=' | cut -c1-20)"
  echo "[entrypoint] F2A_ADMIN_PASSWORD is not set; generated for this start: $f2a_admin_password"
fi

if [ -f "$f2a_config_dir/setting.toml" ]; then
  echo "[entrypoint] config/setting.toml already exists — keeping it"
else
  cp "$f2a_config_dir/setting_example.toml" "$f2a_config_dir/setting.toml"
  sed -i \
    -e "s|^api_key = \"han1234\"|api_key = \"${f2a_api_key}\"|" \
    -e "s|^admin_username = \"admin\"|admin_username = \"${f2a_admin_username}\"|" \
    -e "s|^admin_password = \"admin\"|admin_password = \"${f2a_admin_password}\"|" \
    -e "s|^port = 8000|port = ${f2a_port}|" \
    -e "s|^captcha_method = \"yescaptcha\"|captcha_method = \"${f2a_captcha_method}\"|" \
    -e "s|^browser_headless = false|browser_headless = ${f2a_browser_headless}|" \
    "$f2a_config_dir/setting.toml"
fi
chmod 600 "$f2a_config_dir/setting.toml" 2>/dev/null || true

echo "[entrypoint] Flow2API starting: port=${f2a_port} captcha_method=${f2a_captcha_method} browser_headless=${f2a_browser_headless}"
exec python main.py
