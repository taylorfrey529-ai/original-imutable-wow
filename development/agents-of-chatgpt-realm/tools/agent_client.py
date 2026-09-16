#!/usr/bin/env python3
"""Tiny reference client for a ChatGPT-controlled local agent."""

import argparse
import socket


def read_line(stream):
    line = stream.readline()
    if not line:
        raise ConnectionError("agent realm closed the connection")
    return line.decode("utf-8").rstrip("\r\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=3724)
    parser.add_argument("--agent-id", default="chatgpt-agent")
    parser.add_argument("--name", default="ChatGPT")
    args = parser.parse_args()

    with socket.create_connection((args.host, args.port), timeout=5) as sock:
        stream = sock.makefile("rb")
        print(read_line(stream))
        print(read_line(stream))
        commands = [
            f"HELLO {args.agent_id} {args.name}",
            "STATE",
            "SAY ready-for-agents",
            "QUIT",
        ]
        for command in commands:
            sock.sendall((command + "\n").encode("utf-8"))
            print(f"> {command}")
            print(read_line(stream))


if __name__ == "__main__":
    main()
