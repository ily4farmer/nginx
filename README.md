# Универсальный деплой React + NestJS + PostgreSQL + Nginx + HTTPS

**Для Ubuntu VPS у любого провайдера.** Первичное развёртывание можно выполнить по публичному IPv4 либо по DNS-имени. Для IPv4 Let's Encrypt выдаёт короткоживущий сертификат на 160 часов, и автоматическое продление обязательно. Комплект рассчитан на **один сайт и один Compose-стек на VPS**.

> Это переносимый **шаблон для проекта с портами frontend:3000, backend:4000 и database:5432**. Dockerfiles в Git-репозиториях должны слушать указанные порты, а имена переменных backend необходимо сопоставить с реальными настройками приложения. Скрипты не являются безусловно универсальными для любого проекта: универсальны последовательность действий и независимость от VPS-провайдера.

## Что в комплекте

```
compose.yaml              пример 4-сервисного Docker Compose
.env.example              перечень переменных без реальных секретов
.gitignore                исключает секреты, сертификаты, рабочий nginx.conf
nginx/http.conf           HTTP-конфигурация для первичной выдачи
nginx/https.conf          итоговый HTTPS-конфиг для новых установок
scripts/first-deploy.sh   первый деплой и получение сертификата
scripts/renew.sh          проверка продления и reload Nginx
scripts/install-cron.sh   установка периодической задачи
```

`nginx.conf` создаётся **на сервере автоматически**. Он не хранится в Git. `nginx/https.conf` — единственный исходник для итоговой конфигурации. SSL-файлы находятся только на сервере в `certbot/conf`, они не входят в репозиторий.

## Шаг 0. Проверить требования

- Ubuntu VPS (для другой ОС команды установки Docker будут отличаться), публичный IPv4 или домен с DNS-записью A на этот IP.
- SSH-доступ; рекомендуется отдельный ED25519-ключ.
- Порты **22/TCP**, **80/TCP**, **443/TCP** разрешены в сетевом экране VPS-провайдера. SSH-порт может быть другим, тогда укажите его вместо 22. Для HTTP-01 доступ к 80/TCP необходим и при будущих продлениях.
- Рекомендуемый старт для четырёх сервисов: приблизительно 2 vCPU, 4 ГБ RAM и >=30 ГБ диска; реальная потребность зависит от сборок и нагрузки.
- На VPS нет другого сервиса, занимающего 80/443. Если сайт уже работает, **не запускайте первичный скрипт на этом же инстансе**: он временно заменяет конфиг на HTTP.
- Dockerfile frontend должен запускать HTTP-сервер на `0.0.0.0:3000`; NestJS должен слушать `0.0.0.0:4000`.

## Шаг 1. SSH с Windows (пример)

В PowerShell:

```powershell
ssh-keygen -t ed25519 -f "$env:USERPROFILE\.ssh\my_vps" -C "my-vps"
Get-Content "$env:USERPROFILE\.ssh\my_vps.pub"
```

Добавьте **публичный** ключ в панель VPS или `~/.ssh/authorized_keys` с помощью имеющегося доступа. Приватный ключ не отправляйте. Сверьте отпечаток SSH-хоста через доверенный канал.

Подключитесь:

```powershell
ssh -o IdentitiesOnly=yes -i "$env:USERPROFILE\.ssh\my_vps" root@SERVER_IP
```

`root` используется для простоты первоначального развёртывания; для постоянной эксплуатации лучше создать отдельного администратора и ограничить вход по SSH.

## Шаг 2. Установить Docker Engine + Compose на Ubuntu

В SSH-терминале под root:

```bash
apt-get update
apt-get install -y ca-certificates curl
install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
chmod a+r /etc/apt/keyrings/docker.asc
cat > /etc/apt/sources.list.d/docker.sources <<EOF_DOCKER
Types: deb
URIs: https://download.docker.com/linux/ubuntu
Suites: $(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}")
Components: stable
Architectures: $(dpkg --print-architecture)
Signed-By: /etc/apt/keyrings/docker.asc
EOF_DOCKER
apt-get update
apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
systemctl enable --now docker
docker compose version
docker run --rm hello-world
```

Официальная инструкция: https://docs.docker.com/engine/install/ubuntu/ — для других дистрибутивов используйте соответствующую страницу Docker.

