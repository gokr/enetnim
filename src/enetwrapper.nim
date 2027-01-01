## ENet C library bindings for Nim (hand-written, no generator)
##
## Low-level, 1:1 bindings to the ENet reliable-UDP library
## (https://github.com/lsalzman/enet), declared with Nim's `importc` +
## `header: "enet/enet.h"` pragmas.
##
## The C compiler sees the real header, so struct layouts, enum values and
## function signatures can never drift from the installed ENet version:
## Nim emits `(*peer).roundTripTime` and `ENetEvent ev;` as plain C member
## access and lets gcc/clang resolve them against `enet/enet.h`.
##
## Unlike a generated binding this needs no Futhark/libclang at build time
## and works with `nim check` / language servers.
##
## Installation:
## 1. Install ENet: https://github.com/lsalzman/enet
##    (Debian/Ubuntu: `apt-get install libenet-dev`)
## 2. Compile with the header and library on the search path (or use the
##    defaults: ~/.local/{include,lib}, /usr/local/*, /opt/homebrew/*,
##    /usr/include)
##
## Usage (low level, direct C names):
##   import enetwrapper
##
##   if enet_initialize() != 0:
##     quit("could not initialize ENet")
##   defer: enet_deinitialize()
##
##   var address = newEnetAddress("127.0.0.1", 1234)
##   let host = enet_host_create(addr address, 4, 2, 0, 0)
##
## Compile-time overrides:
##   nim c -d:ENET_INCLUDE=/opt/enet/include -d:ENET_LIBDIR=/opt/enet/lib ...
##
## The higher-level, idiomatic API is `import enet` (src/enet.nim).

import std/os

const
  enetIncludeDir {.strdefine.} =
    getEnv("ENET_INCLUDE", getEnv("HOME") & "/.local/include")

{.passC: "-I" & enetIncludeDir.}
when defined(linux) or defined(macosx):
  {.passC: "-I/usr/local/include".}
  {.passC: "-I/opt/homebrew/include".}
  {.passC: "-I/usr/include".}
when defined(windows):
  # The path contains a space, so it must be quoted for gcc - an unquoted
  # -IC:/Program Files/... makes gcc treat the tail as linker input files.
  {.passC: "-I\"C:/Program Files/enet/include\"".}

const
  enetLibDir {.strdefine.} = getEnv("ENET_LIBDIR", "")
  enetPassL = block:
    when defined(windows):
      # A bare `enet.lib` is resolved against the *current* directory by
      # mingw ld, so the directory must be passed explicitly (ENET_LIBDIR)
      # and the library referenced with -l.
      var flags = ""
      if enetLibDir.len > 0:
        flags.add(" -L" & enetLibDir)
      flags.add(" -lenet")
      flags
    else:
      var flags = ""
      for dir in [enetLibDir, getEnv("HOME") & "/.local/lib",
                  "/usr/local/lib", "/opt/homebrew/lib"]:
        if dir.len > 0:
          flags.add(" -L" & dir)
      flags.add(" -lenet")
      flags

{.passL: enetPassL.}

# ---------------------------------------------------------------------------
# Scalar types (enet/types.h)
# ---------------------------------------------------------------------------

type
  enet_uint8* = uint8
  enet_uint16* = uint16
  enet_uint32* = uint32
  ENetVersion* = enet_uint32

# ---------------------------------------------------------------------------
# Constants
# ---------------------------------------------------------------------------

