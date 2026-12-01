<div align="center">
  <img src="app/cleaner/largeIcon.png" width="88" alt="Очистка ТВ" />
  <h1>Очистка ТВ (<code>com.sancho.cleaner</code>)</h1>
  <p>
    Web-приложение и фоновый Node.js-демон для очистки памяти и кэшей, закрытия и удаления приложений, остановки фоновых служб и управления автозапуском на телевизорах <strong>LG webOS</strong> с root-доступом через <code>webosbrew</code>.
  </p>
  <p>
    <img src="https://img.shields.io/badge/webOS-1.4%2B-747A7E?style=flat-square" alt="webOS 1.4+" />
    <img src="https://img.shields.io/badge/app-v1.2.0-FD312E?style=flat-square" alt="Версия приложения 1.2.0" />
    <img src="https://img.shields.io/badge/daemon-v1.2.2-A50034?style=flat-square" alt="Версия демона 1.2.2" />
    <img src="https://img.shields.io/badge/Node.js-v0.10.15%2B-4A4946?style=flat-square" alt="Node.js v0.10.15+" />
    <img src="https://img.shields.io/badge/root-webosbrew-262626?style=flat-square" alt="Требуется root (webosbrew)" />
  </p>
  <p>
    <a href="#скриншоты">Скриншоты</a> ·
    <a href="#возможности">Возможности</a> ·
    <a href="#клиенты-для-пк-и-телефона">Клиенты</a> ·
    <a href="#интерфейс-и-управление">Управление</a> ·
    <a href="#структура-проекта">Структура проекта</a> ·
    <a href="#api-локального-демона">API демона</a> ·
    <a href="#сборка-и-установка">Сборка и установка</a>
  </p>
</div>

> [!NOTE]
> Проверено на телевизоре **LG 42LB671V-ZF** (**webOS 1.4.0**, прошивка `05.05.70`). Текущая версия приложения: **1.2.0** (`app/cleaner/appinfo.json`), версия демона: **1.2.2** (`daemon/cleaner-daemon.js`).

---

## Скриншоты

![Главный экран приложения «Очистка ТВ» в фирменной палитре LG / webOS](preview_autostart.png)

![Раскрытый раздел «Кэш и мусор»](preview.png)

---

## Возможности

### Мониторинг системы
Горизонтальная строка карточек в верхней части экрана отображает текущее состояние ТВ:
- **ОЗУ** — процент использования и объём свободной памяти;
- **Хранилище** — процент заполнения `/var` и свободное место на `/var` (система) и `/media` (приложения);
- **Swap** — процент и объём использования файла подкачки.

### Очистка кэша, мусора и ОЗУ
- **Кэш и мусор** *(выбирается автоматически по умолчанию для безопасных целей)*:
  - кэш WebAppManager (`/var/lib/webappmanager2/cache`);
  - кэш рекламы (`/mnt/lg/cmn_data/admanager/cache`);
  - временные файлы и логи (`*.log`, `*.tmp`, `*.dmp` в `/tmp` и `/tmp/var/log`, кроме собственного лога демона);
  - оставшиеся установочные пакеты `*.ipk` (`/media/developer/temp`, `/tmp`);
  - битые симлинки автозапуска в `/var/lib/webosbrew/init.d`;
  - остатки удалённых приложений (`leftover`), неактивные копии (`shadowed`) и скрытые предустановленные приложения (`preinstalled`).
- **Кэш ОЗУ** — сброс кэша ядра командой `sync; echo 3 > /proc/sys/vm/drop_caches`.

### Управление приложениями и службами
- **Удаление приложений** — удаление пользовательских и store-приложений через `luna://com.webos.appInstallService/dev/remove` с очисткой связанных ссылок в `/var/lib/webosbrew/init.d`. Системные пакеты (`com.webos.*`, `com.palm.*`, `com.lge.*`), предустановленные приложения LG, сам `com.sancho.cleaner` и `org.webosbrew.hbchannel` защищены от удаления.
- **Закрытие запущенных приложений** — через `luna://com.webos.applicationManager/dev/closeByAppId` (с fallback на `luna://com.webos.applicationManager/closeByAppId`).
- **Остановка фоновых служб** — остановка системных служб через `/sbin/initctl stop` с fallback на `SIGTERM`/`SIGKILL`.

<details>
<summary>Список поддерживаемых фоновых служб (16 служб)</summary>

