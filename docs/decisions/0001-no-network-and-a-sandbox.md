# 0001: No network, and a sandbox

Since the first commit, 18 December 2026.

## What was decided

The app runs in Apple's App Sandbox and has no permission to use the network. Besides the sandbox it asks for two things: to read and write the files a person picks, drops or opens, and to print. No other entitlement is added.

## Why

People open private documents with it. A promise not to upload them would have to be believed. Without the permission macOS stops the app itself, and anyone can check that with `codesign --display --entitlements - Margin.app`. The sandbox also limits what a PDF that was made to attack its reader could get at.

## What else there was

Nothing else is written down. An app without a sandbox could only promise it.

## What follows

- Nothing in the app can depend on a server: no account, no sync, no crash reports, no check for a new version. Whoever wants the next version has to look for it.
- `Scripts/check-app.sh` compares the entitlements of the built app with `Resources/Margin.entitlements`, and fails if the app is linked with `Network`, `CFNetwork` or `WebKit`. It runs on every push.
- The app can't simply write to a folder. The one for finished PDFs is chosen in the Mac's own window, and the permission is kept as a security-scoped bookmark (`KeptFolder`).
- Links on a page and *Report a Problem* are handed to the browser.
- macOS itself may go online for what it offers in any app, such as *Look Up*. [SECURITY.md](../../SECURITY.md) says so.
