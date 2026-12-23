# Лабораторная работа №4

# Отчет по выполнению лабораторной работы: Безопасность системы и файловые системы

**Среда выполнения:** Debian 13 (trixie, ядро `6.12.122+deb13-amd64`), виртуальная машина `debian13-uni` в GNOME Boxes, учётная запись `tip` (член группы `sudo`)

## Цель работы

Настроить межсетевой экран UFW с доступом только по SSH и HTTP/HTTPS, включить автоматические обновления безопасности и защиту от брутфорса fail2ban, подключить и отформатировать новый виртуальный диск с автоматическим монтированием в `/mnt/storage`, а также настроить мониторинг дискового пространства с оповещением при заполнении раздела на 80 %.

## Состав каталога

| Файл | Назначение |
|---|---|
| `README.md` | Отчёт по лабораторной работе |
| `scripts/check_disk.sh` | Скрипт мониторинга заполнения дисков (задание 4) |
| `img/01-ufw.png` | Скриншот `ufw status verbose` и правил `iptables` |
| `img/02-unattended.png` | Скриншот настроек автообновлений, пробного запуска и таймеров |
| `img/03-fail2ban.png` | Скриншот статуса fail2ban и цепочки `f2b-sshd` |
| `img/04-fail2ban-ban.png` | Скриншот блокировки и разблокировки IP в fail2ban |
| `img/05-filesystem.png` | Скриншот нового диска: `lsblk`, `blkid`, `fdisk`, `/etc/fstab`, `findmnt` |
| `img/06-monitoring.png` | Скриншот `df`, `du` и задания cron |
| `img/07-script.png` | Скриншот текста скрипта `check_disk.sh` |
| `img/08-alert.png` | Скриншот срабатывания порога 80 % и письма-оповещения |

---

## 1. Настройка файрвола

### 1.1. Установка UFW и политики по умолчанию

Пакет `ufw` был установлен ещё в лабораторной работе №1 и там же выполнялось `ufw allow ssh` — на момент начала работы файрвол был активен, но пропускал только порт 22. Для чистого старта правила сброшены и настроены заново. Дополнительно поставлены пакеты для остальных заданий: `fail2ban`, `unattended-upgrades` и `mailutils` (клиент `mail` для писем-оповещений).

```bash
sudo apt-get install -y ufw fail2ban unattended-upgrades mailutils
sudo ufw --force reset
sudo ufw default deny incoming
sudo ufw default allow outgoing
```

Политики:

- `default deny incoming` — всё входящее, что явно не разрешено, отбрасывается (политика цепочки `INPUT` в iptables — `DROP`);
- `default allow outgoing` — исходящие соединения (обновления, DNS, ответы сервера) разрешены;
- маршрутизация (`routed`) отключена: машина не работает как шлюз.

### 1.2. Разрешённые правила: только SSH и HTTP/HTTPS

```bash
sudo ufw allow 22/tcp comment 'SSH'
sudo ufw allow 80/tcp comment 'HTTP'
sudo ufw allow 443/tcp comment 'HTTPS'
sudo ufw --force enable
```

Открыты ровно три порта: 22 (SSH), 80 (HTTP), 443 (HTTPS). Правило добавляется сразу для IPv4 и IPv6. Комментарий (`comment`) сохраняется в метаданных правила и выводится в `ufw status`. SSH разрешён до включения файрвола, иначе после `enable` доступ по сети пропал бы.

### 1.3. Проверка: `ufw status` и `iptables`

```bash
sudo ufw status verbose
```

```text
Status: active
Logging: on (low)
Default: deny (incoming), allow (outgoing), disabled (routed)
New profiles: skip

To                         Action      From
--                         ------      ----
22/tcp                     ALLOW IN    Anywhere                   # SSH
80/tcp                     ALLOW IN    Anywhere                   # HTTP
443/tcp                    ALLOW IN    Anywhere                   # HTTPS
22/tcp (v6)                ALLOW IN    Anywhere (v6)              # SSH
80/tcp (v6)                ALLOW IN    Anywhere (v6)              # HTTP
443/tcp (v6)               ALLOW IN    Anywhere (v6)              # HTTPS
```

`ufw status` показывает правила в понятном виде: направление `ALLOW IN` (входящее разрешено), источник `Anywhere` (с любого адреса), комментарий после `#`. Строки `(v6)` — те же правила для IPv6. `Default: deny (incoming)` — политика по умолчанию, `Logging: on (low)` — заблокированные пакеты пишутся в журнал ядра.

UFW — надстройка над iptables: правила лежат в цепочке `ufw-user-input`, на которую ссылается `ufw-before-input`, а та — из `INPUT`. Проверка на уровне ядра:

```bash
sudo iptables -L ufw-user-input -n --line-numbers
```