| Идентификатор | Название | Уровень риска |
| --- | --- | --- |
| `second-screen-gateway` | Второй экран (LG TV Plus) | `warning` |
| `com.webos.service.dial` | Трансляция DIAL (YouTube Cast) | `safe` |
| `com.webos.service.membership` | Аккаунт LG (Membership) | `safe` |
| `sdx` | Магазин LG (SDX) | `warning` |
| `cbox` | Contents Box (cbox) | `safe` |
| `ajservice` | AllJoyn сервис | `safe` |
| `alljoyn` | AllJoyn демон | `safe` |
| `dmr` | DLNA рендерер | `safe` |
| `upnpd` | DLNA/UPnP сервер | `safe` |
| `pushmanager` | Push-уведомления LG | `safe` |
| `nlp` | Голосовые функции | `safe` |
| `iepg` | Телегид (EPG) | `warning` |
| `rdxd` | Телеметрия LG (rdxd) | `safe` |
| `uploadd` | Отправка логов (uploadd) | `safe` |
| `admanager` | Рекламный сервис (AdManager) | `safe` |
| `btmngr` | Bluetooth (Magic Remote, наушники, геймпад) | `danger` |

</details>

### Управление автозапуском
- **Автозапуск самого демона** — запускается при старте ТВ через `/var/lib/webosbrew/init.d/70-cleanerdaemon` (`run-parts` в `/var/lib/webosbrew/startup.sh`). По замерам на **LG 42LB671V-ZF** (webOS 1.4.0): `startup.sh` запускается через **~2 мин 13 с** после старта ядра, демон выходит на порт `127.0.0.1:9988` за **~9 с** от старта `startup.sh` (**~2 мин 22 с** от включения ТВ), а при ручном перезапуске (`start.sh`) — за **~1.5 с**.
- **Стоковые фоновые службы** — настройка сохраняется в `/var/lib/webosbrew/cleaner/autostart.json`; при загрузке ТВ (если при старте демона `uptime <= 180` с) демон автоматически останавливает отключённые службы через 15, 40, 80 и 125 секунд.
- **Пользовательские скрипты и приложения** в `/var/lib/webosbrew/init.d/` (за исключением самого демона `70-cleanerdaemon`) — отключённые скрипты переносятся в `/var/lib/webosbrew/cleaner/disabled-init.d/` (а симлинки сохраняются в конфиге и восстанавливаются при повторном включении).

> [!WARNING]
> Отключение службы **Bluetooth** (`btmngr`) может отключить пульт **Magic Remote** и Bluetooth-аксессуары.

---

## Клиенты для ПК и телефона

Кроме приложения на ТВ и веб-установщика `tools/setup-web.js` в репозитории есть два полноценных клиента:

| Клиент | Платформы | Что делает | Документация |
| --- | --- | --- | --- |
| **Go-клиент** (`pc-setup/`) | Windows, macOS, Linux | Локальный веб-интерфейс, SSH-установка, пульт очистки, логи, обновление ассетов, SSDP | [`pc-setup/README.md`](pc-setup/README.md) |
| **Flutter-клиент** (`mobile-client/`) | Android 5.0+ | Трёхстраничный мобильный клиент: подключение и установка (под спойлерами, SSDP), пульт очистки (кэши, ОЗУ, фоновые процессы и автозапуск), синхронизация с GitHub и логи (`:9989` / SSH) | [`mobile-client/README.md`](mobile-client/README.md) |

Оба клиента:

- используют SSH `cat >` вместо SCP/SFTP (совместимо со старым Dropbear без SFTP);
- нормализуют переводы строк в `.js`/`.sh`;
- настраивают автозапуск `/var/lib/webosbrew/init.d/70-cleanerdaemon` и проверяют `run-parts --test`;
- устанавливают IPK через `luna-send -i` и запускают `com.sancho.cleaner`;
- обращаются к демону по loopback через SSH-команды (`curl`/`wget`/`node`).

Готовые сборки публикуются в **GitHub Releases** по тегу `v*`:

| Артефакт | Описание |
| --- | --- |
| `cleaner-tv-windows-amd64.exe` | Windows x64 (без консольного окна) |
| `cleaner-tv-linux-amd64` | Linux x64 |
| `cleaner-tv-macos-universal.dmg` / `.zip` | macOS universal (Intel + Apple Silicon) |
| `cleaner-tv-android.apk` | Android APK |

Сборка выполняется workflow `.github/workflows/build-clients.yml` (Go 1.22, Flutter 3.24.5, JDK 17).

