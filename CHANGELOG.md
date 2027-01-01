# Changelog

All notable changes to BloodBridge are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and versions follow [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added

- A window, `bloodbridge`, with pages for the overview, AI accounts, models, apps, connectors and settings, in English and German, dark and light, with the themes of BloodTheme ([more](docs/window.md)). `bloodbridge stop` ends the background service.
- The window moves by the rules of BloodTheme: pages fade in, menus come and go, and all colours fade when the theme changes.
- A background service, `bloodbridged`: one per user, started when a program first needs it. It answers over a local socket that only your user can open, and keeps the settings ([how it works](docs/service.md)).
- A package for Blood apps, `plugins`, that reads user plugins and runs them with the rights the user allowed and with limits.
- A website in English and German that shows what BloodBridge is planned to do. It is not published yet.

[Unreleased]: https://github.com/BloodApps/BloodBridge/commits/main
