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
