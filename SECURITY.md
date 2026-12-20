# Security Policy

## Supported versions

Security fixes apply to the latest release of FaderNest. Preview builds and unreleased `main` commits are not supported.

## Reporting a vulnerability

Do not open a public issue. Report vulnerabilities through GitHub's private vulnerability reporting at <https://github.com/Davin-X/FaderNest/security/advisories/new>.

Include the affected version, macOS version, Mac architecture, reproduction steps and impact. Please allow time for a fix before public disclosure.

## Scope

FaderNest requests Microphone access only for the optional virtual HDMI audio bridge and Accessibility access only for optional brightness-key mirroring. Nothing downloads automatically; update checks (daily while the app runs, toggleable in Settings, or on demand) only read the GitHub releases API. Release artifacts are signed and notarized with a Developer ID.
