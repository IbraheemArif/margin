# Security

People trust this app with private documents, so here is what it protects, what it doesn't, and how to tell me when I got it wrong.

It is early software written by one person, and nobody independent has reviewed it. Before you send something sensitive, open the exported copy and check it.

## What is protected

**Your files stay on your Mac.** The app runs in Apple's App Sandbox without permission to use the network, so macOS itself stops it from uploading anything. It can only read and write files you choose.

**Your original is never changed.** Exports are new files. The app refuses to save over any file you opened or added, also by way of a link.

**A removed page is gone.** A copy is drawn from scratch, using only the pages you kept. The text, pictures, comments and form fields of a removed page aren't in it. Neither are the document's bookmarks, title, author, attachments, scripts or earlier versions. There is one exception, about fonts, below.

**What you black out is gone.** If anything is blacked out, every page of the copy becomes a picture at 144 dpi, and the marked pixels are overwritten with black. Nothing else is copied from the original. If one page can't be handled, nothing is saved.

**Hostile files have little to reach.** A PDF may be made to attack whoever opens it. The app doesn't follow links or run scripts in a PDF, and the sandbox limits what a successful attack could get at.

## What isn't

In an ordinary copy, with nothing blacked out:

- Whatever is hidden on a page you keep stays in the file: text under a drawn shape, invisible text, and parts that were cropped off. Only Mark redaction removes things.
- Photos keep their own details. That can include where and when they were taken.
- If a kept page and a removed page share a font, the copy may hold the shapes of letters that only the removed page used. Someone could learn which letters those were, and sometimes the order they first appeared in, but not the text.

A copy with something blacked out has none of these problems. If they matter to you, use that kind.

In every copy:

- The size of a black box can hint at what was under it, and the same thing may be written somewhere else in the document. The app can't notice that for you.
- The file says when it was exported and with which version of macOS.
- The original still has everything. Send the copy.

The app also can't protect you from other software on your Mac, from someone using your account, or from mistakes in the part of macOS that reads PDFs. A hostile or damaged file may still make the app close or stop responding.

## Limits

- Files up to 500 MB, and up to 500 pages altogether
- Pages up to 200 inches on a side
- Blacking out: up to 100 pages, up to 20 megapixels a page, upright and uncropped pages only
- No files that need a password, or whose maker doesn't allow changes or copying

## How it is checked

The tests build PDFs with a marker in every place a PDF can keep something, export them, and search every byte of the result, also after decompressing it. Others check each pixel under a black mark. Then `Scripts/check-export.sh` has two other PDF libraries, pypdf and PDFium, take the exported sample apart. All of it runs on every change.

## Telling me about a problem

Please don't open a public issue. Use **Report a vulnerability** on this repository's **Security** tab, which only I can see. Something left behind in an exported file is the most important kind. Don't attach a real private document: a made-up one, or steps for the sample, is better.

I do this in my own time and will answer as soon as I can. Only the latest version gets fixes.
