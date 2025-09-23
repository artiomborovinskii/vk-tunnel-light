#!/usr/bin/env bash
set -euo pipefail
set -E

# MODE: "interactive" (default) or "auto"
MODE="${MODE:-auto}"
# For auto mode, how many seconds to wait before sending confirmation
AUTO_WAIT="${AUTO_WAIT:-20}"
# What to send in auto mode — MUST be ENTER (\n) after browser approval
AUTO_SEND="${AUTO_SEND:-$'\n'}"

echo "🤖 Запуск VK Tunnel сервера (MODE=$MODE)"
echo "📁 Директория: $(pwd)"
echo "⏱️  AUTO_WAIT=$AUTO_WAIT, AUTO_SEND='$AUTO_SEND'"

if ! command -v vk-tunnel >/dev/null 2>&1; then
  echo "❌ vk-tunnel не найден в PATH. Установите и повторите."
  exit 1
fi

echo "🔄 Запускаем src.server..."
python3 -m src.server >> server.log 2>&1 &
SERVER_PID=$!
sleep 2

# ==================== Tunnel Starters ====================

start_vk_tunnel_fg() {
  echo "🌐 Запускаю vk-tunnel в foreground (интерактивный)."
  vk-tunnel --insecure=1 --http-protocol=https --ws-protocol=ws --ws-origin=0 --host=127.0.0.1 --port=8080 2>&1 | tee -a tunnel.log
}

start_vk_tunnel_auto_confirm() {
  echo "🌐 Запускаю vk-tunnel с авто-подтверждением через ${AUTO_WAIT}s."

  # Validate AUTO_SEND
  if ! printf "%b" "$AUTO_SEND" >/dev/null 2>&1; then
    echo "⚠️  Некорректный AUTO_SEND. Использую \$'\\n' по умолчанию."
    AUTO_SEND=$'\n'
  fi

  (
    sleep "$AUTO_WAIT"
    printf "%b" "$AUTO_SEND"
  ) | vk-tunnel --insecure=1 --http-protocol=https --ws-protocol=ws --ws-origin=0 --host=127.0.0.1 --port=8080 2>&1 | tee -a tunnel.log
}

# ==================== Helpers ====================

extract_wss_once() {
  grep -Eo '(ws|wss)://[^[:space:]]+' tunnel.log | grep -E 'tunnel\.vk-apps\.com' | tail -n1 || true
}

extract_wss_retry() {
  local tries=${1:-30}
  local w=""
  for _ in $(seq 1 "$tries"); do
    w=$(extract_wss_once)
    if [ -n "$w" ]; then
      echo "$w"; return 0
    fi
    sleep 1
  done
  return 1
}

extract_oauth_url() {
  grep -o 'https://oauth.vk.ru/code_auth?[^[:space:]]*' tunnel.log | tail -n1 || true
}

