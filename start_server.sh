#!/usr/bin/env bash
set -euo pipefail

# MODE: "interactive" (default) or "auto"
MODE="${MODE:-interactive}"
# For auto mode, how many seconds to wait before sending confirmation
AUTO_WAIT="${AUTO_WAIT:-20}"
# What to send in auto mode: "\n" for ENTER or "y\n" for explicit 'y'
AUTO_SEND="${AUTO_SEND:-\n}"

echo "🤖 Запуск VK Tunnel сервера (MODE=$MODE)"
echo "📁 Директория: $(pwd)"

if ! command -v vk-tunnel >/dev/null 2>&1; then
  echo "❌ vk-tunnel не найден в PATH. Установите и повторите."
  exit 1
fi

echo "🔄 Запускаем src.server..."
python3 -m src.server >> server.log 2>&1 &
SERVER_PID=$!
sleep 2

start_vk_tunnel_fg() {
  # Start vk-tunnel in foreground (accepts interactive input)
  echo "🌐 Запускаю vk-tunnel в foreground (интерактивный)."
  vk-tunnel --insecure=1 --http-protocol=https --ws-protocol=ws --ws-origin=0 --host=127.0.0.1 --port=8080 2>&1 | tee -a tunnel.log
}

start_vk_tunnel_bg() {
  # Start vk-tunnel in background (no stdin)
  echo "🌐 Запускаю vk-tunnel в background."
  nohup vk-tunnel --insecure=1 --http-protocol=https --ws-protocol=ws --ws-origin=0 --host=127.0.0.1 --port=8080 >> tunnel.log 2>&1 &
  TUNNEL_PID=$!
}

start_vk_tunnel_auto_confirm() {
  # Start vk-tunnel and feed delayed confirmation into its stdin.
  echo "🌐 Запускаю vk-tunnel с авто-подтверждением через ${AUTO_WAIT}s."
  # feeder produces confirmation after AUTO_WAIT seconds
  (
    sleep "$AUTO_WAIT"
    # Use printf with -v expansion to handle newline literal
    printf "%b" "$AUTO_SEND"
  ) | vk-tunnel --insecure=1 --http-protocol=https --ws-protocol=ws --ws-origin=0 --host=127.0.0.1 --port=8080 2>&1 | tee -a tunnel.log &
  TUNNEL_PID=$!
}

# ================= helpers (unchanged) =================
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
# ======================================================

: > tunnel.log

# Launch according to mode
if [ "$MODE" = "interactive" ]; then
  # interactive: run in foreground so user can press y/ENTER manually
  start_vk_tunnel_fg &
  TUNNEL_PID=$!
elif [ "$MODE" = "auto" ]; then
  # auto: send confirmation after AUTO_WAIT seconds
  # AUTO_SEND must be a literal like $'y\n' or $'\n' when exported; here we support \n notation
  start_vk_tunnel_auto_confirm
else
  echo "❌ Unknown MODE='$MODE' (allowed: interactive, auto)"
  exit 2
fi

# Try to extract WSS
WSS_URL=""
if WSS_URL=$(extract_wss_retry 30); then
  if copy_to_clipboard "$WSS_URL"; then
    COPIED_MSG="(скопирован в буфер обмена)"
  else
    COPIED_MSG="(не удалось скопировать: установите xclip/xsel/wl-clipboard/termux-clipboard-set)"
  fi
  echo ""
  echo "============================================================="
  echo "🎉 СЕРВЕР ЗАПУЩЕН"
  echo "🔗 WSS: $WSS_URL ${COPIED_MSG:-}"
  echo "📡 Локально слушаем ws://127.0.0.1:8080"
  echo "⏹️  Для остановки нажмите Ctrl+C"
  echo "============================================================="
else
  echo "❌ Не удалось получить WSS URL за 30с"
  tail -n 200 tunnel.log || true
fi

# Watchdog variables
LAST_TUNNEL_SIZE=$(wc -c < tunnel.log 2>/dev/null || echo 0)
LAST_SERVER_SIZE=$(wc -c < server.log 2>/dev/null || echo 0)
LAST_CHANGE=$(date +%s)
IDLE_LIMIT=30

cleanup() {
  echo
  echo "⏹️  Останавливаем..."
  kill $SERVER_PID ${TUNNEL_PID:-} 2>/dev/null || true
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
    kill ${TUNNEL_PID:-} 2>/dev/null || true
    sleep 2
    : > tunnel.log

    # restart according to selected mode
    if [ "$MODE" = "interactive" ]; then
      start_vk_tunnel_fg &
      TUNNEL_PID=$!
    else
      start_vk_tunnel_auto_confirm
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
