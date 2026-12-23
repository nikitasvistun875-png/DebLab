# Лабораторная работа №2

# Отчет по выполнению лабораторной работы: Управление системой и пользователями

**Среда выполнения:** Debian 13 (trixie), виртуальная машина `debian13-uni` в GNOME Boxes, учётная запись `tip` (член группы `sudo`)

## Цель работы

Освоить управление пользователями и группами в Linux: создание и изменение учётных записей, назначение прав доступа к каталогам, мониторинг активности пользователей и автоматизация этих операций с помощью bash-скрипта.

## Состав каталога

| Файл | Назначение |
|---|---|
| `README.md` | Отчёт по лабораторной работе |
| `scripts/create_users.sh` | Скрипт автоматического создания пользователей и групп (задание 5) |
| `users.txt` | Пример файла со списком пользователей и групп для скрипта |
| `img/01-useradd.png` | Скриншот создания пользователей `admin`, `user1`, `user2` |
| `img/02-passwd.png` | Скриншот установки паролей пользователям |
| `img/03-groups.png` | Скриншот проверки групп пользователей |

---

## 1. Создание пользователей и групп

### 1.1. Создание пользователей

Трое пользователей созданы командой `useradd` с ключом `-m` (создать домашний каталог из `/etc/skel`):

```bash
sudo useradd -m admin
sudo useradd -m user1
sudo useradd -m user2
```

![Создание пользователей](img/01-useradd.png)

Пароли заданы командой `passwd`:

```bash
sudo passwd admin
sudo passwd user1
sudo passwd user2
```

![Установка паролей](img/02-passwd.png)

### 1.2. Создание групп и добавление пользователей

Созданы группы `developers` и `testers`:

```bash
sudo groupadd developers
sudo groupadd testers
```

Пользователи распределены по группам:

```bash
sudo usermod -aG developers admin
sudo usermod -aG testers user1
sudo usermod -aG testers user2
```

Ключ `-aG` (append, GID) добавляет пользователя в дополнительную группу, не удаляя его из остальных групп. После этого проверяем состав групп:

```bash
groups admin user1 user2
```

Вывод:

```text
admin : admin developers
user1 : user1 testers
user2 : user2 testers
```

![Проверка групп](img/03-groups.png)

> Итоговое распределение: `admin` — в группе `developers`, `user1` и `user2` — в группе `testers`.

### 1.3. Проверка учётных записей

```bash
getent passwd admin user1 user2
id admin user1 user2
```

```text
admin:x:1001:1001::/home/admin:/bin/sh
user1:x:1002:1002::/home/user1:/bin/sh
user2:x:1003:1003::/home/user2:/bin/sh
uid=1001(admin) gid=1001(admin) группы=1001(admin),1004(developers)
uid=1002(user1) gid=1002(user1) группы=1002(user1),1005(testers)
uid=1003(user2) gid=1003(user2) группы=1003(user2),1005(testers)
```

У каждого пользователя своя основная группа с тем же именем (схема *user private group*, стандартная для Debian), а общей группой выступает дополнительная.

---

## 2. Настройка прав доступа

### 2.1. Создание каталогов

```bash
sudo mkdir -p /home/admin/data /home/admin/logs
```

### 2.2. Назначение владельцев и прав

```bash
# data: владелец — admin, доступ только владельцу
sudo chown admin:admin /home/admin/data
sudo chmod 700 /home/admin/data

# logs: владелец — admin, группа — developers, чтение/запись для группы
sudo chown admin:developers /home/admin/logs
sudo chmod 2770 /home/admin/logs

# сам домашний каталог: чтобы участники developers могли пройти в logs
sudo chown admin:developers /home/admin
sudo chmod 750 /home/admin
```

| Объект | Владелец:группа | Права | Числовая запись |
|---|---|---|---|
| `/home/admin` | `admin:developers` | `drwxr-x---` | `750` |
| `/home/admin/data` | `admin:admin` | `drwx------` | `700` |
| `/home/admin/logs` | `admin:developers` | `drwxrws---` | `2770` |

### 2.3. Пояснение к правам

- **`/home/admin/data`, `700`** — только владелец `admin` имеет право читать, создавать и изменять файлы. Ни `user1`, ни `user2` доступа не получают.
- **`/home/admin/logs`, `2770`** — владелец `admin` и группа `developers` имеют полный доступ (`rwx` для владельца и группы), остальные — никакого (`---`). Четвёртая цифра `2` — бит **setgid**: новые файлы, созданные в каталоге, автоматически получают группу `developers`, а не личную группу создателя. Это удобно для общей папки журналов.
- **`/home/admin`, `750`** — важный момент: при исходных правах `700` участники группы `developers`, не являющиеся владельцем, не могли даже войти в `/home/admin`, и права на `/home/admin/logs` оказывались недоступны. Поэтому group-права на домашний каталог дали `r-x` группе `developers`.

