# Security

People trust this app with private documents, so here is what it protects, what it doesn't, and how to tell me when I got it wrong.

It is early software written by one person, and nobody independent has reviewed it. Before you send something sensitive, open the exported copy and check it.

## What is protected

**Your files stay on your Mac.** The app runs in Apple's App Sandbox without permission to use the network, so macOS itself stops it from uploading anything. It can only read and write files you choose.

**Your original is never changed.** Exports are new files. The app refuses to save over any file you opened or added, also by way of a link.

**A removed page is gone.** A copy is drawn from scratch, using only the pages you kept. The text, pictures, comments and form fields of a removed page aren't in it. Neither are the document's bookmarks, title, author, attachments, scripts or earlier versions. There is one exception, about fonts, below.

**What you black out is gone.** If anything is blacked out, every page of the copy becomes a picture, and the marked pixels are overwritten with black before the picture is compressed or looked at in any other way. What was there has no effect on the copy, not even on its size. Nothing else is copied from the original, and of a cropped page only the part that others see. If one page can't be handled, nothing is saved.

**What you put in is made anew.** A photo added as a page is kept as pixels. What the camera wrote into it, such as where it was taken, is not.

**Hostile files have little to reach.** A PDF may be made to attack whoever opens it. The app doesn't follow links or run scripts in a PDF, and the sandbox limits what a successful attack could get at.

## What isn't

In an ordinary copy, with nothing blacked out:

- Whatever is hidden on a page you keep stays in the file: text under a drawn shape, invisible text, and parts that were cropped off. Only Mark redaction removes things.
- Photos that are already in a PDF keep their own details. That can include where and when they were taken.
- If a kept page and a removed page share a font, the copy may hold the shapes of letters that only the removed page used. Someone could learn which letters those were, and sometimes the order they first appeared in, but not the text.

A copy with something blacked out has none of these problems. If they matter to you, use that kind.

In every copy:

- The size of a black box can hint at what was under it, and the same thing may be written somewhere else in the document. The app can't notice that for you.
- The file says when it was exported and with which version of macOS.
- The original still has everything. Send the copy.

## The last look

The core can read a finished copy back and compare what is in it with what was asked for. It looks for anything that isn't a page, for text under or instead of black areas, for pictures that were only covered, and for missing pages, signatures and answers. If something is wrong there is no report, only a list of what was wrong. The window doesn't do this yet.

It is a second pair of eyes and not a proof. These things it can't notice:

- Something you meant to black out and didn't. It knows what was under a black area only if whoever made the area said so, and it finds the same words elsewhere only in text, not in pictures.
- Hidden text with something else to see in the same place, such as words under a photo. Words under a flat shape it does report.
- A page that was exchanged for one that looks nearly the same from a distance.

## Searchable copies

A copy made of pictures has no text. The core can add text that someone recognizes in the finished pictures, with the black already in them. Whoever does that is never shown the original, and words that touch a black area are left out. The app has no such reader yet, so its copies can't be searched.

## Your work

The core can turn your work on a document into data to be kept: marks, signatures, answers, and the words you blacked out if they are known. That is as private as the document itself. The app doesn't keep any of it yet, and everything you did is gone when you close the window.

## What nothing here can do

The app can't protect you from other software on your Mac, from someone using your account, or from mistakes in the part of macOS that reads PDFs. A hostile or damaged file may still make the app close or stop responding.

## Limits

- Files up to 500 MB, and up to 500 pages altogether
- Pages up to 200 inches on a side
- Blacking out: up to 300 pages at a time. Pages are kept at 300 dpi, photos and scans at 200, and very large pages at less. A page that would need less than 144 dpi is refused: about 31 by 31 inches.
- No files whose maker doesn't allow changes or copying. The core can open a locked file with its password, which it keeps in memory while the file is open and never writes down. The window can't ask for one yet.
- Up to 5,000 marks on a page

## How it is checked

The tests build PDFs with a marker in every place a PDF can keep something, export them, and search every byte of the result, also after decompressing it. Others check each pixel under a black mark, on pages turned and cropped in every way, and make copies that differ only in what was blacked out, which have to be the same. The last look is tested with copies that were tampered with. Then `Scripts/check-export.sh` has two other PDF libraries, pypdf and PDFium, take five copies of the sample apart. All of it runs on every change.

## Telling me about a problem

Please don't open a public issue. Use **Report a vulnerability** on this repository's **Security** tab, which only I can see. Something left behind in an exported file is the most important kind. Don't attach a real private document: a made-up one, or steps for the sample, is better.

I do this in my own time and will answer as soon as I can. Only the latest version gets fixes.