```text
Chain ufw-user-input (1 references)
num  target     prot opt source               destination
1    ACCEPT     tcp  --  0.0.0.0/0            0.0.0.0/0            tcp dpt:22
2    ACCEPT     tcp  --  0.0.0.0/0            0.0.0.0/0            tcp dpt:80
3    ACCEPT     tcp  --  0.0.0.0/0            0.0.0.0/0            tcp dpt:443
```

```bash
sudo iptables -S
```

```text
-P INPUT DROP
-A INPUT -j ufw-before-logging-input
-A INPUT -j ufw-before-input
...
-A ufw-user-input -p tcp -m tcp --dport 22 -j ACCEPT
-A ufw-user-input -p tcp -m tcp --dport 80 -j ACCEPT
-A ufw-user-input -p tcp -m tcp --dport 443 -j ACCEPT
```

`-L` выводит правила таблицей (`-n` — без резолва имён, `--line-numbers` — с номерами), `-S` — в виде команд, которыми правила можно воссоздать; там же видна политика `-P INPUT DROP`.

![Проверка UFW и iptables](img/01-ufw.png)

### 1.4. Проверка, что файрвол реально блокирует

Чтобы убедиться, что правило работает, а не только записано: на время проверки в госте поднят тестовый HTTP-сервер на порту 8080 (он не разрешён), порт 8080 проброшен с хоста через QEMU (`hostfwd_add hostnet0 tcp:127.0.0.1:18080-10.0.2.50:8080`), и с хоста выполнены запросы к запрещённому и разрешённому портам.

```bash
curl -s -m 6 -o /dev/null -w '%{http_code}\n' http://127.0.0.1:18080/    # порт 8080 — запрещён
curl -s -m 6 -o /dev/null -w '%{http_code}\n' http://127.0.0.1:18081/    # порт 80 — разрешён
```

```text
000   (rc=28, таймаут — пакеты отброшены)
200
```

Порт 80 (apache2) отвечает, порт 8080 молчит — входящие пакеты к нему отбрасываются. Это же видно в журнале ядра:

```bash
sudo dmesg | grep 'UFW BLOCK' | grep 'DPT=8080' | tail -1
```

```text
[  814.027906] [UFW BLOCK] IN=enp1s0 OUT= MAC=… SRC=10.0.2.2 DST=10.0.2.50 … PROTO=TCP SPT=41794 DPT=8080 WINDOW=65535 RES=0x00 SYN URGP=0
```

Строка `[UFW BLOCK]` — пакет с порта 41794 на порт 8080 отброшен на `INPUT`. Тестовый сервер после проверки остановлен.

---

## 2. Обеспечение безопасности системы

### 2.1. Автоматические обновления безопасности

За автоматические обновления отвечает пакет `unattended-upgrades`. Его поведение задают два файла в `/etc/apt/apt.conf.d/`: `20auto-upgrades` (что и как часто запускать) и `50unattended-upgrades` (какие репозитории обновлять и куда сообщать о проблемах).

После установки `/etc/apt/apt.conf.d/20auto-upgrades` отсутствовал, поэтому создан вручную:

```bash
sudo nano /etc/apt/apt.conf.d/20auto-upgrades
```

```text
// Автоматическая установка обновлений безопасности (unattended-upgrades)
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
APT::Periodic::Download-Upgradeable-Packages "1";
APT::Periodic::AutocleanInterval "7";
```

| Параметр | Значение | Что делает |
|---|---|---|
| `Update-Package-Lists "1"` | ежедневно | обновляет списки пакетов (`apt update`), иначе системе неоткуда узнать о новых версиях |
| `Unattended-Upgrade "1"` | ежедневно | запускает установку обновлений безопасности |
| `Download-Upgradeable-Packages "1"` | ежедневно | заранее скачивает доступные обновления, чтобы установка прошла быстрее |
| `AutocleanInterval "7"` | раз в 7 дней | чистит кэш пакетов от старых версий |

В `/etc/apt/apt.conf.d/50unattended-upgrades` по умолчанию уже включены обновления из репозиториев Debian и Debian-Security:

```text
Unattended-Upgrade::Origins-Pattern {
        "origin=Debian,codename=${distro_codename},label=Debian";
        "origin=Debian,codename=${distro_codename},label=Debian-Security";
        "origin=Debian,codename=${distro_codename}-security,label=Debian-Security";
};
```

В конец файла добавлено, куда отправлять отчёт, если при обновлении возникнут проблемы (конфликт конфигураций, ошибка установки); исходный файл сохранён как `50unattended-upgrades.bak`:

```text
// Куда присылать отчёт о проблемах автоматических обновлений
Unattended-Upgrade::Mail "root";
Unattended-Upgrade::MailReport "on-change";
```

