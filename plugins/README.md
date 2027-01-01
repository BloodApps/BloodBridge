# plugins

A package for [Blood apps](https://bloodapps.org) that runs plugins written by their users. A plugin is a folder with a manifest and a Lua script. It runs in a sandbox: it has no files, system or network, it gets only the rights the user allowed, and every call has limits.

Installing plugins, a catalogue, screens and storing approvals are not part of the package.

[A plugin folder](#a-plugin-folder), [the manifest](#the-manifest-format-1), [for plugin authors](#for-plugin-authors), [for apps](#for-apps), [time](#time), [errors](#errors), [not covered](#not-covered).

## A plugin folder

| File | Content | Largest size |
|---|---|---|
| `manifest.json` | what the plugin is, adds and wants | 16 KiB |
| `main.lua` | the Lua script | 256 KiB |

Other files in the folder are ignored.

`plugins.load(path)` reads the folder and checks the manifest. It does not look at what the script says. The folder and both files must not be links. The folders above `path` are not checked. An empty `path` is refused; it does not mean the current folder.

## The manifest, format 1

```json
{
  "format": 1,
  "id": "word_count",
  "name": "Word count",
  "version": "1.0.0",
  "apps": [
    {
      "app": "song",
      "rights": ["song_read", "before_save"],
      "menu": [{ "id": "count", "title": "Count words" }]
    }
  ]
}
```

A **name** is `a`-`z`, `0`-`9` and `_`, starts with a letter and has 1 to 40 bytes. A **line** is 1 to 80 bytes of text that shows at least one character and has no line break, tab, control character, mark that changes the writing direction or format character that shows nothing, such as a zero-width space. Spaces, joiners, fillers, variation selectors and combining marks alone show nothing.

| Key | Rule |
|---|---|
| `format` | must be 1 |
| `id` | a name |
| `name` | a line |
| `version` | `MAJOR.MINOR.PATCH`, 1 to 9 digits each |
| `apps` | at least one entry, each app once |
| `apps[].app` | a name |
| `apps[].rights` | required, may be empty, at most 20 names, each once |
| `apps[].menu` | optional, at most 20 entries |
| `apps[].menu[].id` | a name, each once in its app |
| `apps[].menu[].title` | a line |

Unknown keys and keys given twice are refused.

## Rights

One list holds everything a plugin wants in an app. A right that starts with `before_` or `after_` is a hook: it lets the plugin see that action. Every other right is an app function of the same name. A menu entry needs no right.

## For plugin authors

`main.lua` defines global functions with fixed names:

| Function | Called | May return |
|---|---|---|
| `menu_<id>()` | when the user picks the menu entry `<id>` | `nil` or `{ message = "text" }` |
| `before_<action>(data)` | before the app does `<action>` | `nil`, or `{ cancel = "reason" }` to stop it |
| `after_<action>(data)` | after the app did `<action>` | `nil` or `{ message = "text" }` |

The app says which actions and app functions it has, and what `data` holds.

A returned table has exactly that one key, with a text that shows at least one character, by the rule for a line in the manifest. Only its first 4096 bytes are looked at. The user sees it as one line of at most 200 bytes; line breaks and tabs become spaces, other control characters are removed, and the rest is cut off. Any other return value is a bad reply: the action goes on and the app gets a report. The same happens when the function is missing, fails or reaches a limit.

### App functions

An app function is a global, such as `song_read()`. One that the user did not allow is `nil`. It can be called only from inside your functions, not at the top level of the script.

It takes up to 8 arguments: `nil`, booleans, numbers and UTF-8 text of at most 65,536 bytes each. Control characters except tab and line feed, and marks that change the writing direction, are removed from text. One call of a plugin may pass them at most 1 MiB of text in total. It can return any value. When it does not work, its error is `'song_read' failed` (with its own name), without any text from the app.

### What the script can use

The script runs in the [`lua` package of Blood](https://github.com/anomalyco/blood/tree/v0.0.26/pkg/lua), a Lua 5.1 interpreter. `io`, `os`, `require`, `load`, `dofile`, `debug`, `package` and coroutines do not exist.

- Every call starts from nothing: globals are not kept between calls.
- `print` shows nothing, but what it is given still counts against the memory limit.
- `math.random` gives the same numbers in every call.

### Limits

| Limit | Value |
|---|---|
| Interpreter steps, for each of: compiling the script, running its top level, running the function | 1,000,000 |
| Memory of one call | 16 MiB |
| Lua tables in one call | 65,536 |
| Call depth | 100 |
| Calls of app functions in one call, refused ones included | 100 |
| Text passed to app functions in one call, refused calls included | 1 MiB |

Reaching a limit ends the call, and `pcall` cannot catch it.

### Example

The `manifest.json` above, with this `main.lua`, for a made-up app whose `song_read()` returns `{ text = .. }` and whose `save` action passes `{ title = .. }`:

```lua
function menu_count()
  local n = 0
  for _ in string.gmatch(song_read().text, "%S+") do
    n = n + 1
  end
  return { message = "Words: " .. n }
end

function before_save(data)
  if data.title == "" then
    return { cancel = "The song has no title." }
  end
end
```

## For apps

### Add the package

```blood
Package {
    name: "song"
    // What the app may use itself. `.Fs` is needed to give it to the package.
    caps: [.Fs, .Stdio]
    deps: [
        // `.Fs` is for reading plugin folders.
        Dep { name: "plugins", source: .Git { url: "https://github.com/BloodApps/BloodBridge.git", rev: "<commit>", path: "plugins" }, caps: [.Fs] }
    ]
}
```

Put the full hash of a commit for `<commit>`, then run `blood pkg lock`. The package uses the `lua` package of the app's own compiler version, so run `blood pkg update` after changing that version.

### Use it

You implement `plugins.App` with a `layer` that holds the functions your app offers. This program offers one:

```blood
namespace song

priv layer Songs(title: str, text: str): plugins.App {
    fn call(function: str, _args: [plugins.Value]) -> plugins.Value fails { plugins.Refused } {
        match function {
            "song_read" => .Record([
                plugins.Field { name: "title", value: .Text(title.clone()) },
                plugins.Field { name: "text", value: .Text(text.clone()) },
            ]),
            _ => { fail plugins.Refused {} }
        }
    }
}

pub fn main() needs { std.sys.Fs, std.sys.Stdio } fails { plugins.LoadError, plugins.AddError } {
    let p = plugins.load("word_count")?
    // Show the user the plugin's name and these rights, and go on only if they agree.
    let .Some(part) = p.part("song") else { return }
    std.sys.Stdio.eprintln("${p.manifest().name} wants: ${std.text.join(part.rights.clone(), ", ")}")
    let .Some(approval) = p.approve("song") else { return }
    // Store `std.json.encode<plugins.Approval>(approval)` for the next start.

    // Every right your app knows, hooks included.
    let r = plugins.Runner.new("song", ["song_read", "before_save"])
    r.add(p, approval)?
    let song: plugins.Value = .Record([plugins.Field { name: "title", value: .Text("") }])
    provide { Songs("My song", "one two three") } {
        for item in r.menu() {
            let out = r.run_menu(item.plugin, item.id)
            for m in out.messages { std.sys.Stdio.eprintln("${m.plugin_name}: ${m.text}") }
        }
        let verdict = r.before("save", song)
        for x in verdict.problems { std.sys.Stdio.eprintln("${x.plugin_name}: ${x.function} did not work: ${x.detail}") }
        if verdict.cancel is .Some(c) { std.sys.Stdio.eprintln("${c.plugin_name}: ${c.text}") }
    }
}
```

With the example plugin in the folder `word_count`, it prints:

```
Word count wants: song_read, before_save
Word count: Words: 3
Word count: The song has no title.
```

### The flow

1. `plugins.load(path)` reads the plugin.
2. Show the user the plugin's name, its `id` and `p.part(app).rights`. Two plugins may have the same name, never in one runner the same `id`. If the user agrees, `p.approve(app)` makes an `Approval` of all of them. Store it.
3. `Runner.new(app, offered)`, then `add` each plugin with its stored approval. At most 20 fit in one runner. `add` grants the rights that the plugin wants and the approval holds.
4. `menu`, `run_menu`, `before` and `after` run the plugins. `before` asks them in the order they were added and stops at the first cancel. `after` takes the name of the action, as `before` does.

Two mistakes of the app ask no plugin, and `before` and `after` report them as a problem with an empty `plugin` and `plugin_name`: an action whose hook is not in `offered` (`UnknownAction`, for example `before("Save", ..)` or `before("before_save", ..)`), and `data` with more than 64 lists and records inside one another (`TooDeep`). A result of `App.call` that is nested deeper than that fails like a refusal.

There is no function that removes a plugin. To switch one off, make a new runner without it.

After an update, `add` fails with `Changed`. Ask the user if `p.new_rights(old)` is not empty. If it is empty, you may store a new approval without asking, but only if your app or the hub made the update itself.

### Rules for apps

- Never offer keys, sign-ins, files or web access through `App`.
- Pass single fields to plugins, not whole records. This holds for what `App.call` returns and for `data`.
- A right whose meaning grows gets a new name, so that the user is asked again.
- Store approvals outside the plugin's folder.
- Show the texts of plugins as plain text, with the plugin's name.
- Show problems to the user.
- After a cancel, let the user do the action anyway or switch the plugin off (a new runner without it).
- Do not call a runner from `App.call`. The compiler refuses it for the runner that is running; do not reach for a second one.
- Keep app functions fast: the step limit does not cover them.
- Keep `data` small: it counts against the memory limit of the call.

## Time

The limits bound the work of a plugin, not the time it takes. The worst case measured for one `before` with 20 hostile plugins was between 2 and 4 seconds, or up to 200 ms for each; most runs of the worst scripts took about 1 second. This was a release build with Blood 0.0.26 on Linux x86-64 (a virtual machine with 4 Intel Xeon cores at 2.3 GHz), with app functions that return at once and without `data`. Other scripts, data or computers may take longer.

## Errors

`load` and `Plugin.from_bytes`:

| `LoadError` | Meaning |
|---|---|
| `NotAFolder` | the folder is missing, is a link, or is not a folder |
| `BadFile { file }` | that file is missing, is a link, is not a regular file, is too large, or cannot be read |
| `BadManifest { field }` | the manifest breaks a rule at the key `field`; `field` is empty if the text is not the expected JSON at all |
| `UnknownFormat { format }` | the manifest has another format than 1 |

The package returns data, not messages. The app words the error for its user.

`Runner.add` checks in this order:

| `AddError` | Meaning |
|---|---|
| `WrongApp` | the manifest has no part for this app |
| `NotApproved` | the approval is for another app or plugin |
| `Changed { new_rights }` | the files differ from the approved ones |
| `NotOffered { right }` | this app does not know the right |
| `AlreadyAdded` | a plugin with this `id` is in the runner |
| `TooMany` | the runner holds 20 plugins |
| `BadScript { detail }` | the script does not compile within the limits |

Nothing in this table stops the action. It is listed in `problems`, with the plugin, the function and a `detail` in English for plugin authors:

| `ProblemKind` | Meaning |
|---|---|
| `Limit` | a limit was reached |
| `Failed` | the script failed, or the function is missing |
| `BadReply` | the function returned something else than allowed; `detail` is empty |
| `UnknownAction` | the app named an action it does not offer; `plugin` and `detail` are empty |
| `TooDeep` | the app passed `data` that is nested too deeply; `plugin` and `detail` are empty |

## Not covered

- A bug in the interpreter that traps would end the app; Blood cannot catch a trap. No such case is known.
- The package was tested with Blood 0.0.26, and with 0.0.28 as a dependency of another workspace, on Linux x86-64 only. Android was not checked.
