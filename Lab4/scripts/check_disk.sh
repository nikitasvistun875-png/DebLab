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
