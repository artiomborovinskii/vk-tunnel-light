#!/usr/bin/env bash
set -euo pipefail

echo "🤖 Запуск VK Tunnel сервера"
echo "📁 Директория: $(pwd)"

# Проверяем наличие vk-tunnel
if ! command -v vk-tunnel >/dev/null 2>&1; then
  echo "❌ vk-tunnel не найден в PATH. Установите и повторите."
  exit 1
fi

# Запускаем сервер в фоне (лог пишем в server.log)
echo "🔄 Запускаем src.server..."
python3 -m src.server >> server.log 2>&1 &
SERVER_PID=$!
sleep 2

# ============ ОПРЕДЕЛЕНИЕ ПУТИ К КОНФИГУ VK-TUNNEL ============
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*)
    VK_TUNNEL_CONFIG_FILE="$USERPROFILE/.config/configstore/@vkontakte/vk-tunnel.json"
    ;;
  *)
    VK_TUNNEL_CONFIG_FILE="$HOME/.config/configstore/@vkontakte/vk-tunnel.json"
    ;;
esac
# =============================================================

start_vk_tunnel() {
  echo "🌐 Запускаем vk-tunnel..."

  if [ ! -f "$VK_TUNNEL_CONFIG_FILE" ]; then
    echo "🆕 Первый запуск: ждём 5 сек и отправляем 'y' для подтверждения..."
    {
      sleep 5
      echo "y"
    } | vk-tunnel --insecure=1 --http-protocol=https --ws-protocol=ws --ws-origin=0 --host=127.0.0.1 --port=8080 >> tunnel.log 2>&1 &
  else
    echo "✅ Конфиг найден — запускаем без подтверждения."
    vk-tunnel --insecure=1 --http-protocol=https --ws-protocol=ws --ws-origin=0 --host=127.0.0.1 --port=8080 >> tunnel.log 2>&1 &
  fi

  TUNNEL_PID=$!
}

extract_wss_once() {
  # Ищем последний URL ws/wss, содержащий домен tunnel.vk-apps.com
  # Пример строк vk-tunnel: "wss: https://..." и "wss: wss://..."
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

# Стартуем vk-tunnel и ждём появления WSS до 30 cекунд
: > tunnel.log
start_vk_tunnel

WSS_URL=""
if ! WSS_URL=$(extract_wss_retry 30); then
  echo "❌ Не удалось получить WSS URL за 30с"
  echo "Лог vk-tunnel (последние 200 строк):"
  tail -n 200 tunnel.log || true
else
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
fi

# Watchdog: перезапуск vk-tunnel при отсутствии новых строк > 30 сек
LAST_TUNNEL_SIZE=$(wc -c < tunnel.log 2>/dev/null || echo 0)
LAST_SERVER_SIZE=$(wc -c < server.log 2>/dev/null || echo 0)
LAST_CHANGE=$(date +%s)
IDLE_LIMIT=30

cleanup() {
  echo
  echo "⏹️  Останавливаем..."
  kill $SERVER_PID $TUNNEL_PID 2>/dev/null || true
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
    # Пришло что-то новое — пробуем обновить WSS, если ранее его не было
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

  # Нет новых байт ни в tunnel.log, ни в server.log
  if [ $((NOW - LAST_CHANGE)) -ge $IDLE_LIMIT ]; then
    echo "⚠️  Нет новых событий более ${IDLE_LIMIT}с — перезапуск vk-tunnel..."
    kill $TUNNEL_PID 2>/dev/null || true
    sleep 2
    : > tunnel.log
    start_vk_tunnel
    # Ждём новый WSS до 30с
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
done    if [ -n "$w" ]; then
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

# Стартуем vk-tunnel и ждём появления WSS до 30 cекунд
: > tunnel.log
start_vk_tunnel

WSS_URL=""
if ! WSS_URL=$(extract_wss_retry 30); then
  echo "❌ Не удалось получить WSS URL за 30с"
  echo "Лог vk-tunnel (последние 200 строк):"
  tail -n 200 tunnel.log || true
else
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
fi

# Watchdog: перезапуск vk-tunnel при отсутствии новых строк > 30 сек
LAST_TUNNEL_SIZE=$(wc -c < tunnel.log 2>/dev/null || echo 0)
LAST_SERVER_SIZE=$(wc -c < server.log 2>/dev/null || echo 0)
LAST_CHANGE=$(date +%s)
IDLE_LIMIT=30

cleanup() {
  echo
  echo "⏹️  Останавливаем..."
  kill $SERVER_PID $TUNNEL_PID 2>/dev/null || true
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
    # Пришло что-то новое — пробуем обновить WSS, если ранее его не было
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

  # Нет новых байт ни в tunnel.log, ни в server.log
  if [ $((NOW - LAST_CHANGE)) -ge $IDLE_LIMIT ]; then
    echo "⚠️  Нет новых событий более ${IDLE_LIMIT}с — перезапуск vk-tunnel..."
    kill $TUNNEL_PID 2>/dev/null || true
    sleep 2
    : > tunnel.log
    start_vk_tunnel
    # Ждём новый WSS до 30с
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
