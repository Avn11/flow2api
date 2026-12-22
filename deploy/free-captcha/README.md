# Бесплатный вариант капчи для Flow2API (без платных сервисов)

`captcha_method = "browser"` + `browser_headless = true`: сервер сам открывает Flow в headless-Chromium
и добывает токен reCAPTCHA из твоей сессии. Платные YesCaptcha/CapSolver/2Captcha/… не нужны.

Всё, что добавлено к форку, лежит в этой папке:

| Файл | Назначение |
|---|---|
| `Dockerfile.headless` | образ на базе `python:3.11-slim` + Playwright Chromium, без Xvfb/Fluxbox |
| `docker-compose.free.yml` | сервис `flow2api-free`, порт только на `127.0.0.1:8000`, `shm_size: 2gb` |
| `setup-oracle.sh` | установка Docker, генерация `config/setting.toml`, сборка, запуск, опционально Cloudflare Quick Tunnel |

## Что нужно

- Сервер: **Oracle Cloud Always Free** (Ubuntu 24.04, ARM `VM.Standard.A1.Flex`, 2 OCPU / 12 ГБ RAM, 200 ГБ диска).
  Подойдёт и любой другой VPS/Docker-хост с 2+ ГБ RAM. Старый Android не подойдёт (см. обсуждение).
- Google-аккаунт с доступом к Flow (подписка Pro/Ultra или бесплатный тариф — по возможностям аккаунта).
- Карта для регистрации в Oracle (только верификация) — или уже готовый VPS.

## Шаг 1. Инстанс Oracle

1. Регион — любой, где есть мощности Ampere A1 (часто работают Frankfurt/Amsterdam/Ashburn; пробуй разные AD).
2. Shape: `VM.Standard.A1.Flex`, **2 OCPU, 12 GB RAM**, образ **Ubuntu 24.04** (ARM), boot volume 50 ГБ.
3. Загрузи SSH-ключ, подключись: `ssh ubuntu@<IP>`.
4. Security List: входящие оставить только `22 (SSH)`. Наружу сервис не выставляем (см. шаг 3).

## Шаг 2. Установка

```bash
git clone https://github.com/Avn11/flow2api.git /opt/flow2api
cd /opt/flow2api
bash deploy/free-captcha/setup-oracle.sh --tunnel
```

Скрипт сам:
- поставит Docker + compose plugin;
- создаст `config/setting.toml` из `config/setting_example.toml`, заменив:
  `api_key`, `admin_password` (случайные), `captcha_method = "browser"`, `browser_headless = true`;
- соберёт образ (первый раз 5–10 минут: pip-зависимости + Chromium) и поднимет `flow2api-free`;
- дождётся `/health`;
- с `--tunnel` — поставит `cloudflared` и напечатает временный HTTPS-адрес вида
  `https://<random>.trycloudflare.com` (живёт, пока жив процесс туннеля; для постоянного адреса — named tunnel).

Без `--tunnel` сервис доступен только на самом сервере; пробрось порт к себе:
`ssh -N -L 8000:127.0.0.1:8000 ubuntu@<IP>` → `http://localhost:8000`.

## Шаг 3. Google-аккаунт и проверка

1. Открой админку (`http://localhost:8000` или адрес туннеля). Логин `admin`, пароль — из вывода скрипта
   (или `cat /opt/flow2api/data/credentials.txt`).
2. **Аккаунты → Добавить**: вставь cookies от `flow.google.com`. Удобнее всего расширением
   [Flow2API-Token-Updater](https://github.com/TheSmallHanCat/Flow2API-Token-Updater)
   (лежит и в `extension/`), либо вручную: DevTools → Application → Cookies → скопировать заголовок Cookie.
3. **Тест** (`/test`): ключ — свой `API key`, модель `gemini-3.1-flash-image-landscape`, любой промпт.
   Первая генерация запускает Chromium и решает капчу — смотри `docker logs -f flow2api-free`.
4. Проверка API из консоли:

```bash
curl -sS http://127.0.0.1:8000/health
curl -sS http://127.0.0.1:8000/v1/models -H "Authorization: Bearer <API_KEY>" | head -c 400
```

## Если капча не проходит

- В логах `reCAPTCHA evaluation failed` / много ретраев → у дата-центровых IP (Oracle) низкий score.
  Варианты по убыванию бесплатности:
  1. `captcha_method = "personal"` (тот же Chromium, стратегия `personal_solve_strategy = "auto"`), перезапуск:
     `sudo docker compose -f deploy/free-captcha/docker-compose.free.yml up -d`.
  2. `captcha_method = "remote_browser"` — капчу решает обычный Chrome на твоём домашнем ПК
     (коннектор/расширение в `extension/`), в настройках указать `remote_browser_base_url` и `remote_browser_api_key`.
  3. Платные сервисы (`yescaptcha`, `capsolver`, `twocaptcha`, …) — как крайний запасной вариант.
- `Chromium … not found` → образ собран с `INSTALL_PLAYWRIGHT_BROWSERS=true` (по умолчанию так).
  Пересобрать: `sudo docker compose -f deploy/free-captcha/docker-compose.free.yml build --no-cache`.
- Не хватает памяти → смотреть `free -h`, `docker stats`; на 2 ГБ RAM поднять swap.

## Обновление

```bash
cd /opt/flow2api && git pull --ff-only
sudo docker compose -f deploy/free-captcha/docker-compose.free.yml up -d --build
```

> `config/setting.toml`, `data/` и `tmp/` в git не попадают — правки конфига при обновлении сохраняются.

## Безопасность

- Пароль админки и API key генерируются случайно; не публикуй `data/credentials.txt`.
- Не открывай порт 8000 в Security List — используй Cloudflare Tunnel (лучше named) или SSH-проброс.
- Токены/куки Google живут только на сервере в `data/`; в репозиторий их не коммить.