### 2.4. Проверка

```bash
stat -c '%A %a %U:%G %n' /home/admin /home/admin/data /home/admin/logs
```

```text
drwxr-x--- 750 admin:developers /home/admin
drwx------ 700 admin:admin /home/admin/data
drwxrws--- 2770 admin:developers /home/admin/logs
```

Созданы демонстрационные файлы:

```bash
sudo -u admin bash -c 'echo "report" > /home/admin/data/report.txt'
sudo -u admin bash -c 'echo "[2026-12-23 22:02] admin: запуск сервиса" > /home/admin/logs/test.log'
```

Проверка доступа:

| Проверка | Результат |
|---|---|
| `admin` пишет в `data` | ✅ `admin-write-ok` |
| `user1` читает `data` | ❌ `Отказано в доступе` |
| `user1` создаёт файл в `data` | ❌ `Отказано в доступе` |
| участник `developers` читает и пишет в `logs` | ✅ `write-ok`, запись в `test.log` прошла |
| `user1` (не в `developers`) пишет в `logs` | ❌ `Отказано в доступе` |
| участник `developers` пытается читать `data` | ❌ `Отказано в доступе` |

Пример вывода для `logs`:

```text
$ sudo ls -la /home/admin/logs
drwxrws--- 2 admin developers 4096 дек 23 22:00 .
-rw-rw-r-- 1 admin developers   54 дек 23 22:04 test.log

$ sudo -u devtest bash -c 'echo "devtest entry" >> /home/admin/logs/test.log && echo write-ok'
write-ok
```

> Проверка выполнялась от временного пользователя `devtest`, добавленного в группу `developers` (после проверки удалён), чтобы не менять основной состав групп.

---

## 3. Изучение команд для работы с пользователями

### 3.1. Назначение команд

| Команда | Назначение | Основные ключи |
|---|---|---|
| `useradd` | Создание учётной записи | `-m` — создать домашний каталог; `-s` — оболочка; `-G` — дополнительные группы; `-c` — комментарий; `-d` — домашний каталог |
| `usermod` | Изменение существующей учётной записи | `-aG` — добавить в группы без снятия остальных; `-L` / `-U` — заблокировать / разблокировать; `-s` — сменить оболочку; `-l` — переименовать; `-d` — сменить домашний каталог |
| `groupadd` | Создание группы | `-g` — задать GID явно |
| `passwd` | Установка и смена пароля, блокировка | `passwd <имя>` — от root задать пароль; `-S` — статус; `-l` / `-u` — блокировать / разблокировать; `-d` — удалить пароль |
| `chown` | Смена владельца и группы файла/каталога | `chown пользователь:группа путь`; `-R` — рекурсивно |
| `chmod` | Смена прав доступа | `chmod 750 путь`; символическая запись `u=rwx,g=rx,o=`; `g+s` или `2xxx` — setgid |
| `userdel` | Удаление учётной записи | `-r` — вместе с домашним каталогом |
| `gpasswd` | Управление членством в группе | `gpasswd -d пользователь группа` — исключить из группы |

Примеры использования:

```bash
sudo useradd -m -s /bin/bash newuser        # создать пользователя с bash
sudo usermod -aG developers newuser         # добавить в группу
sudo usermod -c "Тестовый пользователь" newuser  # изменить комментарий
sudo usermod -s /bin/bash newuser           # сменить оболочку
sudo groupadd project                       # создать группу
sudo passwd newuser                         # задать пароль
sudo chown admin:developers /path           # сменить владельца и группу
sudo chmod 2770 /path                       # права rwxrws--- с setgid
```

### 3.2. Изменение пароля пользователя user1

```bash
sudo passwd user1
```

```text
Новый пароль:
Повторите ввод нового пароля:
passwd: пароль успешно обновлён
```

Проверка статуса — поле `P` (password set) и дата последней смены:

```bash
sudo passwd -S user1
```

```text
user1 P 2026-12-23 0 99999 7 -1
```

### 3.3. Блокировка учётной записи user2

```bash
sudo usermod -L user2
```

Флаг `-L` (`--lock`) добавляет символ `!` в начало хеша пароля в `/etc/shadow`, после чего вход по паролю становится невозможен:

```bash
sudo passwd -S user2
sudo grep '^user2:' /etc/shadow | cut -d: -f1,2
```

