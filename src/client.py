#!/usr/bin/env python3
import asyncio, json, socket, ssl, argparse, logging, os
from urllib.parse import urlparse
import websockets
import lz4.frame

from .config_light import CONFIG
from .crypto_aead_light import aead_seal, aead_open

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s [cli] %(message)s")
log = logging.getLogger("cli")

KEY = bytes.fromhex(CONFIG["aes_key_hex"])

def unpack_udp_packet(data: bytes) -> tuple[str, int, bytes] | None:
    try:
        atyp = data[3]
        if atyp == 0x01:
            addr = socket.inet_ntop(socket.AF_INET, data[4:8])
            port = int.from_bytes(data[8:10], 'big')
            payload = data[10:]
            return addr, port, payload
        elif atyp == 0x03:
            ln = data[4]
            addr = data[5:5+ln].decode('utf-8', 'ignore')
            port = int.from_bytes(data[5+ln:5+ln+2], 'big')
            payload = data[5+ln+2:]
            return addr, port, payload
        elif atyp == 0x04:
            addr = socket.inet_ntop(socket.AF_INET6, data[4:20])
            port = int.from_bytes(data[20:22], 'big')
            payload = data[22:]
            return addr, port, payload
    except Exception:
        pass
    return None

def pack_udp_packet(addr: str, port: int, data: bytes) -> bytes:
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

class UdpClientProtocol(asyncio.DatagramProtocol):
    def __init__(self, ws: websockets.WebSocketClientProtocol):
        self.ws = ws
        self.transport = None
        self.clients = {}
        super().__init__()

    def connection_made(self, transport: asyncio.DatagramTransport):
        self.transport = transport

    def datagram_received(self, data: bytes, addr: tuple[str, int]):
        if self.ws.closed:
            return

        # The first packet from a source address tells us where to send future packets
        if addr not in self.clients:
            self.clients[addr] = None # Value is not used, just the key

        try:
            # The SOCKS5 UDP header is stripped by the SOCKS client, so we must add it back
            unpacked = unpack_udp_packet(data)
            if unpacked:
                dest_addr, dest_port, payload = unpacked
                packed = pack_udp_packet(dest_addr, dest_port, payload)

                compressed = lz4.frame.compress(packed, block_linked=True)
                encrypted = aead_seal(KEY, compressed)
                asyncio.create_task(self.ws.send(encrypted))
        except Exception as e:
            log.warning(f"Error sending UDP packet from client: {e}")

async def forward_tcp_to_ws(reader: asyncio.StreamReader, ws: websockets.WebSocketClientProtocol):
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

async def forward_ws_to_tcp(ws: websockets.WebSocketClientProtocol, writer: asyncio.StreamWriter):
    try:
        async for msg in ws:
            if isinstance(msg, (bytes, bytearray)):
                try:
                    plain = aead_open(KEY, bytes(msg))
                    decompressed = lz4.frame.decompress(plain)
                except Exception:
                    continue
                try:
                    writer.write(decompressed)
                    await writer.drain()
                except Exception:
                    break
            # текст после OPEN игнорируем
    except Exception:
        pass

async def forward_ws_to_udp(ws: websockets.WebSocketClientProtocol, udp_protocol: UdpClientProtocol):
    try:
        async for msg in ws:
            if isinstance(msg, (bytes, bytearray)):
                try:
                    decrypted = aead_open(KEY, bytes(msg))
                    decompressed = lz4.frame.decompress(decrypted)

                    unpacked = unpack_udp_packet(decompressed)
                    if unpacked:
                        # Find the correct client to send the packet to
                        for client_addr in udp_protocol.clients.keys():
                            udp_protocol.transport.sendto(decompressed, client_addr)
                except Exception:
                    continue # Ignore malformed packets
    except websockets.exceptions.ConnectionClosed:
        pass
    finally:
        try:
            writer.close()
            await writer.wait_closed()
        except Exception:
            pass

