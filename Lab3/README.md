# Лабораторная работа №3

# Отчет по выполнению лабораторной работы: Управление пакетами, системными сервисами и настройка сети

**Среда выполнения:** Debian 13 (trixie, ядро `6.12.117+deb13-amd64`), виртуальная машина `debian13-uni` в GNOME Boxes, учётная запись `tip` (член группы `sudo`)

## Цель работы

Освоить управление пакетами в Debian с помощью APT, работу с системными сервисами через `systemctl` и планировщик `cron`, настройку статического IP-адреса через `/etc/network/interfaces` и диагностику сети утилитами `ifconfig`, `ip`, `ping`, `traceroute`, `netstat`, `ss`.

## Состав каталога

| Файл | Назначение |
|---|---|
| `README.md` | Отчёт по лабораторной работе |
| `scripts/install_packages.sh` | Скрипт установки пакетов `vim`, `curl`, `net-tools`, `apache2` (задание 1) |
| `img/01-apt-sources.png` | Скриншот `/etc/apt/sources.list` и обновления списков пакетов |
| `img/02-packages.png` | Скриншот установленных пакетов и работы скрипта установки |
| `img/03-systemctl.png` | Скриншот управления автозапуском Apache через `systemctl` |
| `img/04-cron.png` | Скриншот задания `cron` для ежедневного перезапуска Apache |
| `img/05-network-interfaces.png` | Скриншот `/etc/network/interfaces` и проверки статического IP |
| `img/06-ifconfig.png` | Скриншот проверки сети командами `ifconfig` и `ip` |
| `img/07-diagnostics.png` | Скриншот диагностики: `traceroute`, `ss`, `netstat` |

---

## 1. Управление пакетами

### 1.1. Настройка `/etc/apt/sources.list`

Исходный файл содержал только основной репозиторий `deb.debian.org` для ветки `trixie` (без `contrib`, `non-free`, обновлений и репозитория безопасности). Файл переписан: добавлены официальные репозитории Debian 13 (основной, обновления, безопасность, backports и исходники) и российское зеркало `ftp.ru.debian.org`. Старый файл сохранён как `/etc/apt/sources.list.bak`.

```bash
sudo cp /etc/apt/sources.list /etc/apt/sources.list.bak
sudo nano /etc/apt/sources.list
sudo apt-get update
```

Содержимое `/etc/apt/sources.list`:

```text
# Официальные репозитории Debian 13 (trixie)
deb http://deb.debian.org/debian/ trixie main contrib non-free non-free-firmware
deb-src http://deb.debian.org/debian/ trixie main contrib non-free non-free-firmware
deb http://deb.debian.org/debian/ trixie-updates main contrib non-free non-free-firmware
deb http://security.debian.org/debian-security/ trixie-security main contrib non-free non-free-firmware
deb http://deb.debian.org/debian/ trixie-backports main contrib non-free non-free-firmware

# Зеркало (Россия)
deb http://ftp.ru.debian.org/debian/ trixie main contrib non-free non-free-firmware
deb http://ftp.ru.debian.org/debian/ trixie-updates main contrib non-free non-free-firmware
deb http://ftp.ru.debian.org/debian-security/ trixie-security main contrib non-free non-free-firmware
```

Формат строки: `deb` — бинарные пакеты (`deb-src` — исходные коды), адрес репозитория, ветка (`trixie`, `trixie-updates`, `trixie-security`, `trixie-backports`), компоненты (`main` — свободное ПО, `contrib` — свободное, зависящее от несвободного, `non-free` — несвободное, `non-free-firmware` — прошивки). Ветка `trixie-backports` подключается, но пакеты из неё ставятся только явным указанием `-t trixie-backports`.

Обновление индексов прошло успешно — `apt-get update` скачал 36,1 МБ за 16 с:

```text
Получено 36,1 MB за 16с (2 186 kB/s)
Чтение списков пакетов…
```

