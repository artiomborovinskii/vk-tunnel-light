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
pip install -r requirements.txt
```

3. **Убедитесь, что vk-tunnel установлен:**
```bash
vk-tunnel --version
```

## Быстрый запуск

Используйте скрипт `scripts/start.sh` для автоматического запуска:

```bash
chmod +x scripts/start.sh
./scripts/start.sh
```

Скрипт автоматически:
- Генерирует новый AES ключ
- Запускает server.py
- Запускает vk-tunnel
- Запускает client.py
- Создает SOCKS5 прокси на `127.0.0.1:1080`

## Конфигурация

Основные настройки находятся в `config_light.py`:

```python
CONFIG = {
    "aes_key_hex": "0123456789abcdef0123456789abcdef",  # 32 hex символа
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
3. **Тестирование** можно провести с помощью `tests/test_proxy.py`:
```bash
python tests/test_proxy.py
```

## Структура проекта

```
vk-tunnel-light/
├── src/                          # Исходный код
│   ├── __init__.py              # Пакет инициализация
│   ├── client.py                 # SOCKS5 клиент
│   ├── server.py                 # WebSocket сервер
│   ├── config_light.py           # Конфигурация системы
│   └── crypto_aead_light.py      # AES-GCM шифрование
├── tests/                        # Тесты
│   ├── __init__.py
│   └── test_proxy.py             # Тест прокси
├── scripts/                      # Скрипты
│   └── start.sh                  # Скрипт автоматического запуска
├── docs/                         # Документация
├── run_server.py                 # Точка входа для сервера
├── run_client.py                 # Точка входа для клиента
├── requirements.txt              # Python зависимости
├── .gitignore                   # Git исключения
├── LICENSE                      # Лицензия
└── README.md                    # Документация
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
