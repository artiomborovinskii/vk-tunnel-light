import requests
import socks
import socket

# Настроить SOCKS5 прокси
socks.set_default_proxy(socks.SOCKS5, "127.0.0.1", 1080)
socket.socket = socks.socksocket

# Тестовый запрос
response = requests.get('https://ifconfig.me')
print("Your IP:", response.text)