const
  ENET_VERSION_MAJOR* = 1
  ENET_VERSION_MINOR* = 3
  ENET_VERSION_PATCH* = 18
    ## Version this binding was written against. Use `enetVersionString()`
    ## for the version actually linked at runtime.

  ENET_HOST_ANY* = 0'u32
  ENET_HOST_BROADCAST* = 0xFFFFFFFF'u32
  ENET_PORT_ANY* = 0'u16

  ENET_HOST_RECEIVE_BUFFER_SIZE* = 256 * 1024
  ENET_HOST_SEND_BUFFER_SIZE* = 256 * 1024
  ENET_HOST_BANDWIDTH_THROTTLE_INTERVAL* = 1000
  ENET_HOST_DEFAULT_MTU* = 1392
  ENET_HOST_DEFAULT_MAXIMUM_PACKET_SIZE* = 32 * 1024 * 1024
  ENET_HOST_DEFAULT_MAXIMUM_WAITING_DATA* = 32 * 1024 * 1024

  ENET_PEER_DEFAULT_ROUND_TRIP_TIME* = 500
  ENET_PEER_DEFAULT_PACKET_THROTTLE* = 32
  ENET_PEER_PACKET_THROTTLE_SCALE* = 32
  ENET_PEER_PACKET_THROTTLE_COUNTER* = 7
  ENET_PEER_PACKET_THROTTLE_ACCELERATION* = 2
  ENET_PEER_PACKET_THROTTLE_DECELERATION* = 2
  ENET_PEER_PACKET_THROTTLE_INTERVAL* = 5000
  ENET_PEER_PACKET_LOSS_SCALE* = 1 shl 16
  ENET_PEER_PACKET_LOSS_INTERVAL* = 10000
  ENET_PEER_WINDOW_SIZE_SCALE* = 64 * 1024
  ENET_PEER_TIMEOUT_LIMIT* = 32
  ENET_PEER_TIMEOUT_MINIMUM* = 5000
  ENET_PEER_TIMEOUT_MAXIMUM* = 30000
  ENET_PEER_PING_INTERVAL* = 500
  ENET_PEER_UNSEQUENCED_WINDOWS* = 64
  ENET_PEER_UNSEQUENCED_WINDOW_SIZE* = 1024
  ENET_PEER_FREE_UNSEQUENCED_WINDOWS* = 32
  ENET_PEER_RELIABLE_WINDOWS* = 16
  ENET_PEER_RELIABLE_WINDOW_SIZE* = 0x1000
  ENET_PEER_FREE_RELIABLE_WINDOWS* = 8

# ---------------------------------------------------------------------------
# Enums
# ---------------------------------------------------------------------------

type
  ENetPacketFlag* {.size: sizeof(cint), importc: "ENetPacketFlag",
                   header: "enet/enet.h".} = enum
    ENET_PACKET_FLAG_RELIABLE = 1
    ENET_PACKET_FLAG_UNSEQUENCED = 2
    ENET_PACKET_FLAG_NO_ALLOCATE = 4
    ENET_PACKET_FLAG_UNRELIABLE_FRAGMENT = 8
    ENET_PACKET_FLAG_SENT = 256

  ENetPeerState* {.size: sizeof(cint), importc: "ENetPeerState",
                  header: "enet/enet.h".} = enum
    ENET_PEER_STATE_DISCONNECTED = 0
    ENET_PEER_STATE_CONNECTING = 1
    ENET_PEER_STATE_ACKNOWLEDGING_CONNECT = 2
    ENET_PEER_STATE_CONNECTION_PENDING = 3
    ENET_PEER_STATE_CONNECTION_SUCCEEDED = 4
    ENET_PEER_STATE_CONNECTED = 5
    ENET_PEER_STATE_DISCONNECT_LATER = 6
    ENET_PEER_STATE_DISCONNECTING = 7
    ENET_PEER_STATE_ACKNOWLEDGING_DISCONNECT = 8
    ENET_PEER_STATE_ZOMBIE = 9

  ENetEventType* {.size: sizeof(cint), importc: "ENetEventType",
                  header: "enet/enet.h".} = enum
    ENET_EVENT_TYPE_NONE = 0
    ENET_EVENT_TYPE_CONNECT = 1
    ENET_EVENT_TYPE_DISCONNECT = 2
    ENET_EVENT_TYPE_RECEIVE = 3

  ENetSocketType* {.size: sizeof(cint), importc: "ENetSocketType",
                   header: "enet/enet.h".} = enum
    ENET_SOCKET_TYPE_STREAM = 1
    ENET_SOCKET_TYPE_DATAGRAM = 2

  ENetSocketWait* {.size: sizeof(cint), importc: "ENetSocketWait",
                   header: "enet/enet.h".} = enum
    ENET_SOCKET_WAIT_NONE = 0
    ENET_SOCKET_WAIT_SEND = 1
    ENET_SOCKET_WAIT_RECEIVE = 2
    ENET_SOCKET_WAIT_INTERRUPT = 4

  ENetSocketOption* {.size: sizeof(cint), importc: "ENetSocketOption",
                     header: "enet/enet.h".} = enum
    ENET_SOCKOPT_NONBLOCK = 1
    ENET_SOCKOPT_BROADCAST = 2
    ENET_SOCKOPT_RCVBUF = 3
    ENET_SOCKOPT_SNDBUF = 4
    ENET_SOCKOPT_REUSEADDR = 5
    ENET_SOCKOPT_RCVTIMEO = 6
    ENET_SOCKOPT_SNDTIMEO = 7
    ENET_SOCKOPT_ERROR = 8
    ENET_SOCKOPT_NODELAY = 9
    ENET_SOCKOPT_TTL = 10

  ENetSocketShutdown* {.size: sizeof(cint), importc: "ENetSocketShutdown",
                       header: "enet/enet.h".} = enum
    ENET_SOCKET_SHUTDOWN_READ = 0
    ENET_SOCKET_SHUTDOWN_WRITE = 1
    ENET_SOCKET_SHUTDOWN_READ_WRITE = 2

