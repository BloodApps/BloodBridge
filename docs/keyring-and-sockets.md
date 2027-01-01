# Keyring and local sockets from Blood

How the BloodBridge background service can keep secrets and talk to apps on Linux. These are the
findings of [issue #6](https://github.com/BloodApps/BloodBridge/issues/6), not a description of
the app, which is not built yet.

Both work in Blood without any C code. Tried with the probes in [`probes/`](../probes) on
Ubuntu 24.04 in a container, with Blood 0.0.26 and 0.0.30, gnome-keyring 46.1 and
libsecret-tools 0.21.4.

## Secrets

Blood has nothing for the Linux keyring: the credential store of `ui.desktop` returns
`Unsupported` there. So the service runs `/usr/bin/secret-tool`, which talks to the Secret
Service.

| Action | Arguments | The secret travels through | Blood |
|---|---|---|---|
| Store | `store --label=… <attributes>` | stdin | `std.sys.spawn_stdin`, `PipeChild.write_all`, `close` |
| Read | `lookup <attributes>` | stdout | `std.sys.run_bytes` |
| Delete | `clear <attributes>` | | `std.sys.run_bytes` |

Code: [`probes/keyring/keyring.blood`](../probes/keyring/keyring.blood). The package needs
`caps: [.Process]`.

Rules for the service:

- Call the tool by its full path, with an argument list and no shell.
- Never pass a secret as an argument or environment variable. Attributes and labels are
  arguments, so other processes can see them: put nothing secret in them.
- Refuse secrets longer than 8192 bytes before calling. `secret-tool` cuts them to that length
  and still exits 0. Keep each key or token in an item of its own.
- Store text only. Encode binary data as base64, which leaves 6144 bytes.
- Read with `run_bytes`. `PipeChild.close` decodes the output as text and replaces bad bytes.
- A locked item and a missing one look the same to `lookup` and `clear` (exit 1, no message).
  Run `search` without `--unlock` to tell them apart.
- A message on stderr means the service cannot be used, not that the item is missing.
- Set a timeout with `std.sys.timeout`. A locked keyring may open a prompt on a desktop.

The user's computer needs `libsecret-tools` and a running Secret Service. Other programs of the
same user can read unlocked items, and the probe does not wipe secrets from memory.

## Local socket

`std.sys.Unix` serves Unix domain sockets and reports who is at the other end. Code:
[`probes/socket/src/server.blood`](../probes/socket/src/server.blood).

1. Use `$XDG_RUNTIME_DIR/<app>/hub.sock`. Do not start if the variable is unset or relative.
   Linux allows 107 bytes for the path.
2. Create the folder with mode 0700. With `lstat`, check that it is a folder and not a link and
   has that mode, even if it existed already.
3. Lock a file in the folder (`std.sys.Fs.lock`), so that only one service runs. Only then
   remove an old socket file, and only if connecting to it is refused.
4. Listen with `listen_with_mode(path, backlog, 0o600)`. Blood never removes the file, so
   remove it on exit.
5. On every `accept`, compare `peer(fd).uid` with your own user id. `std` has no `geteuid`: ask
   `peer` about one end of `Unix.pair()`.
6. Limit the size of a message and the time to receive it.
7. Hand connections to a fixed set of workers through a `std.sync.Channel`, because a task
   cannot capture an accepted socket.
8. Stop on a signal with `std.sys.Signals` and `std.sys.Poll`, then cancel the tasks.

The probe needs `caps: [.Fs, .Net, .Env, .Stdio, .Process, .Scheduler]`. `.Process` is only for
signals.

In the probe, 15 silent clients did not delay another request, and all were cut off after 2
seconds. A second user was refused by the folder mode, and by the user id check alone when the
file permissions were opened on purpose.

### What the socket does not protect

- It says which **user** connects, not which **app**. Every program of the same user gets in,
  so approving apps needs a check of its own.
- A client should check the server's user id with `peer` before it sends anything. The probe
  client does not do this.
- The owner of the folder is not checked, because `std` reports no owner. Another user's 0700
  folder fails with `Denied`, except for root.

## C wrappers

None is needed. Two are possible later; the sizes are estimates, nothing was built.

| Wrapper | What it would give | Cost |
|---|---|---|
| libsecret instead of `secret-tool` | no extra program at run time, probably no 8192 byte limit | 80 to 120 lines of C, about 60 of Blood, libsecret headers to build, `allow_ffi` in every package that uses it |
| `lstat` with owner | checking who owns the socket folder | about 30 lines of C and Blood |

## Not tested

A real desktop session, unlock prompts, KWallet, KeePassXC, Flatpak, arm64 and running as a
systemd service.