---

## Интерфейс и управление

- **Фирменная палитра LG / webOS**: тёмная тема на базе официальных цветов LG (`Black #000000`, `Warm Gray 01–06 #262626`–`#F0ECE4`, `Active Red #FD312E`, `Heritage Red #A50034`) и фирменного серого **webOS** (`#747A7E`).
- **Одноэкранный интерфейс** со сворачиваемыми секциями (аккордеон) и крупными шрифтами, рассчитанный на `1920×1080` с автоадаптацией `w1280` для экранов с шириной `< 1600px` (`1280×720`).
- Вёрстка выполнена без `display: flex`, `gap` и беспрефиксного `transform` для полной совместимости со старым движком **QtWebKit** на webOS 1.4.
- Поддерживается управление как с обычного пульта, так и курсором / кликом (**Magic Remote**).

| Кнопка пульта | Действие |
| --- | --- |
| `↑` / `↓` | Перемещение фокуса и автоматическая прокрутка списка |
| `PgUp` / `PgDn` (`CH+` / `CH-`) | Быстрый переход на 5 пунктов |
| `←` / `→` | Выбор кнопки в диалогах подтверждения |
| `Enter` (`OK`) | Выбор элемента / сворачивание секции / нажатие кнопки |
| `Back` | Закрытие диалога или выход из приложения |

---

## Структура проекта

```text
cleaner_webos/
├── app/
│   ├── cleaner/                           # Основное web-приложение (com.sancho.cleaner)
│   │   ├── appinfo.json                   # Манифест (v1.2.0, uiRevision: 2, bgColor/iconColor: #000000)
│   │   ├── index.html                     # Одностраничный интерфейс приложения
│   │   ├── icon.png                       # Иконка приложения (60×60)
│   │   └── largeIcon.png                  # Большая иконка приложения (98×98)
│   └── testapp/                           # Тестовое приложение проверки связи с демоном (com.sancho.cleanertest)
├── daemon/
│   ├── cleaner-daemon.js                  # HTTP-демон (127.0.0.1:9988 + read-only 0.0.0.0:9989, v1.2.2)
│   ├── start.sh                           # Запуск демона
│   └── stop.sh                            # Остановка демона
├── dist/
│   └── com.sancho.cleaner_1.2.0_all.ipk   # Собранный IPK-пакет
├── tools/
│   └── setup-web.js                       # Универсальный SSH-установщик демона с веб-интерфейсом
├── pc-setup/                              # Go-клиент: локальный веб-пульт, SSH-установщик, сборки для ПК
├── mobile-client/                         # Flutter-клиент для Android
├── .github/workflows/
│   └── build-clients.yml                  # CI: сборка ПК-клиентов, APK и GitHub Release
├── install_app.sh                         # Шаблон команды установки IPK на ТВ
├── launch_app.sh                          # Запуск приложения через luna-send
├── preview_autostart.png                  # Превью главного экрана (палитра LG / webOS, 1280×720)
├── preview.png                            # Превью раскрытого списка (палитра LG / webOS, 1280×720)
├── phone_logs.png                         # Скриншот веб-просмотра логов с телефона (порт 9989)
├── setup_web_screen.png                   # Скриншот мастера установки демона (setup-web.js)
└── README.md
```

---

## API локального демона

`daemon/cleaner-daemon.js` (версия **1.2.2**, совместим с Node.js `v0.10.15` на ТВ) поднимает два HTTP-сервера:
- **`127.0.0.1:9988`** — основной API для приложения на ТВ (мутирующие маршруты `POST /clean`, `POST /autostart`, а также `GET /scan` и `GET /report` дополнительно проверяют локальный адрес `127.0.0.1`).
- **`0.0.0.0:9989`** — безопасный **read-only** веб-интерфейс просмотра логов и последнего отчёта из домашней сети (например, с телефона по адресу `http://<IP_ТВ>:9989/` или `http://<IP_ТВ>:9989/logs`).

- Лог работы: `/tmp/cleaner-daemon.log` *(исключён из очистки `/tmp`)*
- PID-файл: `/tmp/cleaner-daemon.pid`
- Конфигурация автозапуска: `/var/lib/webosbrew/cleaner/autostart.json`
- Последний отчёт: `/var/lib/webosbrew/cleaner/last-result.json`

