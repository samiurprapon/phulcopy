# Contributing to Phulcopy

Thanks for helping out. For anything larger than a small fix, please open an issue first so we can agree on the approach.

## Setup

You need macOS 14 or later and an Xcode version that supports Swift 6.2. A paid Apple Developer account is not required.

```sh
git clone https://github.com/samiurprapon/phulcopy.git
cd phulcopy
open Phulcopy.xcodeproj
```

Select the **Phulcopy** scheme and press `Cmd + R` to build and run the app. If Xcode reports a signing team error, set **Team** to *None* under **Signing & Capabilities** and leave that change out of your commit.

Phulcopy uses SwiftUI and AppKit. The app source is in [`Phulcopy/`](Phulcopy/), with models, services, views, and helpers in their own folders. Tests live in [`PhulcopyTests/`](PhulcopyTests/).

## Tests

Press `Cmd + U`, or run:

```sh
xcodebuild test -project Phulcopy.xcodeproj -scheme Phulcopy \
  -destination 'platform=macOS' -only-testing:PhulcopyTests \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM=
```

## Package a local DMG

Node.js and npm are only needed for this step.

1. In Xcode, select the **Phulcopy** scheme and press `Cmd + B` to build.
2. In the **Products** group, right-click `Phulcopy.app` and select **Show in Finder**. Copy the app to a clean output directory.
3. Open a terminal in that directory and run:

   ```sh
   npx create-dmg@8.1.0 ./Phulcopy.app .
   ```

The DMG is written to the current directory. The [release workflow](.github/workflows/release.yml) documents how official builds are signed, packaged, and published.

## Pull requests

- Branch from `main` and keep each pull request to one topic.
- Use a [Conventional Commits](https://www.conventionalcommits.org/) prefix such as `feat:` or `fix:`. Release notes are built from commit subjects.
- Add or update tests when you change logic.
- Never include real passwords, 2FA secrets or clipboard contents in code, tests, screenshots or issues.

By contributing, you agree that your work is licensed under the [Apache License 2.0](LICENSE).