# ---------------------------------------------------------------------------
# Structs
# ---------------------------------------------------------------------------
# Only the documented, read-only fields are declared. Fields marked
# "internal use only" by ENet (sequence numbers, command queues, ...) are
# intentionally omitted: callers must not touch them, and leaving them out
# keeps this binding small. Because the types are imported from the header,
# omitting a field never shifts the offsets of the fields that remain.

type
  ENetAddress* {.importc: "ENetAddress", header: "enet/enet.h",
                bycopy.} = object
    host*: enet_uint32 ## network byte order
    port*: enet_uint16 ## host byte order

  ENetPacket* {.importc: "ENetPacket", header: "enet/enet.h",
               bycopy.} = object
    referenceCount*: csize_t ## internal use only
    flags*: enet_uint32 ## bitwise-or of ENetPacketFlag
    data*: ptr enet_uint8 ## payload bytes
    dataLength*: csize_t ## payload length
    freeCallback*: pointer ## internal, ENetPacketFreeCallback
    userData*: pointer ## application private data, freely modified

  ENetPeer* {.importc: "ENetPeer", header: "enet/enet.h",
             bycopy.} = object
    host*: ptr ENetHost
    address*: ENetAddress ## Internet address of the peer
    data*: pointer ## application private data, freely modified
    state*: ENetPeerState
    channels*: pointer
    channelCount*: csize_t
    incomingBandwidth*: enet_uint32
    outgoingBandwidth*: enet_uint32
    incomingDataTotal*: enet_uint32
    outgoingDataTotal*: enet_uint32
    lastSendTime*: enet_uint32
    lastReceiveTime*: enet_uint32
    packetsSent*: enet_uint32
    packetsLost*: enet_uint32
    packetLoss*: enet_uint32 ## relative to ENET_PEER_PACKET_LOSS_SCALE
    packetLossVariance*: enet_uint32
    packetThrottle*: enet_uint32
    packetThrottleLimit*: enet_uint32
    packetThrottleAcceleration*: enet_uint32
    packetThrottleDeceleration*: enet_uint32
    packetThrottleInterval*: enet_uint32
    pingInterval*: enet_uint32
    timeoutLimit*: enet_uint32
    timeoutMinimum*: enet_uint32
    timeoutMaximum*: enet_uint32
    lastRoundTripTime*: enet_uint32
    lowestRoundTripTime*: enet_uint32
    lastRoundTripTimeVariance*: enet_uint32
    highestRoundTripTimeVariance*: enet_uint32
    roundTripTime*: enet_uint32 ## smoothed mean RTT in ms
    roundTripTimeVariance*: enet_uint32
    mtu*: enet_uint32
    windowSize*: enet_uint32
    reliableDataInTransit*: enet_uint32
    eventData*: enet_uint32
    totalWaitingData*: csize_t

  ENetEvent* {.importc: "ENetEvent", header: "enet/enet.h",
              bycopy.} = object
    type_field* {.importc: "type".}: ENetEventType
    peer*: ptr ENetPeer
    channelID*: enet_uint8
    data*: enet_uint32
    packet*: ptr ENetPacket

  ENetHost* {.importc: "ENetHost", header: "enet/enet.h",
             bycopy.} = object
    address*: ENetAddress ## Internet address of the host
    incomingBandwidth*: enet_uint32
    outgoingBandwidth*: enet_uint32
    mtu*: enet_uint32
    peers*: ptr ENetPeer ## array of peers allocated for this host
    peerCount*: csize_t ## number of peers allocated for this host
    channelLimit*: csize_t ## max channels allowed for connected peers
    totalSentData*: enet_uint32
    totalSentPackets*: enet_uint32
    totalReceivedData*: enet_uint32
    totalReceivedPackets*: enet_uint32
    connectedPeers*: csize_t
    bandwidthLimitedPeers*: csize_t
    maximumPacketSize*: csize_t
    maximumWaitingData*: csize_t

  ENetCallbacks* {.importc: "ENetCallbacks", header: "enet/enet.h",
                  bycopy.} = object
    malloc*: pointer
    free*: pointer
    noMemory* {.importc: "no_memory".}: pointer