![Репозитории APT](img/01-apt-sources.png)

### 1.2. Установка пакетов

Пакеты установлены командой `apt-get install`:

```bash
sudo apt-get install -y vim curl net-tools apache2
sudo apt-get install -y traceroute
```

Пакет `traceroute` добавлен дополнительно — он нужен для задания 4 (`traceroute` не входит в стандартную поставку Debian).

Проверка установленных версий:

```bash
dpkg -l vim curl net-tools apache2 | grep '^ii' | awk '{print $1, $2, $3}'
```

```text
ii apache2 2.4.72-1~deb13u1
ii curl 8.14.1-2+deb13u7
ii net-tools 2.10-1.3
ii vim 2:9.1.1230-2+deb13u2
```

`dpkg -l` выводит таблицу пакетов, `grep '^ii'` оставляет только полностью установленные (`ii` — установлен и настроен), `awk` печатает статус, имя и версию. После установки `net-tools` в системе появились `ifconfig` (`/usr/sbin/ifconfig`), `netstat` и `route`; `apache2` сразу запустился и включён в автозагрузку установщиком пакета.

### 1.3. Скрипт установки пакетов

Файл `scripts/install_packages.sh`:

```bash
#!/usr/bin/env bash
# install_packages.sh — установка базового набора пакетов для лабораторной работы №3
# Запуск: sudo ./install_packages.sh

set -euo pipefail

PACKAGES=(vim curl net-tools apache2)

if [[ $EUID -ne 0 ]]; then
    echo "Запустите скрипт от имени root: sudo $0" >&2
    exit 1
fi

echo "[*] Обновление списков пакетов..."
apt-get update

echo "[*] Установка пакетов: ${PACKAGES[*]}"
apt-get install -y "${PACKAGES[@]}"

echo "[*] Проверка установки:"
for pkg in "${PACKAGES[@]}"; do
    if dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null | grep -q "install ok installed"; then
        echo "  [ok] $pkg $(dpkg-query -W -f='${Version}' "$pkg")"
    else
        echo "  [FAIL] $pkg не установлен" >&2
        exit 1
    fi
done

echo "Готово."
```

Как работает скрипт:

1. `set -euo pipefail` — остановка при ошибке, запрет неинициализированных переменных, проброс кода ошибки из конвейеров.
2. Проверяет, что запущен от root (`$EUID -eq 0`), иначе выводит сообщение в stderr и завершается с кодом 1.
3. Имена пакетов хранятся в массиве `PACKAGES`; `apt-get update` обновляет списки, `apt-get install -y "${PACKAGES[@]}"` устанавливает все пакеты одной командой без подтверждения.
4. Цикл проверяет каждый пакет через `dpkg-query -W -f='${Status}'`: если статус `install ok installed` — печатает `[ok] имя версия`, иначе `[FAIL]` и завершается с ошибкой.

Запуск и вывод:

```bash
chmod +x scripts/install_packages.sh
sudo ~/install_packages.sh 2>&1 | tail -8
```

```text
Уже установлен пакет apache2 самой новой версии (2.4.72-1~deb13u1).
Обновлено 0 пакетов, установлено 0 новых пакетов, для удаления отмечено 0 пакетов, и 109 пакетов не обновлено.
[*] Проверка установки:
  [ok] vim 2:9.1.1230-2+deb13u2
  [ok] curl 8.14.1-2+deb13u7
  [ok] net-tools 2.10-1.3
  [ok] apache2 2.4.72-1~deb13u1
Готово.
```

![Установленные пакеты и скрипт](img/02-packages.png)

---

## 2. Работа с системными сервисами

### 2.1. Автозапуск Apache и SSH

Пакет `apache2` при установке создал юнит `apache2.service` и симлинк в `multi-user.target.wants`, поэтому автозапуск уже включён. Для SSH служба установлена ещё в лабораторной работе №1 (`openssh-server`) и тоже в автозагрузке. Проверка:

