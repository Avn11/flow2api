#!/usr/bin/env bash
# ============================================================
# Flow2API — установка «бесплатного варианта» капчи
# (captcha_method = "browser": локальный headless Chromium, без платных сервисов)
#
# Проверено для: Ubuntu 24.04 (Oracle Cloud Always Free ARM64), x86_64 VPS.
# Запускать из корня клонированного репозитория:
#   bash deploy/free-captcha/setup-oracle.sh [--tunnel]
#
#   --tunnel   дополнительно поднять временный публичный HTTPS-адрес через
#              Cloudflare Quick Tunnel (trycloudflare.com). Без него сервис
#              слушает только 127.0.0.1:8000 (доступ по SSH-пробросу порта).
# ============================================================
set -euo pipefail

REPO_URL="${FLOW2API_REPO_URL:-https://github.com/Avn11/flow2api.git}"
BRANCH="${FLOW2API_BRANCH:-main}"
INSTALL_DIR="${FLOW2API_DIR:-/opt/flow2api}"
WITH_TUNNEL=0

for arg in "$@"; do
  case "$arg" in
    --tunnel) WITH_TUNNEL=1 ;;
    -h|--help) sed -n '2,15p' "$0"; exit 0 ;;
    *) echo "Неизвестный аргумент: $arg (доступен только --tunnel)" >&2; exit 1 ;;
  esac
done

