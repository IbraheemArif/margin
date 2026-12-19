"""Take apart the copies made by export-check with pypdf and PDFium.

Use: verify_export.py <sample packet> <folder with the copies>
"""

import sys
from pathlib import Path

import pypdfium2 as pdfium
from PIL import ImageStat
from pypdf import PdfReader
from pypdf.generic import IndirectObject, StreamObject

# Hidden on page 1 of the sample: in visible text, in invisible text, in the document details and
# in an attached file.
MARKER = "MARGIN-PRIVATE-7319"
FORMS = [MARKER.encode(code) for code in ("ascii", "utf-16-be", "utf-16-le")]
FORMS += [MARKER.encode().hex().encode(), MARKER.encode().hex().upper().encode()]


def check(condition, message):
    if not condition:
        raise SystemExit(f"FAILED: {message}")


def has_marker(data):
    return any(form in data for form in FORMS)


def every_object(reader):
    """Each object in the file, decoded, whether or not anything refers to it."""
    numbers = {(n, g) for g, table in reader.xref.items() for n in table if n}
    numbers |= {(n, 0) for n in reader.xref_objStm}
    for number, generation in sorted(numbers):
        found = reader.get_object(IndirectObject(number, generation, reader))
        yield str(found).encode()
        if isinstance(found, StreamObject):
            yield found.get_data()


def texts(path):
    """What each page says, according to each reader."""
    with pdfium.PdfDocument(path) as document:
        by_pdfium = []
        for page in document:
            words = page.get_textpage()
            by_pdfium.append(words.get_text_bounded())
            words.close()
            page.close()
    return [page.extract_text() for page in PdfReader(path).pages], by_pdfium


def render(path, index):
    with pdfium.PdfDocument(path) as document:
        page = document[index]
        bitmap = page.render(scale=1)
        picture = bitmap.to_pil().convert("RGB")
        bitmap.close()
        page.close()
        return picture


def check_nothing_hidden(path, pages):
    """True of every copy: one version, only pages, no marker in any part of the file."""
    reader = PdfReader(path)
    check(len(reader.pages) == pages, f"{path.name} should have {pages} pages.")
    check(
        path.read_bytes().count(b"%%EOF") == 1 and "/Prev" not in reader.trailer,
        f"{path.name} holds an earlier version.",
    )
    check(
        set(reader.root_object) <= {"/Type", "/Pages", "/Version"},
        f"{path.name} has more than pages: {sorted(reader.root_object)}",
    )
    check(
        set(reader.metadata) <= {"/Producer", "/CreationDate", "/ModDate"},
        f"{path.name} has document details: {sorted(reader.metadata)}",
    )
    check(all("/Annots" not in page for page in reader.pages), f"{path.name} has annotations.")
    check(not has_marker(path.read_bytes()), f"The marker is in {path.name}.")
    check(
        not any(has_marker(data) for data in every_object(reader)),
        f"The marker is in a decoded part of {path.name}.",
    )
    check(
        not any(MARKER in text for reading in texts(path) for text in reading),
        f"A reader found the marker in {path.name}.",
    )
    return reader


def check_source(path):
    """The search has to find the marker where it starts, or finding nothing means nothing."""
    reader = PdfReader(path)
    for name, reading in zip(("pypdf", "PDFium"), texts(path)):
        check(MARKER in reading[0], f"{name} missed the visible marker in the sample.")
        check("OCR-" + MARKER in reading[0], f"{name} missed the invisible marker in the sample.")
    check(MARKER in str(reader.metadata), "The sample's document details have no marker.")
    check(
        any(has_marker(data) for data in reader.attachments["internal-routing.txt"]),
        "The sample's attached file has no marker.",
    )
    check(any(has_marker(data) for data in every_object(reader)), "The object search is broken.")


