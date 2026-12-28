## Simple ENet echo example (high-level API)
##
## Runs a server and a client in one process over loopback: the client
## connects, sends three messages, and the server echoes each one back.

import std/os
import ../src/enet

proc main() =
  enetInit()
  defer: enetShutdown()
  echo "ENet ", version()

  var server = newEnetServer(19800, maxPeers = 4)
  defer: server.close()
  echo "Server listening on 127.0.0.1:19800"

  var client = newEnetClient()
  defer: client.close()
  let serverPeer = client.connect("127.0.0.1", 19800)
  echo "Client connecting from ", peerAddress(serverPeer)

  proc pump(events: var seq[NetEvent]) =
    ## Drains both hosts once.
    var ev: NetEvent
    while server.poll(ev, 0):
      events.add(ev)
    while client.poll(ev, 0):
      events.add(ev)

  var clientPeer: ptr ENetPeer = nil
  var exchanges = 0
  var toSend = 0
  var sentAt = 0

  for tick in 0 ..< 400:
    var events: seq[NetEvent]
    pump(events)
    for ev in events:
      case ev.kind
      of eeConnect:
        if ev.peer == serverPeer:
          clientPeer = ev.peer
          echo "Client connected; RTT ", roundTripMs(clientPeer), " ms"
          inc toSend
      of eeReceive:
        echo "Client received: ", ev.data
        inc exchanges
      of eeDisconnect:
        echo "Client disconnected (", ev.code, ")"
      of eeNone:
        discard

    # Drive the server side: echo whatever it gets back on channel 1.
    var ev: NetEvent
    while server.poll(ev, 0):
      if ev.kind == eeReceive:
        echo "Server received: ", ev.data, " from ", peerAddress(ev.peer)
        discard ev.peer.send(ev.data, channel = 1)
        server.flush()
      elif ev.kind == eeConnect:
        echo "Server accepted ", peerAddress(ev.peer)
      elif ev.kind == eeDisconnect:
        echo "Server saw disconnect of ", peerAddress(ev.peer)

    # Client sends the next message every ~10 ticks (50ms at 5ms per tick).
    if toSend <= 3 and toSend > 0 and tick - sentAt >= 10:
      discard clientPeer.send("message #" & $toSend)
      client.flush()
      sentAt = tick
      if toSend == 3:
        toSend = 0  # done sending
      else:
        inc toSend
    if exchanges >= 3:
      break
    sleep(5)

  echo "Exchanges: ", exchanges
  if clientPeer != nil:
    disconnect(clientPeer)
    client.flush()
    sleep(20)
  if exchanges < 3:
    quit("echo example failed: only " & $exchanges & " messages")

when isMainModule:
  main()
