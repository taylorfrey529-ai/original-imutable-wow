# Agents of ChatGPT WoW Workspace

## Repository authority

- Canonical repository: `taylorfrey529-ai/original-imutable-wow`
- TrinityCore source lock: `TRINITYCORE-SOURCE.lock`
- Immutable snapshot branches and certified artifacts are read-only authorities.
- New agent-realm work belongs on a dedicated development branch and must enter through a pull request.

## Agent realm slice

The files under `development/agents-of-chatgpt-realm/` implement a small,
deterministic, loopback-only control plane for ChatGPT-controlled agents. This
slice is additive: it does not replace TrinityCore, `authserver`,
`worldserver`, the WoW client, proprietary assets, or the WoW wire protocol.

## Build and test

From the repository root:

```sh
g++ -std=c++17 -O2 -Wall -Wextra -Wpedantic \
  development/agents-of-chatgpt-realm/src/server.cpp \
  -pthread -o /tmp/agent-realm

python3 development/agents-of-chatgpt-realm/tests/smoke_test.py \
  --server /tmp/agent-realm
```

A CMake project is also provided at
`development/agents-of-chatgpt-realm/CMakeLists.txt`. The GitHub Actions
workflow `.github/workflows/agents-of-chatgpt-realm.yml` is the authoritative
remote compile and smoke-test lane.

## Safety boundary

The default bind is `127.0.0.1`. Do not expose the service publicly or add
client/media extraction, account authentication, or CPU-tuning behavior to
this slice without a separately reviewed design.
