# Agent server

Lets an AI agent drive the open Path of Building window over MCP.

## Turn it on

Create `src/agent.cfg` (it is ignored by git):

```
enabled=true
port=7390
allow_lua=false
```

Start Path of Building from `runtime/`. The server listens on 127.0.0.1 only.
`allow_lua=true` adds a tool that runs arbitrary Lua inside PoB; leave it off unless you need it.

## Connect Claude Code

```
claude mcp add --transport http pob http://127.0.0.1:7390/mcp
```

PoB must be running before the session starts. After restarting PoB, run `/mcp` in the session to reconnect.
New tools only show up in a new session.

## Layout

- `Init.lua`, `Server.lua`: server and protocol.
- `Tools.lua`, `Tools/*.lua`: tool definitions.
- `Adapter.lua`: every call into PoB's own code. Fix breakage after a rebase here.
- `Guide.lua`: the method guide agents read; its header lists what to fact-check.
- Only upstream file touched: two lines in `src/Modules/Main.lua`.

## Test

```
docker compose run --rm busted-tests busted --lua=luajit -p TestAgent_spec.lua
```