# ---------------------------------------------------------------------------
# Functions
# ---------------------------------------------------------------------------

proc enet_initialize*(): cint {.cdecl, importc, header: "enet/enet.h".}
proc enet_initialize_with_callbacks*(version: ENetVersion;
                                     inits: ptr ENetCallbacks): cint {.cdecl,
    importc, header: "enet/enet.h".}
proc enet_deinitialize*() {.cdecl, importc, header: "enet/enet.h".}
proc enet_linked_version*(): ENetVersion {.cdecl, importc, header: "enet/enet.h".}

proc enet_time_get*(): enet_uint32 {.cdecl, importc, header: "enet/enet.h".}
proc enet_time_set*(newTime: enet_uint32) {.cdecl, importc, header: "enet/enet.h".}

proc enet_address_set_host_ip*(address: ptr ENetAddress;
                               hostName: cstring): cint {.cdecl, importc,
    header: "enet/enet.h".}
proc enet_address_set_host*(address: ptr ENetAddress;
                            hostName: cstring): cint {.cdecl, importc,
    header: "enet/enet.h".}
proc enet_address_get_host_ip*(address: ptr ENetAddress; hostName: cstring;
                               nameLength: csize_t): cint {.cdecl, importc,
    header: "enet/enet.h".}
proc enet_address_get_host*(address: ptr ENetAddress; hostName: cstring;
                            nameLength: csize_t): cint {.cdecl, importc,
    header: "enet/enet.h".}

proc enet_packet_create*(data: pointer; dataLength: csize_t;
                         flags: enet_uint32): ptr ENetPacket {.cdecl, importc,
    header: "enet/enet.h".}
proc enet_packet_destroy*(packet: ptr ENetPacket) {.cdecl, importc,
    header: "enet/enet.h".}
proc enet_packet_resize*(packet: ptr ENetPacket;
                         dataLength: csize_t): cint {.cdecl, importc,
    header: "enet/enet.h".}

proc enet_host_create*(address: ptr ENetAddress; peerCount: csize_t;
                       channelLimit: csize_t; incomingBandwidth: enet_uint32;
                       outgoingBandwidth: enet_uint32): ptr ENetHost {.cdecl,
    importc, header: "enet/enet.h".}
