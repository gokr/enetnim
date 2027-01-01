# enetnim - ENet networking library for Nim

Hand-written Nim bindings for the [ENet](https://github.com/lsalzman/enet) reliable-UDP library, plus a
small idiomatic API on top. **No code generator, no Futhark, no libclang** — just Nim's native
`importc` + `header:` pragmas against `enet/enet.h`.

## Why ENet instead of TCP?

Raw TCP breaks down under real-world game conditions, and raw UDP means rebuilding a lot of
networking plumbing from scratch. ENet sits in the middle: a lightweight reliable-UDP library
built to solve TCP's shortcomings for games.

- **No head-of-line blocking.** TCP is one strictly ordered byte stream: a dropped packet stalls
everything behind it, even newer player positions that already arrived — the "rubber-banding"
you see. ENet splits traffic across independent **channels**, so a lost chat or inventory packet
never delays movement on another channel.
- **Pick the guarantee per packet.** Retrying a position from 100 ms ago is useless when a newer
one has already replaced it. ENet offers *unreliable unsequenced* (voice, particle triggers),
*unreliable sequenced* (drops stale state updates for you) and *reliable ordered* (logins, chat,
match start/end) — where TCP gives you only the last one.
- **Message framing built in.** TCP is a byte stream with no message boundaries, so you write
your own length-prefixing. ENet is packet-oriented: send a packet of N bytes, receive that exact
packet.
- **Lower overhead, faster control.** No Nagle's algorithm to remember to disable with
`TCP_NODELAY`, no 3-way handshake or `TIME_WAIT` quirks — instead explicit control over
connection timeouts, keep-alives and RTT tracking that fits a non-blocking game loop tick.
- **Tiny and dependency-free.** A small C library with bindings everywhere; this package is the
Nim one.

TCP (or WebSockets) is still the simpler choice for turn-based games, lobby/matchmaking servers
and anything HTTP-shaped, where a 100–200 ms spike costs nothing.

## Features

- **Connection-oriented UDP**: reliable, ordered packets plus unreliable/unsequenced packets
- **Multiple channels**: independent streams, so a lost state update never blocks chat or events
- **Fragmentation & reassembly**: payloads above the MTU are split and reassembled automatically
- **Adaptive throttling**: per-peer RTT, RTT variance and packet-loss statistics
- **Optional compression**: ENet's built-in range coder
- **ABI-safe**: the C compiler includes the real `enet/enet.h`, so struct layouts, enum values and
  signatures always match the installed ENet
- **Works with `nim check` and language servers** (no compile-time code generation)
- **Tests**: in-process loopback tests, no external server needed

## Installation

### 1. Install the ENet C library

**Ubuntu/Debian:**
```bash
sudo apt-get install libenet-dev
```

**From source (newest 1.3.18, what this binding was written against):**
```bash
git clone https://github.com/lsalzman/enet
cd enet
cmake -S . -B build -DCMAKE_INSTALL_PREFIX=$HOME/.local
cmake --build build && cmake --install build
```

**macOS:**
```bash
brew install enet
```

**Windows:** prebuilt binaries from https://github.com/lsalzman/enet/releases.

### 2. Install this package

```bash
nimble install
```

## Quick Start

Two APIs:

1. **High-level API** (`import enet`) - idiomatic Nim, no manual packet or pointer handling
2. **Low-level API** (`import enetwrapper`) - 1:1 C bindings, full control

### High-Level API (Recommended)

```nim
import enet

enetInit()
defer: enetShutdown()

# Server
var server = newEnetServer(1234)         # listen on all interfaces
defer: server.close()

# Client
var client = newEnetClient()
defer: client.close()
let peer = client.connect("127.0.0.1", 1234)

# Pump events (0 ms timeout = non-blocking)
var ev: NetEvent
while client.poll(ev, 0):
  case ev.kind
  of eeConnect: echo "connected, RTT ", roundTripMs(ev.peer), " ms"
  of eeReceive: echo "got: ", ev.data
  of eeDisconnect: echo "disconnected"
  of eeNone: discard

# Send (reliable by default, channel 0)
discard peer.send("hello")
client.flush()
```

A complete runnable example is in `examples/simple_echo.nim` (server + client in one process over
loopback).

### Low-Level API (Full Control)

```nim
import enetwrapper

if enet_initialize() != 0:
  quit("could not initialize ENet")
defer: enet_deinitialize()

var address = newEnetAddress("127.0.0.1", 1234)
let host = enet_host_create(addr address, 4, 2, 0, 0)
# ... every enet_* function and ENet* type from enet.h is available
```

## API overview (high level)

| Call | Purpose |
|---|---|
| `enetInit()` / `enetShutdown()` | Process-wide init (reference counted) |
| `newEnetServer(port, maxPeers, channels, bindHost)` | Create a listening host |
| `newEnetClient(channels)` | Create a client host (ephemeral port) |
| `client.connect(host, port, channels)` | Start a connection, returns the peer |
| `host.poll(ev, timeoutMs)` | Wait for one event (`eeNone`/`eeConnect`/`eeReceive`/`eeDisconnect`) |
| `peer.send(data, channel, reliable)` | Queue a packet to one peer |
| `host.broadcast(data, channel, reliable)` | Queue a packet to all connected peers |
| `host.flush()` | Push queued packets out now |
| `peer.disconnect()` / `disconnectNow` / `disconnectLater` | Close a connection |
| `peer.roundTripMs`, `roundTripVarianceMs`, `packetLoss` | Live connection statistics |
| `host.enableCompression`, `setBandwidthLimit`, `peer.setTimeout` | Transport tuning |
| `peer.isConnected`, `peer.peerAddress`, `host.peerCount` | State inspection |

Events own their payload: `poll` copies a received packet into `ev.data` and destroys the ENet packet
before returning, so there is nothing to free.

## Running Tests

```bash
nimble test
# or directly
nim c -r --hints:off tests/test_basic.nim
```

The tests run a server host and a client host in the same process over loopback, so they need no
network and no external server.

## Package Structure

```
enetnim/
├── src/
│   ├── enet.nim           # High-level, idiomatic Nim API
│   └── enetwrapper.nim    # Hand-written C bindings (importc + header:)
├── examples/
│   └── simple_echo.nim    # Loopback server + client echo
├── tests/
│   └── test_basic.nim     # Loopback tests
└── enetnim.nimble
```

## How the bindings work

`src/enetwrapper.nim` declares each ENet type and function with Nim's standard FFI pragmas:

```nim
type
  ENetPeer* {.importc: "ENetPeer", header: "enet/enet.h", bycopy.} = object
    address*: ENetAddress
    state*: ENetPeerState
    roundTripTime*: enet_uint32

proc enet_peer_send*(peer: ptr ENetPeer; channelID: enet_uint8;
                     packet: ptr ENetPacket): cint {.cdecl, importc,
    header: "enet/enet.h".}
```

Nim emits `(*peer).roundTripTime` and `ENetEvent ev;` as plain C, so the **C compiler** resolves
everything against the installed `enet/enet.h`. A struct field added or reordered upstream can never
shift the offsets this binding reads — there is no generated copy of the layout to drift.

Only the documented, read-only struct fields are declared; ENet's internal bookkeeping fields
(sequence numbers, command queues) are omitted on purpose. Omitting them is safe: the C compiler
looks the real members up by name.

### Header and library paths

Defaults: `~/.local/{include,lib}`, `/usr/local/{include,lib}`, `/opt/homebrew/{include,lib}`,
`/usr/include`. Override at compile time:

```bash
nim c -d:ENET_INCLUDE=/opt/enet/include -d:ENET_LIBDIR=/opt/enet/lib yourapp.nim
```

### ENet version

The binding was written against ENet 1.3.18 (`ENET_VERSION_MAJOR/MINOR/PATCH` in
`src/enetwrapper.nim`). `enetVersionString()` reports the version actually linked at runtime. The
public API has been stable since 1.3.0; if upstream adds a function, add two lines to
`src/enetwrapper.nim`.

## Notes

- The high-level types are prefixed `Net*` (`NetHost`, `NetEvent`, `NetError`) instead of `Enet*`
  because Nim identifiers are case-insensitive after the first letter, so `EnetHost` would collide
  with ENet's `ENetHost`.
- There is a sibling package `enetwrapper` which is the same ENet binding generated by Futhark
  instead; this package is the hand-written variant (no Futhark/libclang dependency, works with
  `nim check`).

## Requirements

- Nim >= 2.0.0
- ENet >= 1.3 (tested against 1.3.18)

## Documentation

- [ENet docs](http://enet.bespin.org/)