log()  { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
warn() { printf '\033[1;33m[!] %s\033[0m\n' "$*"; }

if [ "$(id -u)" -eq 0 ]; then SUDO=""; else SUDO="sudo"; fi

log "Проверяю/ставлю git, curl, openssl, Docker"
if ! command -v git >/dev/null 2>&1 || ! command -v curl >/dev/null 2>&1 || ! command -v openssl >/dev/null 2>&1; then
  $SUDO apt-get update -y
  $SUDO apt-get install -y git curl openssl ca-certificates
fi
if ! command -v docker >/dev/null 2>&1; then
  curl -fsSL https://get.docker.com | $SUDO sh
else
  $SUDO systemctl enable --now docker >/dev/null 2>&1 || true
fi
if ! docker compose version >/dev/null 2>&1; then
  $SUDO apt-get update -y
  $SUDO apt-get install -y docker-compose-v2 || {
    warn "Не удалось поставить docker-compose-v2 через apt — ставлю плагин вручную"
    COMPOSE_VER="$(curl -fsSL https://api.github.com/repos/docker/compose/releases/latest | grep -m1 '"tag_name"' | cut -d'"' -f4)"
    $SUDO mkdir -p /usr/local/lib/docker/cli-plugins
    $SUDO curl -fsSL -o /usr/local/lib/docker/cli-plugins/docker-compose \
      "https://github.com/docker/compose/releases/download/${COMPOSE_VER}/docker-compose-linux-$(uname -m)"
    $SUDO chmod +x /usr/local/lib/docker/cli-plugins/docker-compose
  }
fi
if [ -n "$SUDO" ]; then $SUDO usermod -aG docker "$USER" 2>/dev/null || true; fi

log "Клонирую репозиторий в $INSTALL_DIR"
if [ ! -d "$INSTALL_DIR/.git" ]; then
  $SUDO mkdir -p "$INSTALL_DIR"
  $SUDO chown "$USER":"$USER" "$INSTALL_DIR" 2>/dev/null || true
  git clone --branch "$BRANCH" "$REPO_URL" "$INSTALL_DIR"
else
  git -C "$INSTALL_DIR" pull --ff-only
fi
cd "$INSTALL_DIR"
mkdir -p config data tmp
chmod 700 data tmp 2>/dev/null || true

log "Готовлю config/setting.toml (browser-капча, headless Chromium)"
if [ -f config/setting.toml ]; then
  echo "config/setting.toml уже существует — оставляю как есть."
else
  cp config/setting_example.toml config/setting.toml
  f2a_apikey="$(openssl rand -hex 24)"
  f2a_adminpw="$(openssl rand -base64 24 | tr -d '/+=' | cut -c1-20)"
  sed -i \
    -e "s|^api_key = \"han1234\"|api_key = \"${f2a_apikey}\"|" \
    -e "s|^admin_password = \"admin\"|admin_password = \"${f2a_adminpw}\"|" \
    -e 's|^captcha_method = "yescaptcha"|captcha_method = "browser"|' \
    -e 's|^browser_headless = false|browser_headless = true|' \
    config/setting.toml
  chmod 600 config/setting.toml
  cat > data/credentials.txt <<EOF
Flow2API admin: http://127.0.0.1:8000
login: admin
password: ${f2a_adminpw}
API key: ${f2a_apikey}
EOF
  chmod 600 data/credentials.txt
fi
f2a_apikey="$(grep -E '^api_key' config/setting.toml | head -1 | cut -d'"' -f2)"
f2a_adminpw="$(grep -E '^admin_password' config/setting.toml | head -1 | cut -d'"' -f2)"

log "Собираю образ и запускаю контейнер (первый раз 5–10 минут: pip + Chromium)"
$SUDO docker compose -f deploy/free-captcha/docker-compose.free.yml up -d --build

log "Жду ответа /health"
OK=0
for _ in $(seq 1 120); do
  if curl -fsS http://127.0.0.1:8000/health >/dev/null 2>&1; then OK=1; break; fi
  sleep 2
done
if [ "$OK" != "1" ]; then
  warn "Сервис не ответил на /health. Последние логи:"
  $SUDO docker logs --tail 40 flow2api-free || true
  exit 1
fi
echo "health: $(curl -fsS http://127.0.0.1:8000/health)"

if [ "$WITH_TUNNEL" = "1" ]; then
  log "Ставлю cloudflared и поднимаю Quick Tunnel (временный HTTPS-адрес)"
  if ! command -v cloudflared >/dev/null 2>&1; then
    ARCH="$(dpkg --print-architecture)"
    curl -fsSL -o /tmp/cloudflared.deb \
      "https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-${ARCH}.deb"
    $SUDO dpkg -i /tmp/cloudflared.deb >/dev/null
  fi
  pkill -f "cloudflared tunnel --no-autoupdate --url http://127.0.0.1:8000" 2>/dev/null || true
  nohup cloudflared tunnel --no-autoupdate --url http://127.0.0.1:8000 \
    > "$INSTALL_DIR/tmp/quick-tunnel.log" 2>&1 &
  URL=""
  for _ in $(seq 1 40); do
    URL="$(grep -Eo 'https://[a-z0-9-]+\.trycloudflare\.com' "$INSTALL_DIR/tmp/quick-tunnel.log" | head -1 || true)"
    [ -n "$URL" ] && break
    sleep 1
  done
  if [ -n "$URL" ]; then
    echo "$URL" > "$INSTALL_DIR/tmp/public-url.txt"
    echo "Публичный HTTPS-адрес (временный): $URL"
  else
    warn "Не удалось получить URL туннеля — смотри $INSTALL_DIR/tmp/quick-tunnel.log"
  fi
fi

cat <<EOF

============================================================
Готово.

Админка:  http://127.0.0.1:8000
Логин:    admin
Пароль:   ${f2a_adminpw}
API key:  ${f2a_apikey}
(эти же данные лежат в ${INSTALL_DIR}/data/credentials.txt)

Если запускали без --tunnel, пробрось порт по SSH на свой компьютер:
  ssh -N -L 8000:127.0.0.1:8000 $(whoami)@<IP_СЕРВЕРА>
и открой http://localhost:8000

Дальше:
 1) «Аккаунты» → добавь Google-аккаунт (cookies flow.google.com)
 2) «Тест» (/test) → модель gemini-3.1-flash-image → сгенерируй картинку
 3) Логи: docker logs -f flow2api-free
============================================================
EOF
