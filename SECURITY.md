# Security Policy

## Supported versions

Only the [latest release](https://github.com/samiurprapon/phulcopy/releases/latest) receives security fixes.

## Reporting a vulnerability

Please do not open a public issue. Report it privately through
[GitHub's vulnerability form](https://github.com/samiurprapon/phulcopy/security/advisories/new).

Include the Phulcopy and macOS versions, steps to reproduce, and the impact you expect.
Leave real passwords, 2FA secrets and clipboard contents out of the report.

## Known limitations

These are documented behavior, not vulnerabilities:

- Clipboard history and Favorites, including generated passwords, are stored unencrypted on disk.
- Releases are ad-hoc signed and not notarized by Apple.
- The update checksum comes from GitHub, so it detects a damaged or altered download
  but not a compromised GitHub account.