```bash
systemctl is-enabled apache2 ssh
systemctl is-active apache2 ssh
```

```text
enabled
enabled
active
active
```

Явное включение автозапуска (идемпотентно) и просмотр состояния:

```bash
sudo systemctl enable apache2
sudo systemctl enable ssh
systemctl status apache2 --no-pager
```

```text
● apache2.service - The Apache HTTP Server
     Loaded: loaded (/usr/lib/systemd/system/apache2.service; enabled; preset: enabled)
     Active: active (running) since Wed 2026-12-23 23:58:01 +07; ...
     Docs: https://httpd.apache.org/docs/2.4/
```

Работа веб-сервера проверена запросом к локальному сайту — код ответа 200:

```bash
curl -sS -o /dev/null -w '%{http_code}\n' http://localhost/
```

```text
200
```

### 2.2. Управление службами через `systemctl`

| Команда | Что делает |
|---|---|
| `systemctl start apache2` | запустить службу сейчас |
| `systemctl stop apache2` | остановить службу |
| `systemctl restart apache2` | перезапустить |
| `systemctl reload apache2` | перечитать конфигурацию без полного перезапуска |
| `systemctl enable apache2` | включить автозапуск при загрузке (создаёт симлинк в `multi-user.target.wants`) |
| `systemctl disable apache2` | отключить автозапуск (служба при этом продолжает работать) |
| `systemctl enable --now apache2` | включить автозапуск и сразу запустить |
| `systemctl is-enabled apache2` | проверить, включён ли автозапуск (`enabled` / `disabled`) |
| `systemctl is-active apache2` | проверить, запущена ли служба (`active` / `inactive` / `failed`) |
| `systemctl status apache2` | подробный статус: загруженность юнита, состояние, PID, последние строки журнала |

Демонстрация отключения и повторного включения автозапуска:

```bash
sudo systemctl disable apache2
systemctl is-enabled apache2
sudo systemctl enable --now apache2
systemctl is-enabled apache2; systemctl is-active apache2
```

```text
Executing: /usr/lib/systemd/systemd-sysv-install disable apache2
Removed '/etc/systemd/system/multi-user.target.wants/apache2.service'.
disabled
Executing: /usr/lib/systemd/systemd-sysv-install enable apache2
Created symlink '/etc/systemd/system/multi-user.target.wants/apache2.service' → /usr/lib/systemd/system/apache2.service'.
enabled
active
```

`disable` убрал симлинк из `multi-user.target.wants` — автозапуск отключён, но сама служба продолжила работать (`stop` не вызывался). `enable --now` вернул симлинк и запустил службу.

![Управление службами systemctl](img/03-systemctl.png)

### 2.3. Ежедневный перезапуск Apache через `cron`

Создан системный файл задания `/etc/cron.d/apache-restart` (владелец `root:root`, права `644` — cron игнорирует файлы в `/etc/cron.d`, доступные на запись группе или другим):

```bash
sudo nano /etc/cron.d/apache-restart
sudo chmod 644 /etc/cron.d/apache-restart
```

Содержимое:

```text
# Ежедневный перезапуск Apache в 03:00
# m  h  dom mon dow  user  command
SHELL=/bin/sh
PATH=/usr/local/sbin:/usr/local/bin:/sbin:/bin:/usr/sbin:/usr/bin
0 3 * * * root /bin/sh -c 'date >> /var/log/apache2-restart.log; systemctl restart apache2 >> /var/log/apache2-restart.log 2>&1'
```

Разбор строки задания: пять полей времени `0 3 * * *` — минута 0, час 3, каждый день, каждый месяц, любой день недели, то есть ежедневно в 03:00. В файлах `/etc/cron.d` после времени указывается пользователь (`root`), от имени которого выполняется команда. Команда сначала дописывает в `/var/log/apache2-restart.log` отметку даты (`date`), затем перезапускает `apache2`, перенаправляя вывод в тот же журнал. Служба `cron` активна (`systemctl is-active cron` → `active`).

