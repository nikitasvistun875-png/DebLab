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
