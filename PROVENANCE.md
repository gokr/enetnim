# Provenance

This package is a hand-written Nim binding over the ENet C library. No ENet
source is vendored or modified; the declarations reference the installed
`enet/enet.h` through Nim's `importc` + `header:` pragmas.

- **Upstream:** https://github.com/lsalzman/enet
- **Version written against:** 1.3.18 (commit `5aa1b68`, 2026-12-21)
- **License:** MIT-style (see [LICENSE](LICENSE), which is ENet's license text)

## Files

| Path | Origin | Notes |
|---|---|---|
| `src/enetwrapper.nim` | hand-written | Types, constants and the 53 public `enet_*` functions from `enet.h`, declared 1:1 with `importc`. Only documented/read-only struct fields are declared; internal ENet fields (sequence numbers, command queues) are deliberately omitted, which is safe because the C compiler resolves members by name against the header. Helpers added: `enetOk`, `enetVersionString`, `newEnetAddress`, `addressToString`, `peerAddressString`, `packetCreate`, `packetToString`, `sendString`, `broadcastString`, `enetPacket*` flags. |
| `src/enet.nim` | hand-written | Idiomatic high-level API: `NetHost`, `NetEvent`, `newEnetServer`/`newEnetClient`, `poll`, `send`/`broadcast`/`flush`, `disconnect*`, stats and tuning. Event payloads are copied into Nim strings and the `ENetPacket` is destroyed inside `poll`, so callers never manage C memory. |
| `tests/test_basic.nim` | ours | 15 behavioural tests over loopback (two hosts in one process): init refcounting, address helpers, bind failures, connect/exchange/disconnect, unreliable delivery, MTU fragmentation, broadcast, RTT/loss stats, host options. |
| `examples/simple_echo.nim` | ours | Loopback server + client echo using the high-level API. |

## Relationship to `enetwrapper` (Futhark)

`gokr/enetwrapper` is the same ENet binding generated at compile time by
Futhark from `enet/enet.h`. The two packages share the high-level API and the
test suite; the difference is only how the C declarations are produced:

| | `enetwrapper` (Futhark) | `enetnim` (this repo) |
|---|---|---|
| build deps | Futhark + libclang | none |
| `nim check` / language server | cannot expand the macro | works |
| bindings follow header automatically | yes | on request (add two lines) |
| ABI safety | clang-derived layout | C compiler reads the real header |

Both are verified against ENet 1.3.18 and pass the same 15 tests.

## Deviations / limitations

- Struct fields marked internal by ENet are not declared.
- `ENetCompressor` and the socket-layer functions (`enet_socket_*`) are not
  bound; the compressor is only reachable through
  `enet_host_compress_with_range_coder` in practice.
- The high-level types are prefixed `Net*` instead of `Enet*` because Nim
  identifiers are case-insensitive after the first letter and `EnetHost`
  collides with ENet's `ENetHost`.
