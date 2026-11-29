<p align="center">
  <img src="./assets/playstore.png" alt="PhulCopy Icon" width="120"/>
</p>

# PhulCopy (ফুলকপি)

**PhulCopy** is a Healthy clipboard manager for macOS.

## 🚀 Features

* 📋 **Clipboard History**
  Automatically tracks and stores copied text, images, and file paths.

* **Global Shortcut**
  Press `Option+C` to open a Phulcopy window at the mouse cursor, use the arrow keys to choose a clipping,
  and press `Return` to paste it into the previously focused application. The shortcut is
  customizable in Preferences.

* 🖍 **UI Customization**
  Choose window size, font family, and text size (or auto-scale with the window) in Preferences.

* 🌗 **Dark & Light Mode Support**
  Adapts seamlessly to macOS appearance settings.

* 🔎 **Searchable Clipboard**
  Quickly find anything you’ve copied — even days ago.

* 💾 **Persistent Memory**
  Clipboard history survives restarts, so nothing is lost.

* 🔐 **Privacy-First Design**
  All data is stored locally. No tracking, no sync, no cloud.

## 💾 Download & Install

The easiest way to get Phulcopy is the prebuilt release:

1. Go to **[Latest Release](https://github.com/samiurprapon/Phulcopy/releases/latest)**.
2. Download `Phulcopy-<version>.dmg` from the release assets.
3. Open the DMG and drag **Phulcopy** into your **Applications** folder.
4. Launch it — a clipboard icon appears in your menu bar.

### ⚠️ Opening Phulcopy for the first time (Gatekeeper)

The release DMG is **ad-hoc signed but not Apple-notarized**, so on first launch
macOS warns that Phulcopy is "from an unidentified developer." The app is safe
to run; this is expected for independent distribution. Pick **one** of:

#### Option A — Finder (recommended for most users)

1. In **Applications**, **right-click** `Phulcopy` → **Open**.
2. In the dialog, confirm **Open**.
3. One-time only — subsequent launches open normally.

> Alternatively: double-click once, dismiss the warning, then open
> **System Settings → Privacy & Security** and click **Open Anyway**.

#### Option B — Terminal (power users / bulk installs)

```bash
xattr -dr com.apple.quarantine /Applications/Phulcopy.app
```

This strips the quarantine flag so no warning appears at all.

> A future notarized build will remove this warning entirely.

## 🛠 Tech Stack

* **Language:** Swift
* **UI Framework:** SwiftUI
* **Platform:** macOS (with AppKit integration)
* **Deployment Target:** macOS 15.0 Sequoia+

## 📦 Project Structure

```sh
PhulCopy/
├── AppDelegate.swift             # App lifecycle handler
├── PhulcopyApp.swift             # SwiftUI app entry point
├── Assets.xcassets               # App icons, images, colors
├── Models/                       # Clipboard data models
├── Services/                     # Clipboard access and persistence
├── Views/                        # SwiftUI views and UI components
├── Helpers/                      # Utility functions
├── Info.plist                    # App metadata and configuration
├── *.entitlements                # macOS app sandbox capabilities
```

## 📦 Build & Run

Clone and open in Xcode:

```sh
git clone https://github.com/samiurprapon/phulcopy.git
cd phulcopy
open Phulcopy.xcodeproj
```

Then press `Cmd + R` to build and run.

## 📦 Exporting `.app` to `.dmg`

You can create a `.dmg` installer from your compiled `.app` using the open-source tool `create-dmg`.

### ✅ Step 1: Install `create-dmg`

If you don’t already have it, install the tool globally using npm:

```sh
npm install -g create-dmg
```

> 💡 You need [Node.js](https://nodejs.org/) installed to run this.

---

### ✅ Step 2: Build the `.app` in Xcode

1. Open the project in Xcode.
2. Select the **"Any Mac (Apple Silicon, Intel)"** build target.
3. Press `Cmd + B` to build the app.
4. Right-click the generated `.app` from **Products** → **Show in Finder**.
5. Copy the `.app` to a clean output folder (e.g., `dist/` or your desktop).

---

### ✅ Step 3: Generate `.dmg` File

Use `create-dmg` in Terminal to generate a `.dmg`:

```sh
npx create-dmg ./Phulcopy.app ./
```

* `./Phulcopy.app` — path to your compiled `.app`
* `./dist` — target directory where the `.dmg` will be created

> You’ll get a `.dmg` file inside the `./dist` folder.

---

### ✅ Step 4: Share or Distribute

Once you have the `.dmg` file, you can:

* Sign and notarize it (optional, for public release)
* Upload it to your website, GitHub release, or distribute directly

## 🙌 Acknowledgements

* Named after the beloved vegetable — **ফুলকপি** — for no good reason. 🥦

## 📸 Screenshots

*(Add your screenshots here when available)*

## 📃 License

This project is licensed under the [Apache License 2.0](LICENSE).
