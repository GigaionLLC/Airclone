"""Makes a server slow: slow_link.py LISTEN_PORT SERVER_PORT, both on loopback.

Every request waits two seconds and data passes at 64 KB/s each way. rclone's own
--tpslimit cannot do this: it lets the first request after a pause through.
"""
import asyncio
import sys

DELAY, RATE = 2.0, 64 * 1024


async def pipe(reader, writer, delay):
    loop = asyncio.get_running_loop()
    last = 0.0
    while data := await reader.read(16 * 1024):
        if loop.time() - last > 0.5:  # not the middle of an upload
            await asyncio.sleep(delay)
        await asyncio.sleep(len(data) / RATE)
        writer.write(data)
        await writer.drain()
        last = loop.time()
    writer.close()


async def client(reader, writer):
    from_server, to_server = await asyncio.open_connection("127.0.0.1", int(sys.argv[2]))
    await asyncio.gather(pipe(reader, to_server, DELAY), pipe(from_server, writer, 0), return_exceptions=True)


async def main():
    server = await asyncio.start_server(client, "127.0.0.1", int(sys.argv[1]))
    await server.serve_forever()


asyncio.run(main())
