# Очистка ТВ — клиент для ПК

Один исполняемый файл: локальный веб-интерфейс, SSH-установщик демона, пульт очистки и обновление ассетов с GitHub.

Работает на **Windows**, **macOS** и **Linux**. Внешние зависимости для запуска не нужны.

## Что умеет

- **Подключение к ТВ** — IP/hostname, порт, пользователь, пароль или PEM-ключ (`auto` пробует ключи из `~/.ssh`, затем пароль `alpine`).
- **Установка** — копирование `cleaner-daemon.js`, `start.sh`, `stop.sh` через `cat >` (без SFTP), нормализация LF, `chmod +x`, симлинк `70-cleanerdaemon`, проверка `run-parts`, перезапуск демона, установка `.ipk` через `luna-send` и запуск приложения.
- **Пульт очистки** — `/scan` и `/clean` демона: кэши, `/tmp`, старые `.ipk`, битые автозапуски, осиротевшие папки, закрытие/удаление приложений, остановка служб, сброс кэша ОЗУ.
- **Логи** — `tail` по SSH и ссылка на `http://<IP_ТВ>:9989/`.
- **Ассеты** — встроенные файлы + кэш + синхронизация `daemon/` и `dist/` из GitHub; проверка последнего релиза.
- **Поиск ТВ** — SSDP (`urn:lge-com:service:webos-second-screen:1`, `MediaRenderer:1`, `ssdp:all`) и профиль `ares`/`novacom`.

## Запуск

1. Включите SSH в **Homebrew Channel** на телевизоре (обычно `root` / `alpine`, порт `22`).
2. Скачайте файл для вашей ОС из **GitHub Releases** или соберите сами.
3. Запустите приложение — браузер откроется автоматически.

```text
cleaner-tv-windows-amd64.exe
cleaner-tv-linux-amd64
cleaner-tv-macos-universal.zip / .dmg
```

Флаги:

```text
--port 9990     фиксированный локальный порт (по умолчанию свободный)
--no-open       не открывать браузер автоматически
```

## Безопасность

- Сервер слушает только `127.0.0.1`; запросы с чужим `Host` отклоняются.
- Сессионный токен в HTML и заголовке `X-Setup-Token`; статические файлы отдаются с CSP.
- Интерфейс шлёт heartbeat каждые 3 с. При закрытии вкладки (`pagehide`) приложение завершается примерно через 4 с; если браузер завис, срабатывает watchdog через 15 с. Перезагрузка страницы отменяет закрытие.
- Пароль SSH не сохраняется на диск. Ключи из `~/.ssh` читаются только для подключения.
- TLS не используется: обмен идёт только по loopback и SSH в локальной сети.

## Сборка

Требуется Go **1.22+**.

```sh
cd pc-setup
go build -trimpath -ldflags "-s -w" -o dist/cleaner-tv .
```

Кросс-компиляция:

```sh
GOOS=windows GOARCH=amd64 go build -trimpath -ldflags "-H=windowsgui -s -w" -o dist/cleaner-tv-windows-amd64.exe .
GOOS=linux   GOARCH=amd64 CGO_ENABLED=0 go build -trimpath -ldflags "-s -w" -o dist/cleaner-tv-linux-amd64 .
```

macOS (universal `.app`, `.dmg`, `.zip`, ad-hoc подпись):

```sh
cd pc-setup
bash macos/build.sh
```

CI собирает все платформы и публикует артефакты по тегу `v*` (`.github/workflows/build-clients.yml`).

## Ассеты

Встроены в бинарник из `pc-setup/payload/`.

- При старте используется кэш GitHub-обновления, если он есть:
  - Windows: `%LOCALAPPDATA%\cleaner-webos\payload`
  - macOS: `~/Library/Caches/cleaner-webos/payload`
  - Linux: `~/.cache/cleaner-webos/payload`
- «Синхронизировать с GitHub» читает `daemon/` и `dist/` репозитория `sanchousmutant/cleaner_webos`.
- Для лимитов GitHub API можно задать `GITHUB_TOKEN`.

## Структура

```text
pc-setup/
├── main.go          # запуск сервера, браузер, токен
├── api.go           # HTTP API, токен, watchdog
├── ssh.go           # SSH-аутентификация, cat >, таймауты
├── install.go       # установка демона и .ipk через luna-send
├── status.go        # состояние ТВ
├── remote.go        # scan/clean/logs на ТВ
├── discovery.go     # SSDP и ares-профиль
├── assets.go        # встроенные/кэшированные/обновлённые ассеты
├── go.mod           # зависимости Go (golang.org/x/crypto/ssh)
├── go.sum
├── payload/         # cleaner-daemon.js, start.sh, stop.sh, *.ipk
├── web/             # встроенный интерфейс
└── macos/           # Info.plist, иконка, сборка .app/.dmg
```

## Диагностика

- **Нет SSH-подключения** — проверьте, что ТВ включён, SSH включён в Homebrew Channel, порт 22 доступен; попробуйте пароль `alpine`.
- **`cat: write error` / размер не совпал** — на ТВ закончилось место в `/var`; освободите его и повторите.
- **Демон не отвечает на `/ping`** — посмотрите `/tmp/cleaner-daemon.log` во вкладке «Логи ТВ»; проверьте, что `/var/lib/webosbrew/cleaner/start.sh` исполняемый.
- **Очистка не идёт** — демон принимает `/clean` только с самого ТВ; клиент выполняет запрос через локальный `node`/`curl` по SSH.