```text
user2 L 2026-12-02 0 99999 7 -1
user2:!$y$j9T$1hhivej/kDaAY3HyrN973/$...
```

Статус `L` означает, что пароль заблокирован. Проверка входа:

```text
$ su - user2
Пароль: su: Сбой при проверке подлинности
```

При необходимости учётная запись разблокируется командой `sudo usermod -U user2` (или `sudo passwd -u user2`).

---

## 4. Мониторинг активности пользователей

### 4.1. `who` — кто сейчас в системе

```bash
who
```

```text
tip      sshd         2026-12-23 22:04 (10.0.2.2)
tip      seat0        2026-12-23 21:43
tip      tty2         2026-12-23 21:43
```

Выводит список активных сеансов: имя пользователя, терминал, время входа и, для удалённых сеансов, адрес источника. `sshd` — подключение по SSH, `tty2` — локальная консоль, `seat0` — графический сеанс.

Полезные ключи: `who -b` (время загрузки), `who -q` (только число пользователей), `who -u` (простой сеансов).

### 4.2. `w` — кто в системе и что делает

```bash
w
```

```text
 22:04:53 up 22 min,  2 users,  load average: 0,01, 0,04, 0,00
USER     TTY      FROM             LOGIN@   IDLE   JCPU   PCPU  WHAT
tip               10.0.2.2         22:04           0.00s  0.01s sshd-session: tip [priv]
tip      tty2     -                21:43   22:39   0.01s  0.01s /usr/libexec/gnome-session-binary
```

Дополняет `who` временем простоя (`IDLE`), текущей выполняемой командой (`WHAT`) и средней загрузкой системы. Обновление в реальном времени: `watch -n 2 w`.

### 4.3. `last` — история входов и перезагрузок

```bash
last -n 5
```

```text
admin                                  Wed Dec 23 21:57 - 21:57  (00:00)
tip      pts/8        127.0.0.1        Thu Dec  3 01:31 - 02:02  (00:31)
tip      pts/7        127.0.0.1        Thu Dec  3 01:25 - 02:02  (00:37)
tip      pts/4        10.0.2.15        Thu Dec  3 01:14 - 02:02  (00:48)
tip      pts/1        10.0.2.15        Thu Dec  3 01:03 - 02:02  (00:59)
```

Читает журнал `/var/log/wtmp` и показывает историю входов: пользователь, терминал, источник, время входа/выхода и длительность сеанса. `last -n 5` — последние пять записей, `last reboot` — перезагрузки, `lastb` — неудачные попытки входа (из `/var/log/btmp`).

> В Debian 13 `last` поставляется отдельным пакетом `wtmpdb` (он использует журнал `/var/log/wtmp.db`, накопительный `/var/log/wtmp` продолжает хранить записи). Установлен: `sudo apt install wtmpdb`. `lastb` входит в пакет `util-linux-extra` (`sudo apt install util-linux-extra`).

---

## 5. Автоматизация управления пользователями

### 5.1. Формат входного файла

Текстовый файл `users.txt`, по одной строке на пользователя, формат:

```text
имя_пользователя:группа1,группа2
```

Пример:

```text
# демонстрационный файл
admin:developers
user1:testers
user2:testers
dev1:developers
tester1:testers
tester2:testers,developers
```

Пустые строки и строки, начинающиеся с `#`, игнорируются.

### 5.2. Скрипт `scripts/create_users.sh`

```bash
#!/usr/bin/env bash
# create_users.sh — автоматическое создание пользователей и групп из текстового файла
# Формат файла (users.txt):  имя_пользователя:группа1,группа2
# Запуск: sudo ./create_users.sh users.txt

set -euo pipefail

FILE="${1:-users.txt}"
DEFAULT_PASS="${DEFAULT_PASS:-ChangeMe123!}"

if [[ $EUID -ne 0 ]]; then
    echo "Запустите скрипт от имени root: sudo $0 $FILE" >&2
    exit 1
fi

if [[ ! -f "$FILE" ]]; then
    echo "Файл не найден: $FILE" >&2
    exit 1
fi

while IFS=: read -r user groups || [[ -n "$user" ]]; do
    # пропускаем пустые строки и комментарии
    [[ -z "${user// /}" || "$user" == \#* ]] && continue
    user="${user// /}"
    groups="${groups// /}"

    # 1. Создаём пользователя с домашним каталогом и оболочкой bash
    if id "$user" &>/dev/null; then
        echo "[=] Пользователь $user уже существует"
    else
        useradd -m -s /bin/bash "$user"
        echo "[+] Создан пользователь $user"
        # 2. Пароль по умолчанию только для новых пользователей
        echo "$user:$DEFAULT_PASS" | chpasswd
        chage -d 0 "$user"
    fi

    # 3. Создаём группы и добавляем в них пользователя
    IFS=',' read -ra GARRAY <<< "$groups"
    for grp in "${GARRAY[@]}"; do
        [[ -z "$grp" ]] && continue
        if getent group "$grp" &>/dev/null; then
            echo "[=] Группа $grp уже существует"
        else
            groupadd "$grp"
            echo "[+] Создана группа $grp"
        fi
        usermod -aG "$grp" "$user"
        echo "[+] $user добавлен в группу $grp"
    done
done < "$FILE"

echo "Готово."
```

