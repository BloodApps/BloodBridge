# Contributing to BloodBridge

Thank you for helping. Contributions are released under the [MIT license](LICENSE). The [rules for contributing to BloodApps](https://github.com/BloodApps/.github/blob/main/CONTRIBUTING.md), the [guidelines for every BloodApps app](https://github.com/BloodApps/BloodApps.github.io/blob/main/GUIDELINES.md) and the [Code of Conduct](https://github.com/BloodApps/BloodCode/blob/main/CODE_OF_CONDUCT.md) apply.

## In short

1. Open or pick an [issue](https://github.com/BloodApps/BloodBridge/issues) first, and wait until the maintainer agrees to it.
2. Make a branch from the current `main`, called `issue-<number>-<short-name>`.
3. Change one thing, and run `./check.sh`.
4. Open a pull request against `main` with `Closes #<number>`.

## Set up

You need:

- Linux on an x86-64 processor with AVX2
- Bash, `curl`, Git and `unzip`
- Clang 19 or newer with lld, a Vulkan driver and the development packages of the window: [the list per distribution](https://github.com/BloodApps/BloodTheme/blob/main/docs/window.md#1-install-what-your-system-needs). If your Clang 19 is not found as `clang` or `clang-19`, set `BLOOD_WINDOW_CC`.
- Perl, for the Git hooks
- `xvfb-run` and `xdotool`, optional, for the check of the built window

Once per clone, install the hooks that look for private data and check commit messages:

```sh
sh .githooks/install.sh
```

`check.sh` fetches the window library of [BloodTheme](https://github.com/BloodApps/BloodTheme) into `build/` with `get-library.sh`. You do not need to install Blood. `./setup.sh` downloads the version named in `workspace.blood` into `build/`, checks its checksum and prints its folder. To call `blood` yourself:

```sh
export PATH="$(./setup.sh):$PATH"
```

A new Blood version needs a new `toolchain` in `workspace.blood` and new checksums in `setup.sh`. The release lists them in `SHA256SUMS.txt`.

## Checks

`./check.sh` runs the same checks as CI, which runs it on Ubuntu only for now, because Linux comes first. It fails if:

- a `.blood` file has an error or belongs to no package in `workspace.blood`
- a `package.blood` has no `caps`
- `blood lint` reports a warning
- a test fails
- the program does not build

It leaves out `probes/`, which is for throwaway experiments and not part of the app.

Give a package only the rights in `caps` that it needs. Add a test for what you add or fix.

## Commits

Commit messages follow [Conventional Commits 1.0.0](https://www.conventionalcommits.org/en/v1.0.0/), for example `feat(keys): list the stored keys`.

Commit with your GitHub noreply address, shown in your [email settings](https://github.com/settings/emails). Never commit private data: names of people, mail addresses, keys or paths of a computer.

## Pull requests

- One topic per pull request. Link the issue with `Closes #<number>`.
- The title has the format of a commit message, because it becomes the commit message on `main`.
- Say what changed, why and how you checked it.
- A change that users notice adds a line to [CHANGELOG.md](CHANGELOG.md) under `Unreleased`.

CI must pass. A pull request is merged only after the maintainer's OK, even when every check is green, and always as a squash.
