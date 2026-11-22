"""Record what plan9port's 9P client and server exchange, as the codec's reference vectors.
docs/spec/ninep.md, How it is checked.

    PLAN9=~/.local/plan9 uv run --no-project python tools/ninep_record.py src/ninep/testdata/plan9port

Starts plan9port's ramfs posted through its 9pserve, puts a proxy on 127.0.0.1 in front
of it, and runs plan9port's `9p` client through the proxy for each command in COMMANDS.
Each command is one connection, written to OUT/NNN.txt: a header naming the command and
the plan9port revision, then one message a line, "T <hex>" from the client and
"R <hex>" from the server, in the order they crossed.

plan9port names the user from the system's account (no variable overrides it), and that
name crosses as uname, uid, gid and muid. It is replaced in every message by as many
letters u, so no length changes and the vectors do not depend on who recorded them.
"""
import asyncio
import getpass
import os
import pathlib
import socket
import subprocess
import sys
import tempfile

# Each: the `9p` arguments after the address, and what goes to its standard input.
COMMANDS = [
    (["create", "/hello"], b""),
    (["write", "/hello"], b"hello, deck\n"),
    (["read", "/hello"], b""),
    (["stat", "/hello"], b""),
    (["ls", "-l", "/"], b""),
    (["create", "/big"], b""),
    (["write", "/big"], b"x" * 20000),
    (["read", "/big"], b""),
    (["read", "/missing"], b""),
    (["rm", "/hello"], b""),
]


async def pump(reader, writer, mark, log):
    try:
        while True:
            size_bytes = await reader.readexactly(4)
            rest = await reader.readexactly(int.from_bytes(size_bytes, "little") - 4)
            log.append(f"{mark} {(size_bytes + rest).hex()}")
            writer.write(size_bytes + rest)
            await writer.drain()
    except (asyncio.IncompleteReadError, ConnectionResetError):
        pass
    finally:
        writer.close()


async def record(plan9, out, revision):
    # A unix socket's path is limited to about 100 bytes, so the namespace is short.
    with tempfile.TemporaryDirectory(prefix="9p") as ns:
        env = dict(os.environ, NAMESPACE=ns, PLAN9=plan9, PATH=f"{plan9}/bin:{os.environ['PATH']}")
        ramfs = subprocess.Popen([f"{plan9}/bin/ramfs", "-S", "vec"], env=env)
        try:
            service = pathlib.Path(ns) / "vec"
            for _ in range(100):
                if service.is_socket():
                    break
                await asyncio.sleep(0.05)
            else:
                sys.exit("ramfs did not post its service")
            logs = []

            async def handle(client_reader, client_writer):
                server_reader, server_writer = await asyncio.open_unix_connection(str(service))
                log = []
                logs.append(log)
                await asyncio.gather(
                    pump(client_reader, server_writer, "T", log),
                    pump(server_reader, client_writer, "R", log),
                )

            with socket.socket() as s:
                s.bind(("127.0.0.1", 0))
                port = s.getsockname()[1]
            server = await asyncio.start_server(handle, "127.0.0.1", port)
            for n, (args, stdin) in enumerate(COMMANDS, 1):
                before = len(logs)
                proc = await asyncio.create_subprocess_exec(
                    f"{plan9}/bin/9p", "-a", f"tcp!127.0.0.1!{port}", *args,
                    stdin=asyncio.subprocess.PIPE, stdout=asyncio.subprocess.DEVNULL, env=env)
                await proc.communicate(stdin)
                for _ in range(100):
                    if len(logs) > before and logs[before] and logs[before][-1].startswith("R"):
                        break
                    await asyncio.sleep(0.05)
                await asyncio.sleep(0.1)
                login = getpass.getuser().encode().hex()
                anonymous = ("u" * len(getpass.getuser())).encode().hex()
                lines = [line.replace(login, anonymous) for line in logs[before]]
                header = [f"# plan9port {revision}: 9p {' '.join(args)} against ramfs", "# T: client to server; R: server to client"]
                (out / f"{n:03d}.txt").write_text("\n".join(header + lines) + "\n")
            server.close()
        finally:
            # ramfs detaches and posts through a 9pserve that names the namespace; stopping
            # the 9pserve closes ramfs's mount, and ramfs ends.
            subprocess.run(["pkill", "-f", f"9pserve -u unix!{ns}/"], check=False)
            ramfs.wait()


def main():
    plan9 = os.environ.get("PLAN9") or sys.exit("PLAN9 must name a plan9port tree")
    out = pathlib.Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    revision = subprocess.run(["git", "-C", plan9, "rev-parse", "--short", "HEAD"], capture_output=True, text=True, check=True).stdout.strip()
    asyncio.run(record(plan9, out, revision))


main()
