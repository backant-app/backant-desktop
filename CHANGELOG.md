# Changelog

All notable changes to **Backant Desktop** (`Backant.app`) are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.5.7] - 2026-12-05

### Added
- Native macOS SwiftUI menu bar and Dock control center powered by the shared `backant-cli` engine (`backant overview --json`).
- OAuth 2.1 + PKCE browser sign-in with macOS Keychain credential storage, multi-account/stack switcher, local project inspector, remote server view, and 1-click CLI installer/updater.

### Changed
- Simplified sidebar navigation to Projects, Accounts, and Settings and collapsed Diagnostics section by default.

## [0.5.6] - 2026-12-04

### Added
- Single-line accordion Projects list with active target badge and 1-click `Set Active` project switching.

### Changed
- Updated GitHub repository links and Sparkle appcast feed URLs to the `backant-app` organization.

## [0.5.5] - 2026-12-04

### Added
- Integrated Sparkle 2 native macOS auto-updater and suppressed duplicate CLI update alerts inside the app.

## [0.5.4] - 2026-12-04

### Changed
- Updated local project configuration hints to reference `backant.config.json`.

## [0.5.3] - 2026-12-04

### Added
- Automatic background checks for DMG releases and 1-click `backant-cli` + global AI skill updates.

## [0.5.2] - 2026-12-03

### Added
- Aligned copyable AI starter prompt with the SaaS-first CLI workflow and added 1-click `Start Dev Mode` project action.

### Fixed
- Simplified menu bar status icon to display warning badges only for actionable alerts and surfaced active alerts directly in the dropdown menu.

## [0.5.0] - 2026-12-02

### Added
- Guided 3-step onboarding flow and 1-click global AI coding agent skill sync (`Claude Code`, `Cursor`, `Antigravity`, `Codex`).

## [0.4.0] - 2026-12-02

### Changed
- Aligned Desktop JSON bridge contract with `backant-cli v0.4.0` (`overview --json`, OAuth 2.1 + Keychain accounts) and added `VERSION` tag verification in CI/release workflows.

## [0.3.0] - 2026-12-02

### Added
- Initial **Backant Desktop** macOS SwiftUI application sharing the `backant-cli` engine, with automated arm64 `.dmg` build and GitHub Releases workflow.
