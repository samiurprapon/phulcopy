# Contributing to Phulcopy

Thanks for helping out. For anything larger than a small fix, please open an issue first so we can agree on the approach.

## Setup

You need macOS 14 or later and an Xcode version that supports Swift 6.2. A paid Apple Developer account is not required.

```sh
git clone https://github.com/samiurprapon/phulcopy.git
cd phulcopy
open Phulcopy.xcodeproj
```

Press `Cmd + R` to run. If Xcode complains about the development team, set **Team** to *None* under
**Signing & Capabilities**, and leave that change out of your commit.

## Tests

Press `Cmd + U`, or run:

```sh
xcodebuild test -project Phulcopy.xcodeproj -scheme Phulcopy \
  -destination 'platform=macOS' -only-testing:PhulcopyTests \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM=
```

## Pull requests

- Branch from `main` and keep each pull request to one topic.
- Use a [Conventional Commits](https://www.conventionalcommits.org/) prefix such as `feat:` or `fix:`. Release notes are built from commit subjects.
- Add or update tests when you change logic.
- Never include real passwords, 2FA secrets or clipboard contents in code, tests, screenshots or issues.

By contributing, you agree that your work is licensed under the [Apache License 2.0](LICENSE).