Проверка, что задание не только записано, но и выполняется: cron перечитывает `/etc/cron.d` при изменении файла, о чём пишет в журнал:

```bash
sudo journalctl -u cron --no-pager -n 30 | grep -E 'apache-restart|CMD' | tail -3
```

```text
дек 23 23:54:01 debian13-uni cron[801]: (*system*apache-restart) RELOAD (/etc/cron.d/apache-restart)
дек 24 00:00:01 debian13-uni cron[801]: (*system*apache-restart) RELOAD (/etc/cron.d/apache-restart)
```

Дополнительно выполнение задания с перезапуском было проверено временным файлом `/etc/cron.d/apache-restart-test` с расписанием `* * * * *`, который сработал в ближайшую минуту:

```text
CRON-RESTART-OK 23:58:01
$ systemctl is-active apache2
active
```

После проверки временный файл удалён, в системе осталось только ежедневное задание. Альтернативный способ — личный crontab администратора (`sudo crontab -e`) со строкой `0 3 * * * systemctl restart apache2`; в системных файлах `/etc/cron.d` он не используется, потому что там формат требует поля пользователя.

![Задание cron для Apache](img/04-cron.png)

---

## 3. Конфигурация сети

### 3.1. Статический IP-адрес и `/etc/network/interfaces`

В Debian 13 сетью управляет NetworkManager (профиль «Профиль 1» с DHCP на `enp1s0`), а классический файл `/etc/network/interfaces` обрабатывается службой `networking` (`ifupdown`). В исходном файле был только `lo`, причём первая строка начиналась с пробела — из-за этого `networking.service` завершалась с ошибкой `misplaced option` при каждой загрузке. Файл исправлен и в него добавлен статический адрес для `enp1s0`.

```bash
sudo nano /etc/network/interfaces
```

Содержимое `/etc/network/interfaces`:

```text
# This file describes the network interfaces available on your system
# and how to activate them. For more information, see interfaces(5).

source /etc/network/interfaces.d/*

# The loopback network interface
auto lo
iface lo inet loopback

# Основной сетевой интерфейс: статический IP-адрес
auto enp1s0
iface enp1s0 inet static
    address 10.0.2.50
    netmask 255.255.255.0
    gateway 10.0.2.2
    dns-nameservers 10.0.2.3 8.8.8.8
```

Значение параметров:

- `auto enp1s0` — интерфейс поднимается автоматически при запуске `ifup -a` (загрузка системы и `systemctl restart networking`);
- `iface enp1s0 inet static` — адресация IPv4, статическая (вместо `dhcp`);
- `address 10.0.2.50` — статический адрес; `netmask 255.255.255.0` — маска /24 (сеть 10.0.2.0/24);
- `gateway 10.0.2.2` — шлюз по умолчанию (в сети QEMU user-mode это адрес 10.0.2.2);
- `dns-nameservers 10.0.2.3 8.8.8.8` — DNS-серверы; для их применения из `interfaces` установлен пакет `resolvconf` (`/etc/resolv.conf` становится ссылкой на `/run/resolvconf/resolv.conf`, куда ifupdown записывает `dns-nameservers`).

Чтобы NetworkManager не перехватывал `enp1s0` и не сбрасывал адрес на DHCP, интерфейс выведен из-под его управления файлом `/etc/NetworkManager/conf.d/99-unmanaged-enp1s0.conf`:

```text
[keyfile]
unmanaged-devices=interface-name:enp1s0
```

Применение:

```bash
sudo systemctl reload NetworkManager
sudo ifdown enp1s0 && sudo ifup enp1s0
sudo systemctl restart networking
systemctl is-active networking
```

```text
active
```

Служба `networking.service` после исправления файла больше не падает: `Active: active (exited)`, `ExecStart=/usr/sbin/ifup -a --read-environment (code=exited, status=0/SUCCESS)`.