def check_pictures(path, searchable=False):
    """True of every copy with something blacked out: one picture on each page and nothing else."""
    reader = check_nothing_hidden(path, pages=2)
    has_text = any(text.strip() for reading in texts(path) for text in reading)
    check(has_text == searchable, f"{path.name} has text: {has_text}.")
    allowed = {"/ProcSet", "/XObject", "/ColorSpace"} | ({"/Font"} if searchable else set())
    for page in reader.pages:
        resources = page["/Resources"].get_object()
        check(set(resources) <= allowed, f"Unexpected page resources: {sorted(resources)}")
        pictures = [entry.get_object() for entry in resources["/XObject"].values()]
        check([picture["/Subtype"] for picture in pictures] == ["/Image"], "Expected one picture.")
        check(not {"/Metadata", "/SMask", "/Mask"} & set(pictures[0]), "The picture has extras.")


def check_blacked_out(source, path, searchable=False):
    check_pictures(path, searchable)

    # In the rendering, y runs down from the top of the 792 point page.
    black = (51, 677, 390, 700)
    before, after = render(source, 0), render(path, 0)
    check(
        all(low < 80 and high > 190 for low, high in ImageStat.Stat(before.crop(black)).extrema),
        "The sample has nothing to black out where it should.",
    )
    check(
        all(high <= 2 for _, high in ImageStat.Stat(after.crop(black)).extrema),
        "Something shows through the black.",
    )
    plan = ImageStat.Stat(after.crop((96, 270, 500, 490))).extrema
    check(all(low < 80 and high > 185 for low, high in plan), "The floor plan is gone.")
    signature = (49, 592, 110, 620)
    check(
        sum(ImageStat.Stat(render(path, 1).crop(signature)).mean)
        < sum(ImageStat.Stat(render(source, 1).crop(signature)).mean) - 10,
        "The signature is gone.",
    )


def check_searchable(path):
    """Both readers find what can be read, and no letter lies on the black."""
    for name, reading in zip(("pypdf", "PDFium"), texts(path)):
        for words, text in zip(("Courtyard", "Inspection"), reading):
            check(words in text, f"{name} can't find “{words}” in {path.name}.")
        for number in ("555-0104", "0104"):
            check(number not in " ".join(reading), f"{name} found {number} in {path.name}.")
    with pdfium.PdfDocument(path) as document:
        page = document[0]
        words = page.get_textpage()
        for index in range(words.count_chars()):
            left, bottom, right, top = words.get_charbox(index)
            outside = right <= 50 or left >= 391 or top <= 91 or bottom >= 116
            check(outside or right <= left, f"Letter {index} of {path.name} is on the black.")
        words.close()
        page.close()


def check_turned(path):
    """Page 1 lies on its right side, and so does its black area."""
    check_pictures(path)
    after = render(path, 0)
    check(after.size == (792, 612), f"Page 1 of {path.name} has the wrong size.")
    # (x, y) on the upright page is (y, 612 - x) after the turn.
    black = (92, 51, 115, 390)
    check(
        all(high <= 2 for _, high in ImageStat.Stat(after.crop(black)).extrema),
        f"Something shows through the black of {path.name}.",
    )
    beside = ImageStat.Stat(after.crop((120, 51, 143, 390))).extrema
    check(all(high > 190 for _, high in beside), f"The black of {path.name} is too large.")


def check_kept(path, expected):
    check_nothing_hidden(path, pages=len(expected))
    for name, reading in zip(("pypdf", "PDFium"), texts(path)):
        for words, text in zip(expected, reading):
            check(words in text, f"{name} can't read “{words}” in {path.name}.")


def main():
    if len(sys.argv) != 3:
        raise SystemExit(__doc__)
    source, folder = Path(sys.argv[1]), Path(sys.argv[2])
    check_source(source)
    check_blacked_out(source, folder / "blacked-out.pdf")
    check_blacked_out(source, folder / "searchable.pdf", searchable=True)
    check_searchable(folder / "searchable.pdf")
    check_turned(folder / "turned.pdf")
    check_kept(folder / "page-removed.pdf", ["Inspection record", "Internal routing"])
    check_kept(folder / "extracted.pdf", ["Inspection record"])
    print("Passed: pypdf and PDFium found nothing left behind in the five copies.")


if __name__ == "__main__":
    main()