`Mail "root"` — письмо локальному root (в этой системе почта root перенаправлена в ящик `tip`, см. п. 4.3), `MailReport "on-change"` — присылать отчёт только когда что-то изменилось, а не после каждого запуска.

Работу обслуживают два системных таймера systemd:

```bash
systemctl list-timers 'apt*' --no-pager
```

```text
NEXT                         LEFT      LAST                          PASSED UNIT                     ACTIVATES
Thu 2026-12-24 06:05:14 +07  3h 41min  Wed 2026-12-23 22:20:06 +07   -       apt-daily-upgrade.timer  apt-daily-upgrade.service
Thu 2026-12-24 09:30:01 +07  7h        Wed 2026-12-23 22:18:06 +07   -       apt-daily.timer          apt-daily.service
```

`apt-daily.timer` запускает `apt-daily.service` (обновление списков и скачивание пакетов), `apt-daily-upgrade.timer` — `apt-daily-upgrade.service` (сама установка). Таймеры активны и уже отрабатывали (22:18 и 22:20).

Проверка настроек и «холостой» прогон без установки:

```bash
sudo unattended-upgrade --dry-run -d 2>&1 | tail -5
```

```text
fetch.run() result: 0
Packages blacklist due to conffile prompts: []
No packages found that can be upgraded unattended and no pending auto-removals
The list of kept packages can't be calculated in dry-run mode.
upgrade result: True No packages found that can be upgraded unattended and no pending auto-removals
```

`--dry-run` — только показать, что было бы установлено, ничего не меняя; `-d` — подробный отладочный вывод. Конфигурация читается без ошибок (`fetch.run() result: 0`), обновлять сейчас нечего (`No packages found that can be upgraded`), проблем с конфликтными конфигами нет (`blacklist … []`).

![Автоматические обновления безопасности](img/02-unattended.png)

### 2.2. Установка и настройка fail2ban

`fail2ban` читает журналы (в Debian 13 — журнал systemd) и при большом числе неудачных попыток входа от имени одного IP блокирует его через iptables на заданное время. Установлен пакет `fail2ban 1.1.0-8`; основная настройка вынесена в `/etc/fail2ban/jail.local`, чтобы не менять файлы пакета.

```bash
sudo nano /etc/fail2ban/jail.local
```

```text
[DEFAULT]
# Длительность бана по умолчанию — 10 минут
bantime  = 10m
# Окно наблюдения — 10 минут
findtime = 10m
# Число неудачных попыток до бана
maxretry = 5
# Бан через iptables (ufw не мешает)
banaction = iptables-multiport

[sshd]
enabled  = true
port     = ssh
filter   = sshd
backend  = systemd
maxretry = 3
findtime = 10m
bantime  = 1h
```

Разбор параметров:

- `bantime` — на сколько блокируется IP (для `sshd` — 1 час);
- `findtime` — окно времени, в котором считаются неудачные попытки (10 минут);
- `maxretry` — сколько неудачных попыток допускается за `findtime`; для SSH — 3, то есть на 4-й неудаче в течение 10 минут адрес банится;
- `backend = systemd` — читать журнал через systemd-journald (журнал `ssh.service`), а не `/var/log/auth.log`, которого в Debian 13 нет;
- `banaction = iptables-multiport` — блокировать через iptables (цепочка `f2b-sshd`), команда `ufw` при этом не используется и правила UFW не трогает;
- секция `[sshd]` — отдельный «карцер» (jail) для SSH-сервера; `enabled = true` включает его.

Применение и проверка:

```bash
sudo systemctl enable --now fail2ban
sudo systemctl restart fail2ban
sudo fail2ban-client status
sudo fail2ban-client status sshd
```

```text
Status
|- Number of jail:      1
`- Jail list:           sshd

Status for the jail: sshd
|- Filter
|  |- Currently failed: 0
|  |- Total failed:     0
|  `- Journal matches:  _SYSTEMD_UNIT=ssh.service + _COMM=sshd
`- Actions
   |- Currently banned: 0
   |- Total banned:     0
   `- Banned IP list:
```

Jail `sshd` активен, фильтр слушает журнал `ssh.service`. Пока активных банов нет: в журнале SSH на этот момент не было серии неудачных входов. Цепочка iptables, созданная fail2ban, в спокойном состоянии содержит только правило `RETURN`:

```bash
sudo iptables -L f2b-sshd -n
```

```text
Chain f2b-sshd (1 references)
target     prot opt source               destination
RETURN     all  --  0.0.0.0/0            0.0.0.0/0
```

![Статус fail2ban](img/03-fail2ban.png)

### 2.3. Проверка бана

Блокировка проверена двумя способами. Сначала — ручной бан «учебного» IP из документационного диапазона RFC 5737:

