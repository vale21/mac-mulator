# Contributing to MacMulator

Thank you for helping MacMulator! This page explains how changes get into the project. To report a bug, see
[Reporting bugs](README.md#reporting-bugs) in the README: bugs are handled through GitHub issues only.

## Before you start

For anything bigger than a small fix, open an issue first (or comment on an existing one) to discuss the change. It
avoids working on something that is already in progress or that does not fit the project.

To set up your Mac, follow [Building from source](README.md#building-from-source) in the README: Xcode, the Homebrew
tools, `pre-commit install` and `scripts/fetch_sysroot.sh`.

## Branches

- `develop` is the default branch: all pull requests target it.
- `main` holds the released versions. It is updated from `develop` by the maintainer when a release is published.

Create your branch from `develop`, named after the kind of change, for example `feat/shared-clipboard` or
`fix/snapshot-restore`.

## Pull requests

- The title must start with `feat: ` (new features) or `fix: ` (bug fixes and everything else), for example
  `fix: Snapshots are not restored on Apple VMs`. Pull requests are squash-merged, so the title becomes the commit
  message on `develop`.
- Describe what changes and why, link the issue it addresses (`Closes #123`) and explain how you tested it.
- Keep each pull request focused on one change.

## Code style

- Swift code is formatted with [SwiftFormat](https://github.com/nicklockwood/SwiftFormat) (Swift 6 rules). Together with
  a few generic checks (trailing whitespace, final newlines, YAML syntax, merge conflict markers, private keys, large
  files), it runs as a [pre-commit](https://pre-commit.com) hook. Run `pre-commit install` once, or
  `pre-commit run --all-files` before pushing.
- Code that only belongs to one flavor goes under `#if ENTHUSIAST` or `#if APPSTORE`.
- User-visible strings are localized in English, Italian, French, German, Spanish and Portuguese: new strings go in
  every `Localizable.strings`, and menu items in every localized `Main.storyboard`.

## Tests

Add or update tests for what you change, in the target that fits it:

| Target | Scheme | What goes there |
| --- | --- | --- |
| `MacMulatorTests` | MacMulator Enthusiast | Unit and component tests, shared by both flavors |
| `MacMulatorIntegrationTests` | MacMulator Enthusiast | Tests that need real macOS services (Virtualization framework, disk images, vmnet) |
| `MacMulatorAppStoreTests` | MacMulator App Store | Behavior specific to the App Store flavor (`#if APPSTORE`) |

Shared helpers live in `MacMulatorTestSupport`. Run the tests of both schemes before opening a pull request:

```sh
xcodebuild test -workspace MacMulator.xcworkspace -scheme "MacMulator Enthusiast" -destination 'platform=macOS'
xcodebuild test -workspace MacMulator.xcworkspace -scheme "MacMulator App Store" -destination 'platform=macOS'
```

## Checks

A pull request must pass these checks:

| Check | Runs on | What it does |
| --- | --- | --- |
| Lint | Every push and pull request | The pre-commit hooks on the whole repository |
| PR Title | Pull requests | The `feat: ` / `fix: ` title rule |
| Build and Test | Every push to a branch of this repository other than `develop` and `main` | Builds both flavors and runs their tests, with a code coverage report |

Build and Test does not run for branches of forks: if you work from a fork, run the tests of both schemes locally and
say so in the pull request. After the merge, Xcode Cloud builds, tests and archives `develop` and `main`.

## License

By contributing, you agree that your contributions are released under the [Apache License 2.0](LICENSE), like the rest
of MacMulator.
