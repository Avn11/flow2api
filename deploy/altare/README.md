# Flow2API на Altare (Docker App, бесплатная капча)

Комплект для запуска Flow2API в **Altare Docker Apps** (Always Free: 1 app, 4 GiB RAM, 125% CPU, 15 GiB).
Капча решается локальным headless Chromium (`captcha_method = "browser"`), платные сервисы не нужны.

| Файл | Назначение |
|---|---|
| `Dockerfile.altare` | образ: `python:3.11-slim` + Playwright Chromium + entrypoint |
| `entrypoint.sh` | при каждом старте создаёт `config/setting.toml` из переменных окружения (в образ секреты не попадают) |
| `.github/workflows/build-altare-image.yml` | собирает и пушит образ в `ghcr.io/<owner>/flow2api-free:latest` |

## 1. Образ

Сборка идёт в GitHub Actions форка: **Actions → Build Altare image → Run workflow**
(или просто пуш в `main` с изменениями в `deploy/altare/`, `src/`, `requirements.txt`).
После сборки образ лежит тут: `ghcr.io/avn11/flow2api-free:latest`.

Если пакет в ghcr.io приватный — один раз сделай его публичным:
GitHub → профиль → Packages → `flow2api-free` → Package settings → Change visibility → Public.
(Либо в Altare укажи Private registry: username `Avn11`, token с правом `read:packages`.)

## 2. Создание приложения в Altare

В консоли: **New app → вкладка «Docker»** (не Minecraft/Python).

| Поле | Значение |
|---|---|
| Image | `ghcr.io/avn11/flow2api-free:latest` → нажать **Check** |
| Port | `8000` (подставится из EXPOSE) |
| Data folder | `/app/data` (тут живёт SQLite `flow.db` с токенами и настройками) |
| Start command | оставить пустым (используется entrypoint образа) |
| Variables | `F2A_API_KEY=<придумай длинный ключ>` и `F2A_ADMIN_PASSWORD=<пароль админки>` |
| Health check path (если есть) | `/health` |
| Size / region | 4 GiB · 125% (бесплатный пул), любой стандартный регион |

Опциональные переменные: `F2A_CAPTCHA_METHOD` (по умолчанию `browser`), `F2A_BROWSER_HEADLESS` (`true`),
`F2A_ADMIN_USERNAME` (по умолчанию `admin`), `F2A_PORT` (по умолчанию `8000`).

Создать → дождаться статуса Running → появится HTTPS-адрес вида `https://<имя>.go.altare.global`.

## 3. Первый вход

1. `https://<имя>.go.altare.global/admin` (или `/login`) — логин `admin`, пароль из `F2A_ADMIN_PASSWORD`.
2. **Аккаунты → Добавить**: вставить cookies от `flow.google.com` (удобно расширением
   [Flow2API-Token-Updater](https://github.com/TheSmallHanCat/Flow2API-Token-Updater) или вручную из DevTools).
3. **Тест** (`/test`): ключ — свой `F2A_API_KEY`, модель `gemini-3.1-flash-image-landscape`, промпт.
   Первая генерация запускает Chromium внутри контейнера — смотри Logs приложения в Altare.

## Важно про персистентность

- Между передеплоями Altare сохраняет **только Data folder** (`/app/data`): там `flow.db` (аккаунты, настройки,
  админ-пароль и API-ключ после первого старта). Остальное (включая `config/setting.toml`) создаётся заново.
- Поэтому `F2A_API_KEY` / `F2A_ADMIN_PASSWORD` из переменных применяются **при первом старте** (первичное
  заполнение БД). Потом меняй их через админку; сброс — очистить Data folder.
- `captcha_method` тоже сохраняется в БД после первого запуска; сменить режим — в админке или через сброс данных.

## Если капча не проходит (IP дата-центра)

`reCAPTCHA evaluation failed` в логах → варианты:
1. `F2A_CAPTCHA_METHOD=personal` (пересоздать приложение с этой переменной до первого старта или сменить в админке).
2. `remote_browser` — капчу решает Chrome на домашнем ПК (коннектор в `extension/`), в настройках указать
   `remote_browser_base_url` и `remote_browser_api_key`.
3. Платный сервис (`yescaptcha`, `capsolver`, `twocaptcha`, …) как запасной вариант.

## Обновление

`git pull` в форке + пуш → Actions пересобирает образ → в Altare **Redeploy** приложения.
