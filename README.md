# VK Tunnel Light

Легковесная система туннелирования трафика через VK Tunnel с шифрованием AES-GCM.

## Описание

Этот проект создает SOCKS5 прокси-сервер, который туннелирует трафик через VK Tunnel с использованием WebSocket соединения и AES-GCM шифрования. Система состоит из трех компонентов:

- **server.py** - WebSocket сервер, принимающий соединения от клиента
- **client.py** - SOCKS5 прокси-сервер, который подключается к серверу через WebSocket
- **start.sh** - скрипт автоматического запуска всей системы

## Требования

### Системные требования
- Python 3.7+
- vk-tunnel (установлен и доступен в PATH)
- Linux/Unix система (или WSL на Windows)

### Python зависимости
```bash
pip install websockets pycryptodome requests pysocks
```

## Установка

1. **Клонируйте репозиторий:**
```bash
git clone https://github.com/ishukov65/vk-tunnel-light.git
cd vk-tunnel-light
```

2. **Установите зависимости:**
```bash
pip install websockets pycryptodome requests pysocks
```

3. **Убедитесь, что vk-tunnel установлен:**
```bash
vk-tunnel --version
```

## Быстрый запуск

Используйте скрипт `start.sh` для автоматического запуска:

```bash
chmod +x start.sh
./start.sh
```

Скрипт автоматически:
- Генерирует новый AES ключ
- Запускает server.py
- Запускает vk-tunnel
- Запускает client.py
- Создает SOCKS5 прокси на `127.0.0.1:1080`

## Ручной запуск

Если нужно запустить компоненты отдельно:

1. **Запустите сервер:**
```bash
python server.py
```

2. **В другом терминале запустите vk-tunnel:**
```bash
vk-tunnel --insecure=1 --http-protocol=http --ws-protocol=ws --ws-origin=0 --host=127.0.0.1 --port=8080
```

3. **В третьем терминале запустите клиент:**
```bash
python client.py --wss wss://<vk-tunnel-url>/
```

## Конфигурация

Основные настройки находятся в `config_light.py`:

```python
CONFIG = {
    "aes_key_hex": "f8a678917d86f764c320d00526d0630c",  # 32 hex символа
    "server": {
        "host": "127.0.0.1",
        "port": 8080
    },
    "client": {
        "socks_host": "127.0.0.1",
        "socks_port": 1080
    }
}
```

### Генерация нового ключа
Для генерации нового AES ключа:
```bash
python -c "import secrets; print(secrets.token_hex(16))"
```

## Использование

После запуска системы:

1. **SOCKS5 прокси** будет доступен на `127.0.0.1:1080`
2. **Настройте ваше приложение** для использования SOCKS5 прокси
3. **Тестирование** можно провести с помощью `test_proxy.py`:
```bash
python test_proxy.py
```

## Структура проекта

```
vk-light/
├── start.sh              # Скрипт автоматического запуска
├── config_light.py       # Конфигурация системы
├── server.py             # WebSocket сервер
├── client.py             # SOCKS5 клиент
├── crypto_aead_light.py  # AES-GCM шифрование
├── test_proxy.py         # Тест прокси
└── README.md             # Документация
```

## Безопасность

- Все данные шифруются с помощью AES-GCM
- Ключ генерируется автоматически при каждом запуске
- Поддерживается аутентификация через VK Tunnel

## Устранение неполадок

### Проблемы с vk-tunnel
- Убедитесь, что vk-tunnel установлен и доступен в PATH
- Проверьте, что порт 8080 свободен

### Проблемы с Python зависимостями
```bash
pip install --upgrade websockets pycryptodome requests pysocks
```

### Проблемы с портами
- Убедитесь, что порты 8080 и 1080 свободны
- Измените порты в `config_light.py` при необходимости

## Остановка

Для остановки системы нажмите `Ctrl+C` в терминале, где запущен `start.sh`, или остановите процессы вручную:

```bash
pkill -f "python server.py"
pkill -f "python client.py"
pkill -f "vk-tunnel"
```

## Лицензия

Этот проект распространяется под лицензией MIT.
