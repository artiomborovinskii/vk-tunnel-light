#!/data/data/com.termux/files/usr/bin/bash
# Скрипт запуска vk-tunnel-light на одном устройстве (Termux)
# Порядок: server.py → vk-tunnel → client.py

set -euo pipefail

# Проверка наличия tmux и vk-tunnel
if ! command -v tmux >/dev/null 2>&1; then
  echo "❌ Не найден tmux. Установите: pkg install tmux"
  exit 1
fi
if ! command -v vk-tunnel >/dev/null 2>&1; then
  echo "❌ Не найден vk-tunnel в PATH. Установите и повторите."
  exit 1
fi

# Убиваем старые процессы (чтобы не мешали)
pkill -f "python3 -m src.server" 2>/dev/null || true
pkill -f "vk-tunnel" 2>/dev/null || true
pkill -f "python3 -m src.client" 2>/dev/null || true

# Чистим старые tmux-сессии (если существуют)
for s in vkserv vktun vkcli; do
  tmux has-session -t "$s" 2>/dev/null && tmux kill-session -t "$s" 2>/dev/null || true
done

# Запускаем сервер (локальный шлюз)
echo "🔄 Запускаем src.server..."
tmux new-session -d -s vkserv "python3 -m src.server"

# Дадим 2 секунды на запуск
sleep 2

# Запускаем vk-tunnel (поднимает публичный wss/https)
echo "🌐 Запускаем vk-tunnel..."
tmux new-session -d -s vktun "vk-tunnel --host=127.0.0.1 --port=8080 --ws-protocol=wss --http-protocol=https"

# Дадим 5 секунд, чтобы vk-tunnel вывел wss-адрес
sleep 5

# Считываем последний выданный wss-адрес из лога tmux
WSS_URL=$(tmux capture-pane -t vktun -p | grep -o "wss://[a-zA-Z0-9.-]*tunnel.vk-apps.com/" | tail -n1 || true)

if [ -z "${WSS_URL:-}" ]; then
  echo "[ERR] vk-tunnel не вернул wss-адрес."
  echo "Посмотрите логи: tmux attach -t vktun"
  exit 1
fi

echo "[OK] Найден wss-адрес: $WSS_URL"

# Запускаем client.py (SOCKS5 на 127.0.0.1:1080)
echo "🚀 Запускаем клиента..."
tmux new-session -d -s vkcli "python3 -m src.client --wss $WSS_URL"

sleep 2

echo "[DONE] Всё запущено!"
echo "SOCKS5 доступен: socks5://127.0.0.1:1080"
echo "Полезные команды:"
echo "  tmux attach -t vkserv   # логи сервера"
echo "  tmux attach -t vktun    # логи vk-tunnel"
echo "  tmux attach -t vkcli    # логи клиента"
echo "  tmux kill-session -t vkserv; tmux kill-session -t vktun; tmux kill-session -t vkcli  # остановить всё"
