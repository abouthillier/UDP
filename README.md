# UDP CLI

A small CLI to manage **multiple UDP endpoints per app** and send UTF-8 messages to all of them (or one) in a single command. Used for controlling NatGeo kiosk apps (e.g. audio duck, attract, mute) over UDP.

## Requirements

- **Node.js** (preferred): runs `testUDP.mjs`; no extra dependencies (built-in `dgram`, `fs` only).
- **PowerShell** (fallback): if Node isn’t available, `testUDP.sh` uses `testUDP.ps1`.

## Quick start

```bash
# From the UDP directory (or ensure testUDP.sh / testUDP.mjs is on PATH)
./testUDP.sh list
./testUDP.sh newApp theater 192.168.1.208 -- AUDIO_DUCK
./testUDP.sh send theater
./testUDP.sh send theater AUDIO_UNDUCK
```

Or run the Node script directly:

```bash
node testUDP.mjs list
node testUDP.mjs newApp theater 192.168.1.208 -- AUDIO_DUCK
node testUDP.mjs send theater
node testUDP.mjs send theater AUDIO_DUCK
```

## Config

- **File**: `apps.json` in the same directory as the script (or set `UDP_CONFIG_DIR` to another directory).
- **Shape**: one object per app; each app has `endpoints` and optional `messages`:

```json
{
  "app1": {
    "endpoints": ["192.168.1.208:48712", "192.168.1.209:48712"],
    "messages": ["AUDIO_DUCK", "AUDIO_UNDUCK"]
  },
  "app2": {
    "endpoints": ["192.168.1.91:48712"],
    "messages": ["AUDIO_DUCK"]
  }
}
```

- **Port**: If you omit `:port` (e.g. `192.168.1.208`), port **48712** is used.

## Commands

| Command | Description |
|--------|-------------|
| `newApp <name> [ip[:port]] ... [--] [msg1] [msg2] ...` | Create an app with one or more endpoints. Use `--` to separate endpoints from optional default message names. |
| `setIP <name> <ip[:port]> [ip2[:port]] ...` | **Replace** all endpoints for the app. |
| `addIP <name> <ip[:port]> [ip2[:port]] ...` | Append endpoints. |
| `removeIP <name> <ip> [ip2] ...` | Remove endpoints by IP (port is ignored when matching). |
| `list [name]` | List all apps, or endpoints (and messages) for one app. |
| `send <name> [msg] [--once <ip[:port]>]` | Send `msg` to every endpoint for that app. If `msg` is omitted, the first default message for the app is used. Use `--once <ip[:port]>` to send only to that endpoint this time. |

### Examples

```bash
# One endpoint, default message
testUDP newApp theater 192.168.1.208 -- AUDIO_DUCK

# Multiple endpoints, no default messages
testUDP newApp app2 192.168.1.91 192.168.1.92

# Add another endpoint
testUDP addIP theater 192.168.1.209

# Replace all endpoints
testUDP setIP theater 192.168.1.210:48712 192.168.1.211:48712

# Remove by IP
testUDP removeIP theater 192.168.1.209

# Send default message (first in list) to all endpoints
testUDP send theater

# Send specific message to all endpoints
testUDP send theater AUDIO_UNDUCK

# Send only to one endpoint this time
testUDP send theater AUDIO_DUCK --once 192.168.1.208
```

## Send behavior

- Resolves the app to its list of endpoints.
- For each endpoint: open UDP, send the message as UTF-8 bytes, close. No response is expected (fire-and-forget).
- With `--once <ip[:port]>`, only that endpoint is used for that invocation; config is unchanged.

## File layout

```
UDP/
  README.md       # This file
  apps.json       # Config (endpoints + optional messages per app)
  testUDP.sh      # Entrypoint: prefers Node, falls back to PowerShell
  testUDP.mjs     # Node implementation (no npm install)
  testUDP.ps1     # PowerShell implementation (fallback)
```
