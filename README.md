# VK Tunnel Light

Легковесная система туннелирования трафика через VK Tunnel с шифрованием AES-GCM.

## Описание

Этот проект создает SOCKS5 прокси-сервер, который туннелирует трафик через VK Tunnel с использованием WebSocket соединения и AES-GCM шифрования.

## Требования

- Python 3.7+
- vk-tunnel (установлен и доступен в PATH)

## Установка и запуск

1. **Клонируйте репозиторий:**
```bash
git clone https://github.com/C0deRonin/vk-tunnel-light.git
cd vk-tunnel-light
```

2. **Установите зависимости:**
```bash
pip install -r requirements.txt
```

3. Раздельный запуск (сервер и клиент на разных устройствах)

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

## Использование

После запуска системы:
- **SOCKS5 прокси** будет доступен на `127.0.0.1:1080`
- **Настройте ваше приложение** для использования SOCKS5 прокси
- **Тестирование** можно провести с помощью `python tests/test_proxy.py`

## Структура проекта

```
vk-tunnel-light/
├── src/                          # Исходный код
│   ├── client.py                 # SOCKS5 клиент
│   ├── server.py                 # WebSocket сервер
│   ├── config_light.py           # Конфигурация системы
│   └── crypto_aead_light.py      # AES-GCM шифрование
├── tests/                        # Тесты
│   └── test_proxy.py             # Тест прокси
├── start.sh                      # Скрипт автоматического запуска
├── start_server.sh               # Запуск только сервера + vk-tunnel
├── start_client.sh               # Запуск только клиента
├── requirements.txt              # Python зависимости
├── LICENSE                       # Лицензия
└── README.md                     # Документация
```

## Безопасность

- Все данные шифруются с помощью AES-GCM
- Ключ генерируется автоматически при каждом запуске
- Поддерживается аутентификация через VK Tunnel

## Остановка

Для остановки системы нажмите `Ctrl+C` в терминале, где запущен `start.sh`.

## Лицензия

Этот проект распространяется под лицензией MIT.