proc enet_host_destroy*(host: ptr ENetHost) {.cdecl, importc,
    header: "enet/enet.h".}
proc enet_host_connect*(host: ptr ENetHost; address: ptr ENetAddress;
                        channelCount: csize_t;
                        data: enet_uint32): ptr ENetPeer {.cdecl, importc,
    header: "enet/enet.h".}
proc enet_host_check_events*(host: ptr ENetHost;
                             event: ptr ENetEvent): cint {.cdecl, importc,
    header: "enet/enet.h".}
proc enet_host_service*(host: ptr ENetHost; event: ptr ENetEvent;
                        timeout: enet_uint32): cint {.cdecl, importc,
    header: "enet/enet.h".}
proc enet_host_flush*(host: ptr ENetHost) {.cdecl, importc,
    header: "enet/enet.h".}
proc enet_host_broadcast*(host: ptr ENetHost; channelID: enet_uint8;
                          packet: ptr ENetPacket) {.cdecl, importc,
    header: "enet/enet.h".}
proc enet_host_compress*(host: ptr ENetHost;
                         compressor: pointer) {.cdecl, importc,
    header: "enet/enet.h".}
proc enet_host_compress_with_range_coder*(host: ptr ENetHost): cint {.cdecl,
    importc, header: "enet/enet.h".}
proc enet_host_channel_limit*(host: ptr ENetHost;
                              channelLimit: csize_t) {.cdecl, importc,
    header: "enet/enet.h".}
proc enet_host_bandwidth_limit*(host: ptr ENetHost;
                                incomingBandwidth: enet_uint32;
                                outgoingBandwidth: enet_uint32) {.cdecl, importc,
    header: "enet/enet.h".}
proc enet_host_bandwidth_throttle*(host: ptr ENetHost) {.cdecl, importc,
    header: "enet/enet.h".}

proc enet_peer_send*(peer: ptr ENetPeer; channelID: enet_uint8;
                     packet: ptr ENetPacket): cint {.cdecl, importc,
    header: "enet/enet.h".}
proc enet_peer_receive*(peer: ptr ENetPeer;
                        channelID: ptr enet_uint8): ptr ENetPacket {.cdecl,
    importc, header: "enet/enet.h".}
proc enet_peer_ping*(peer: ptr ENetPeer) {.cdecl, importc,
    header: "enet/enet.h".}
proc enet_peer_ping_interval*(peer: ptr ENetPeer;
                              pingInterval: enet_uint32) {.cdecl, importc,
    header: "enet/enet.h".}
proc enet_peer_timeout*(peer: ptr ENetPeer; timeoutLimit: enet_uint32;
                        timeoutMinimum: enet_uint32;
                        timeoutMaximum: enet_uint32) {.cdecl, importc,
    header: "enet/enet.h".}
proc enet_peer_reset*(peer: ptr ENetPeer) {.cdecl, importc,
    header: "enet/enet.h".}
proc enet_peer_disconnect*(peer: ptr ENetPeer;
                           data: enet_uint32) {.cdecl, importc,
    header: "enet/enet.h".}
proc enet_peer_disconnect_now*(peer: ptr ENetPeer;
                               data: enet_uint32) {.cdecl, importc,
    header: "enet/enet.h".}
proc enet_peer_disconnect_later*(peer: ptr ENetPeer;
                                 data: enet_uint32) {.cdecl, importc,
    header: "enet/enet.h".}
proc enet_peer_throttle_configure*(peer: ptr ENetPeer;
                                   interval: enet_uint32;
                                   acceleration: enet_uint32;
                                   deceleration: enet_uint32) {.cdecl, importc,
    header: "enet/enet.h".}

proc enet_range_coder_create*(): pointer {.cdecl, importc,
    header: "enet/enet.h".}
