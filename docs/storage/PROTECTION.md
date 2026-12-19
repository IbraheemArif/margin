# What is protected, and what isn't

Every record is encrypted with AES-GCM and one random 256-bit key. The key is in the login Keychain, which isn't synced to other devices, and never in a file of the store.

## What someone can see without the key

The store's folder is only open to the user's own account (folders 0700, files 0600). Someone who gets to the files anyway, for example on a backup disk, can't read any name, title, detail, signature or state. They can see:

- how many documents, added files and records there are, and the size of each. Sizes aren't padded, so the size of the details record hints at how much was typed in.
- which record is of which kind, so also whether there are details and signatures at all
- when each was last written, a number that goes up with every save, and a random one that is the same for the whole store
- that something was set aside, and why

The names of the files are random numbers, or fixed ones that are the same for everybody.

## What changing the files can do

Each record proves which record it is, its kind, its version and its revision. The list of records says which revision should be there. So a changed, cut, swapped or older record is noticed, reported and set aside, and so is something forgotten that was put back, or a record from another store with the same key. If the list itself is an older one, the records that are newer than it show that. It is then made again and reported, and what was put back together with it is used.

One thing can't be noticed: the store going back to a state that it was **really in** at one moment, while the app isn't running. Restoring a backup does exactly that, and looks the same. It doesn't take the whole folder, only every file that has changed since that moment.

Nobody can make the app forget everything by putting a file in the folder. The note that says so is sealed with the key. Deleting the files directly is always possible for someone who can write to the folder, and the app then says that everything is gone. The key stays, so a backup of the folder can still be opened.

## What it doesn't protect against

- Other software running as the same user with more rights than usual, or anyone using the unlocked account. The key and the opened work are in memory while the app runs.
- Copies outside the store: the PDFs themselves, what was exported, and the lists of recent files and windows that macOS keeps.

## Where the key lives

macOS has two kinds of Keychain. Apple recommends the newer one, the data protection Keychain, and says that the older one, which the login Keychain is, will be deprecated some day ([TN3137](https://developer.apple.com/documentation/technotes/tn3137-on-mac-keychains)). This store uses the login Keychain all the same:

| | Signed with Developer ID | Built on this Mac, ad hoc |
| --- | --- | --- |
| Data protection Keychain | Only with entitlements that a provisioning profile has to allow | Impossible: adding fails with -34018. Looking says "not found", which is easily mistaken for a lost key |
| Login Keychain | Works in the sandbox, without an entitlement | Works in the sandbox, without an entitlement |

An open project has to work for people who build it themselves, and one Keychain for everyone is simpler than two with a move between them. `KeyKeeper` is the place to add the other one.

### What happens to the key

| | Signed with Developer ID | Built on this Mac, ad hoc |
| --- | --- | --- |
| Who can read it | The app that made it. macOS recognises it by its Developer ID team and identifier | The exact build that made it |
| After an update or a new build | It should go on working without a question, as long as the team and the identifier stay the same | macOS asks for permission with the login password. "Always Allow" is enough for that build. If it is refused, the store throws `keyRefused` and changes nothing, and the older build can still read the key |
| When switching between the two | macOS asks, as for any other app | The same |
| Deleting it | The app can | Any build can, without a question |

The ad hoc column was measured with `Scripts/check-keychain.sh`, on macOS 26.4 with questions turned off, so "asks" is seen there as a refusal. The Developer ID column comes from Apple's documentation and forums and **has not been tried**. Someone who builds often can avoid the question by signing with a certificate of their own.

A sandboxed app's own folder is also tied to its signature since macOS 14, so macOS may ask about that too after a new build.

### When the key is deleted while the app runs

The app still has it in memory. Before anything counts as saved, the store looks whether the key is still in the Keychain, and puts it back and reports it if not. It only asks for the item's attributes, which aren't encrypted. The same script shows that this works for a key of another build, with questions turned off. It takes about 0.14 ms.

So deleting the key in Keychain Access is not a way to forget everything while the app is open.

### When the key is lost

It can be: the app's identifier changed, the item was deleted in Keychain Access, or an administrator reset the login password and macOS started a new login Keychain. Since macOS 26.4 a Keychain file may also need something that isn't in the file, so copying it to another Mac by hand isn't enough.

Without the key, the records can't be opened by anyone. The store says so, leaves them alone, and starts again only when told to. The old records are then set aside and not deleted, but there is no function to bring them back.

## What deleting can promise

Deleting on an SSD is a request and not an act. The drive keeps the old contents somewhere until it needs the space, and macOS never writes over them in place either, so writing zeros first would change nothing. Every save also leaves an older version behind in this way.

**Forget this document** deletes its record, the files added to it, what was set aside of it, and what a save that was killed half way has left, and the store can't open them again. What the drive still holds is encrypted, but the key is still there for the other documents. Someone with the key and special access to the raw drive might find old versions.

**Forget everything** deletes the key first and then every record. What the drive, a snapshot or a backup still holds is then unreadable, unless a copy of the key survived. The Keychain file is on the same drive and in the same backups, protected by the login password, so an old copy of it may still hold the key.

Neither reaches Time Machine, local snapshots or other backups. The people who need more than this should turn on FileVault, which protects all of it when the Mac is off, and delete the backups too.

Everything in the store's folders is deleted, also what isn't the store's own. Five empty folders and an empty lock file stay behind.

## Why it is in backups

The store is not excluded from Time Machine. The work in it exists nowhere else, and losing months of it with a broken drive is a far more likely harm than someone reading a backup that is encrypted. [Apple's advice](https://developer.apple.com/documentation/foundation/optimizing-your-app-s-data-for-icloud-backup) is also not to exclude what a person can't easily make again. The price is that forgetting doesn't reach a backup.
