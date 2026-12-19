#!/usr/bin/env python3
"""cutproxy.py LISTEN_PORT SERVER_PORT SECONDS -- a TCP proxy that hangs up
on every client once, SECONDS after it starts (a link lost in the middle
of a game), then carries on: the client must say CONNECTION LOST, dial
again and get its seat back."""
import asyncio
import sys

conns = []


async def pipe(reader, writer):
    try:
        while data := await reader.read(4096):
            writer.write(data)
            await writer.drain()
    except (ConnectionError, asyncio.CancelledError):
        pass
    finally:
        writer.close()


async def handle(cli_rd, cli_wr):
    srv_rd, srv_wr = await asyncio.open_connection("127.0.0.1", int(sys.argv[2]))
    conns.append((cli_wr, srv_wr))
    await asyncio.gather(pipe(cli_rd, srv_wr), pipe(srv_rd, cli_wr))


async def cut(after):
    await asyncio.sleep(after)
    for cli_wr, srv_wr in conns:
        cli_wr.close()
        srv_wr.close()
    print("cut %d links" % len(conns), flush=True)
    conns.clear()


async def main():
    srv = await asyncio.start_server(handle, "127.0.0.1", int(sys.argv[1]))
    asyncio.get_running_loop().create_task(cut(float(sys.argv[3])))
    async with srv:
        await srv.serve_forever()


asyncio.run(main())
