## High-level, idiomatic Nim wrapper for ENet
##
## This module provides a clean, Nim-friendly API on top of the low-level
## enetwrapper C bindings (which Futhark generates from enet/enet.h).
##
## Example:
##   import enet
##
##   enetInit()
##   defer: enetShutdown()
##
##   var server = newEnetServer(1234)
##   defer: server.close()
##
##   var client = newEnetClient()
##   defer: client.close()
##   let peer = client.connect("127.0.0.1", 1234)
##
##   var ev: NetEvent
##   while client.poll(ev, 100):
##     if ev.kind == eeConnect:
##       peer.sendString("hello")
##     elif ev.kind == eeReceive:
##       echo "got: ", ev.data

import enetwrapper

export enetwrapper.ENetPeer

type
  NetError* = object of CatchableError

  NetEventKind* = enum
    eeNone ## no event within the timeout
    eeConnect ## a connection was established (ev.peer)
    eeDisconnect ## a peer disconnected or timed out (ev.peer, ev.code)
    eeReceive ## a packet arrived (ev.peer, ev.channel, ev.data)

  NetEvent* = object
    ## One decoded ENet event. `data` holds the payload for eeReceive only;
    ## the underlying packet is destroyed before poll returns.
    kind*: NetEventKind
    peer*: ptr ENetPeer
    channel*: int
    data*: string
    code*: uint32 ## disconnect data (user-supplied on the far side)

  NetHost* = ref object
    ## An ENet host: a server (many peers) or a client (one peer).
    host*: ptr ENetHost
    isServer*: bool

var enetRefCount = 0

proc enetInit*() =
  ## Initializes ENet globally. Reference counted: call once per process (or
  ## pair every call with `enetShutdown`).
  if enetRefCount == 0:
    if enet_initialize() != 0:
      raise newException(NetError, "Could not initialize ENet")
  inc enetRefCount

proc enetShutdown*() =
  ## Deinitializes ENet once the matching `enetInit` calls are gone.
  if enetRefCount > 0:
    dec enetRefCount
    if enetRefCount == 0:
      enet_deinitialize()

proc newEnetServer*(port: uint16; maxPeers: int = 32; channels: int = 16;
                    bindHost: string = ""; incomingBandwidth: uint32 = 0;
                    outgoingBandwidth: uint32 = 0): NetHost =
  ## Creates a server host bound to `bindHost`:`port` ("" = all interfaces).
  ## Raises NetError when the socket cannot be created (e.g. port in use).
  var address: ENetAddress
  address.host = 0
  address.port = port
  if bindHost.len > 0 and
      enet_address_set_host(addr address, bindHost.cstring) != 0:
    raise newException(NetError, "Could not resolve bind host " & bindHost)
  let host = enet_host_create(addr address, csize_t(maxPeers),
                              csize_t(channels), incomingBandwidth,
                              outgoingBandwidth)
  if host == nil:
    raise newException(NetError,
      "Could not create ENet server on port " & $port)
  result = NetHost(host: host, isServer: true)

proc newEnetClient*(channels: int = 4; incomingBandwidth: uint32 = 0;
                    outgoingBandwidth: uint32 = 0): NetHost =
  ## Creates a client host (an ephemeral local port, no listening address).
  let host = enet_host_create(nil, 1, csize_t(channels), incomingBandwidth,
                              outgoingBandwidth)
  if host == nil:
    raise newException(NetError, "Could not create ENet client host")
  result = NetHost(host: host, isServer: false)

proc connect*(client: NetHost; host: string; port: uint16;
              channels: int = 4; data: uint32 = 0): ptr ENetPeer =
  ## Starts a connection from a client host. The connection completes when
  ## poll() reports `eeConnect` for the returned peer.
  if client == nil or client.host == nil:
    raise newException(NetError, "connect on a closed host")
  var address: ENetAddress
  if enet_address_set_host(addr address, host.cstring) != 0:
    raise newException(NetError, "Could not resolve host " & host)
  address.port = port
  result = enet_host_connect(client.host, addr address, csize_t(channels), data)
  if result == nil:
    raise newException(NetError, "Could not start connection to " & host)

