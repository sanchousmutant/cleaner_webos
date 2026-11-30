<div align="center">
  <img src="app/cleaner/largeIcon.png" width="88" alt="Очистка ТВ" />
  <h1>Очистка ТВ (<code>com.sancho.cleaner</code>)</h1>
  <p>
    Web-приложение и фоновый Node.js-демон для очистки памяти и кэшей, закрытия и удаления приложений, остановки фоновых служб и управления автозапуском на телевизорах <strong>LG webOS</strong> с root-доступом через <code>webosbrew</code>.
  </p>
  <p>
    <img src="https://img.shields.io/badge/webOS-1.4%2B-747A7E?style=flat-square" alt="webOS 1.4+" />
    <img src="https://img.shields.io/badge/app-v1.2.0-FD312E?style=flat-square" alt="Версия приложения 1.2.0" />
    <img src="https://img.shields.io/badge/daemon-v1.2.1-A50034?style=flat-square" alt="Версия демона 1.2.1" />
    <img src="https://img.shields.io/badge/Node.js-v0.10.15%2B-4A4946?style=flat-square" alt="Node.js v0.10.15+" />
    <img src="https://img.shields.io/badge/root-webosbrew-262626?style=flat-square" alt="Требуется root (webosbrew)" />
  </p>
  <p>
    <a href="#скриншоты">Скриншоты</a> ·
    <a href="#возможности">Возможности</a> ·
    <a href="#интерфейс-и-управление">Управление</a> ·
    <a href="#структура-проекта">Структура проекта</a> ·
    <a href="#api-локального-демона">API демона</a> ·
    <a href="#сборка-и-установка">Сборка и установка</a>
  </p>
</div>

> [!NOTE]
> Проверено на телевизоре **LG 42LB671V-ZF** (**webOS 1.4.0**, прошивка `05.05.70`). Текущая версия приложения: **1.2.0** (`app/cleaner/appinfo.json`), версия демона: **1.2.1** (`daemon/cleaner-daemon.js`).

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
│   │   ├── largeIcon.png                  # Большая иконка приложения (98×98)
│   │   └── 4940545.png                    # Исходная иконка высокого разрешения (1024×1024)
│   └── testapp/                           # Тестовое приложение проверки связи с демоном (com.sancho.cleanertest)
├── daemon/
│   ├── cleaner-daemon.js                  # Локальный HTTP-демон (127.0.0.1:9988, v1.2.1)
│   ├── start.sh                           # Запуск демона
│   └── stop.sh                            # Остановка демона
├── diagnostics/                           # Скрипт diag.sh и дампы диагностики ТВ
├── dist/
│   └── com.sancho.cleaner_1.2.0_all.ipk   # Собранный IPK-пакет
├── install_app.sh                         # Шаблон команды установки IPK на ТВ
├── launch_app.sh                          # Запуск приложения через luna-send
├── preview_autostart.png                  # Превью главного экрана (палитра LG / webOS, 1280×720)
├── preview.png                            # Превью раскрытого списка (палитра LG / webOS, 1280×720)
├── tv_screenshot.png                      # Снимок экрана ТВ (1280×720)
└── README.md
```

---

## API локального демона

`daemon/cleaner-daemon.js` (версия **1.2.1**) слушает `127.0.0.1:9988` и совместим с Node.js `v0.10.15` на ТВ.

- Лог работы: `/tmp/cleaner-daemon.log` *(исключён из очистки `/tmp`)*
- PID-файл: `/tmp/cleaner-daemon.pid`
- Конфигурация автозапуска: `/var/lib/webosbrew/cleaner/autostart.json`
- Последний отчёт: `/var/lib/webosbrew/cleaner/last-result.json`

| Метод и путь | Описание |
| --- | --- |
| `GET /ping` | Проверка доступности, версии, PID и аптайма демона |
| `GET /scan` | Сканирование памяти, разделов, кэшей, остатков, приложений, служб и автозапуска *(кэш 5 с)* |
| `POST /clean` | Выполнение выбранной очистки (`targets`, `orphans`, `removeApps`, `closeApps`, `services`, `dropCaches`) |
| `POST /autostart` | Сохранение и применение списка отключённых служб и `init.d`-скриптов (`{ "disabled": [...] }`) |
| `GET /last-result` | Последний сохранённый результат очистки |
| `GET /report?msg=...` | Запись отладочных сообщений клиента в лог демона |

---

## Сборка и установка

### Требования
- Телевизор LG webOS с **root-доступом** (через **Homebrew Channel / `webosbrew`**) и включённым SSH.
- На ПК для пересборки пакета — установленный webOS CLI (`ares-package`).

### 1. Сборка IPK на ПК

```sh
ares-package app/cleaner -o dist
```

Готовый пакет сохраняется в `dist/com.sancho.cleaner_1.2.0_all.ipk`.

### 2. Развёртывание демона на ТВ (по SSH)

Скопируйте файлы из `daemon/` на ТВ в `/var/lib/webosbrew/cleaner/` и запустите демон:

```sh
mkdir -p /var/lib/webosbrew/cleaner
chmod +x /var/lib/webosbrew/cleaner/start.sh /var/lib/webosbrew/cleaner/stop.sh
/var/lib/webosbrew/cleaner/start.sh
```

Для автозапуска демона при старте ТВ создайте симлинк в `/var/lib/webosbrew/init.d/` (имя должно быть без расширения `.sh`, чтобы его подхватил `run-parts`):

```sh
ln -sf /var/lib/webosbrew/cleaner/start.sh /var/lib/webosbrew/init.d/70-cleanerdaemon
```

### 3. Установка и запуск приложения на ТВ

Скопируйте `dist/com.sancho.cleaner_1.2.0_all.ipk` в `/media/developer/temp/` на ТВ и установите (по подписке дождитесь `"state":"installed"`):

```sh
luna-send -i luna://com.webos.appInstallService/dev/install \
'{"id":"com.sancho.cleaner","ipkUrl":"/media/developer/temp/com.sancho.cleaner_1.2.0_all.ipk","subscribe":true}'
```

Запуск приложения:

```sh
luna-send -n 1 luna://com.webos.applicationManager/launch '{"id":"com.sancho.cleaner"}'
```
