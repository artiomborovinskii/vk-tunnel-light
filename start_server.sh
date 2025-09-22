#!/usr/bin/env bash
set -euo pipefail

echo "🤖 Запуск VK Tunnel сервера"
echo "📁 Директория: $(pwd)"

# Проверяем наличие vk-tunnel
if ! command -v vk-tunnel >/dev/null 2>&1; then
  echo "❌ vk-tunnel не найден в PATH. Установите и повторите."
  exit 1
fi

# Запускаем сервер в фоне
echo "🔄 Запускаем src.server..."
python3 -m src.server &
SERVER_PID=$!
sleep 2

# Запускаем vk-tunnel в фоне и получаем URL
echo "🌐 Запускаем vk-tunnel..."
# Локально подключаемся по обычному HTTP/WS к нашему серверу (без TLS)
vk-tunnel --http-protocol=https --ws-protocol=ws --host=127.0.0.1 --port=8080 > tunnel.log 2>&1 &
TUNNEL_PID=$!
sleep 5

# Извлекаем URL из лога (поддержка wss:// или ws://)
WSS_URL=$(grep -oE "wss?://[a-zA-Z0-9.-]*tunnel\.vk-apps\.com/" tunnel.log | head -1 || true)
if [ -z "${WSS_URL:-}" ]; then
  echo "❌ Не удалось получить WSS URL"
  echo "Лог vk-tunnel:"
  sed -n '1,200p' tunnel.log
  kill $SERVER_PID $TUNNEL_PID 2>/dev/null || true
  exit 1
fi

# Копирование в буфер обмена (лучшее из доступных)
copy_to_clipboard() {
  data="$1"
  if command -v termux-clipboard-set >/dev/null 2>&1; then
    printf "%s" "$data" | termux-clipboard-set && return 0
  fi
  if command -v wl-copy >/dev/null 2>&1; then
    printf "%s" "$data" | wl-copy && return 0
  fi
  if command -v xclip >/dev/null 2>&1; then
    printf "%s" "$data" | xclip -selection clipboard && return 0
  fi
  if command -v xsel >/dev/null 2>&1; then
    printf "%s" "$data" | xsel --clipboard --input && return 0
  fi
  if command -v pbcopy >/dev/null 2>&1; then
    printf "%s" "$data" | pbcopy && return 0
  fi
  if command -v clip >/dev/null 2>&1; then
    printf "%s" "$data" | clip && return 0
  fi
  return 1
}

if copy_to_clipboard "$WSS_URL"; then
  COPIED_MSG="(скопирован в буфер обмена)"
else
  COPIED_MSG="(не удалось скопировать: установите xclip/xsel/wl-clipboard/termux-clipboard-set)"
fi

echo ""
echo "============================================================="
echo "🎉 СЕРВЕР ЗАПУЩЕН"
echo "🔗 WSS: $WSS_URL $COPIED_MSG"
echo "📡 Локально слушаем ws://127.0.0.1:8080"
echo "⏹️  Для остановки нажмите Ctrl+C"
echo "============================================================="

trap 'echo; echo "⏹️  Останавливаем..."; kill $SERVER_PID $TUNNEL_PID 2>/dev/null || true; echo "✅ Процессы остановлены"; exit 0' INT TERM

# Ждем Ctrl+C
wait