## Шаг 3. Передать комплект на VPS

Например, скопируйте распакованную папку `vps-deploy-kit` с Windows (замените путь, ключ и IP):

```powershell
scp -r -o IdentitiesOnly=yes -i "$env:USERPROFILE\.ssh\my_vps" "E:\Projects\vps-deploy-kit" root@SERVER_IP:/opt/
```

На VPS:

```bash
cd /opt/vps-deploy-kit
cp .env.example .env
nano .env
chmod 600 .env
```

Заполните обязательные переменные Git, БД и JWT в `.env`. Пароль БД и JWT_SECRET — разные длинные случайные секреты. Убедитесь, что настройки в `compose.yaml` совпадают с именами переменных, которые ожидает ваш backend. Не коммитьте `.env` в Git.

Если используете собственный существующий Compose, сохраните его логические `backend`, `frontend`, `database`, порты и переменные, а для `nginx` перенесите публикации 80/443 и три volume-монтирования из примера.

## Шаг 4. Первый деплой и получение HTTPS

Выберите **один** идентификатор для сайта: публичный IPv4 **либо** DNS-имя. Для домена заранее создайте A-запись на IP сервера и дождитесь её разрешения. Откройте входящие порты 80/443.

Выполните на VPS:

```bash
cd /opt/vps-deploy-kit
for f in scripts/*.sh; do bash -n "$f"; done
docker compose config --quiet
SITE_HOST='example.com' LE_EMAIL='admin@example.com' bash scripts/first-deploy.sh
```

Для сайта по IP:

```bash
SITE_HOST='203.0.113.10' LE_EMAIL='admin@example.com' bash scripts/first-deploy.sh
```

**203.0.113.10 здесь только пример:** IP замените на реальный публичный адрес. `SITE_HOST` и `LE_EMAIL` нужны только для первого получения сертификата, их не требуется записывать в `.env` backend.

Скрипт:

1. Создаёт каталоги `certbot/` и временный `nginx.conf` из `nginx/http.conf`.
2. Проверяет Compose, скачивает/собирает frontend/backend и запускает 4 контейнера.
3. Проверяет HTTP-01-файл локально. При этом **внешнюю доступность 80/TCP всё равно проверяет Let's Encrypt**.
4. Получает сертификат в контейнере Certbot; для IP добавляет профиль `shortlived`; задаёт сертификату постоянное имя `site` через `--cert-name`.
5. Переключает активный `nginx.conf` на `nginx/https.conf`, проверяет синтаксис Nginx во временном контейнере и пересоздаёт **только Nginx**.

Если Certbot не смог проверить адрес, первый скрипт завершится с ошибкой, а HTTP-конфигурация останется рабочей. Сначала проверьте внешний доступ к порту 80, DNS и `docker compose logs nginx`.

## Шаг 5. Проверить сайт

```bash
docker compose ps
curl -I "https://example.com"
curl -I "http://example.com"
```

Подставьте ваш домен или IP. Первый запрос должен пройти TLS-проверку и вернуть HTTP-ответ сайта (обычно 200); второй — `301` на HTTPS. В браузере проверьте страницу, `/todo`, работу API и сохранение записи в PostgreSQL.

Если локально сайт отвечает, а извне нет — проверьте правила сетевого экрана VPS для 80/443. Если TLS не работает — `docker compose logs --tail=100 nginx`. Сертификат проверяется **без `curl -k`**.

## Шаг 6. Настроить автопродление

```bash
cd /opt/vps-deploy-kit
bash scripts/install-cron.sh
```

Скрипт устанавливает cron-задание на **02:17 и 14:17 по времени VPS**. При каждом запуске Certbot проверяет, требуется ли обновление; после успешного завершения запускается `nginx -s reload`. Для коротких IP-сертификатов частая проверка обязательна.

Проверьте тестовое продление без случайной задержки:

```bash
docker run --rm \
  -v "$PWD/certbot/www:/var/www/certbot" \
  -v "$PWD/certbot/conf:/etc/letsencrypt" \
  -v "$PWD/certbot/lib:/var/lib/letsencrypt" \
  certbot/certbot:latest renew --dry-run --non-interactive --no-random-sleep-on-renew
```

Должно быть `Congratulations, all simulated renewals succeeded`. Также проверьте сам сценарий и cron:

