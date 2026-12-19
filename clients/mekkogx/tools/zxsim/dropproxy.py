#!/usr/bin/env python3
"""dropproxy.py LISTEN_PORT SERVER_PORT -- a TCP proxy that loses the
client's first frame (its bytes up to the first 0 after a non-0 byte), the way a
real FujiNet does while it dials the server after netstream comes on. The
client must still get in (it says HELLO again until answered)."""
import asyncio
import sys


async def pipe(reader, writer, drop_first):
    dropping, seen = drop_first, False
    try:
        while data := await reader.read(4096):
            if dropping:
                out = bytearray()
                for byte in data:
                    if dropping:
                        seen = seen or byte != 0
                        if seen and byte == 0:
                            dropping = False
                            print("dropped the first frame", flush=True)
                        continue
                    out.append(byte)
                data = bytes(out)
            if data:
                writer.write(data)
                await writer.drain()
    finally:
        writer.close()


async def handle(cli_rd, cli_wr):
    srv_rd, srv_wr = await asyncio.open_connection("127.0.0.1", int(sys.argv[2]))
    await asyncio.gather(pipe(cli_rd, srv_wr, True), pipe(srv_rd, cli_wr, False), return_exceptions=True)


async def main():
    srv = await asyncio.start_server(handle, "127.0.0.1", int(sys.argv[1]))
    async with srv:
        await srv.serve_forever()


asyncio.run(main())
