# Keyring and local sockets from Blood

How the BloodBridge background service can keep secrets and talk to apps on Linux. These are the
findings of [issue #6](https://github.com/BloodApps/BloodBridge/issues/6). What the service does
today is in [service.md](service.md); it keeps no secrets yet.

Both work in Blood without C code of our own. Tried with the probes in [`probes/`](../probes) on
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
- Judge `store` by its exit code only. At exactly 8192 bytes and above it prints "password is
  too long" and still exits 0.
- Attributes match by subset: `lookup` and `clear` also match items with more attributes, and
  `clear` removes every match. Use the same full set of attributes for every item and call.
- Refuse an attribute value that starts with `-`. `secret-tool` reads it as an option.
- Store text only. Encode binary data as base64, which leaves 6144 bytes.
- Read with `run_bytes`. `PipeChild.close` decodes the output as text and replaces bad bytes.
- A locked item and a missing one look the same to `lookup` and `clear` (exit 1, no message).
  Run `search` without `--unlock` to tell them apart. `search` prints the secret of an unlocked
  item, so never log or keep its output.
- For `lookup` and `clear`, exit 1 with a message on stderr means the service cannot be used,
  not that the item is missing.
- Set a timeout with `std.sys.timeout`. A locked keyring may open a prompt on a desktop.

The user's computer needs `libsecret-tools` and a running Secret Service. Other programs of the
same user can read unlocked items, and the probe does not wipe secrets from memory.

## Local socket

`std.sys.Unix` serves Unix domain sockets and reports who is at the other end. Code:
[`probes/socket/src/server.blood`](../probes/socket/src/server.blood).

1. Use `$XDG_RUNTIME_DIR/<app>/hub.sock`. Do not start if the variable is unset or relative.
   Linux allows 107 bytes for the path.
   `listen_with_mode` first binds in a folder `.bsXXXXXXXX/s` beside it, so the path of
   `<app>/hub.sock` may have only 102 bytes.
2. Check that the runtime folder belongs to your user and that nobody else may write to it.
   Create the folder in it with mode 0700 and check owner and mode, even if it existed
   already. Read both from one descriptor with `std.os.DirFd.open_dir_nofollow` and
   `statx_self`, so that a link or a swapped folder cannot pass. The user id comes from
   `std.os.current_euid()`.
3. Lock a file in the folder (`std.sys.Fs.lock`), so that only one service runs. Only then
   remove an old socket file, and only if connecting to it is refused.
4. Listen with `listen_with_mode(path, backlog, 0o600)`. Blood never removes the file, so
   remove it on exit.
5. On every `accept`, compare `peer(fd).uid` with your own user id.
6. In the client, compare the server's user id with your own before sending anything.
7. Limit the size of a message and the time to receive it.
8. Hand connections to a fixed set of workers through a `std.sync.Channel`, because a task
   cannot capture an accepted socket.
9. Stop on a signal with `std.sys.Signals` and `std.sys.Poll`, then cancel the tasks.

The probe declares `ffi: Ffi {}` for the calls into libc in step 2, and
`caps: [.Fs, .Net, .Env, .Stdio, .Process, .Scheduler]`. `.Process` is only for signals. `caps`
does not limit the libc calls.

The probe has 16 workers and a queue of 16. 15 silent clients did not delay another request, and
all were cut off after 2 seconds. Clients beyond workers and queue are refused. A second user was
refused by the folder mode, and by the user id check alone when the file permissions were opened
on purpose.

### What the socket does not protect

- It says which **user** connects, not which **app**. Every program of the same user gets in,
  so approving apps needs a check of its own.
- The folders above `XDG_RUNTIME_DIR` are trusted.

## C wrappers

None is needed. One is possible later; its size is an estimate, nothing was built.

| Wrapper | What it would give | Cost |
|---|---|---|
| libsecret instead of `secret-tool` | no extra program at run time, probably no 8192 byte limit | 80 to 120 lines of C, about 60 of Blood, libsecret headers to build, and a permission for C code in every program that uses it (`allow_ffi` or a grant) |

## Not tested

A real desktop session, unlock prompts, KWallet, KeePassXC, Flatpak, arm64 and running as a
systemd service.
