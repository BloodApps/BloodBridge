# Socket probe

A throwaway probe: it shows how a hub (a background service) written in Blood serves a Unix
domain socket that only the same user can reach. It is not the hub of BloodBridge.

## Run

```sh
BLOOD=/path/to/blood ./run.sh   # or with blood on PATH
```

It needs Linux and Blood 0.0.26 (0.0.30 passed too, with `BLOOD_TOOLCHAIN=local`). It works on a copy in a temporary folder, so nothing is built
here. The two checks with a second user need root and `setpriv` and are skipped without them.

## What it shows

- Socket at `$XDG_RUNTIME_DIR/bloodbridge-probe/hub.sock`; no start without `XDG_RUNTIME_DIR`.
- Folder mode 0700, checked even if the folder exists; socket mode 0600.
- The user id of every peer is checked on accept. Another user is refused by the folder
  permissions and, if those were too open, by this check.
- 16 workers: slow or silent clients do not block others while a worker is free.
- One message per connection and direction: 4 bytes of length (big-endian), at most 4096 bytes
  of payload, 2 s to receive the request and send the reply.
- A stale socket file is removed only when nobody listens; a lock file keeps a second instance
  out. `SIGINT`, `SIGTERM` and `SIGHUP` remove the socket.

`hub --test-loose-permissions` and the `--test-*` arguments of the client exist only for
`run.sh`.

## Not covered

- The client does not check who runs the server.
- The owner of an existing folder is not checked: `std` reports no owner.