| Порт | Метод и путь | Описание |
| --- | --- | --- |
| `9988` | `GET /ping` | Проверка доступности, версии, PID и аптайма демона |
| `9988` | `GET /scan` | Сканирование памяти, разделов, кэшей, остатков, приложений, служб и автозапуска *(кэш 5 с, только `127.0.0.1`)* |
| `9988` | `POST /clean` | Выполнение выбранной очистки (`targets`, `orphans`, `removeApps`, `closeApps`, `services`, `dropCaches`, только `127.0.0.1`) |
| `9988` | `POST /autostart` | Сохранение и применение списка отключённых служб и `init.d`-скриптов (`{ "disabled": [...] }`, только `127.0.0.1`) |
| `9988` / `9989` | `GET /last-result` | Последний сохранённый результат очистки |
| `9988` | `GET /report?msg=...` | Запись отладочных сообщений клиента в лог демона *(только `127.0.0.1`)* |
| `9989` (`9988`) | `GET /`, `GET /logs` | Веб-просмотр логов и последнего отчёта в браузере; при `Accept` без `text/html` или `?format=json` отдаёт JSON, с `?raw=1` — чистый текст |
| `9989` (`9988`) | `GET /logs.json`, `GET /logs.txt` | Прямой вывод логов и `last-result` в формате JSON или `text/plain` (`?lines=100\|200\|500\|all`) |

---

## Сборка и установка

> [!IMPORTANT]
> Установка `.ipk` пакета устанавливает **только графическое web-приложение**. Фоновый демон `cleaner-daemon.js` (работающий с `root`-правами) нужно скопировать на ТВ и добавить в автозапуск **отдельно по SSH** — без него приложение покажет ошибку связи со службой.

### Требования
- Телевизор LG webOS с **root-доступом** через **Homebrew Channel (`webosbrew`)** и включённым **SSH** (включается в настройках Homebrew Channel на ТВ).
- Клиент `ssh` и `scp` на ПК (в Windows 10/11 встроен OpenSSH).
- На ПК для пересборки `.ipk` из исходников — webOS CLI (`ares-package`; если устанавливаете готовый пакет из `dist/` или из GitHub Releases, `ares-package` не нужен).

### 1. Сборка IPK на ПК *(если собираете из исходников)*

```sh
ares-package app/cleaner -o dist
```

Готовый пакет сохраняется в `dist/com.sancho.cleaner_1.2.0_all.ipk`.

### 2. Установка и запуск демона на ТВ (по SSH)

#### Вариант А. Универсальный скрипт с веб-интерфейсом *(рекомендуется)*

Подходит для **Windows, macOS и Linux**, не требует сторонних npm-пакетов (использует только встроенные модули Node.js и системный `ssh`):

```sh
node tools/setup-web.js
```

Скрипт поднимет локальный веб-интерфейс (по умолчанию `http://127.0.0.1:9990/`, откроется в браузере автоматически), подхватит настроенное устройство из `ares` / ключи из `~/.ssh/` и позволит в один клик:
- проверить подключение и текущее состояние ТВ (модель, `webosbrew`, демон, автозапуск, приложение);
- скопировать `cleaner-daemon.js`, `start.sh` и `stop.sh` в `/var/lib/webosbrew/cleaner/` (с нормализацией переводов строк `LF` и `chmod +x`);
- создать симлинк автозапуска `/var/lib/webosbrew/init.d/70-cleanerdaemon` и проверить `run-parts --test`;
- запустить / перезапустить демон, проверить `/ping` на портах `9988`/`9989` и при желании сразу установить `.ipk` из `dist/`.

![Мастер установки демона](setup_web_screen.png)

#### Вариант Б. Вручную по SSH

##### Шаг 1. Создайте каталог на ТВ
Подключитесь к ТВ по SSH или создайте папку одной командой с ПК:

```sh
ssh root@<IP_ТВ> "mkdir -p /var/lib/webosbrew/cleaner"
```

##### Шаг 2. Скопируйте файлы демона на ТВ
Выполните из корня репозитория (или из папки, куда скачали файлы из `daemon/`):

```sh
scp -O daemon/cleaner-daemon.js daemon/start.sh daemon/stop.sh root@<IP_ТВ>:/var/lib/webosbrew/cleaner/
```

> [!NOTE]
> Флаг `-O` включает классический протокол SCP — на старом webOS (Dropbear без SFTP-подсистемы) современный `scp` без `-O` обычно завершается ошибкой `subsystem request failed`.

##### Шаг 3. Выдайте права и запустите демон
Зайдите на ТВ (`ssh root@<IP_ТВ>`) и выполните:

