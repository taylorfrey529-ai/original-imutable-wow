# Agents of ChatGPT — Local Agent Realm

This is the first local coding slice for a private, deterministic, WoW-inspired
agent realm. It is an original server-side sandbox for ChatGPT-controlled
agents; it does not include or emulate the proprietary World of Warcraft client,
assets, authentication service, or wire protocol.

## Build

```sh
cmake -S . -B build -DCMAKE_BUILD_TYPE=Debug
cmake --build build
ctest --test-dir build --output-on-failure
```

If CMake is unavailable, the same source can be compiled directly on Linux:

```sh
g++ -std=c++17 -O2 -Wall -Wextra -Wpedantic src/server.cpp -pthread -o agent-realm
```

## Run

The default configuration binds to loopback only:

```sh
./build/agent-realm --config config/agent-realm.conf
```

The protocol is intentionally small and line-oriented:

```text
HELLO <agent-id> <display-name>
PING
WHO
STATE
MOVE <x> <y> <z>
SAY <message>
QUIT
```

The default port is `127.0.0.1:3724`, selected as a local realm endpoint. The
server is not internet-facing and has no account database yet. Persistence,
agent capability negotiation, map data, and an explicit compatibility boundary
are later milestones.

## Reference agent

With the server running, launch the included client from another terminal:

```sh
python3 tools/agent_client.py --agent-id trixie --name Trinity
```
