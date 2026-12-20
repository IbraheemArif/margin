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

Each record proves which record it is, its kind, its version and its revision. The list of records says which revision should be there. So as long as that list is there, a changed, cut, swapped or older record is noticed, reported and set aside, and so is something forgotten that was put back, or a record from another store with the same key.

**Without the list, an older record looks like the last one.** The list can be deleted, damaged or exchanged for an older one. It is then made again from the records, because the other way would be to lose them all, and that is always reported.

- While the app runs it still knows what the list said, and what is older or was forgotten is set aside all the same.
- When the store is opened, nothing can tell. What is there is used, and marked. When such a document is opened, the app says that this may be an older state, and that what should be black has to be checked. The mark stays until something in it is changed.

One thing can't be noticed at all: the store going back to a state that it was **really in** at one moment, while the app isn't running. Restoring a backup does exactly that, and looks the same. It doesn't take the whole folder, only every file that has changed since that moment, with the list.

**Nobody can make the app forget everything by putting a file in the folder, as long as the key is there.** The note that says so is sealed with it. Once the key is gone, nothing can prove a note any more. It still has to count, because the app deletes the key first, and a note without a key is what is left if it is stopped just then. So it has to be a whole one at least, with the number of the key that the list was sealed with. Anyone can read that number in the folder and copy it. What such a note deletes can't be opened by anyone at that moment, but it could be if the key came back from a backup. That is why the app says when it has followed one.

Deleting the files directly is always possible for someone who can write to the folder, and the app then says that everything is gone. The key stays, so a backup of the folder can still be opened.

## What it doesn't protect against

**Other software that runs as the same user.** The app is in a sandbox, and most software on a Mac isn't. Between the two there are only questions: macOS asks the person before it hands the key of one program to another, and since macOS 14 before one program reads in the folder of another. Someone can say yes to both without knowing what it was about. And for some things it doesn't ask at all. Such software can

- delete the key, put another one in its place, or put one there that it knows before the app has made its own
- read the PDFs themselves wherever it may read files
- with more rights than usual, read the memory of the app, where the key and the opened work are while it runs.

The store notices some of it, as this page says. It can't prevent it, and the app never says that it could.

**Anyone who uses the unlocked account.**

**Copies outside the store:** the PDFs, what was exported, and the lists of recent files and windows that macOS keeps.

## Where the key lives

