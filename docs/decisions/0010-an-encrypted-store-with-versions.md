# 0010: Work is kept in an encrypted store with versions

Since 18 December 2026.

## What was decided

Work, details and signatures are kept in a store of the app's own, `PrivateStore`. Every record is sealed with AES-GCM. The one key lies in the login Keychain, and never in a file of the store. The store, the state of a document and the saved work in it each have a version. Old ones are read for good, and one that is too new is left alone.

## Why

- Marks, answers and the words somebody blacked out are as private as the document itself. Backups and other software could read a plain file.
- Work is the only thing that exists nowhere else. So a save must never leave less than there was before, whenever the app is stopped.

## What else there was

- *The data protection Keychain*, which Apple recommends. It needs a provisioning profile, and an app that somebody builds without a certificate can't use it at all. An open project has to work for people who build it themselves.
- *One key for each store.* Only written down, because the software it would help against can do most other harm all the same.
- *Leaving the store out of backups.* Decided against: a broken drive is a far more likely harm than somebody reading an encrypted backup.

[PROTECTION.md](../storage/PROTECTION.md) has the reasons in full.

## What follows

- If the key is lost, so is the work. The app says so and deletes nothing.
- After each build without a certificate, macOS asks for the password of the login Keychain, because every such build is another app to it.
- Other software of the same user isn't kept out. That is said, and not promised.
- A released format never changes. `Tests/PrivateStoreTests/Fixtures` has stores that version 1 wrote, and every later version has to open them. Those files are never edited.
- Saved work is written with the lowest version that can hold it, so that older apps can still open what they understand.
