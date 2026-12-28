## Basic tests for enetnim
##
## Run with: nim c -r tests/test_basic.nim
##
## Everything runs in-process over loopback (a server host and a client host
## in the same binary), so no external server or network is needed.

import std/[os, strutils]
import unittest
import ../src/enet
import ../src/enetwrapper

var serverPort = 19750

proc pump(server, client: NetHost; events: var seq[NetEvent]) =
  ## Drains both hosts once, tagging which side an event came from.
  var ev: NetEvent
  while server.poll(ev, 0):
    events.add(ev)
  while client.poll(ev, 0):
    events.add(ev)

proc runEcho(port: uint16; messageCount = 3;
             timeoutTicks = 400): tuple[echoed: seq[string];
                                        connects: int; disconnects: int] =
  ## Connects a client to a fresh server, sends `messageCount` messages and
  ## collects the server's echoes. Exercises the whole wrapper API.
  var server = newEnetServer(port, maxPeers = 4, channels = 4)
  var client = newEnetClient(channels = 4)
  let connectPeer = client.connect("127.0.0.1", port)
  result.connects = 0
  result.disconnects = 0

  var clientPeer: ptr ENetPeer = nil
  var sent = 0
  for tick in 0 ..< timeoutTicks:
    var events: seq[NetEvent]
    pump(server, client, events)
    for ev in events:
      case ev.kind
      of eeConnect:
        inc result.connects
        if ev.peer == connectPeer:
          clientPeer = ev.peer
      of eeReceive:
        result.echoed.add(ev.data)
      of eeDisconnect:
        inc result.disconnects
      of eeNone:
        discard

    # Server echoes everything back on channel 1.
    var ev: NetEvent
    while server.poll(ev, 0):
      if ev.kind == eeReceive:
        discard ev.peer.send(ev.data, channel = 1)
        server.flush()
      elif ev.kind == eeConnect:
        inc result.connects
      elif ev.kind == eeDisconnect:
        inc result.disconnects

    if clientPeer != nil and sent < messageCount and tick mod 10 == 0:
      inc sent
      discard clientPeer.send("msg#" & $sent)
      client.flush()
    if result.echoed.len >= messageCount:
      break
    sleep(2)

  if clientPeer != nil:
    disconnect(clientPeer)
    client.flush()
    for _ in 0 ..< 20:
      var events: seq[NetEvent]
      pump(server, client, events)
      for ev in events:
        if ev.kind == eeDisconnect:
          inc result.disconnects
      sleep(2)
  client.close()
  server.close()

