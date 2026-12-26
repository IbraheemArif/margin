# Security

People trust this app with private documents, so here is what it protects, what it doesn't, and how to tell me when I got it wrong.

It is early software. One person is responsible for it, and nobody independent has reviewed it yet. Before you send something sensitive, open the exported copy and check it.

**If you have 0.9.2 or an older version, please update.** In some tables the black could cover a word only in part, and on pages whose lines nearly touch it could lie beside the word. Both can be seen on the page. And *Sign all* signed the lines of others as well. Versions before 0.9.2 also didn't always point out words that are blacked out on one page and stand on another. [The changelog](CHANGELOG.md) says what to do with copies from before. What the app still can't find for you stands below, under [What isn't](#what-isnt).

## What is protected

**Your files stay on your Mac.** The app runs in Apple's App Sandbox without permission to use the network, so macOS itself stops it from uploading anything. It can only read and write files and folders you choose. Besides the sandbox it asks for exactly two permissions: to read and write the files that you pick, drop or open, and to print.

**Your original is never changed.** Copies are new files. The app refuses to save over any file you opened, added or compared with in any of its windows, photos too, also by way of a link, and also after the document was closed and opened again or the file was renamed.

**A removed page is gone.** A copy is drawn from scratch, using only the pages you kept. The text, pictures, comments and form fields of a removed page aren't in it. Neither are the document's bookmarks, title, author, attachments, scripts or earlier versions. There is one exception, about fonts, below.

**What you black out is gone.** If anything is blacked out, every page of the copy becomes a picture, and the marked pixels are overwritten with black before the picture is compressed or looked at in any other way. What was there has no effect on the copy, not even on its size. Nothing else is copied from the original, and of a cropped page only the part that others see. If one page can't be handled, nothing is saved.

**What you crop or white out is gone too.** Other programs only hide it. Here that page becomes a picture in the copy, and words that can still be seen are added to it again. The other pages stay as they are. If you show the whole page again later, what you had blacked out or whited out on the part that was cut off is covered as before.

**What you put in is made anew.** A photo opened or added as a page is kept as pixels. What the camera wrote into it, such as where it was taken, is not.

**Nothing goes out unseen.** Every copy is opened again and read before it can be sent, saved, printed or dragged out of the window, and one that isn't what you asked for can't be. In the code only a copy that has passed can be handed to the parts that write files and print, and none can be made without saying what is hidden in the whole document, so neither can be forgotten in a new place.

**Hostile files have little to reach.** A PDF may be made to attack whoever opens it. The app doesn't follow links or run scripts in a PDF, and the sandbox limits what a successful attack could get at.

## What isn't

In an ordinary copy, with nothing blacked out:

- Whatever is hidden on a page you keep stays in the file: text under a drawn shape, invisible text, and parts that another program had cropped off. The last look tells you about words nobody can see. A page you drag out, a document you split and what you print don't. Only **Black out**, white out and cropping remove things.
- Photos that are already in a PDF keep their own details. That can include where and when they were taken.
- If a kept page and a removed page share a font, the copy may hold the shapes of letters that only the removed page used. Someone could learn which letters those were, and sometimes the order they first appeared in, but not the text.

A copy with something blacked out has none of these problems. If they matter to you, use that kind.

In every copy:

- The size of a black box can hint at what was under it.
- *Find private* is a help and not a check. On twenty made-up papers that nobody who built it had seen, such as leases, lists and letters, it left 60 of 632 private places readable, at least in part: about one in ten. On the hardest of them it was about one in eight, 44 of 339. What it misses are above all rare names, first names by themselves, and names made of everyday words that stand alone on a line, such as *Rob Hunter*. Read every page yourself before you send it.
- *Find private* looks through the pages that go into the copy at that moment. One that was left out then and is put back later wasn't looked through. The head of the margin says so, but not any more once the document was closed and opened again. A detail that you left readable as a whole in one look begins without a tick in the next one, also on a page you have added since, so read the list again.
- The same thing may be written somewhere else in the document. The app finds it and offers to black it out as well, and the last look tells you on which pages a copy still says it. That counts for print and for what you typed here, and wherever the black is: on another page, on one you left out, or on a part you cropped off. Whether it may stay there is for you to decide. In a picture or a scan your Mac has to read the words first, and it may miss some. If it can't read a page at all, the last look says which one.
- The app looks for every name, number, date and address in what you covered, also by itself: *Ms Ellis* where you covered *Nora Ellis*. A sum or a share by itself, such as *£950* or *7.2 %*, is too short to be looked for. It can't know other names for the same person, such as *Nell* or *the tenant in flat 9*, or that the end of a number belongs to it.
- On a page with printed words, words that are only in a picture, such as a logo or a photo of a card, are read only if the copy is one of pictures. A page by itself with nothing blacked out on it isn't, and there nobody looks into its pictures.
- Words that everybody uses need company, or it would ask on every page. *Young* by itself isn't found if you covered *Grace Young*, and labels such as *Address* never are. Nor is a single everyday word written small: *depression*, covered by itself, is not looked for. Several of them are, *breast cancer* for example, but not if you cover them together with a name or a number: with *Nora Ellis, breast cancer* it looks for *Nora Ellis*. Cover such words by themselves.
- Some places the app doesn't look at yet: words that lie beside the paper of a page or are drawn as a pattern, and what a camera wrote into a photo. Nor does it find a name of two characters in the middle of a line of Chinese, Japanese or Korean, or a number that goes on in the next line of a table.
- It doesn't always know what you covered, and then it looks for it nowhere else. That is so for a number covered group by group, the words of a digital signature and of some notes that other programs put into a PDF, and your own words in a page number or a watermark. In a scan it goes by what your Mac could read: a name that was read wrongly is looked for as it was read. Use one bar over the whole thing.
- In a few fonts that look like handwriting, an accent or the end of a letter can look out a little from under the black. You see it on the page.
- Where a line stands at an angle, also if it is only slightly crooked, the black is an upright box around the word. Letters and digits lie under it completely, but two things can look out: an accent on a capital, such as the ring of an *Å*, and the end of a slanted letter, such as an *f* in italics, by up to a seventh of the size of the print. That is less than two points where it is 12 points large. In a font that looks like handwriting it can be four tenths. The box also covers something of the lines beside it.
- Where lines stand closer than their letters are high, the black can also touch a word beside the one that was meant. As long as that word can still be read, the app doesn't count it as covered, and doesn't ask about it on other pages. You see it on the page.
- The name of the file goes along. If it says something you blacked out, the last look says so and proposes a name without it. It doesn't recognize short forms, such as *nellis* for *Nora Ellis*. What you then type is up to you.
- The file says when it was exported and with which version of macOS.
- The original still has everything. Send the copy.

## The last look

Before a copy goes out, the app reads it back and compares what is in it with what was asked for. It looks for anything that isn't a page, for text under or instead of black areas, for pictures that were only covered, and for missing pages, signatures and answers. If something is wrong you see what it was, and nothing is sent, saved or printed.

Words you blacked out in one place may still stand in another, because you want them there: a name is covered in a letter and stays under the signature. The last look then says where, and you can send the copy all the same. It lets such words pass only where they can plainly be seen in the copy, also if nobody had found them there before, or where your own signature says them, and only if no black touches them. It names every page where they are, and every page that it couldn't read. Anywhere else they still stop the copy: under a black area, where nothing can be seen, or in the details of the file. They also stop it if the black missed the words it was meant for. What is very short, such as a number of two digits, is found everywhere, so it isn't looked for. If it stops a copy it says on which page, and not which words: people send pictures of such a message.

This is also so for words whose black area was cut off with a part of the page, or lies on a page that isn't in the copy. If you split a document into files, what is blacked out anywhere in it is looked for in every one of them. If one still says it, no file is written before you have decided. A page that is dragged out of the window can't be asked about in the middle of the drag. If it says something that is blacked out anywhere in the document, no file is written, and a message leads you to the last look for it. A page that you deleted from the document has no say in any of this.

To know where else the words you blacked out are written, the app reads the pages of the copy before it is made. A page that nobody could read isn't one without words, so the last look names it.

Several pages are made and read back at once, to save time. That changes nothing about the copy or about what is checked: every page is looked at, and the copy goes out only when all of them were.

It is a second pair of eyes and not a proof. These things it can't notice:

- Something you meant to black out and didn't. It knows what was under a black area only if whoever made the area said so, and in pictures and scans it finds the same words elsewhere only as far as your Mac could read them.
- Hidden text with something else to see in the same place, such as words under a photo. Words under a flat shape it does report.
- A page that was exchanged for one that looks nearly the same from a distance.

## Searchable copies

A copy made of pictures has no text. So the app lets macOS recognize the words in the finished pictures, with the black already in them, and adds those. This happens on your Mac. Whoever reads the pictures is never shown the original, and words that touch a black area are left out. No other word is, or a questionnaire in which every *No* can be copied but no *Yes* would say what is under the black. Words beside each other have one space between them, however wide the gap is, and none is added beside black.

## Files on their way

Mail, Messages and AirDrop can only take a file. While you send, the copy lies in the app's own part of your Mac, in a folder only you can open. It is deleted two minutes after it was handed over or the window was closed, at once when you forget the document, when the app quits, and when it starts again after it was stopped in the middle.

A PDF or a picture that you drop on the window without its file, from a web page for example, lies in the same folder until it was read. If you open it that way instead of adding it to a document, it stays there until the app quits. The app also keeps it with your work on it, encrypted like the rest and also if you only read it, because there is no other file to open from your recent documents. It goes when you forget that document.

## The folder for finished PDFs

If you want one, finished copies go into a folder of yours, *margin* in Documents unless you choose another. You make or choose it in the Mac's own window, and that is the only way the app gets permission for it: for this one folder and what is in it, and for nothing beside it. macOS gives the app a note of that permission, which it keeps, and uses only while it writes a copy or looks whether the folder is still there. If macOS gives no such permission, there is no folder, and you choose a place each time.

Only copies that passed the last look are written there, and your work never is. Each is written under a hidden name first and gets its own once it is whole. macOS gives it that name only if nothing has it, so no file is replaced, also not one that another program puts there in the same moment. If the app is stopped in the middle, what is left under the hidden name is deleted the next time a copy is saved there.

**What lies in that folder isn't encrypted.** It is like any other folder of yours: other people who use your account can read what is in it, and so can apps that may read your Documents, your backups, and iCloud if your Documents are kept there. Lock a copy with a password in *Save as…* if that matters.

Which folder it is stands in the app's settings on this Mac, which aren't encrypted either. It stays there while you choose a place for each copy, so that you can go back to it. *Forget everything* deletes that note and nothing in the folder.

## On paper

What is printed is a copy that passed the last look. The app makes it in memory and hands it to macOS, which keeps the pages and the name of the document until they are printed, and the name for longer, in the list of print jobs. Other people can see that list on a shared printer. What you blacked out is taken out of that name.

The print panel belongs to macOS. It can save a PDF by itself, and what it saves is the same copy. But it doesn't know which file is your original, so if you give it that name and agree, it replaces it.

## Words and marks you copy

What you copy lies on the clipboard, where every app on your Mac can read it. It is not passed on to your other devices, also if you copy it while you type, from the find field or from your details in the settings. Words under a black area are never selected or copied, also not with your notes: a highlight quotes *[blacked out]* there. One thing can be: an answer you typed and then blacked out, if you go back into its blank and copy it there yourself. A black area that you copy doesn't take along what was under it. What you paste here is checked as if a stranger had written it.

**Look Up** and **Services** in the menus hand the words you selected to macOS or to another app. That only happens when you choose them. Look Up is part of macOS, and may ask Apple about the words over the internet, depending on your settings.

**Report a Problem**, **Report a Security Problem**, **Look for a Newer Version** and **Source code** open a page in your browser. The app sends nothing along. It has no network and can't tell you that there is a newer version, so look now and then.

## Your work

Your marks, answers and signature, the words you blacked out, and the files and photos you added are as private as the document itself. The app keeps them so that they are still there the next time, with the place where you were reading, and a small picture of the first page for the list of recent documents. All of it is encrypted, with a key in your Mac's Keychain, in the app's own part of your Mac. The words of a watermark and of page numbers are kept in the same way, with the document they are on. The app's settings, which aren't encrypted, only hold how they looked and where they stood. The names of your files are encrypted too. [docs/storage/PROTECTION.md](docs/storage/PROTECTION.md) says exactly what is protected, what someone can still see from outside, and what deleting can promise.

Two people's copies of one blank form hold the same bytes. So when you open a PDF that is like one you worked on, and the app can't prove that it is the same file, it asks, and shows nothing of the earlier work before you answer but when you worked on it and, if there is more than one, the names of the files.

A PDF you have worked on shows nothing of that work when you open it from Finder or with *Open…*, until you have chosen to go on with it. Before that you only see when it was, how much there is, how many details are blacked out in it, and a small picture of its first page. A PDF with a password has no such picture, and nothing is said about it before you have typed the password. If you tick *Always continue*, the work is shown at once, as it is when you choose the document from the list in the app.

**If you start fresh, what you blacked out before is in the open again**, because that belongs to the earlier work. A copy of the fresh one holds it, and the last look only speaks of what is in front of you. So the question names the details that are blacked out before you choose.

**Revert to Original** takes everything you did off the document, also what you blacked out, which is then in the open again. Before that, the work as it was is kept as earlier work, encrypted like the rest, so that Undo and *Go Back to Earlier Work* can bring it back. It goes when you forget the document. Your PDFs, the files you added, your details, your signatures and the folder for finished PDFs aren't touched.

If you bring your marks to a new version of a PDF, the app finds the pages again by their words. It can't know whether a black area is still over the right ones, so it tells you to check, names each page that is held back or has black on it and that it isn't sure about, and says so if one of them isn't there any more. What was on it may be on another page then.

**Forget This Document** deletes the work on one document, with any other work on the same file and on the version it was brought from, unless that one lies somewhere else by now, and **Forget everything** in the settings deletes all of it, the key, and what macOS noted about the app's windows and open panels. Neither touches your PDFs, and neither reaches a backup. If something can't be deleted, the app says so. What was damaged or exchanged, or lost its key, is set aside and not deleted. It is listed in the settings, where you can delete it too.

If something else deleted or damaged the list of your work, the app can't tell an older state from the last one. It says so when you open a document, so that you check it before you send anything, above all what should be black.

If the store can't be opened, for example because its key is gone, the app keeps your work in memory until you quit. It says so in the window, asks before quitting, and writes nothing down in any other way.

The password of a locked PDF is kept in memory while the document is open, because a second copy of it has to be opened for drawing. It is never written down, so you are asked for it each time. The work on a locked PDF is kept like any other, but no picture of its first page is.

macOS itself may keep names of files you opened, in Finder for example. The app gives it none: it keeps no list of recent documents with the Mac, and it turns off the pictures of windows that macOS keeps for the next launch.

## What nothing here can do

The app can't protect you from other software on your Mac. Software that runs under your account and isn't in a sandbox can exchange or delete the key to your saved work, put older files back, and ask you for things in the name of others. The app notices some of that and says so. [docs/storage/PROTECTION.md](docs/storage/PROTECTION.md) says what. Nor can it protect you from someone using your account, or from mistakes in the part of macOS that reads PDFs. A hostile or damaged file may still make the app close or stop responding.

## Limits

- Files up to 500 MB, and up to 10,000 pages altogether
- Pages up to 200 inches on a side
- Blacking out: up to 300 pages at a time. Pages are kept at 300 dpi, photos and scans at 200, and very large pages at less. A page that would need less than 144 dpi is refused: about 31 by 31 inches.
- No files whose maker doesn't allow changes or copying. Locked files can be opened with their password, but not added to another document.
- Up to 5,000 marks on a page

## How it is checked

The tests build PDFs with a marker in every place a PDF can keep something, export them, and search every byte of the result, also after decompressing it. Others check each pixel under a black mark, on pages turned and cropped in every way, and make copies that differ only in what was blacked out, which have to be the same. The last look is tested with copies that were tampered with. A table takes each thing that can be hidden, printed, typed, on a page that was left out or in the name of the file, past each way out, and checks that somebody hears of it and that the copies don't say it. Other tests work the real window from the first click to the saved file, and look for what was held back in its bytes. They quit and start the app again, kill it in the middle of its work, fill its disk, take its key away and delete its store, and check that what it said was kept is there and what was forgotten isn't. Then `Scripts/check-export.sh` has two other PDF libraries, pypdf and PDFium, take five copies of the sample apart, and `Scripts/check-app.sh` looks at the finished app: that its permissions are exactly the three it should have, that the hardened runtime is on, that it isn't linked with the network libraries of macOS, and that no file is in it that shouldn't be.

The tests of copies and of the store, with those that kill a process while it saves and fill its disk, the two other libraries and the look at the finished app run on every change. The tests that work the window, where the app itself is killed and its store deleted, take longer. They run every night and before each release. [docs/TESTING.md](docs/TESTING.md) says more.

## Telling me about a problem

Please don't open a public issue. Use **Report a vulnerability** on this repository's **Security** tab, which only I can see. *Report a Security Problem* in the app's Help menu goes there. Something left behind in an exported file is the most important kind. Don't attach a real private document: a made-up one, or steps for the sample, is better.

I do this in my own time and will answer as soon as I can. Only the latest version gets fixes.