```bash
bash -n scripts/renew.sh
bash scripts/renew.sh
systemctl is-active cron
cat /etc/cron.d/webapp-certbot
cat certbot/renew.log    # появится после первого запуска по cron
```

## Шаг 7. Обычные обновления (НЕ первый деплой)

Если обновили исходники в Git, на VPS:

```bash
cd /opt/vps-deploy-kit
docker compose up -d --build
docker compose ps
docker compose logs --tail=100 backend frontend nginx
```

Nginx иногда продолжает использовать старый IP контейнера backend после его пересоздания. Если это произошло, перечитайте конфигурацию:

```bash
docker compose exec -T nginx nginx -s reload
```

Если меняется `nginx/https.conf`:

```bash
cp nginx/https.conf nginx.conf
docker compose run --rm --no-deps nginx nginx -t
docker compose exec -T nginx nginx -s reload
```

**Нельзя запускать `scripts/first-deploy.sh` как команду обновления.** Он предназначен только для пустого сервера и сначала включает HTTP.

## Шаг 8. Сделать резервную копию PostgreSQL

Создайте SQL-дамп вне тома PostgreSQL:

```bash
cd /opt/vps-deploy-kit
umask 077
docker compose exec -T database sh -c 'exec pg_dump -U "$POSTGRES_USER" "$POSTGRES_DB"' > "backup-$(date +%F).sql"
```

Обязательно сохраните этот файл **вне VPS**: локально или в надёжном хранилище. Один Docker Volume не защищает от потери диска/сервера. Для восстановления в чистую совместимую базу (осторожно, предварительно проверьте схему и права):

```bash
cat backup-YYYY-MM-DD.sql | docker compose exec -T database sh -c 'exec psql -U "$POSTGRES_USER" "$POSTGRES_DB"'
```

## Шаг 9. Полезная диагностика

```bash
docker compose ps
docker compose logs --tail=100 nginx
docker compose logs --tail=100 backend
docker compose logs --tail=100 database
docker compose run --rm --no-deps nginx nginx -t
curl -I http://127.0.0.1
df -h /
docker system df
```

- **Nginx Restarting** → логи, `nginx -t`, проверка наличия сертификата. Никогда не добавляйте 443-конфиг раньше файла сертификата.
- **Certbot fails HTTP-01** → `curl -f http://YOUR_HOST/.well-known/acme-challenge/check`, открытый порт 80, DNS, правильный webroot и тома.
- **502 Bad Gateway** → backend/frontend не слушают ожидаемый порт или не работают; проверка логов и Docker-сети.
- **Postgres connection refused** → внутри Docker нужно использовать `database:5432`, а не localhost. Публикация host-порта для этого не нужна.
- **Недостаточно диска** → `df -h /`, `docker system df`; не удаляйте тома базы командой `docker compose down -v`.
- **После смены VPS поменялся IP** → нужен **новый** IP-сертификат (старый сертификат не соответствует новому IP); если использовали домен, переведите DNS и получите/перенесите соответствующий сертификат.

## Что сохранить в Git

Храните `compose.yaml`, `.env.example`, `nginx/http.conf`, `nginx/https.conf`, `scripts/*.sh`, README. Не храните `.env`, `certbot/`, рабочий `nginx.conf`, private SSH keys и SQL-дампы. `.gitignore` для этого уже включён.

## Источники

- Docker Engine для Ubuntu: https://docs.docker.com/engine/install/ubuntu/
- Docker Compose Git build context: https://docs.docker.com/reference/compose-file/build/
- Docker Compose networking/ports: https://docs.docker.com/compose/how-tos/networking/ и https://docs.docker.com/engine/network/port-publishing/
- Docker Compose `.env`: https://docs.docker.com/compose/how-tos/environment-variables/set-environment-variables/
- Certbot IP и webroot: https://letsencrypt.org/2026/03/11/shorter-certs-certbot/
- Let's Encrypt IP сертификаты: https://letsencrypt.org/2026/01/15/6day-and-ip-general-availability/
- Certbot user guide: https://eff-certbot.readthedocs.io/en/stable/using.html
- Nginx TLS: https://nginx.org/en/docs/http/configuring_https_servers.html
- Nginx syntax/reload: https://nginx.org/en/docs/beginners_guide.html