async def handle_socks(reader: asyncio.StreamReader, writer: asyncio.StreamWriter, remote_wss: str, origin: str):
    cid = None
    try:
        # SOCKS5 greeting
        ver_nm = await reader.readexactly(2)
        ver, nmethods = ver_nm[0], ver_nm[1]
        _ = await reader.readexactly(nmethods)
        writer.write(b"\x05\x00"); await writer.drain()

        # request
        req = await reader.readexactly(4)
        ver, cmd, _, atyp = req
        if ver != 0x05 or cmd not in (0x01, 0x03): # 1=CONNECT, 3=UDP ASSOCIATE
            writer.write(b"\x05\x07\x00\x01\x00\x00\x00\x00\x00\x00"); await writer.drain(); writer.close(); return

        # WS connect kwargs
        u = urlparse(remote_wss)
        ws_kwargs = dict(max_size=2**22, ping_interval=20, ping_timeout=20, compression=None, origin=origin)
        if u.scheme == "wss":
            ws_kwargs["ssl"] = ssl.create_default_context()
        else:
            ws_kwargs["ssl"] = None

        if cmd == 0x01: # TCP CONNECT
            if atyp == 0x01:
                addr = socket.inet_ntop(socket.AF_INET, await reader.readexactly(4))
            elif atyp == 0x03:
                ln = (await reader.readexactly(1))[0]
                addr = (await reader.readexactly(ln)).decode('utf-8','ignore')
            elif atyp == 0x04:
                addr = socket.inet_ntop(socket.AF_INET6, await reader.readexactly(16))
            else:
                writer.write(b"\x05\x08\x00\x01\x00\x00\x00\x00\x00\x00"); await writer.drain(); writer.close(); return
            port = int.from_bytes(await reader.readexactly(2), 'big')

            async with websockets.connect(remote_wss, **ws_kwargs) as ws:
                open_obj = {"proto": "tcp", "addr": addr, "port": port}
                await ws.send(json.dumps(open_obj, separators=(",",":")))
                writer.write(b"\x05\x00\x00\x01\x00\x00\x00\x00\x00\x00"); await writer.drain()

                t1 = asyncio.create_task(forward_tcp_to_ws(reader, ws))
                t2 = asyncio.create_task(forward_ws_to_tcp(ws, writer))
                await asyncio.gather(t1, t2)

        elif cmd == 0x03: # UDP ASSOCIATE
            # Read and ignore the client's requested bind address
            if atyp == 0x01: await reader.readexactly(4)
            elif atyp == 0x03: ln = (await reader.readexactly(1))[0]; await reader.readexactly(ln)
            elif atyp == 0x04: await reader.readexactly(16)
            await reader.readexactly(2)

            async with websockets.connect(remote_wss, **ws_kwargs) as ws:
                await ws.send(json.dumps({"proto": "udp"}, separators=(",",":")))

                # Create the actual UDP endpoint that the client app will send to
                loop = asyncio.get_running_loop()
                udp_protocol = UdpClientProtocol(ws)
                transport, _ = await loop.create_datagram_endpoint(
                    lambda: udp_protocol,
                    local_addr=('127.0.0.1', 0)
                )
                bind_addr, bind_port = transport.get_extra_info('sockname')

                # Respond to SOCKS client with the address it should use
                reply = b'\x05\x00\x00\x01' + socket.inet_aton(bind_addr) + bind_port.to_bytes(2, 'big')
                writer.write(reply)
                await writer.drain()
                log.info(f"UDP association on {bind_addr}:{bind_port} established")

                # Forward packets from WebSocket to the UDP client
                forward_task = asyncio.create_task(forward_ws_to_udp(ws, udp_protocol))

                # Keep the control connection alive to detect when the client disconnects
                try:
                    await reader.read(-1)
                except (asyncio.IncompleteReadError, ConnectionResetError):
                    pass # Client closed connection
                finally:
                    log.info(f"UDP association for {bind_addr}:{bind_port} ended.")
                    forward_task.cancel()
                    transport.close()

    except asyncio.IncompleteReadError:
        pass
    except Exception as e:
        log.warning(f"SOCKS error: {e}")
    finally:
        try:
            writer.close()
        except Exception:
            pass

async def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--wss", required=True, help="WSS URL от vk-tunnel (например wss://<host>/)")
    ap.add_argument("--origin", default=None, help="Origin заголовок; по умолчанию https://<host>")
    args = ap.parse_args()

    remote_wss = args.wss
    u = urlparse(remote_wss)
    if not u.scheme.startswith("ws") or not u.hostname:
        raise SystemExit("--wss должен быть ws:// или wss:// с хостом")

    origin = args.origin or f"https://{u.hostname}"
    host, port = CONFIG["client"]["socks_host"], CONFIG["client"]["socks_port"]
    log.info(f"SOCKS5 listening on socks5://{host}:{port} -> {remote_wss} (Origin={origin})")

    srv = await asyncio.start_server(lambda r,w: handle_socks(r,w,remote_wss,origin), host, port)
    async with srv:
        await srv.serve_forever()

if __name__ == "__main__":
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        pass