### 3.2. Проверка конфигурации: `ip`, `ifconfig`, `ping`

```bash
ip -br a
```

```text
lo               UNKNOWN        127.0.0.1/8 ::1/128
enp1s0           UP             10.0.2.50/24 fec0::5054:ff:feea:8ee3/64 fe80::5054:ff:feea:8ee3/64
```

Адрес `10.0.2.50/24` применён к интерфейсу (вместо прежнего динамического `10.0.2.15/24` от DHCP). Маршруты:

```bash
ip route
```

```text
default via 10.0.2.2 dev enp1s0 onlink
10.0.2.0/24 dev enp1s0 proto kernel scope link src 10.0.2.50
```

DNS:

```text
nameserver 10.0.2.3
nameserver 8.8.8.8
```

Проверка связи:

```bash
ping -c 2 10.0.2.2
ping -c 2 8.8.8.8
```

```text
2 packets transmitted, 2 received, 0% packet loss, time 1020ms
rtt min/avg/max/mdev = 0.083/0.166/0.249/0.083 ms

2 packets transmitted, 2 received, 0% packet loss, time 1001ms
rtt min/avg/max/mdev = 267.146/269.353/271.561/2.207 ms
```

Шлюз отвечает, внешний адрес 8.8.8.8 доступен (0% потерь), имя `deb.debian.org` разрешается — сеть работает.

![Конфигурация сети](img/05-network-interfaces.png)

Сравнение `ifconfig` и `ip` для того же интерфейса:

```bash
ifconfig enp1s0
```

```text
enp1s0: flags=4163<UP,BROADCAST,RUNNING,MULTICAST>  mtu 1500
        inet 10.0.2.50  netmask 255.255.255.0  broadcast 10.0.2.255
        inet6 fec0::5054:ff:feea:8ee3  prefixlen 64  scopeid 0x40<site>
        inet6 fe80::5054:ff:feea:8ee3  prefixlen 64  scopeid 0x20<link>
        ether 52:54:00:ea:8e:e3  txqueuelen 1000  (Ethernet)
        RX packets 37489  bytes 50879340 (48.5 MiB)
        RX errors 0  dropped 0  overruns 0  frame 0
        TX packets 6147  bytes 706387 (689.8 KiB)
        TX errors 0  dropped 0 overruns 0  carrier 0  collisions 0
```

| | `ifconfig` (пакет `net-tools`) | `ip` (пакет `iproute2`) |
|---|---|---|
| Статус | устаревшая утилита, в Debian по умолчанию не устанавливается | современный штатный инструмент |
| Вывод | подробно: флаги, MTU, адреса, MAC, счётчики RX/TX, ошибки | кратко (`-br`) или подробно (`ip a`), адреса в CIDR |
| Маска | `netmask 255.255.255.0` | `10.0.2.50/24` |
| Что не показывает | маршруты (нужен отдельный `route -n`) | маршруты по умолчанию не входит в `ip a`, но есть `ip r` |

Флаги `ifconfig`: `UP` — интерфейс поднят, `RUNNING` — есть линк, `BROADCAST` и `MULTICAST` — поддерживаются широковещание и групповая рассылка. Счётчики ошибок (`errors`, `dropped`, `overruns`, `carrier`, `collisions`) равны нулю. MAC-адрес `52:54:00:ea:8e:e3` (префикс QEMU/KVM) вместе с `10.0.2.0/24` и шлюзом `10.0.2.2` подтверждают, что машина виртуальная.

![Проверка ifconfig и ip](img/06-ifconfig.png)

---

## 4. Диагностика сетевых проблем

### 4.1. `traceroute` — маршрут до узла

```bash
traceroute -n -w 2 -q 1 8.8.8.8
```