```sh
sed -i 's/\r$//' /var/lib/webosbrew/cleaner/start.sh /var/lib/webosbrew/cleaner/stop.sh
chmod +x /var/lib/webosbrew/cleaner/start.sh /var/lib/webosbrew/cleaner/stop.sh
/var/lib/webosbrew/cleaner/start.sh
```

*(Команда `sed -i 's/\r$//'` убирает переводы строк Windows `CRLF`, если файлы скачивались на Windows с `autocrlf`.)*

Проверьте, что демон запустился и отвечает:

```sh
curl -s http://127.0.0.1:9988/ping
```

Ожидаемый ответ: `{"ok":true,"version":"1.2.2","pid":...,"uptimeSec":...}`.

##### Шаг 4. Добавьте демон в автозапуск ТВ
Создайте симлинк в `/var/lib/webosbrew/init.d/` (имя **обязательно без точки и расширения `.sh`**, иначе BusyBox `run-parts` его проигнорирует):

```sh
mkdir -p /var/lib/webosbrew/init.d
ln -sf /var/lib/webosbrew/cleaner/start.sh /var/lib/webosbrew/init.d/70-cleanerdaemon
run-parts --test /var/lib/webosbrew/init.d
```

Если `run-parts --test` вывел `/var/lib/webosbrew/init.d/70-cleanerdaemon`, демон будет автоматически запускаться при каждом включении ТВ через `/var/lib/webosbrew/startup.sh`.

> [!TIP]
> - **Обновление демона**: скопируйте новый `cleaner-daemon.js` через `scp -O` в `/var/lib/webosbrew/cleaner/` и выполните `/var/lib/webosbrew/cleaner/stop.sh && /var/lib/webosbrew/cleaner/start.sh`.
> - **Другие пользовательские демоны / скрипты**: любые свои скрипты автозапуска можно аналогично размещать в `/var/lib/webosbrew/init.d/` (исполняемый файл без `.` в имени, например `80-mydaemon`); впоследствии ими можно управлять (включать/отключать) прямо из секции **«Автозапуск»** приложения, кроме защищённого `70-cleanerdaemon`.

### 3. Установка и запуск приложения на ТВ

Скопируйте `dist/com.sancho.cleaner_1.2.0_all.ipk` с ПК в `/media/developer/temp/` на ТВ:

```sh
scp -O dist/com.sancho.cleaner_1.2.0_all.ipk root@<IP_ТВ>:/media/developer/temp/
```

Затем на ТВ установите пакет (по подписке дождитесь `"state":"installed"`, после чего нажмите `Ctrl+C`):

```sh
luna-send -i luna://com.webos.appInstallService/dev/install \
'{"id":"com.sancho.cleaner","ipkUrl":"/media/developer/temp/com.sancho.cleaner_1.2.0_all.ipk","subscribe":true}'
```

*(Если на ПК используется старый `ares-install` поверх Node.js v22+, он может падать с ошибкой `isDate is not a function` — установка через `scp -O` + `luna-send` работает независимо от версии Node на ПК.)*

Запуск приложения:

```sh
luna-send -n 1 luna://com.webos.applicationManager/launch '{"id":"com.sancho.cleaner"}'
```

### 4. Просмотр логов с телефона и по SSH

В браузере телефона или ПК (в одной Wi-Fi сети с ТВ) откройте read-only страницу логов и последнего отчёта:

```text
http://<IP_ТВ>:9989/
http://<IP_ТВ>:9989/logs
```

Доступны также параметры `?lines=200` (`100` / `200` / `500` / `all`), `?format=json` и `?raw=1`. Операции очистки и изменения автозапуска (`POST /clean`, `POST /autostart`) на порту `9989` заблокированы и доступны только локально на ТВ (`127.0.0.1:9988`).

<p align="center">
  <img src="phone_logs.png" width="360" alt="Просмотр логов и последнего отчёта в браузере телефона (порт 9989)" />
</p>

Для расширенной отладки можно также подключиться по SSH (`ssh root@<IP_ТВ>`, например через Termius на смартфоне):

```sh
tail -n 100 /tmp/cleaner-daemon.log
tail -f /tmp/cleaner-daemon.log
```

Проверка доступности демона и последнего сохранённого результата прямо на ТВ:

```sh
curl -s http://127.0.0.1:9988/ping
cat /var/lib/webosbrew/cleaner/last-result.json
```
