# plugins

A package for [Blood apps](https://bloodapps.org) that will run plugins written by their users.

**Status: reads plugins, cannot run them yet.**

## A plugin folder

| File | Content | Largest size |
|---|---|---|
| `manifest.json` | what the plugin is, adds and wants | 16 KiB |
| `main.lua` | the Lua script | 256 KiB |

Other files in the folder are ignored.

`plugins.load(path)` reads the folder and checks the manifest. It does not look at what the script says. The folder and both files must not be links. The folders above `path` are not checked.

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

## Errors

| `LoadError` | Meaning |
|---|---|
| `NotAFolder` | the folder is missing, is a link, or is not a folder |
| `BadFile { file }` | that file is missing, is a link, is not a regular file, is too large, or cannot be read |
| `BadManifest { field }` | the manifest breaks a rule at the key `field`; `field` is empty if the text is not the expected JSON at all |
| `UnknownFormat { format }` | the manifest has another format than 1 |

The package returns data, not messages. The app words the error for its user.