proc enet_range_coder_destroy*(context: pointer) {.cdecl, importc,
    header: "enet/enet.h".}

# ---------------------------------------------------------------------------
# Helper procs for more idiomatic Nim usage
# ---------------------------------------------------------------------------

proc enetOk*(status: cint): bool {.inline.} =
  ## ENet status functions return 0 on success and < 0 on failure.
  result = status == 0

proc enetVersionString*(): string =
  ## The linked ENet version as "major.minor.patch".
  let v = enet_linked_version()
  result = $((v shr 16) and 0xFF) & "." & $((v shr 8) and 0xFF) & "." &
           $(v and 0xFF)

proc newEnetAddress*(host: string; port: uint16): ENetAddress =
  ## Builds an ENetAddress from a host name/IP and a port.
  ## Raises IOError when the host cannot be resolved.
  result.host = ENET_HOST_ANY
  result.port = port
  if host.len > 0 and enet_address_set_host(addr result, host.cstring) != 0:
    raise newException(IOError,
      "Could not resolve ENet host '" & host & "'")

proc addressToString*(address: ENetAddress): string =
  ## "ip:port" for an ENetAddress.
  var buffer: array[64, char]
  var copy = address
  if enet_address_get_host_ip(addr copy, cast[cstring](addr buffer[0]),
                              csize_t(buffer.len)) == 0:
    let ip = cast[cstring](addr buffer[0])
    result = $ip & ":" & $address.port
  else:
    result = "?:" & $address.port

proc peerAddressString*(peer: ptr ENetPeer): string =
  ## "ip:port" of a connected peer.
  if peer == nil:
    return ""
  result = addressToString(peer.address)

# ---------------------------------------------------------------------------
# Packet helpers: Nim strings in, Nim strings out, no manual packet handling
# ---------------------------------------------------------------------------

const
  enetPacketReliable* = ENET_PACKET_FLAG_RELIABLE.uint32
  enetPacketUnsequenced* = ENET_PACKET_FLAG_UNSEQUENCED.uint32
  enetPacketUnreliableFragment* = ENET_PACKET_FLAG_UNRELIABLE_FRAGMENT.uint32

proc packetCreate*(data: string,
                   flags: uint32 = enetPacketReliable): ptr ENetPacket =
  ## Creates an ENetPacket copying `data`. Returns nil on failure.
  if data.len == 0:
    result = enet_packet_create(nil, 0, flags)
  else:
    result = enet_packet_create(unsafeAddr data[0], csize_t(data.len), flags)

proc packetToString*(packet: ptr ENetPacket): string =
  ## Copies a received packet's payload into a Nim string.
  if packet == nil or packet.dataLength == 0 or packet.data == nil:
    return ""
  result = newString(packet.dataLength.int)
  copyMem(addr result[0], packet.data, packet.dataLength.int)

proc sendString*(peer: ptr ENetPeer; data: string; channel: uint8 = 0;
                 reliable = true): bool =
  ## Creates and queues a packet from a Nim string on `peer`.
  ## Returns false when the packet could not be queued (e.g. not connected).
  let packet = packetCreate(data,
    if reliable: enetPacketReliable else: enetPacketUnsequenced)
  if packet == nil:
    return false
  if enet_peer_send(peer, channel, packet) != 0:
    enet_packet_destroy(packet)
    return false
  result = true

proc broadcastString*(host: ptr ENetHost; data: string; channel: uint8 = 0;
                      reliable = true) =
  ## Queues a packet from a Nim string to every connected peer of `host`.
  if host == nil:
    return
  let packet = packetCreate(data,
    if reliable: enetPacketReliable else: enetPacketUnsequenced)
  if packet != nil:
    enet_host_broadcast(host, channel, packet)

# Example usage (commented out)
when isMainModule:
  proc main() =
    if enet_initialize() != 0:
      quit("Could not initialize ENet")
    defer: enet_deinitialize()
    echo "ENet ", enetVersionString(), " manual binding ready"
  main()