macOS has two kinds of Keychain. Apple recommends the newer one, the data protection Keychain, and says that the older one, which the login Keychain is, will be deprecated some day ([TN3137](https://developer.apple.com/documentation/technotes/tn3137-on-mac-keychains)). This store uses the login Keychain all the same:

| | Signed with Developer ID | Built on this Mac, ad hoc |
| --- | --- | --- |
| Data protection Keychain | Only with entitlements that a provisioning profile has to allow | Impossible: adding fails with -34018. Looking says "not found", which is easily mistaken for a lost key |
| Login Keychain | Works in the sandbox, without an entitlement | Works in the sandbox, without an entitlement |

An open project has to work for people who build it themselves, and one Keychain for everyone is simpler than two with a move between them. `KeyKeeper` is the place to add the other one.

That decides which of Apple's means there are:

| | Here | In the other Keychain |
| --- | --- | --- |
| Not synced to other devices (`kSecAttrSynchronizable`) | Yes. Only what is added with that attribute is synced, and the key isn't | The same |
| Only readable on this device (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`) | No. Apple's header says that such classes aren't supported for these items. The Keychain file is in backups, locked with the login password | Yes |
| A group that only the app is in (`kSecAttrAccessGroup`) | No. macOS asks the person when another program wants the key, and lets any program delete it | Yes, so others can neither read the key nor put one there |

The last two are worth having once releases are signed with a provisioning profile. It takes the entitlement `keychain-access-groups`, the profile that allows it, and a move of the key that people have by then.

### What happens to the key

| | Signed with Developer ID | Built on this Mac, ad hoc |
| --- | --- | --- |
| Who can read it without a question | The app that made it. macOS recognises it by its Developer ID team and identifier | The exact build that made it |
| After an update or a new build | It should go on working without a question, as long as the team and the identifier stay the same | macOS asks for permission with the login password. "Always Allow" is enough for that build. If it is refused, the store throws `keyRefused` and changes nothing, and the older build can still read the key |
| When switching between the two | macOS asks, as for any other app | The same |
| Deleting it | The app can | Any build can, without a question |

The ad hoc column was measured with `Scripts/check-keychain.sh`, on macOS 26.4 with questions turned off, so "asks" is seen there as a refusal. The Developer ID column comes from Apple's documentation and forums and **has not been tried**. Someone who builds often can avoid the question by signing with a certificate of their own.

A sandboxed app's own folder is also tied to its signature since macOS 14, so macOS may ask about that too after a new build.

### When the key is deleted while the app runs

The app still has it in memory. Before anything counts as saved, the store looks whether the key is still in the Keychain, and puts it back and reports it if not. It only asks for the item's attributes, which aren't encrypted. The same script shows that this works for a key of another build, with questions turned off. It takes about 0.14 ms.

So deleting the key in Keychain Access is not a way to forget everything while the app is open.

### When another key is in its place

With the key the Keychain has its number: 16 bytes that are made from it and say nothing about it, in an attribute that isn't encrypted (`kSecAttrGeneric`). The same number is in the clear in every record. The store compares the two before anything counts as saved. If they differ, nothing is saved, and the app says so and asks before quitting, because whatever was saved now couldn't be opened the next time. Deleting still works.

The store doesn't put its own key back by itself. The other one may open something else, such as a store that someone has just put back from a backup. The message has a button for it, and says that the other key is deleted then. The Keychain exchanges the two in one step, so that there is never none.

This is meant for accidents, such as a Keychain that was put back. It isn't a defence: whoever puts a key there on purpose can give it the right number. And a key from before there were numbers has none. The store goes on using it, and compares it only when it is opened, so an exchange is noticed then and not before.

All of this was tried with a stand-in for the Keychain, and not yet with the real one. `Scripts/check-keychain.sh` does that.

### When there is a key already

A new store uses the key that it finds, and makes one only if there is none. The key stays on purpose when the folder is deleted. A backup of the folder can then still be opened, also after something new was saved.

The price is that a program of the same user can put a key there that it knows, before the app has saved anything or after everything was forgotten. The app can't tell. Whoever knows that key and gets a copy of the folder can read everything in it, and can write records that pass for real ones.

A key of its own for each store, found by the number in its records, would prevent that. It would mean several keys side by side, one for each folder there ever was, and the software it helps against can do most of the other things above all the same. So for now it is only written down here.

### When the key is lost

It can be: the app's identifier changed, the item was deleted in Keychain Access, or an administrator reset the login password and macOS started a new login Keychain. Since macOS 26.4 a Keychain file may also need something that isn't in the file, so copying it to another Mac by hand isn't enough.

Without the key, the records can't be opened by anyone. The store says so, leaves them alone, and starts again only when told to. Until then, putting the key back is enough to open everything.

After starting again, the old records are set aside and not deleted, but there is no function to bring them back, also not with their key. The app says so before anyone agrees. A way back would need the old key and the new one at once, and the old list with its records, because what was forgotten or replaced before lies beside them.

## What deleting can promise

Deleting on an SSD is a request and not an act. The drive keeps the old contents somewhere until it needs the space, and macOS never writes over them in place either, so writing zeros first would change nothing. Every save also leaves an older version behind in this way.

**Forget this document** deletes its record, other work on the very same file, what either was brought from, the files added to them, what was set aside of it, and what a save that was killed half way has left, and the store can't open them again. What the drive still holds is encrypted, but the key is still there for the other documents. Someone with the key and special access to the raw drive might find old versions.

**Forget everything** deletes the key first and then every record. What the drive, a snapshot or a backup still holds is then unreadable, unless a copy of the key survived. The Keychain file is on the same drive and in the same backups, protected by the login password, so an old copy of it may still hold the key.

It doesn't need a store that opens. It works the same if the key is gone, if the Keychain refuses it, because deleting a key needs no permission, and if a newer version made the store.

**What was set aside** is deleted by both, as far as it belongs to what is forgotten. After starting again, or if the record of a document was damaged, there is nothing left that someone could choose. So the settings have a row for it, and *Forget everything* can be pressed as long as anything is there or the store doesn't open.

**If something can't be deleted**, everything else goes all the same, and the app says that not everything could be deleted. It only says that nothing was if that is so. What was begun is written down and goes on when the store is next opened, with two exceptions: on a full disk there may be no room to write it down, and without the key nobody can seal the note for forgetting everything.

Neither reaches Time Machine, local snapshots or other backups. The people who need more than this should turn on FileVault, which protects all of it when the Mac is off, and delete the backups too.

Everything in the store's folders is deleted, also what isn't the store's own. Five empty folders and an empty lock file stay behind.

## Why it is in backups

The store is not excluded from Time Machine. The work in it exists nowhere else, and losing months of it with a broken drive is a far more likely harm than someone reading a backup that is encrypted. [Apple's advice](https://developer.apple.com/documentation/foundation/optimizing-your-app-s-data-for-icloud-backup) is also not to exclude what a person can't easily make again. The price is that forgetting doesn't reach a backup.
