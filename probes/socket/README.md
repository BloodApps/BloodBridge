# Socket probe

A throwaway probe: it shows how a hub (a background service) written in Blood serves a Unix
domain socket that only the same user can reach. It is not the hub of BloodBridge.

## Run

```sh
BLOOD=/path/to/blood ./run.sh   # or with blood on PATH
```

It needs Linux, `flock` and Blood 0.0.26, the pinned release (0.0.30 passed too, with
`BLOOD_TOOLCHAIN=local`). It works on a copy in a temporary folder, so nothing is built here. The
checks with a second user need root and `setpriv` and are skipped without them.

## What it shows

- Socket at `$XDG_RUNTIME_DIR/bloodbridge-probe/hub.sock`; no start without `XDG_RUNTIME_DIR`.
- The folder must belong to the user and have mode 0700, both read from one open descriptor, even
  if the folder exists. `XDG_RUNTIME_DIR` must be the user's and closed to writes by others, so
  that nobody else can swap the folder afterwards. Socket mode 0600.
- The user id of every peer is checked on accept. Another user is refused by the folder
  permissions and, if those were too open, by this check.
- The client checks the user id of the server before it sends anything.
- The limit is 16 workers plus a queue of 16: slow or silent clients do not block others while a
  worker is free, up to 16 more wait, and further clients are refused.
- One message per connection and direction: 4 bytes of length (big-endian), at most 4096 bytes
  of payload, 2 s to receive the request and send the reply.
- A stale socket file is removed only when nobody listens; a lock file keeps a second instance
  out. `SIGINT`, `SIGTERM` and `SIGHUP` remove the socket.

`hub --test-loose-permissions` and the `--test-*` arguments of the client exist only for
`run.sh`.

## Not covered

- The folders above `XDG_RUNTIME_DIR` are trusted.
- Processes of the same user are all trusted.

The package declares `ffi` for the calls into libc; `caps` does not limit those.
