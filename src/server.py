#!/usr/bin/env python3
# ws_gateway_light.py
import asyncio, json, socket, logging, os
import websockets
import lz4.frame

from .config_light import CONFIG
from .crypto_aead_light import aead_seal, aead_open

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s [gw] %(message)s")
log = logging.getLogger("gw")

KEY = bytes.fromhex(CONFIG["aes_key_hex"])

def unpack_udp_packet(data: bytes) -> tuple[str, int, bytes] | None:
    try:
        # RSV (2), FRAG (1) are ignored
        atyp = data[3]
        if atyp == 0x01: # IPv4
            addr = socket.inet_ntop(socket.AF_INET, data[4:8])
            port = int.from_bytes(data[8:10], 'big')
            payload = data[10:]
            return addr, port, payload
        elif atyp == 0x03: # Domain
            ln = data[4]
            addr = data[5:5+ln].decode('utf-8', 'ignore')
            port = int.from_bytes(data[5+ln:5+ln+2], 'big')
            payload = data[5+ln+2:]
            return addr, port, payload
        elif atyp == 0x04: # IPv6
            addr = socket.inet_ntop(socket.AF_INET6, data[4:20])
            port = int.from_bytes(data[20:22], 'big')
            payload = data[22:]
            return addr, port, payload
    except Exception:
        pass
    return None

def pack_udp_packet(addr: str, port: int, data: bytes) -> bytes:
    # SOCKS5 UDP request header: RSV(2), FRAG(1), ATYP(1), ADDR, PORT(2)
    try:
        addr_bytes = socket.inet_pton(socket.AF_INET, addr)
        atyp = b'\x01'
    except OSError:
        try:
            addr_bytes = socket.inet_pton(socket.AF_INET6, addr)
            atyp = b'\x04'
        except OSError:
            addr_bytes = addr.encode('utf-8')
            atyp = b'\x03' + len(addr_bytes).to_bytes(1, 'big')

    return b'\x00\x00\x00' + atyp + addr_bytes + port.to_bytes(2, 'big') + data

class UdpServerProtocol(asyncio.DatagramProtocol):
    def __init__(self, ws: websockets.WebSocketServerProtocol):
        self.ws = ws
        self.transport = None
        super().__init__()

    def connection_made(self, transport: asyncio.DatagramTransport):
        self.transport = transport

    def datagram_received(self, data: bytes, addr: tuple[str, int]):
        if self.ws.closed:
            return

        try:
            packed_data = pack_udp_packet(addr[0], addr[1], data)
            compressed = lz4.frame.compress(packed_data, block_linked=True)
            encrypted = aead_seal(KEY, compressed)
            asyncio.create_task(self.ws.send(encrypted))
        except Exception as e:
            log.warning(f"Error sending UDP packet to client: {e}")

    def error_received(self, exc):
        log.warning(f"UDP socket error: {exc}")

    def connection_lost(self, exc):
        if not self.ws.closed:
            asyncio.create_task(self.ws.close())

async def pipe_tcp_to_ws(reader: asyncio.StreamReader, ws: websockets.WebSocketServerProtocol):
    try:
        while True:
            data = await reader.read(262144)
            if not data:
                break
            compressed = lz4.frame.compress(data, block_linked=True)
            enc = aead_seal(KEY, compressed)
            await ws.send(enc)
    except Exception:
        pass
    finally:
        try:
            await ws.close()
        except Exception:
            pass

async def pipe_ws_to_tcp(ws: websockets.WebSocketServerProtocol, writer: asyncio.StreamWriter):
    try:
        async for msg in ws:
            if isinstance(msg, (bytes, bytearray)):
                try:
                    plain = aead_open(KEY, bytes(msg))
                    decompressed = lz4.frame.decompress(plain)
                except Exception:
                    continue
                writer.write(decompressed)
                await writer.drain()
            # текстовые кадры после OPEN игнорируем
    except Exception:
        pass
    finally:
        try:
            writer.close()
            await writer.wait_closed()
        except Exception:
            pass

async def handle_ws(ws: websockets.WebSocketServerProtocol):
    peer = getattr(ws, "remote_address", None)
    log.info(f"client connected: {peer}")
    # 1) ждём OPEN (текстом)
    try:
        first = await asyncio.wait_for(ws.recv(), timeout=10)
    except Exception:
        await ws.close()
        return

    if not isinstance(first, str):
        await ws.close()
        return

    try:
        obj = json.loads(first)
        proto = obj.get("proto", "tcp")
    except (json.JSONDecodeError, AttributeError):
        await ws.close()
        return

    if proto == "tcp":
        try:
            addr, port = obj["addr"], int(obj["port"])
        except (KeyError, ValueError):
            await ws.close()
            return

        # 2) TCP подключение
        try:
            reader, writer = await asyncio.open_connection(addr, port, family=socket.AF_UNSPEC)
        except Exception as e:
            log.info(f"connect to {addr}:{port} failed: {e}")
            await ws.close()
            return

        # 3) TCP Pipes
        log.info(f"TCP pipe to {addr}:{port} established")
        t1 = asyncio.create_task(pipe_tcp_to_ws(reader, ws))
        t2 = asyncio.create_task(pipe_ws_to_tcp(ws, writer))
        try:
            await asyncio.gather(t1, t2)
        finally:
            log.info(f"TCP pipe to {addr}:{port} disconnected")
    elif proto == "udp":
        loop = asyncio.get_running_loop()
        try:
            transport, protocol = await loop.create_datagram_endpoint(
                lambda: UdpServerProtocol(ws),
                local_addr=('0.0.0.0', 0)
            )
            log.info(f"UDP association established")
        except Exception as e:
            log.error(f"Failed to create UDP endpoint: {e}")
            await ws.close()
            return

        try:
            async for msg in ws:
                if isinstance(msg, (bytes, bytearray)):
                    try:
                        decrypted = aead_open(KEY, bytes(msg))
                        decompressed = lz4.frame.decompress(decrypted)
                        unpacked = unpack_udp_packet(decompressed)
                        if unpacked:
                            addr, port, payload = unpacked
                            transport.sendto(payload, (addr, port))
                    except Exception:
                        continue # Ignore malformed packets
        except websockets.exceptions.ConnectionClosed:
            pass
        finally:
            log.info(f"UDP association ended")
            transport.close()
    else:
        log.warning(f"unsupported protocol: {proto}")
        await ws.close()

async def main():
    host = CONFIG["server"]["host"]
    port = CONFIG["server"]["port"]
    log.info(f"listening ws://{host}:{port}")
    async with websockets.serve(handle_ws, host, port, max_size=2**22, ping_interval=20, ping_timeout=20, compression=None):
        await asyncio.Future()

if __name__ == "__main__":
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        pass
