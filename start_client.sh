#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<EOF
Usage: ./start_client.sh --wss <WSS_URL>
       ./start_client.sh --from-clipboard

Options:
  --wss URL           Указать WSS URL явно
  --from-clipboard    Взять WSS из буфера (termux-clipboard-get/xclip/xsel)
EOF
}

WSS=""
FROM_CLIP=0
while [ $# -gt 0 ]; do
  case "$1" in
    --wss)
      shift; WSS="${1:-}" || true; shift || true;;
    --from-clipboard)
      FROM_CLIP=1; shift;;
    -h|--help)
      usage; exit 0;;
    *)
      echo "Неизвестный аргумент: $1"; usage; exit 1;;
  esac
done

if [ $FROM_CLIP -eq 1 ]; then
  if command -v termux-clipboard-get >/dev/null 2>&1; then
    WSS=$(termux-clipboard-get | tr -d '\r\n')
  elif command -v xclip >/dev/null 2>&1; then
    WSS=$(xclip -o -selection clipboard | tr -d '\r\n')
  elif command -v xsel >/dev/null 2>&1; then
    WSS=$(xsel --clipboard --output | tr -d '\r\n')
  else
    echo "❌ Не найден инструмент для чтения из буфера. Установите termux-clipboard-get/xclip/xsel, или используйте --wss"; exit 1
  fi
fi

if [ -z "${WSS:-}" ]; then
  echo "❌ Не указан WSS. Используйте --wss или --from-clipboard"; usage; exit 1
fi

# Валидация формата
case "$WSS" in
  wss://*|ws://*) ;;
  *) echo "❌ Некорректный WSS URL: $WSS"; exit 1;;
 esac

# Запуск клиента
echo "🚀 Запуск клиента с $WSS"
python3 -m src.client --wss "$WSS"
