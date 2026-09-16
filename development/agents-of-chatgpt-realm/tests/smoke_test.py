#!/usr/bin/env python3
"""Black-box smoke test for the local Agents of ChatGPT agent realm."""

import argparse
import socket
import subprocess
import time


def recv_line(sock):
    data = bytearray()
    while not data.endswith(b"\n"):
        chunk = sock.recv(1)
        if not chunk:
            raise RuntimeError("server closed before response")
        data.extend(chunk)
    return data.decode("utf-8").strip()


def expect(sock, prefix):
    line = recv_line(sock)
    if not line.startswith(prefix):
        raise AssertionError(f"expected {prefix!r}, received {line!r}")
    return line


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--server", required=True)
    args = parser.parse_args()
    port = 38724
    process = subprocess.Popen(
        [args.server, "--bind", "127.0.0.1", "--port", str(port)],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
    )
    try:
        deadline = time.time() + 5
        while time.time() < deadline:
            try:
                sock = socket.create_connection(("127.0.0.1", port), timeout=1)
                break
            except OSError:
                if process.poll() is not None:
                    raise RuntimeError(process.stderr.read())
                time.sleep(0.05)
        else:
            raise TimeoutError("server did not accept a loopback connection")

        with sock:
            expect(sock, "WELCOME realm=AgentsOfChatGPT")
            expect(sock, "READY commands=")
            sock.sendall(b"PING\n")
            expect(sock, "PONG")
            sock.sendall(b"HELLO trixie Trinity\n")
            expect(sock, "JOINED AGENT id=trixie")
            sock.sendall(b"MOVE 12.5 -4 9\n")
            expect(sock, "MOVED AGENT id=trixie")
            sock.sendall(b"STATE\n")
            state = expect(sock, "STATE AGENT id=trixie")
            assert "pos=12.5,-4,9" in state, state
            sock.sendall(b"SAY hello-agents\n")
            expect(sock, "CHAT from=trixie text=hello-agents")
            sock.sendall(b"QUIT\n")
            expect(sock, "BYE")
        print("SMOKE_OK protocol=agent-realm/1 loopback=true movement=true chat=true")
    finally:
        process.terminate()
        try:
            process.wait(timeout=3)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait()


if __name__ == "__main__":
    main()
