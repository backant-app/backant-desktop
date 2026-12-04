# Backant Desktop (macOS)

Native SwiftUI control center and menu bar companion for **Backant**.

Backant Desktop is a thin native UI layer powered by the shared **[backant-cli](https://github.com/backant-app/backant-cli)** engine (`backant overview --json`) — so Backant Desktop, terminal users, Cursor, and Claude Code always share the exact same authentication, macOS Keychain credentials, project links, and deployment behavior.

## Features

- **OAuth 2.1 + PKCE (`S256`) Browser Sign-In** — Sign in via browser with full MFA support; credentials are stored securely in **macOS Keychain**.
- **Multi-Account & Stack Management** — Manage `Personal`, `Work`, or client accounts across Cloud (Production), Staging, and Local stacks with instant account switching.
- **Projects & Pinned Account Safety** — Inspect local Backant projects, validate, push, open Studio/Dashboard links, and see which account each project is pinned to.
- **Remote Servers & Running Ports** — View remote Backant servers across stacks and inspect/open/stop local dev ports.
- **CLI & Runtime Manager** — View installed vs. latest `backant-cli` version, 1-click install/update via npm, and verify PATH / Node / Keychain diagnostics.
- **Native macOS Menu Bar + Dock App** — Lightweight Docker-style menu bar dropdown plus a full `Keep in Dock` desktop window.

## Install

1. Download the latest `.dmg` from [GitHub Releases](https://github.com/backant-app/backant-desktop/releases).
2. Open the `.dmg` and drag **Backant** into **Applications**.
3. *(Preview builds without Apple Developer notarization)* If macOS Gatekeeper warns on first launch, run:
   ```bash
   xattr -dr com.apple.quarantine /Applications/Backant.app
   ```
   Then open **Backant** from Applications.

## Build from Source

Requires macOS 14+ and Swift 5.9+ (Xcode Command Line Tools).

```bash
# Build & install to /Applications/Backant.app
./scripts/build-app.sh --install

# Build distributable DMG installer (outputs dist/Backant-<version>-<arch>.dmg)
./scripts/build-dmg.sh
```
