"""Make the sample document in Samples/. Every name and place in it is invented.

The private marker is hidden on page 1 in four places, for verify_export.py to look for.
"""

from io import BytesIO
from pathlib import Path

from pypdf import PdfReader, PdfWriter
from reportlab.lib.colors import HexColor
from reportlab.pdfgen import canvas

INK = "#172E2C"
TEAL = "#30645B"
LIGHT = "#DDEAE3"
RUST = "#B64E32"
SECRET = "MARGIN-PRIVATE-7319"
OUT = Path(__file__).resolve().parent.parent / "Samples"
buffer = BytesIO()
c = canvas.Canvas(buffer, pagesize=(612, 792), pageCompression=1)


def text(x, y, label, size=11, style="Helvetica", color=INK):
    c.setFillColor(HexColor(color))
    c.setFont(style, size)
    c.drawString(x, y, label)


def rect(x, y, w, h, color, stroke=None, width=1):
    c.setFillColor(HexColor(color))
    if stroke:
        c.setStrokeColor(HexColor(stroke))
        c.setLineWidth(width)
    c.rect(x, y, w, h, fill=1, stroke=int(bool(stroke)))


def rule(x1, y1, x2, y2, color="#B9C9C0", w=0.6):
    c.setStrokeColor(HexColor(color))
    c.setLineWidth(w)
    c.line(x1, y1, x2, y2)


def header(kind, title, page):
    rect(0, 0, 612, 792, "#FFFEFA")
    text(42, 752, "LINDEN COURT", 11, "Helvetica-Bold", TEAL)
    text(418, 752, "FIELD SERVICES  /  " + page, 9, "Helvetica", TEAL)
    rule(42, 737, 570, 737, TEAL)
    text(42, 695, kind.upper(), 9, "Helvetica-Bold", RUST)
    text(40, 646, title, 36, "Helvetica-Bold")
    rule(42, 48, 570, 48)
    text(42, 29, "FICTIONAL PROJECT  /  SAMPLE DOCUMENT", 8, "Helvetica", TEAL)
    text(508, 29, "LC-014", 8, "Helvetica-Bold", TEAL)


header("Field drawing  /  revision B", "Courtyard entrance", "A1")
text(43, 615, "Ground floor     /     East entrance     /     Issue for field review", 11)
rect(42, 264, 528, 320, "#EEF2EA")
for x in range(56, 570, 18):
    rule(x, 277, x, 570, "#DCE5DD", 0.35)
for y in range(279, 576, 18):
    rule(55, y, 556, y, "#DCE5DD", 0.35)
rect(98, 322, 400, 192, "#FDFDF6", INK, 3)
rect(102, 488, 76, 22, LIGHT)
rect(255, 326, 88, 53, "#F2EBDD")
for xx, yy, ww, hh in [
    (105, 385, 58, 13),
    (109, 423, 48, 14),
    (446, 470, 43, 13),
    (438, 344, 52, 12),
]:
    rect(xx, yy, ww, hh, "#DFE9DE", TEAL, 0.65)
for x, y, X, Y in [
    (179, 322, 179, 392),
    (179, 418, 179, 514),
    (345, 322, 345, 374),
    (345, 400, 345, 514),
    (179, 449, 281, 449),
    (309, 449, 345, 449),
    (345, 419, 497, 419),
]:
    rule(x, y, X, Y, INK, 2.5)
rule(269, 322, 304, 322, "#FDFDF6", 5)
rule(269, 322, 269, 356, TEAL, 1)
c.setStrokeColor(HexColor(TEAL))
c.setLineWidth(1)
c.arc(235, 288, 303, 356, 0, 90)
rule(179, 393, 202, 393, TEAL, 1)
c.arc(155, 369, 203, 417, 0, 90)
text(110, 471, "STORE", 8, "Helvetica-Bold", TEAL)
text(209, 478, "LOBBY", 9, "Helvetica-Bold", TEAL)
text(235, 397, "COURTYARD", 9, "Helvetica-Bold", TEAL)
text(376, 451, "STUDIO", 9, "Helvetica-Bold", TEAL)
text(370, 369, "VESTIBULE", 8, "Helvetica-Bold", TEAL)
rule(98, 535, 498, 535, TEAL)
rule(98, 531, 98, 540, TEAL)
rule(498, 531, 498, 540, TEAL)
text(275, 541, "14 400", 8, "Helvetica", TEAL)
text(54, 277, "PLAN A1", 8, "Helvetica-Bold", TEAL)
text(463, 277, "DRAWING 01", 8, "Helvetica", TEAL)
text(42, 224, "Field instruction", 14, "Helvetica-Bold")
text(42, 202, "Mark the east doorway and confirm the clearance with site staff.", 11)
text(42, 182, "Attach the inspection record before issuing the field copy.", 11)
rect(42, 75, 528, 69, "#F3EFE7")
text(54, 126, "INTERNAL CONTACT", 8, "Helvetica-Bold", RUST)
text(54, 100, "Dispatch 555-0104     " + SECRET, 12, "Helvetica-Bold")
tx = c.beginText(55, 100)
tx.setFont("Helvetica", 10)
tx.setTextRenderMode(3)
tx.textOut("OCR-" + SECRET)
c.drawText(tx)
c.showPage()

header("Field record  /  site team", "Inspection record", "A2")
text(42, 610, "A short record of the work requested at the east entrance.", 12)
for y, lab, answer in [
    (546, "Location", "East courtyard, ground floor"),
    (480, "Inspection scope", "Door swing, clearance, and frame finish"),
    (414, "Record owner", "Field coordination team"),
    (348, "Decision", "Prepare one revised field copy"),
]:
    text(42, y, lab.upper(), 9, "Helvetica-Bold", TEAL)
    text(42, y - 25, answer, 15)
    rule(42, y - 41, 570, y - 41)
text(42, 235, "Reviewer mark", 12, "Helvetica-Bold")
rule(42, 165, 318, 165, TEAL)
text(42, 145, "Synthetic demonstration mark only", 9, "Helvetica", TEAL)
c.showPage()
header("Transmittal  /  field services", "Internal routing", "A3")
text(42, 608, "Use the first two pages for the outgoing field copy.", 14)
for i, line in enumerate(
    [
        "Review the entrance drawing.",
        "Include the signed inspection record.",
        "Keep this routing page in the internal working file.",
    ]
):
    rect(42, 540 - 66 * i, 8, 8, TEAL)
    text(63, 539 - 66 * i, line, 12)
c.showPage()
c.save()
buffer.seek(0)
writer = PdfWriter()
writer.append(PdfReader(buffer))
writer.add_metadata(
    {
        "/Title": "Linden Court field review",
        "/Subject": "Synthetic fixture " + SECRET,
        "/Author": "Margin demonstration",
    }
)
writer.add_attachment("internal-routing.txt", ("Internal synthetic contact " + SECRET).encode())
with (OUT / "Linden Court - working packet.pdf").open("wb") as target:
    writer.write(target)