### 5.3. Как работает скрипт

1. Проверяет, что запущен от **root** (`EUID -eq 0`) и что файл существует — иначе сообщает об ошибке и завершается с кодом 1.
2. Читает файл построчно: имя пользователя отделяется от списка групп двоеточием (`IFS=:`), группы внутри строки — запятыми.
3. Пропускает пустые строки и комментарии `#`.
4. Если пользователя ещё нет (`id "$user"`), создаёт его: `useradd -m -s /bin/bash`, задаёт временный пароль из переменной `DEFAULT_PASS` через `chpasswd` и требует сменить его при первом входе (`chage -d 0`).
5. Для каждой группы: создаёт её через `groupadd`, если группы нет, и добавляет пользователя через `usermod -aG`.
6. Скрипт **идемпотентен**: повторный запуск не создаёт дубликатов и не меняет пароли существующих пользователей — только выводит `[=] ... уже существует`.

Параметры:

- `DEFAULT_PASS` — пароль для новых учётных записей (по умолчанию `ChangeMe123!`); после первого входа пользователь обязан его сменить;
- аргумент — путь к файлу (по умолчанию `users.txt` в текущем каталоге).

### 5.4. Запуск и результат

```bash
chmod +x scripts/create_users.sh
sudo ./scripts/create_users.sh users_lab2.txt
```

```text
[+] Создан пользователь dev1
[=] Группа developers уже существует
[+] dev1 добавлен в группу developers
[+] Создан пользователь tester1
[=] Группа testers уже существует
[+] tester1 добавлен в группу testers
[+] Создан пользователь tester2
[=] Группа testers уже существует
[+] tester2 добавлен в группу testers
[=] Группа developers уже существует
[+] tester2 добавлен в группу developers
Готово.
```

Проверка:

```bash
id dev1 tester1 tester2
getent group developers testers
```

```text
uid=1004(dev1) gid=1006(dev1) группы=1006(dev1),1004(developers)
uid=1005(tester1) gid=1007(tester1) группы=1007(tester1),1005(testers)
uid=1006(tester2) gid=1008(tester2) группы=1008(tester2),1004(developers),1005(testers)
developers:x:1004:admin,dev1,tester2
testers:x:1005:user2,user1,tester1,tester2
```

Повторный запуск скрипта на тех же данных:

```text
[=] Пользователь dev1 уже существует
[=] Группа developers уже существует
[+] dev1 добавлен в группу developers
...
Готово.
```

Ошибок и дубликатов нет. После проверки временные пользователи `dev1`, `tester1`, `tester2` удалены (`sudo userdel -r ...`).

---

## Итоговое состояние системы

```text
$ getent passwd admin user1 user2
admin:x:1001:1001::/home/admin:/bin/sh
user1:x:1002:1002::/home/user1:/bin/sh
user2:x:1003:1003::/home/user2:/bin/sh

$ groups admin user1 user2
admin : admin developers
user1 : user1 testers
user2 : user2 testers

$ sudo passwd -S user1; sudo passwd -S user2
user1 P 2026-12-23 0 99999 7 -1
user2 L 2026-12-02 0 99999 7 -1

$ sudo stat -c '%A %a %U:%G %n' /home/admin /home/admin/data /home/admin/logs
drwxr-x--- 750 admin:developers /home/admin
drwx------ 700 admin:admin /home/admin/data
drwxrws--- 2770 admin:developers /home/admin/logs
```

## Вывод

В ходе работы созданы учётные записи `admin`, `user1`, `user2` и группы `developers`, `testers`; настроены права на каталоги `/home/admin/data` (только `admin`) и `/home/admin/logs` (чтение/запись для группы `developers` с setgid-битом и проходом через домашний каталог `750`); изучены команды `useradd`, `usermod`, `groupadd`, `passwd`, `chown`, `chmod`; выполнен сброс пароля `user1` и блокировка `user2`; рассмотрены `who`, `w`, `last`; написан и проверен идемпотентный bash-скрипт, создающий пользователей и группы из текстового файла.