```text
traceroute to 8.8.8.8 (8.8.8.8), 30 hops max, 60 byte packets
 1  10.0.2.2  0.190 ms
 2  172.20.10.1  7.981 ms
 3  *
 4  *
 5  *
 6  172.31.0.0  145.788 ms
```

Назначение: показывает, через какие маршрутизаторы (hop) проходят пакеты до цели, и время ответа каждого. Ключи: `-n` — не resolve-ить имена (быстрее), `-w 2` — ждать ответ 2 с, `-q 1` — один запрос на hop. Первый hop `10.0.2.2` — шлюз виртуальной сети QEMU, второй `172.20.10.1` — точка доступа хоста. Звёздочки `*` на hops 3–5 означают, что промежуточный узел не ответил (фильтрация ICMP или таймаут), — это не обязательно обрыв; по traceroute видно, на каком участке пути теряются ответы. Полный путь до 8.8.8.8 за отведённое время не прослежен: часть узлов не отвечает на ICMP.

Применение: `traceroute ya.ru`, `traceroute -I` (ICMP вместо UDP), `traceroute -T` (TCP); аналоги — `mtr`, `tracepath`.

### 4.2. `netstat` — соединения и таблицы (устаревшая, пакет `net-tools`)

```bash
sudo netstat -tulpn
```

```text
tcp        0      0 127.0.0.1:631           0.0.0.0:*               LISTEN      9104/cupsd
tcp        0      0 0.0.0.0:22              0.0.0.0:*               LISTEN      957/sshd: /usr/sbin
tcp        0      0 127.0.0.1:9843          0.0.0.0:*               LISTEN      890/spice-webdavd
tcp6       0      0 :::80                   :::*                    LISTEN      8506/apache2
tcp6       0      0 :::22                   :::*                    LISTEN      957/sshd: /usr/sbin
tcp6       0      0 ::1:631                 :::*                    LISTEN      9104/cupsd
```

```bash
sudo netstat -rn
```

```text
Kernel IP routing table
Destination     Gateway         Genmask         Flags   MSS Window  irtt Iface
0.0.0.0         10.0.2.2        0.0.0.0         UG        0 0          0 enp1s0
10.0.2.0        0.0.0.0         255.255.255.0   U         0 0          0 enp1s0
```

Ключи: `-t` — TCP, `-u` — UDP, `-l` — только слушающие сокеты, `-p` — показать процесс и PID (нужен root), `-n` — числовые адреса и порты без DNS-имён, `-r` — таблица маршрутизации, `-i` — статистика интерфейсов. Вывод: локально слушают CUPS (631), `spice-webdavd` (9843), SSH (22) и Apache (80) — последний на всех адресах через IPv6. Маршрут по умолчанию — через `10.0.2.2` (флаг `UG`: up, gateway), локальная сеть `10.0.2.0/24` — напрямую (флаг `U`).

### 4.3. `ss` — современная замена `netstat` (пакет `iproute2`)

```bash
sudo ss -tulpn
```

```text
Netid State  Recv-Q Send-Q Local Address:Port  Peer Address:Port Process
udp   UNCONN 0      0      0.0.0.0:5353       0.0.0.0:*         users:(("avahi-daemon",pid=791,fd=12))
udp   UNCONN 0      0         [::]:5353          [::]:*         users:(("avahi-daemon",pid=791,fd=13))
tcp   LISTEN 0      4096   127.0.0.1:631      0.0.0.0:*         users:(("cupsd",pid=9104,fd=7))
tcp   LISTEN 0      128      0.0.0.0:22       0.0.0.0:*         users:(("sshd",pid=957,fd=6))
tcp   LISTEN 0      10     127.0.0.1:9843     0.0.0.0:*         users:(("spice-webdavd",pid=890,fd=5))
tcp   LISTEN 0      511          *:80             *:*           users:(("apache2",pid=9106,fd=4),("apache2",pid=9105,fd=4),("apache2",pid=8506,fd=4))
tcp   LISTEN 0      128         [::]:22          [::]:*         users:(("sshd",pid=957,fd=7))
tcp   LISTEN 0      4096         [::1]:631        [::]:*         users:(("cupsd",pid=9104,fd=6))
```