suite "Initialization and helpers":
  test "enetInit / enetShutdown are reference counted":
    enetInit()
    enetInit()
    enetShutdown()
    enetShutdown()
    # A further shutdown is a harmless no-op.
    enetShutdown()

  test "version string looks sane":
    enetInit()
    defer: enetShutdown()
    let v = version()
    check v.split('.').len == 3
    check v.len >= 5

  test "address formatting and resolution":
    enetInit()
    defer: enetShutdown()
    let a = newEnetAddress("127.0.0.1", 1234'u16)
    check a.port == 1234'u16
    check addressToString(a) == "127.0.0.1:1234"

  test "unresolvable host raises an error":
    enetInit()
    defer: enetShutdown()
    expect IOError:
      discard newEnetAddress("no-such-host.invalid", 1234'u16)

  test "binding a port twice raises (port in use)":
    enetInit()
    defer: enetShutdown()
    var first = newEnetServer(19805, maxPeers = 2, bindHost = "127.0.0.1")
    defer: first.close()
    expect NetError:
      discard newEnetServer(19805, maxPeers = 2, bindHost = "127.0.0.1")

  test "an unresolvable bind host raises":
    enetInit()
    defer: enetShutdown()
    expect NetError:
      discard newEnetServer(19806, maxPeers = 2,
                            bindHost = "no.such.host.invalid")

suite "Host and connection lifecycle":
  test "server and client hosts can be created and closed":
    enetInit()
    defer: enetShutdown()
    var server = newEnetServer(19760, maxPeers = 4)
    check server.peerCount == 0
    var client = newEnetClient()
    check client.host != nil
    client.close()
    server.close()
    # Closing twice is safe.
    client.close()
    server.close()

  test "connect, exchange and disconnect over loopback":
    enetInit()
    defer: enetShutdown()
    let r = runEcho(19761)
    check r.echoed == @["msg#1", "msg#2", "msg#3"]
    check r.connects >= 2  # both sides see the connect event
    check r.disconnects >= 1

  test "poll with a timeout reports no event when idle":
    enetInit()
    defer: enetShutdown()
    var server = newEnetServer(19762, maxPeers = 2)
    var ev: NetEvent
    check server.poll(ev, 10) == false
    check ev.kind == eeNone
    server.close()

  test "send on a nil peer fails gracefully":
    check send(nil, "x") == false
    check isConnected(nil) == false
    check peerAddress(nil) == ""
    check roundTripMs(nil) == 0

suite "Reliable and unreliable delivery":
  test "unsequenced packets arrive like reliable ones on a clean link":
    enetInit()
    defer: enetShutdown()
    var server = newEnetServer(19770, maxPeers = 2, channels = 4)
    var client = newEnetClient(channels = 4)
    let connectPeer = client.connect("127.0.0.1", 19770)
    var clientPeer: ptr ENetPeer = nil
    var got = ""
    for tick in 0 ..< 300:
      var ev: NetEvent
      while server.poll(ev, 0):
        if ev.kind == eeConnect:
          discard ev.peer.send("unreliable-hello", channel = 2,
                               reliable = false)
          server.flush()
      while client.poll(ev, 0):
        if ev.kind == eeConnect and ev.peer == connectPeer:
          clientPeer = ev.peer
        elif ev.kind == eeReceive:
          got = ev.data
      if got.len > 0:
        break
      sleep(2)
    check got == "unreliable-hello"
    check clientPeer != nil
    disconnect(clientPeer)
    client.close()
    server.close()

  test "a payload larger than the MTU is fragmented and reassembled":
    enetInit()
    defer: enetShutdown()
    var server = newEnetServer(19771, maxPeers = 2, channels = 4)
    var client = newEnetClient(channels = 4)
    let connectPeer = client.connect("127.0.0.1", 19771)
    var clientPeer: ptr ENetPeer = nil
    var payload = ""
    for i in 0 ..< 5000:
      payload.add(chr(ord('a') + (i mod 26)))
    var got = ""
    for tick in 0 ..< 400:
      var ev: NetEvent
      while server.poll(ev, 0):
        if ev.kind == eeReceive:
          got = ev.data
      while client.poll(ev, 0):
        if ev.kind == eeConnect and ev.peer == connectPeer:
          clientPeer = ev.peer
          discard clientPeer.send(payload)
          client.flush()
        elif ev.kind == eeReceive:
          got = ev.data
      if got.len > 0:
        break
      sleep(2)
    check got == payload
    if clientPeer != nil:
      disconnect(clientPeer)
    client.close()
    server.close()

suite "Broadcast and statistics":
  test "broadcast reaches the connected peer":
    enetInit()
    defer: enetShutdown()
    var server = newEnetServer(19780, maxPeers = 2, channels = 4)
    var client = newEnetClient(channels = 4)
    let connectPeer = client.connect("127.0.0.1", 19780)
    var clientPeer: ptr ENetPeer = nil
    var connected = false
    var got = ""
    for tick in 0 ..< 300:
      var ev: NetEvent
      while server.poll(ev, 0):
        if ev.kind == eeConnect:
          connected = true
      while client.poll(ev, 0):
        if ev.kind == eeConnect and ev.peer == connectPeer:
          clientPeer = ev.peer
        elif ev.kind == eeReceive:
          got = ev.data
      if connected and got.len == 0:
        broadcast(server, "broadcast-hi")
        server.flush()
      if got.len > 0:
        break
      sleep(2)
    check got == "broadcast-hi"
    check server.peerCount >= 1
    if clientPeer != nil:
      disconnect(clientPeer)
    client.close()
    server.close()

  test "RTT and loss statistics are readable":
    enetInit()
    defer: enetShutdown()
    var server = newEnetServer(19781, maxPeers = 2, channels = 4)
    var client = newEnetClient(channels = 4)
    let connectPeer = client.connect("127.0.0.1", 19781)
    var clientPeer: ptr ENetPeer = nil
    for tick in 0 ..< 200:
      var ev: NetEvent
      while server.poll(ev, 0):
        discard
      while client.poll(ev, 0):
        if ev.kind == eeConnect and ev.peer == connectPeer:
          clientPeer = ev.peer
      if clientPeer != nil:
        break
      sleep(2)
    check clientPeer != nil
    check roundTripMs(clientPeer) >= 0
    check roundTripVarianceMs(clientPeer) >= 0
    check packetLoss(clientPeer) >= 0.0
    disconnect(clientPeer)
    client.close()
    server.close()

suite "Host options":
  test "compression, bandwidth limit and timeouts can be set":
    enetInit()
    defer: enetShutdown()
    var server = newEnetServer(19790, maxPeers = 2, channels = 4)
    check enableCompression(server) == true
    setBandwidthLimit(server, 64_000, 64_000)
    var client = newEnetClient(channels = 4)
    let connectPeer = client.connect("127.0.0.1", 19790)
    setTimeout(connectPeer, 5000, 5000, 30000)
    for _ in 0 ..< 100:
      var ev: NetEvent
      discard server.poll(ev, 0)
      discard client.poll(ev, 0)
      if isConnected(connectPeer):
        break
      sleep(2)
    if isConnected(connectPeer):
      disconnect(connectPeer)
    client.close()
    server.close()
