# The background service

Reference of `bloodbridged`, the service of BloodBridge, and its local interface. There is one
service per user. It starts when a program first needs it and keeps running.

Programs in Blood use the package [`client`](../client/client.blood): `client.state`,
`client.set_settings` and `client.stop`. The message types are in
[`protocol`](../protocol/protocol.blood).

The service has no window and cannot add accounts, models, apps or connectors yet, so those lists
are empty. It is not started by the desktop or by systemd.

## Socket

`$XDG_RUNTIME_DIR/bloodbridge/hub.sock`. `XDG_RUNTIME_DIR` must be an absolute path, and the
whole socket path at most 102 bytes, which leaves 81 bytes for `XDG_RUNTIME_DIR`. Linux allows
107 bytes, but the socket is first bound in a folder beside it, to appear with the right mode.

- The runtime folder must belong to the user, and nobody else may write to it.
- The folder `bloodbridge` must belong to the user and have mode 0700. The socket has mode 0600.
- The service closes a connection of another user without reading it. The client checks the
  user of the service before it sends anything.
- A lock on `hub.lock` in the same folder keeps a second service out. A second start exits with
  status 0 and a line on stderr. A socket file that nobody listens on is removed at the start.
- The service looks every second whether `hub.sock` is still its own. If the file or the folder
  was removed or replaced, it stops, and the next call starts a new service.
- A service that is suspended still counts as running: a second start exits.
- The checks tell users apart, not programs: every program of the same user may connect.

## Starting

`client` runs `bloodbridged --detach` and waits for it. That run starts the service in a session
of its own and ends at once, so the service is no child of the calling program: it outlives it,
and leaves no zombie in it when it ends first. Without an argument `bloodbridged` serves in the
foreground.

## Framing

One connection carries one request and one answer. Each is a frame:

| Bytes | Content |
|---|---|
| 4 | Length of the text, highest byte first |
| length | JSON in UTF-8 |

The text has at most 1048576 bytes. A longer length closes the connection before anything is
stored. The service waits 2 seconds for a request and 2 seconds to send the answer. It handles 16
connections at once, 16 more wait and further ones are closed.

## Messages

A request names the sender's version in `protocol`:

```json
{"protocol":1,"request":"State"}
{"protocol":1,"request":{"SetSettings":{"settings":{"theme":"vein","language":"German","mode":"Dark"}}}}
{"protocol":1,"request":"Stop"}
```

`State` and `SetSettings` are answered with the state:

```json
{"protocol":1,"reply":{"State":{"state":{"account":null,"providers":[],"models":[],"apps":[],"connectors":[],"settings":{"theme":"vein","language":"German","mode":"Dark"}}}}}
```

`Stop` is answered with:

```json
{"protocol":1,"reply":"Stopping"}
```

A request that cannot be done, and a text that is no valid request, get `Failed`. `reason` is
English text for logs:

```json
{"protocol":1,"reply":{"Failed":{"reason":"the theme id is not acceptable"}}}
{"protocol":1,"reply":{"Failed":{"reason":"the message is not a valid request"}}}
```

`language` is `System`, `English` or `German`, and `mode` is `System`, `Dark` or `Light`. Both
are `System` when left out. `theme` is 1 to 64 bytes of lower-case ASCII letters, digits and `-`.

## Versions

The version of this interface is `protocol.VERSION`, now 1. The service reads the number before
the rest of a message.

- `Stop` is obeyed in every version.
- Any other request of another version changes nothing and gets:

```json
{"protocol":1,"reply":"WrongVersion"}
```

The client does the same with answers: it reads the number first. If the running service is older
than the client, the client stops it and starts its own `bloodbridged` once. If the service is
newer, the call fails with `WrongVersion`.

A request whose connection is closed or reset, for example by a service that is ending, is sent
again within about 5 seconds. A request that is not answered in time is not repeated.

For this to keep working, every later version must keep the framing, the field `protocol`, the
request `"Stop"` and the reply `"Stopping"`.

## Storage

The folder is `$XDG_CONFIG_HOME/bloodbridge` if `XDG_CONFIG_HOME` is an absolute path, else
`$HOME/.config/bloodbridge`. The service gives it mode 0700, and also gives mode 0700 to the
configuration folder above it if it has to make that. A link to a folder of the same user is
followed.

`settings.json` in it holds the settings, with mode 0600:

```json
{"theme":"vein","language":"German","mode":"Dark"}
```

It is replaced through a temporary file and a rename. A `settings.json` that is a link is read but
cannot be saved: a change of the settings gets `Failed`. Link the folder instead. The service reads it when it starts. A
missing, unreadable or unacceptable file gives the default settings: theme `vein`, language and
mode `System`.

## Stopping

`client.stop`, the request `Stop`, or `SIGINT`, `SIGTERM` or `SIGHUP`. Each removes the socket.
A service whose socket file was removed or replaced stops too, and leaves the other file alone.
After `SIGKILL` the socket file stays, and the next start removes it.

## Checks

[`tests/service.sh`](../tests/service.sh) tries the built service in temporary folders, with the
test tool [`tests/servicectl`](../tests/servicectl). `check.sh` runs it.
