# The window

`bloodbridge` shows what the background service holds. It uses `ui`, `theme` and `controls` from [BloodTheme](https://github.com/BloodApps/BloodTheme/blob/main/docs/window.md), which `get-library.sh` puts into `build/`. That page lists the system packages you need.

## Commands

| Command | Does |
|---|---|
| `bloodbridge` | Opens the window. It asks the service for the state every two seconds, which starts the service if none runs. Closing the window leaves the service running |
| `bloodbridge stop` | Ends the service. Needs no display. A window that is still open starts it again |

The service program `bloodbridged` must be in the same folder as `bloodbridge`. The fonts of the themes are read from a folder `fonts` in that folder too; without it the window uses the fonts of the system.

## Pages

| Page | Shows |
|---|---|
| Overview | How many AI accounts are ready, apps connected and models running, and the apps |
| AI accounts | Each provider and whether it is ready |
| Models | Each model, where it runs and whether it runs |
| Apps | Each Blood app and whether it is connected |
| Connectors & skills | Each connector or skill and whether it is on |
| Settings | The signed-in account, theme, light or dark, language, and whether the service runs |

A change of a setting is sent to the service at once, one at a time: changes made while one is on its way are combined, and the newest is sent when the answer is there. If the service cannot save a change (see [Storage](service.md#storage)), the window goes back to the saved settings and says so on the settings page.

The texts are English or German. With the setting `System`, the window is German when the first set variable of `LC_ALL`, `LC_MESSAGES` and `LANG` starts with `de`, and it is light when the desktop portal or GNOME asks for light windows, else dark.

## Check of the built window

`./check.sh` also runs `tests/window.sh`: it opens the built window on its own X server (Xvfb) with temporary XDG folders and checks that this starts the service, that the service keeps running after the window closed and that `bloodbridge stop` ends it. It needs `xvfb-run` and `xdotool`. Without them it is skipped, except in CI, where it fails.

## Pictures

`./check.sh` draws every page without a window, in both languages and both modes, and fails on a layout finding. To look at the pictures, run this after the check, which writes PPM files:

```sh
build/bridge-render build/pictures
```

All names and numbers in them are invented.