```bash
sudo fail2ban-client set sshd banip 203.0.113.77
sudo fail2ban-client status sshd | tail -5
sudo iptables -L f2b-sshd -n | head -5
sudo fail2ban-client set sshd unbanip 203.0.113.77
```

```text
1
   |- Currently banned: 1
   |- Total banned:     2
   `- Banned IP list:   203.0.113.77

Chain f2b-sshd (1 references)
target     prot opt source               destination
REJECT     all  --  203.0.113.77         0.0.0.0/0            reject-with icmp-port-unreachable
RETURN     all  --  0.0.0.0/0            0.0.0.0/0
1
```

Команда `set sshd banip` возвращает `1` при успехе; в цепочке появляется правило `REJECT` для забаненного адреса (пакеты от него отвергаются), `unbanip` правило убирает. Со счётчиком `Currently banned: 1` бан виден и в статусе jail.

Второй способ — реальный брутфорс: с хоста через проброшенный SSH-порт выполнено несколько попыток входа с неверным паролем. В журнале `sshd` появились записи `Failed password for tip from 10.0.2.2`, и на третьей неудаче fail2ban забанил адрес `10.0.2.2` на 1 час — об этом запись в `/var/log/fail2ban.log`:

```bash
sudo grep -E 'Ban|Found' /var/log/fail2ban.log | tail -3
```

```text
2026-12-24 02:01:28,695 fail2ban.actions        [15142]: NOTICE  [sshd] Ban 10.0.2.2
```

Подтверждение в журнале SSH: следующие подключения с этого адреса стали обрываться по таймауту на этапе обмена баннерами (`Connection timed out during banner exchange`), а не выдавать «Permission denied», как при просто неверном пароле. После проверки бан снят вручную (`sudo fail2ban-client set sshd unbanip 10.0.2.2`, в журнале `Unban 10.0.2.2`) — иначе доступ по SSH был бы потерян на час.

![Бан и разбан IP в fail2ban](img/04-fail2ban-ban.png)

---

## 3. Управление файловыми системами

### 3.1. Создание и подключение виртуального диска

В системе был только один диск `vda` на 32 ГБ. Второй диск создан на хосте как образ qcow2 размером 4 ГиБ и подключён к работающей VM «на лету» средствами libvirt:

```bash
qemu-img create -f qcow2 ~/.var/app/org.gnome.Boxes/data/gnome-boxes/images/lab4-storage.qcow2 4G
flatpak run --command=virsh org.gnome.Boxes -c qemu:///session \
    attach-disk debian13-uni .../lab4-storage.qcow2 vdb --targetbus virtio --persistent --live --subdriver qcow2
```

`attach-disk` (аналог добавления диска через интерфейс Boxes) подключил образ как `/dev/vdb` с шиной virtio; `--live` — без выключения VM, `--persistent` — сохранить в конфигурации домена, чтобы диск был виден и после перезагрузки. В госте диск появился сразу:

```bash
lsblk -o NAME,SIZE,FSTYPE,LABEL,MOUNTPOINT
```

```text
NAME    SIZE FSTYPE LABEL   MOUNTPOINT
sr0       2K
vda      32G
├─vda1  8,2G ext4           /
├─vda2    1K
├─vda5  1,7G swap           [SWAP]
└─vda6 22,1G ext4           /home
vdb       4G
```

`lsblk` строит дерево блочных устройств: `vda` с разделами (`vda1` — корень, `vda5` — swap, `vda6` — `/home`), новый пустой диск `vdb` на 4G без файловой системы и точки монтирования.

### 3.2. Разметка и форматирование в ext4

Диск новый, таблицы разделов на нём нет — её создаёт `fdisk`. Единственный раздел на весь диск:

```bash
sudo fdisk /dev/vdb      # n → p → 1 → Enter → Enter → w
sudo partprobe /dev/vdb
```

```text
Command (m for help): n
Partition type
   p   primary (0 primary, 0 extended, 4 free)
Select (default p): Partition number (1-4, default 1): First sector (2048-8388607, default 2048): Last sector, +/-sectors or +/-size{K,M,G,T,P} (2048-8388607, default 8388607):
Created a new partition 1 of type 'Linux' of size 4 GiB.
Command (m for help): w
The partition table has been altered.
```

Команды в `fdisk`: `n` — новый раздел, `p` — первичный (MBR-разметка DOS), `1` — номер, два Enter — начало и конец по умолчанию (весь диск, выравнивание по 1 МиБ), `w` — записать. `partprobe` просит ядро перечитать таблицу разделов, чтобы появился `/dev/vdb1`. Проверка разметки:

```bash
sudo fdisk -l /dev/vdb
```

```text
Disk /dev/vdb: 4 GiB, 4294967296 bytes, 8388608 sectors
Disklabel type: dos
Disk identifier: 0xc20f1178

