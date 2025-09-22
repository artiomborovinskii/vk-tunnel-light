# config_light.py
CONFIG = {
    "aes_key_hex": "177775dccf3bce796bb5cfa87f5ecd12",  # 32 hex, заменить! Ичпользуйте openssl rand -hex 16 и создайте свой ключ!
    "server": {
        "host": "127.0.0.1",
        "port": 8080
    },
    "client": {
        "socks_host": "127.0.0.1",
        "socks_port": 1080
    }
}
