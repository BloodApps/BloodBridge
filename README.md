# BloodBridge

BloodBridge is a planned Linux desktop app that will give people who use [Blood apps](https://bloodapps.org) one place for their account, API keys and connectors.

**Status: in development.** So far there is the [background service](docs/service.md), `bloodbridged`, which other programs can start and ask for its state. There is no window and no release yet; the program `bloodbridge` only prints `BloodBridge: nothing is built yet`. The repository also holds a [package that runs plugins](plugins/README.md) for Blood apps; BloodBridge itself does not use it.

## Systems

Linux comes first. The app is written in [Blood](https://blood-lang.org/).

## Work on it

```sh
./check.sh
```

Runs every check and builds the program. [CONTRIBUTING.md](CONTRIBUTING.md) says what you need.

## Website

The texts of the website, in English and German, are in [site/app.json](site/app.json). `sh site/build.sh` builds the pages into `_site/` with the [shared template](https://github.com/BloodApps/BloodTheme/tree/main/web); it needs Git, Node.js and a network connection. The website is not published yet.

## What it cannot do yet

Everything it is planned for:

- sign you in with a BloodApps account
- keep API keys
- connect to outside services
- connect Blood apps with each other over MCP
- show any of this in a window

## More

[Plugins for Blood apps](plugins/README.md), [contributing](CONTRIBUTING.md), [security](SECURITY.md), [changelog](CHANGELOG.md), [MIT license](LICENSE).