Device     Boot Start     End Sectors  Size Id Type
/dev/vdb1        2048 8388607 8386560    4G 83 Linux
```

Создание файловой системы с меткой `storage`:

```bash
sudo mkfs.ext4 -L storage /dev/vdb1
```

```text
mke2fs 1.47.2 (1-Jan-2025)
Creating filesystem with 1048320 4k blocks and 262144 inodes
Filesystem UUID: 68d79922-b5b5-4156-abb1-28e80bf8d84a
...
```

`mkfs.ext4` форматирует раздел в ext4 (журналируемая файловая система, устойчивая к сбоям), `-L storage` задаёт метку тома. После форматирования получены атрибуты раздела:

```bash
sudo blkid /dev/vdb1
```

```text
/dev/vdb1: LABEL="storage" UUID="68d79922-b5b5-4156-abb1-28e80bf8d84a" BLOCK_SIZE="4096" TYPE="ext4" PARTUUID="c20f1178-01"
```

UUID — уникальный идентификатор файловой системы; именно по нему (а не по имени `/dev/vdb1`) диск прописывается в `/etc/fstab`: имена устройств могут поменяться, UUID — нет.

### 3.3. Монтирование и автозагрузка через `/etc/fstab`

```bash
sudo mkdir -p /mnt/storage
sudo mount /dev/vdb1 /mnt/storage
sudo nano /etc/fstab
```

В `/etc/fstab` добавлена строка:

```text
UUID=68d79922-b5b5-4156-abb1-28e80bf8d84a /mnt/storage ext4 defaults 0 2
```

Поля записи: устройство (UUID файловой системы), точка монтирования `/mnt/storage`, тип `ext4`, опции `defaults` (чтение-запись, `relatime`, без `noexec`/`nosuid` и т. п.), `dump = 0` (файловая система не выгружается утилитой `dump`), `pass = 2` (порядок проверки `fsck` при загрузке: корень проверяется первым с `pass = 1`, остальные — после него).

Проверка, что запись в `fstab` корректна и применяется:

```bash
sudo umount /mnt/storage
sudo mount -a
sudo findmnt --verify
findmnt /mnt/storage
```

```text
0 parse errors, 0 errors, 1 warning
/media/cdrom0
   [W] cannot detect on-disk filesystem type (Нет такого файла или каталога)

TARGET       SOURCE    FSTYPE OPTIONS
/mnt/storage /dev/vdb1 ext4   rw,relatime
```

`mount -a` смонтировал всё, что описано в `fstab`, без ошибок; `findmnt --verify` разобрал файл без ошибок (единственное предупреждение относится не к нашему разделу, а к старой строке `/dev/sr0 /media/cdrom0` — диска в приводе нет). `findmnt` показывает, что `/mnt/storage` действительно смонтирован с `/dev/vdb1` в режиме чтения-записи.

Запись на диск проверена созданием файла:

```bash
echo "Storage mounted OK $(date)" | sudo tee /mnt/storage/test.txt
ls -la /mnt/storage
```

```text
drwxr-xr-x 3 root root  4096 дек 24 01:52 .
drwxr-xr-x 3 root root  4096 дек 24 01:52 ..
drwx------ 2 root root 16384 дек 24 01:52 lost+found
-rw-r--r-- 1 tip  tip     52 дек 24 01:52 test.txt
```

`lost+found` — служебный каталог ext4, создаётся `mkfs` для восстановления файлов после сбоев.

![Новый диск: lsblk, blkid, fstab, findmnt](img/05-filesystem.png)

После перезагрузки VM диск смонтирован автоматически: `findmnt /mnt/storage` → `/dev/vdb1 ext4 rw,relatime`, файл `test.txt` на месте.

---

## 4. Мониторинг дискового пространства

### 4.1. Анализ: `df`, `du`, `lsblk`, `fdisk`

```bash
df -hT | grep -Ev 'tmpfs|udev'
```

```text
Файловая система Тип      Размер Использовано  Дост Использовано% Смонтировано в
/dev/vda1        ext4       8,0G         5,9G  1,7G           78% /
/dev/vdb1        ext4       3,9G         1,1M  3,7G            1% /mnt/storage
/dev/vda6        ext4        22G         904M   20G            5% /home
```

`df` (`disk free`) — использование смонтированных файловых систем: `-h` — человекочитаемые единицы, `-T` — тип ФС. `grep -Ev` убирает виртуальные `tmpfs` и `udev`, чтобы не засорять вывод. Корень занят на 78 % (5,9G из 8,0G) — близко к порогу, поэтому за ним и нужно следить.

```bash
sudo du -sh /var/log /var/cache/apt /home /mnt/storage
```

```text
79M     /var/log
486M    /var/cache/apt
901M    /home
24K     /mnt/storage
```

`du` (`disk usage`) — сколько реально занимают каталоги; `-s` — только итог, `-h` — в удобных единицах. Кэш APT — 486M (его можно очистить `apt clean`), логи — 79M.

```bash
sudo du -h -d1 /var/log | sort -hr | head -5
```

```text
79M     /var/log
62M     /var/log/journal
16M     /var/log/installer
796K    /var/log/apt
32K     /var/log/unattended-upgrades
```

`-d1` — глубина на один уровень, `sort -hr` — по убыванию размера, `head -5` — первые пять строк. Основной объём логов даёт журнал systemd (`journal` — 62M).

```bash
lsblk -o NAME,SIZE,FSTYPE,LABEL,MOUNTPOINT
sudo fdisk -l /dev/vdb
```

Вывод `lsblk` показан в п. 3.1, `fdisk -l /dev/vdb` — в п. 3.2: `lsblk` даёт общую картину дисков и разделов (размер, ФС, метка, точка монтирования), `fdisk -l` — подробности таблицы разделов (начало, конец, тип, ID).

![Анализ дискового пространства](img/06-monitoring.png)

### 4.2. Скрипт `check_disk.sh`

Файл `scripts/check_disk.sh` (в системе — `/usr/local/bin/check_disk.sh`, владелец `root`, права `755`):

```bash
#!/usr/bin/env bash
# check_disk.sh — оповещение при заполнении файловой системы >= порога (по умолчанию 80%)
# Запуск: check_disk.sh [порог_в_процентах]
# Результат: запись в /var/log/disk_monitor.log, письмо root (mail) и запись в syslog (logger).