Ключи те же, что у `netstat`: `-t` — TCP, `-u` — UDP, `-l` — слушающие, `-p` — процессы, `-n` — без имён. Дополнительно: `ss -s` — сводка по типам сокетов, `ss -tan state established` — только установленные соединения, `ss -tp` — соединения с процессами, `ss -i` — детали TCP (RTT, ретрансмиссии).

| | `netstat` | `ss` |
|---|---|---|
| Пакет | `net-tools` (устаревший) | `iproute2` (установлен по умолчанию) |
| Скорость на большом числе соединений | медленно (читает `/proc/net/*` целиком) | быстро (netlink к ядру) |
| Вывод | колонка Local Address, Process | Local Address:Port, Process с PID и fd |
| Совместимость ключей | `-tulpn`, `-r`, `-i` | те же `-tulpn`, маршруты — `ip route`, интерфейсы — `ip -s link` |

### 4.4. Как использовать для диагностики

1. `ping` — есть ли связь с шлюзом (`ping 10.0.2.2`) и внешним адресом (`ping 8.8.8.8`); если шлюз отвечает, а внешний адрес нет — проблема за пределами машины (NAT, провайдер).
2. `ip a` / `ifconfig`, `ip r` / `netstat -rn`, `cat /etc/resolv.conf` — правильные ли адрес, маска, шлюз, DNS.
3. `traceroute` — на каком hop-е обрывается путь.
4. `ss -tulpn` или `netstat -tulpn` — слушает ли нужный сервис порт и какой процесс его занимает (например, `:80` — `apache2`, `:22` — `sshd`); конфликт портов виден сразу по двум процессам на одном порту.
5. `journalctl -u <сервис>`, `systemctl status <сервис>` — ошибки самого сервиса.

![Диагностика сети](img/07-diagnostics.png)

---

## Итоговое состояние системы

```text
$ systemctl is-enabled apache2 ssh cron networking
enabled
enabled
enabled
enabled

$ systemctl is-active apache2 ssh cron networking
active
active
active
active

$ dpkg-query -W -f='${Package} ${Version}\n' apache2 vim curl net-tools traceroute cron ifupdown
apache2 2.4.72-1~deb13u1
vim 2:9.1.1230-2+deb13u2
curl 8.14.1-2+deb13u7
net-tools 2.10-1.3
traceroute 1:2.1.6-1
cron 3.0pl1-197
ifupdown 0.8.44+deb13u1

$ ip -4 addr show enp1s0 | grep inet
inet 10.0.2.50/24 brd 10.0.2.255 scope global enp1s0

$ ip route
default via 10.0.2.2 dev enp1s0 onlink
10.0.2.0/24 dev enp1s0 proto kernel scope link src 10.0.2.50

$ curl -sS -o /dev/null -w '%{http_code}\n' http://localhost/
200
```

## Вывод

В ходе работы настроен `/etc/apt/sources.list` с официальными репозиториями Debian 13 и российским зеркалом, установлены пакеты `vim`, `curl`, `net-tools`, `apache2` (и `traceroute` для диагностики), написан и проверен bash-скрипт автоматической установки с контролем результата; изучено управление службами через `systemctl` (включение/отключение автозапуска, проверка статуса и активности) и настроен ежедневный перезапуск Apache в 03:00 через `/etc/cron.d/apache-restart`; интерфейсу `enp1s0` назначен статический адрес `10.0.2.50/24` через `/etc/network/interfaces` (с выводом интерфейса из-под NetworkManager и установкой `resolvconf` для DNS), исправлена ошибка в файле, из-за которой падала служба `networking`; проверены `ifconfig`, `ip`, `ping` и разобраны утилиты диагностики `traceroute`, `netstat`, `ss`.
