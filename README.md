# VK Tunnel Light

Легковесная система туннелирования трафика через VK Tunnel с шифрованием AES-GCM.

## Описание

Этот проект создает SOCKS5 прокси-сервер, который туннелирует трафик через VK Tunnel с использованием WebSocket соединения и AES-GCM шифрования.

## Требования

- Python 3.7+
- vk-tunnel (установлен и доступен в PATH)

## Установка

```bash
git clone https://github.com/C0deRonin/vk-tunnel-light.git
cd vk-tunnel-light
pip install -r requirements.txt
```

## Раздельный запуск (сервер и клиент на разных устройствах)

- Сервер (ПК/сервер):
```bash
chmod +x start_server.sh
./start_server.sh
# Скрипт выведет WSS и попытается скопировать его в буфер обмена
```

- Клиент (Termux/другое):
```bash
chmod +x start_client.sh
./start_client.sh --from-clipboard    # взять WSS из буфера
# или
./start_client.sh --wss wss://<...>
```

## Один телефон (Termux)

```bash
pkg install tmux -y
chmod +x start_one_device.sh
./start_one_device.sh
# Скрипт сам поднимет src.server → vk-tunnel → src.client и вытащит WSS
```

После запуска:
- **SOCKS5 прокси** доступен на `127.0.0.1:1080`

## Структура проекта

```
vk-tunnel-light/
├── src/
│   ├── client.py
│   ├── server.py
│   ├── config_light.py
│   └── crypto_aead_light.py
├── tests/
│   └── test_proxy.py
├── start_server.sh       # Сервер + vk-tunnel, копирует WSS
├── start_client.sh       # Клиент (по WSS из буфера/аргумента)
├── start_one_device.sh   # Всё на одном устройстве (Termux)
├── requirements.txt
├── LICENSE
└── README.md
```

## Безопасность

- Все данные шифруются с помощью AES-GCM
- Ключ генерируется автоматически при каждом запуске
- Поддерживается аутентификация через VK Tunnel

## Остановка

Для остановки системы нажмите `Ctrl+C` в терминале, где запущен `start.sh`.

## Лицензия

Этот проект распространяется под лицензией MIT.