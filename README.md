<p align="center">
  <img src="./assets/playstore.png" alt="Phulcopy icon" width="120"/>
</p>

# 🥦 Phulcopy (ফুলকপি)

Phulcopy is an open-source clipboard manager for the macOS menu bar. Search what you’ve copied, keep frequently used items in Favorites, and paste a previous clipping without leaving your active app.

## 🚀 Features

- 📋 **Clipboard history:** Search and reuse copied text, images, and files. History survives app restarts.
- ⌨️ **Quick paste:** Press `Option+C` to open clipboard history at the pointer, select an item with the arrow keys, and press `Return` to paste it into the previous app. Change the shortcut in Preferences.
- ⭐ **Favorites:** Keep clippings you use often in one place.
- 🔑 **Password generator and authenticator:** Generate passwords and copy time-based one-time codes from the menu bar.
- 🖍 **Customization:** Adjust window size, fonts, and appearance in Preferences.

## 💾 Download and install

Phulcopy requires macOS 14 (Sonoma) or later.

1. Download `Phulcopy-<version>.dmg` from the [latest release](https://github.com/samiurprapon/Phulcopy/releases/latest).
2. If you’re updating, quit Phulcopy from its menu bar icon.
3. Open the DMG and drag **Phulcopy** into **Applications**. Choose **Replace** if prompted.
4. Open Phulcopy from **Applications**. Click its icon in the menu bar to get started.

### ⚠️ First launch on macOS

Phulcopy is ad-hoc signed and isn’t notarized by Apple. If macOS blocks it, dismiss the alert, then open **System Settings → Privacy & Security**, click **Open Anyway**, and confirm.

If you installed Phulcopy in **Applications** and prefer Terminal, run:

```sh
xattr -dr com.apple.quarantine /Applications/Phulcopy.app
```

## 🔒 Privacy and security

- **Clipboard history and Favorites are stored locally and are not encrypted.** This can include passwords you copy or generate. Use a dedicated password manager for important credentials.
- **Generated passwords are saved to Favorites** when you copy them. Delete the entry if you don’t want to keep it.
- **Authenticator accounts** are stored in the macOS Keychain.
- **Private Mode** pauses clipboard capture. Phulcopy also skips items marked concealed or transient by the app that copied them.
- Phulcopy does not track or sync your data. It contacts GitHub to check for or download updates, and verifies downloads against the SHA-256 published by GitHub.

For private vulnerability reporting, see [SECURITY.md](SECURITY.md).

## 🤝 Contributing

Bug reports and pull requests are welcome. See the [contributing guide](CONTRIBUTING.md) to build from source, run tests, or package a local DMG.
