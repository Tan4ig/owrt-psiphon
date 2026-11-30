# OWRTPsiphon

**[Русский](#русский) | [English](#english)**

---

## Русский

Лёгкий контроллер и веб-интерфейс LuCI для OpenWrt поверх **[bepass-org/warp-plus](https://github.com/bepass-org/warp-plus)** (`--cfon`), поднимающий локальный `SOCKS5`-прокси (по умолчанию `192.168.1.1:8086`) для интеграции с маршрутизаторами трафика.

> **Важно:** OWRTPsiphon **не занимается маршрутизацией трафика** (не создаёт ipset/nftables-правила, списки доменов или подсетей). Он предоставляет готовый локальный `SOCKS5`-туннель с автопроверкой и подбором рабочего узла. Для маршрутизации трафика рекомендуется использовать **[Zapret-Manager](https://github.com/StressOzz/Zapret-Manager)** (модули **Steer**, **Forkozz** и аналогичные инструменты маршрутизации по спискам/сервисам).

### Возможности

* Запуск и остановка `warp-plus` через `procd` (`SOCKS5` на `192.168.1.1:8086`).
* Выбор страны узла из 31 направления, проверка статуса `SOCKS5`, внешнего IP, страны выхода и задержки (`мс`).
* **«Первый рабочий»** — быстрый подбор первого живого узла и автоматическое переключение на него (включается также сразу при установке и загрузке роутера).
* **«Автоподбор по пингу»** — проверка всех узлов с сохранением результатов и сортировкой по задержке.
* Контроль состояния (**Watchdog**) при загрузке роутера или по расписанию (1, 2, 3, 6 часов) с защитой от зацикливания и backoff при сбоях.
* Проверка и установка обновлений самого OWRTPsiphon и бинарника `warp-plus` прямо из интерфейса LuCI.
* Корректное полное удаление всех файлов, конфигов, cron-задач и кэша.

### Установка

Подключитесь к роутеру по SSH (`ssh root@192.168.1.1`) и выполните одной строкой:

```sh
curl -fsSL [https://raw.githubusercontent.com/Tan4ig/owrt-psiphon/main/install.sh](https://raw.githubusercontent.com/Tan4ig/owrt-psiphon/main/install.sh) -o /tmp/install.sh && sh /tmp/install.sh && rm -f /tmp/install.sh
```

Установка без веб-интерфейса LuCI (только CLI и фоновая служба):

```sh
curl -fsSL [https://raw.githubusercontent.com/Tan4ig/owrt-psiphon/main/install.sh](https://raw.githubusercontent.com/Tan4ig/owrt-psiphon/main/install.sh) -o /tmp/install.sh && sh /tmp/install.sh --no-luci && rm -f /tmp/install.sh
```

После установки служба запускается автоматически и начинает поиск первого рабочего узла. Веб-интерфейс доступен в LuCI в разделе **Services → OWRTPsiphon** (при необходимости обновите страницу с очисткой кэша браузера `Ctrl+F5`).

### Интеграция с маршрутизаторами трафика

1. Убедитесь, что служба запущена и `SOCKS5`-прокси отвечает.
2. Скопируйте строку подключения из интерфейса (по умолчанию `socks5://192.168.1.1:8086#OWRTPsiphon`).
3. Укажите её в **[Zapret-Manager](https://github.com/StressOzz/Zapret-Manager)** (например, в секции **Steer** или **Forkozz**) либо в другом вашем маршрутизаторе трафика, поддерживающем внешний `SOCKS5`-прокси.

### Удаление

Удалить можно кнопкой **«Удалить приложение»** в интерфейсе LuCI либо командой по SSH:

```sh
/usr/libexec/owrt-psiphon/owrt-psiphonctl uninstall
```

### Отказ от ответственности и лицензии

* Проект **OWRTPsiphon** является независимой экспериментальной адаптацией для OpenWrt и **не аффилирован** с Cloudflare, Inc., Psiphon Inc. или авторами `Zapret-Manager`.
* Движок туннелирования предоставляется проектом **[bepass-org/warp-plus](https://github.com/bepass-org/warp-plus)** (распространяется на условиях его лицензии, в том числе MIT).
* Программное обеспечение предоставляется **«как есть» (AS IS)**, без каких-либо явных или подразумеваемых гарантий работоспособности, стабильности, безопасности или доступности в конкретной сети и регионе.
* Автор не несёт ответственности за любой прямой или косвенный ущерб, потерю данных, сбои в работе сети или роутера, а также за то, каким образом пользователь применяет данное ПО в соответствии с применимым законодательством и правилами провайдера/сетевых сервисов. Используйте на свой страх и риск.

---

## English

Lightweight OpenWrt controller and LuCI web interface built on top of **[bepass-org/warp-plus](https://github.com/bepass-org/warp-plus)** (`--cfon`), providing a local `SOCKS5` proxy (default: `192.168.1.1:8086`) for integration with traffic routers.

> **Important:** OWRTPsiphon **does not perform traffic routing** (it does not manage ipset/nftables rules, domain lists, or subnet routing). It simply provides a local `SOCKS5` tunnel with automatic node health checks and failover. For policy-based traffic routing, it is recommended to use **[Zapret-Manager](https://github.com/StressOzz/Zapret-Manager)** (**Steer**, **Forkozz** modules, or similar routing tools).

### Features

* Start and stop `warp-plus` via `procd` (`SOCKS5` bound to `192.168.1.1:8086`).
* Country selection across 31 exit locations with live `SOCKS5` status, exit IP, exit country, and latency (`ms`) verification.
* **First Working Node** — fast discovery of the first responsive node with automatic switching (also triggered automatically right after installation and on router boot).
* **Ping Auto-Scan** — full scan across all 31 countries with persistent results sorted by latency.
* **Watchdog** health monitoring on boot or on schedule (every 1, 2, 3, or 6 hours) with loop protection and failure backoff.
* Built-in GitHub update checks and one-click updates for both OWRTPsiphon and the `warp-plus` binary directly from LuCI.
* Clean, complete uninstallation removing all binaries, configs, cron entries, and cache files.

### Installation

Connect to your router via SSH (`ssh root@192.168.1.1`) and run:

```sh
curl -fsSL [https://raw.githubusercontent.com/Tan4ig/owrt-psiphon/main/install.sh](https://raw.githubusercontent.com/Tan4ig/owrt-psiphon/main/install.sh) -o /tmp/install.sh && sh /tmp/install.sh && rm -f /tmp/install.sh
```

Headless installation without LuCI web UI (CLI and background service only):

```sh
curl -fsSL [https://raw.githubusercontent.com/Tan4ig/owrt-psiphon/main/install.sh](https://raw.githubusercontent.com/Tan4ig/owrt-psiphon/main/install.sh) -o /tmp/install.sh && sh /tmp/install.sh --no-luci && rm -f /tmp/install.sh
```

Upon installation, the service starts automatically and searches for the first working node. The web UI is available in LuCI under **Services → OWRTPsiphon** (hard-refresh with `Ctrl+F5` if cached).

### Traffic Router Integration

1. Verify that the service is running and the `SOCKS5` proxy is active.
2. Copy the connection URI from the UI (default: `socks5://192.168.1.1:8086#OWRTPsiphon`).
3. Paste it into **[Zapret-Manager](https://github.com/StressOzz/Zapret-Manager)** (e.g., **Steer** or **Forkozz** sections) or any other traffic router supporting an upstream `SOCKS5` proxy.

### Uninstallation

Use the **Delete Application** button in the LuCI interface or run via SSH:

```sh
/usr/libexec/owrt-psiphon/owrt-psiphonctl uninstall
```

### Disclaimer & Licenses

* **OWRTPsiphon** is an independent, experimental adaptation for OpenWrt and is **not affiliated** with Cloudflare, Inc., Psiphon Inc., or the authors of `Zapret-Manager`.
* The underlying tunneling engine is provided by **[bepass-org/warp-plus](https://github.com/bepass-org/warp-plus)** under its respective license terms (MIT).
* This software is provided **"AS IS"**, without warranty of any kind, express or implied, including but not limited to merchantability, fitness for a particular purpose, stability, or availability in any specific network or region.
* The author assumes no liability for any direct or indirect damages, data loss, network or router disruptions, or how end users deploy this software under applicable laws and ISP/service terms. Use at your own risk.
