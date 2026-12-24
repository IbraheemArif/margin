# Roadmap

What margin. is going to do next, in order. The order can change when people who use it show us that something else is needed sooner. Nothing here has a date: a version is ready when it is as quick and as careful as the rest. [CHANGELOG.md](CHANGELOG.md) has what is already there.

## The rule for everything below

margin. stays fast and light, also with a document of thousands of pages. Every feature is measured on 1,000 and 5,000 pages before it is added ([docs/PERFORMANCE.md](docs/PERFORMANCE.md)): nothing may hold the window while you scroll, type or draw, nothing reads every page just because a document opened, and memory follows what is on the screen, not how long the document is.

## First: keep the promises there are

- **0.9.2** repairs the cases in which words that are blacked out on one page weren't pointed out on another. Nothing new goes before it.
- **Long documents:** after a change, only the pages it touched are looked at again. Small pictures of pages are kept only around what is in view. Copies and *Find private* show how far they are and can be stopped.
- **Checks that can be trusted:** the tests of the window run with and without movement, and a failed one says in a line what broke.

## Then: small versions, in the order in which people need them

Each brings a few things that belong together, and is tried by people before the next one begins.

1. **What they ask for:** a picture on a page, both sides of an ID card at real size, a copy that is small enough to send, initials on every page, and going through a form with each blank close up.
2. **From paper:** your iPhone as the camera and the pen, sideways and empty pages found, a photo that looks scanned, a book scan in two, photos in the right order, every page the same size, pasting onto a page and starting from the clipboard.
3. **For the whole family:** details for more than one person, keeping what you typed if you want, the same answer proposed again, totals that add up, and a signature you type.
4. **A copy like the original:** links, contents and fillable fields where that is safe, names that say what a copy is, a list of the copies you made, several pages dragged out as one PDF, a reason on a black area, and copies that screen readers can read.
5. **At home on the Mac:** the name in the title bar as in other apps, Shortcuts and Finder actions, Services, *Open PDFs with margin.* in the settings, help that works offline, and what's new, shown once.
6. **Reading and looking after you:** the way back after a link, *Page 4 of 12* while scrolling, underline and strike through, a reading view with bigger words, finding words in all your work, earlier versions of it, a warning when a link says one address and goes to another, what a PDF you were sent carries, forgetting work after a time you choose, *Sign here* flags for somebody else, colours with names, and a form read aloud.

**If it can be done well:** the Share menu, opening from the Print dialog, PDF/A for archives, and Touch ID before your details are used. Each needs a trial first, and may turn out not to fit an app that has no network and few permissions.

**1.0** is the version after which people we have never met have used it for real papers, and nothing was lost and nothing got out.

## What margin. won't do

No assistant or chat, no account, sync or cloud, no tracking of who signed what, no Word conversion, no reflowing of paragraphs, and no custom toolbars. Your work stays encrypted on your Mac and out of Spotlight, and nothing is filled in without showing it to you first.