set -euo pipefail

THRESHOLD="${1:-${DISK_THRESHOLD:-80}}"
if ! [[ "$THRESHOLD" =~ ^[0-9]+$ ]] || (( THRESHOLD < 1 || THRESHOLD > 100 )); then
    echo "Порог должен быть целым числом от 1 до 100" >&2
    exit 2
fi

LOG=/var/log/disk_monitor.log
HOST=$(hostname)
DATE=$(date '+%Y-%m-%d %H:%M:%S')

# Проверяем реальные файловые системы (ext2/3/4, xfs, btrfs), пропуская /boot/efi и съёмные носители в /media
while read -r fs type size used avail pct mount; do
    [[ "$type" =~ ^(ext[234]|xfs|btrfs)$ ]] || continue
    [[ "$mount" == /boot/efi || "$mount" == /media/* ]] && continue
    usage=${pct%\%}
    if (( usage >= THRESHOLD )); then
        msg="[$DATE] ВНИМАНИЕ: $HOST — раздел $mount ($fs) заполнен на ${usage}% (порог ${THRESHOLD}%): использовано $used из $size, свободно $avail"
        echo "$msg" >> "$LOG"
        logger -t check_disk "$msg"
        echo "$msg" | mail -s "Disk space alert: $mount ${usage}% on $HOST" root || true
    else
        echo "[$DATE] OK: $mount ${usage}% (порог ${THRESHOLD}%)" >> "$LOG"
    fi
done < <(df -PT -h)
```

Как работает скрипт:

1. `set -euo pipefail` — остановка при ошибке, обращение к неинициализированной переменной считается ошибкой, ошибка в любом звене конвейера — тоже.
2. Порог берётся из первого аргумента, иначе из переменной окружения `DISK_THRESHOLD`, иначе 80. Затем проверяется, что это целое число от 1 до 100; иначе сообщение об ошибке и выход с кодом 2.
3. `while read … done < <(df -PT -h)` — читает построчный вывод `df`: `-P` — POSIX-формат (одна строка на ФС, длинные имена не переносятся), `-T` — тип ФС, `-h` — размеры в G/M. Поля строки: устройство, тип, размер, занято, свободно, процент, точка монтирования.
4. Фильтр `[[ "$type" =~ ^(ext[234]|xfs|btrfs)$ ]] || continue` пропускает только реальные файловые системы (убирает `tmpfs`, `devtmpfs`, `proc`, `overlay`); `[[ … /boot/efi || /media/* ]] && continue` — пропускает раздел EFI и съёмные носители.
5. `usage=${pct%\%}` — срезает знак `%`, чтобы получить число.
6. Если `usage >= THRESHOLD`: сообщение с датой, хостом, точкой монтирования, типом ФС, процентом, размером и свободным местом — дописывается в `/var/log/disk_monitor.log` (`>>`), отправляется в syslog (`logger -t check_disk`, видно в `journalctl -t check_disk`), и письмо `mail -s "Disk space alert: …" root`. `|| true` нужен, чтобы отсутствие почтового клиента не уронило скрипт из-за `set -e`.
7. Иначе в лог пишется строка `OK` — журнал ведётся по всем проверенным разделам, видно, что скрипт работает.

![Текст скрипта check_disk.sh](img/07-script.png)

### 4.3. Задание cron и оповещение

Задание в `/etc/cron.d/disk-monitor` (владелец `root`, права `644` — cron игнорирует файлы в `/etc/cron.d`, доступные на запись группе или другим):

```bash
sudo nano /etc/cron.d/disk-monitor
```

```text
*/10 * * * * root /usr/local/bin/check_disk.sh 80 >> /var/log/disk_monitor.log 2>&1
```

`*/10 * * * *` — каждые 10 минут (0, 10, 20, …, 50 минут каждого часа), пользователь `root`, порог 80 %. Перенаправление вывода в тот же журнал не мешает: скрипт пишет туда сам, а вывод (если появится) добавится рядом.

Записи в журнале и подтверждение, что cron задание выполняет:

```bash
sudo tail -4 /var/log/disk_monitor.log
sudo journalctl -u cron --no-pager -n 200 | grep 'disk-monitor\|CMD' | tail -2
```

```text
[2026-12-24 03:04:27] OK: / 78% (порог 80%)
[2026-12-24 03:04:27] OK: /home 5% (порог 80%)

дек 24 03:00:01 debian13-uni CRON[3125]: (root) CMD (/usr/local/bin/check_disk.sh 80 >> /var/log/disk_monitor.log 2>&1)
```

В 03:00:01 cron запустил скрипт с порогом 80 — записи в логе с метками `03:00:01` и дальше принадлежат именно ему.

**Проверка срабатывания оповещения.** Чтобы проверить ветку «ВНИМАНИЕ», раздел `/mnt/storage` искусственно заполнен на 89 % (файл-заполнитель на 3,3 ГБ из 3,9 ГБ), скрипт запущен вручную, затем файл удалён:

```bash
sudo fallocate -l 3300M /mnt/storage/fill.bin
df -hT /mnt/storage | tail -1
sudo /usr/local/bin/check_disk.sh
sudo tail -3 /var/log/disk_monitor.log
sudo grep '^Subject: Disk space alert' /var/mail/tip | tail -2
sudo rm -f /mnt/storage/fill.bin
df -hT /mnt/storage | tail -1
```

```text
/dev/vdb1      ext4      3,9G   3,3G   429M  89% /mnt/storage

[2026-12-24 03:04:27] OK: / 78% (порог 80%)
[2026-12-24 03:04:27] ВНИМАНИЕ: debian13-uni — раздел /mnt/storage (/dev/vdb1) заполнен на 89% (порог 80%): использовано 3,3G из 3,9G, свободно 429M
[2026-12-24 03:04:27] OK: /home 5% (порог 80%)

Subject: Disk space alert: /mnt/storage 89% on debian13-uni
Subject: Disk space alert: /mnt/storage 89% on debian13-uni

/dev/vdb1      ext4      3,9G      1,1M  3,7G    1% /mnt/storage
```

- `fallocate -l 3300M` — мгновенно выделяет файлу 3300 МиБ реальных блоков (без записи нулей), раздел заполняется до 89 %;
- при запуске с порогом 80 % для `/` (78 %) и `/home` (5 %) пишется `OK`, а для `/mnt/storage` (89 %) — строка `ВНИМАНИЕ` с подробностями;
- письмо уходит на `root`, но в `/etc/aliases` стоит `root: tip`, поэтому попадает в ящик `/var/mail/tip` — две одинаковые темы, потому что скрипт запускали дважды, пока файл ещё был на диске;
- `rm -f` удаляет файл, раздел снова заполнен на 1 %, следующий запуск снова пишет `OK`.

В syslog то же предупреждение доступно по тегу `check_disk`:

```bash
journalctl -t check_disk --no-pager -n 1
```

```text
дек 24 03:04:27 debian13-uni check_disk[3471]: [2026-12-24 03:04:27] ВНИМАНИЕ: debian13-uni — раздел /mnt/storage (/dev/vdb1) заполнен на 89% (порог 80%): использовано 3,3G из 3,9G, свободно 429M
```

Корневой раздел `/` на момент сдачи работы заполнен на 78 % — порог 80 % ещё не достигнут, журнал пишет для него `OK`; когда заполнение превысит 80 %, cron-задание каждые 10 минут будет писать `ВНИМАНИЕ` и отправлять письмо.

![Срабатывание порога 80 % и письмо](img/08-alert.png)

---

## Итоговое состояние системы

```text
$ sudo ufw status | head -12
Status: active
To                         Action      From
--                         ------      ----
22/tcp                     ALLOW       Anywhere                   # SSH
80/tcp                     ALLOW       Anywhere                   # HTTP
443/tcp                    ALLOW       Anywhere                   # HTTPS
22/tcp (v6)                ALLOW       Anywhere (v6)              # SSH
80/tcp (v6)                ALLOW       Anywhere (v6)              # HTTP
443/tcp (v6)               ALLOW       Anywhere (v6)              # HTTPS

$ systemctl is-enabled ufw fail2ban apache2 ssh cron networking
enabled (все 6)
$ systemctl is-active ufw fail2ban apache2 ssh cron networking
active (все 6)

$ dpkg-query -W -f='${Package} ${Version}\n' ufw fail2ban unattended-upgrades mailutils
fail2ban 1.1.0-8
mailutils 1:3.19-1
ufw 0.36.2-9
unattended-upgrades 2.12

$ sudo fail2ban-client status sshd | tail -4
   |- Currently banned: 0
   |- Total banned:     0
   `- Banned IP list:

$ lsblk -o NAME,SIZE,FSTYPE,LABEL,MOUNTPOINT /dev/vdb
NAME   SIZE FSTYPE LABEL   MOUNTPOINT
vdb      4G
└─vdb1   4G ext4   storage /mnt/storage

$ findmnt /mnt/storage
TARGET       SOURCE    FSTYPE OPTIONS
/mnt/storage /dev/vdb1 ext4   rw,relatime

$ grep storage /etc/fstab
UUID=68d79922-b5b5-4156-abb1-28e80bf8d84a /mnt/storage ext4 defaults 0 2

$ df -hT | grep -Ev 'tmpfs|udev'
/dev/vda1        ext4       8,0G         5,9G  1,7G           78% /
/dev/vdb1        ext4       3,9G         1,1M  3,7G            1% /mnt/storage
/dev/vda6        ext4        22G         904M   20G            5% /home

$ cat /etc/cron.d/disk-monitor
*/10 * * * * root /usr/local/bin/check_disk.sh 80 >> /var/log/disk_monitor.log 2>&1
```

Файлы конфигурации, изменённые или созданные в работе:

| Файл | Содержимое |
|---|---|
| `/etc/ufw/user.rules`, `/etc/ufw/user6.rules` | правила UFW: 22, 80, 443/tcp |
| `/etc/fail2ban/jail.local` | jail `sshd`: `maxretry = 3`, `findtime = 10m`, `bantime = 1h`, `backend = systemd` |
| `/etc/apt/apt.conf.d/20auto-upgrades` | `Update-Package-Lists "1"`, `Unattended-Upgrade "1"`, `Download-Upgradeable-Packages "1"`, `AutocleanInterval "7"` |
| `/etc/apt/apt.conf.d/50unattended-upgrades` | добавлены `Unattended-Upgrade::Mail "root"` и `MailReport "on-change"` |
| `/etc/fstab` | `UUID=68d79922-… /mnt/storage ext4 defaults 0 2` |
| `/usr/local/bin/check_disk.sh` | скрипт мониторинга (755, root) |
| `/etc/cron.d/disk-monitor` | `*/10 * * * * root /usr/local/bin/check_disk.sh 80 >> /var/log/disk_monitor.log 2>&1` |
| образ диска `lab4-storage.qcow2` (на хосте) | 4 ГиБ, подключён к VM как `/dev/vdb` (`--persistent`) |

## Вывод

В ходе работы настроен файрвол UFW с политикой «запрещать всё входящее» и тремя разрешёнными правилами — SSH (22), HTTP (80), HTTPS (443); проверены `ufw status verbose`, `iptables -L`/`-S` и реальная блокировка неразрешённого порта 8080 (журнал `UFW BLOCK`). Включены автоматические обновления безопасности (`unattended-upgrades`: ежедневное обновление списков и установка, автоочистка кэша раз в неделю, отчёт о проблемах на почту root, таймеры `apt-daily.timer` и `apt-daily-upgrade.timer`). Установлен и настроен `fail2ban` с jail `sshd` (3 попытки за 10 минут → бан на 1 час через iptables-цепочку `f2b-sshd`); бан проверен вручную и реальными неудачными попытками входа. Создан и подключён второй виртуальный диск 4 ГиБ, размечен `fdisk`, отформатирован в ext4 с меткой `storage`, смонтирован в `/mnt/storage` и прописан в `/etc/fstab` по UUID — после перезагрузки монтируется автоматически. Освоены `df`, `du`, `lsblk`, `fdisk`; написан скрипт `check_disk.sh`, который пишет в журнал, syslog и шлёт письмо при заполнении раздела на 80 % и более, и поставлен в cron на запуск каждые 10 минут; срабатывание проверено заполнением `/mnt/storage` на 89 % и получением письма `Disk space alert`.