proc poll*(host: NetHost; event: var NetEvent; timeoutMs: int = 0): bool =
  ## Waits up to `timeoutMs` for one event. Returns true when `event` was
  ## filled (kind /= eeNone), false when nothing arrived.
  result = false
  if host == nil or host.host == nil:
    event = NetEvent(kind: eeNone)
    return
  var raw: ENetEvent
  let res = enet_host_service(host.host, addr raw, cuint(max(0, timeoutMs)))
  if res <= 0:
    event = NetEvent(kind: eeNone)
    return
  result = true
  event = NetEvent(kind: eeNone, peer: raw.peer)
  case raw.type_field
  of ENET_EVENT_TYPE_CONNECT:
    event.kind = eeConnect
  of ENET_EVENT_TYPE_DISCONNECT:
    event.kind = eeDisconnect
    event.code = raw.data
  of ENET_EVENT_TYPE_RECEIVE:
    event.kind = eeReceive
    event.channel = raw.channelID.int
    event.data = packetToString(raw.packet)
    # The received packet is ours to destroy; the Nim string holds the copy.
    enet_packet_destroy(raw.packet)
  else:
    event.kind = eeNone

proc flush*(host: NetHost) =
  ## Sends any queued packets now instead of waiting for the next poll.
  if host != nil and host.host != nil:
    enet_host_flush(host.host)

proc close*(host: var NetHost) =
  ## Destroys the host and closes its socket. Safe to call twice.
  if host != nil and host.host != nil:
    enet_host_destroy(host.host)
    host.host = nil

proc send*(peer: ptr ENetPeer; data: string; channel: int = 0;
           reliable: bool = true): bool =
  ## Queues `data` to one peer. Call `flush` (or the next `poll`) to put it
  ## on the wire. Returns false when the peer is not connected or the queue
  ## is full.
  if peer == nil or data.len == 0:
    return false
  result = sendString(peer, data, uint8(clamp(channel, 0, 255)), reliable)

proc broadcast*(host: NetHost; data: string; channel: int = 0;
                reliable: bool = true) =
  ## Queues `data` to every connected peer of a server host.
  if host != nil and host.host != nil and data.len > 0:
    broadcastString(host.host, data, uint8(clamp(channel, 0, 255)), reliable)

proc disconnect*(peer: ptr ENetPeer; data: uint32 = 0) =
  ## Graceful disconnect: the peer gets the disconnect event after the
  ## reliable disconnect handshake.
  if peer != nil:
    enet_peer_disconnect(peer, data)

proc disconnectNow*(peer: ptr ENetPeer; data: uint32 = 0) =
  ## Immediate disconnect without the handshake.
  if peer != nil:
    enet_peer_disconnect_now(peer, data)

proc disconnectLater*(peer: ptr ENetPeer; data: uint32 = 0) =
  ## Disconnects once the outgoing reliable queue is flushed.
  if peer != nil:
    enet_peer_disconnect_later(peer, data)

proc isConnected*(peer: ptr ENetPeer): bool =
  ## True while the peer is in the ENet connected state.
  peer != nil and peer.state == ENET_PEER_STATE_CONNECTED

proc peerAddress*(peer: ptr ENetPeer): string =
  ## "ip:port" of a peer ("" for nil).
  if peer == nil:
    return ""
  result = addressToString(peer.address)

proc roundTripMs*(peer: ptr ENetPeer): int =
  ## ENet's smoothed round-trip time estimate in milliseconds.
  if peer == nil:
    return 0
  result = peer.roundTripTime.int

proc roundTripVarianceMs*(peer: ptr ENetPeer): int =
  ## RTT variance (jitter estimate) in milliseconds.
  if peer == nil:
    return 0
  result = peer.roundTripTimeVariance.int

proc packetLoss*(peer: ptr ENetPeer): float =
  ## Fraction of reliable packets currently estimated lost (0.0 .. 1.0).
  if peer == nil:
    return 0.0
  result = peer.packetLoss.float / 65536.0

proc enableCompression*(host: NetHost): bool =
  ## Turns on ENet's built-in range coder for this host.
  if host == nil or host.host == nil:
    return false
  result = enet_host_compress_with_range_coder(host.host) == 0

proc setBandwidthLimit*(host: NetHost; incoming: uint32; outgoing: uint32) =
  ## Caps host bandwidth in bytes/second (0 = unlimited).
  if host != nil and host.host != nil:
    enet_host_bandwidth_limit(host.host, incoming, outgoing)

proc setTimeout*(peer: ptr ENetPeer; limitMs: uint32; minMs: uint32;
                 maxMs: uint32) =
  ## Tunes the ENet timeout for one peer (defaults: 5000 / 5000 / 30000 ms).
  if peer != nil:
    enet_peer_timeout(peer, limitMs, minMs, maxMs)

proc peerCount*(host: NetHost): int =
  ## Number of currently connected peers.
  if host == nil or host.host == nil:
    return 0
  result = host.host.connectedPeers.int

proc version*(): string =
  ## Linked ENet version as "major.minor.patch".
  enetVersionString()