copy_to_clipboard() {
  data="$1"
  if [ -z "${data}" ]; then return 1; fi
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

# ==================== Main ====================

: > tunnel.log

# Launch according to mode
if [ "$MODE" = "interactive" ]; then
  echo "⌨️  Режим: интерактивный — следите за консолью."
  start_vk_tunnel_fg
  TUNNEL_PID=""
elif [ "$MODE" = "auto" ]; then
  echo "🚀 Режим: автоматический — ждём подтверждения в браузере..."

  MAX_RETRIES=5
  retry_count=0
  WSS_URL=""

  while [ -z "$WSS_URL" ] && [ $retry_count -lt $MAX_RETRIES ]; do
    retry_count=$((retry_count + 1))
    echo ""
    echo "🔁 Попытка $retry_count из $MAX_RETRIES"

    : > tunnel.log

    # Start tunnel in background so we can monitor log for OAuth URL
    start_vk_tunnel_auto_confirm &
    TUNNEL_PID=$!

    # Wait a bit for OAuth URL to appear
    sleep 5

    # Try to extract and show OAuth URL
    if OAUTH_URL=$(extract_oauth_url); then
      echo ""
      echo "🔑🔑🔑 ОБЯЗАТЕЛЬНОЕ ДЕЙСТВИЕ 🔑🔑🔑"
      echo "🌐 Откройте в браузере и подтвердите доступ:"
      echo "   $OAUTH_URL"
      if copy_to_clipboard "$OAUTH_URL"; then
        echo "   📋 Скопировано в буфер обмена — вставьте в браузер."
      else
        echo "   📋 Скопируйте ссылку вручную."
      fi
      echo "⏳ Скрипт автоматически продолжит через $AUTO_WAIT секунд..."
      echo ""
    else
      echo "⚠️  Не удалось извлечь OAuth URL — проверьте логи."
    fi

    # Wait for WSS URL
    if WSS_URL=$(extract_wss_retry 60); then
      echo "🎉 WSS URL получен: $WSS_URL"
      break
    else
      echo "⚠️  Таймаут ожидания WSS — перезапускаю туннель..."
      kill $TUNNEL_PID 2>/dev/null || true
      wait $TUNNEL_PID 2>/dev/null || true
      sleep 2
    fi
  done

  if [ -z "$WSS_URL" ]; then
    echo "❌ Не удалось получить WSS URL после $MAX_RETRIES попыток."
    echo "💡 Убедитесь, что вы:"
    echo "   1. Открыли ссылку в браузере"
    echo "   2. Вошли в аккаунт VK"
    echo "   3. Нажали 'Разрешить' или 'Allow'"
    echo "   4. Дождались сообщения 'Успешно' в браузере"
    tail -n 30 tunnel.log
    exit 1
  fi

else
  echo "❌ Unknown MODE='$MODE' (allowed: interactive, auto)"
  exit 2
fi

# Copy WSS to clipboard
if copy_to_clipboard "$WSS_URL"; then
  COPIED_MSG="(скопирован в буфер обмена)"
else
  COPIED_MSG="(не удалось скопировать: установите xclip/xsel/wl-clipboard/termux-clipboard-set)"
fi

echo ""
echo "============================================================="
echo "🎉 СЕРВЕР УСПЕШНО ЗАПУЩЕН"
echo "🔗 WSS: $WSS_URL ${COPIED_MSG:-}"
echo "📡 Локально слушаем ws://127.0.0.1:8080"
echo "⏹️  Для остановки нажмите Ctrl+C"
echo "============================================================="

# ==================== Watchdog ====================

LAST_TUNNEL_SIZE=$(wc -c < tunnel.log 2>/dev/null || echo 0)
LAST_SERVER_SIZE=$(wc -c < server.log 2>/dev/null || echo 0)
LAST_CHANGE=$(date +%s)
IDLE_LIMIT=30

cleanup() {
  echo
  echo "⏹️  Останавливаем..."
  [ -n "${SERVER_PID:-}" ] && kill "$SERVER_PID" 2>/dev/null || true
  [ -n "${TUNNEL_PID:-}" ] && kill "$TUNNEL_PID" 2>/dev/null || true
  echo "✅ Процессы остановлены"
  exit 0
}
trap cleanup INT TERM

while true; do
  sleep 5
  CUR_TUNNEL_SIZE=$(wc -c < tunnel.log 2>/dev/null || echo 0)
  CUR_SERVER_SIZE=$(wc -c < server.log 2>/dev/null || echo 0)
  NOW=$(date +%s)

  if [ "$CUR_TUNNEL_SIZE" -gt "$LAST_TUNNEL_SIZE" ] || [ "$CUR_SERVER_SIZE" -gt "$LAST_SERVER_SIZE" ]; then
    LAST_TUNNEL_SIZE=$CUR_TUNNEL_SIZE
    LAST_SERVER_SIZE=$CUR_SERVER_SIZE
    LAST_CHANGE=$NOW
    if [ -z "${WSS_URL:-}" ]; then
      WSS_TRY=$(extract_wss_once)
      if [ -n "$WSS_TRY" ]; then
        WSS_URL="$WSS_TRY"
        echo "🔗 Новый WSS: $WSS_URL"
        copy_to_clipboard "$WSS_URL" >/dev/null 2>&1 || true
      fi
    fi
    continue
  fi

  if [ $((NOW - LAST_CHANGE)) -ge $IDLE_LIMIT ]; then
    echo "⚠️  Нет новых событий более ${IDLE_LIMIT}с — перезапуск vk-tunnel..."
    [ -n "${TUNNEL_PID:-}" ] && kill "$TUNNEL_PID" 2>/dev/null || true
    sleep 2
    : > tunnel.log

    if [ "$MODE" = "interactive" ]; then
      start_vk_tunnel_fg &
      TUNNEL_PID=$!
    else
      start_vk_tunnel_auto_confirm &
      TUNNEL_PID=$!
    fi

    if NEW_WSS=$(extract_wss_retry 30); then
      if [ "$NEW_WSS" != "${WSS_URL:-}" ]; then
        WSS_URL="$NEW_WSS"
        echo "🔗 Обновлённый WSS: $WSS_URL"
        copy_to_clipboard "$WSS_URL" >/dev/null 2>&1 || true
      fi
    else
      echo "⚠️  Не удалось извлечь WSS после перезапуска за 30с"
    fi

    LAST_TUNNEL_SIZE=$(wc -c < tunnel.log 2>/dev/null || echo 0)
    LAST_CHANGE=$(date +%s)
  fi
done
