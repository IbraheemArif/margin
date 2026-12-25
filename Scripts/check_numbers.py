"""Check that no number in the tests and the docs can belong to somebody. Needs Python and nothing else.

Use: python3 Scripts/check_numbers.py [folder of this repository]

It looks for phone numbers and for numbers of people, accounts and cards. A phone number has to come
from a range that is kept for examples, or be one that nobody can be given. The others need a wrong
check digit, or have to be an example that is printed everywhere. A PDF isn't read: its words are in
the file that it is made from. Names, streets and number plates aren't looked at either.
"""

import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LOOKED_AT = ("Tests/", "docs/", "Sources/", "Scripts/")
KINDS = (".swift", ".md", ".html", ".json", ".py", ".sh")

# Kept for films and examples by whoever hands out the numbers of a country, without the 0 before the area: Ofcom,
# the Bundesnetzagentur, Arcep, ACMA and PTS. In North America it is 555-0100 to 555-0199, see `is_free`.
RESERVED = {
    "44": r"1632960\d{3}|2079460\d{3}|1(?:1[3-8]|21|31|41|51|61)4960\d{3}|1914980\d{3}|7700900\d{3}"
    r"|2890180\d{3}|2920180\d{3}|8081570\d{3}|3069990\d{3}",
    "49": r"3023125\d*|6990009\d*|4066969\d*|2214710\d*|8999998\d*|17139200\d\d",
    "33": r"19900\d{4}|26191\d{4}|35301\d{4}|46571\d{4}|53649\d{4}|63998\d{4}",
    "61": r"[2378](?:5550|7010)\d{4}|49157(?:0006|0156|0157|0158|0159|0110)",
    "46": r"7017406\d\d",
}
# Nobody can have one of these: no number of that country begins so.
NEVER_GIVEN = {
    "1": r"555\d{7}|\d{3}[01]\d{6}",
    "31": r"69\d*",  # mobile phones have 061 to 065 and 068
    "34": r"99\d*",  # kept free
    "41": r"45\d*",  # an area that was given up in 1996
    "43": r"10\d*",  # in Vienna a number never begins with 0
    "44": r"987\d{6}",  # too short
    "45": r"0\d*",
    "47": r"01\d*",
    "48": r"0\d*",
    "49": r"6156\d*",  # an area that doesn't exist
    "55": r"39\d*",  # the same
    "90": r"599\d*",  # the same
    "91": r"0\d*",
    "351": r"299\d*",  # the same
}
# 555-01xx isn't kept free behind these.
TOLL_FREE = {"800", "833", "844", "855", "866", "877", "888"}

COUNTRY = re.compile(r"(?<![\w+(.])(?<!\d )\(?(?:\+|00)([1-9][\d ()./\-–]{6,}\d)")
AMERICAN = re.compile(r"(?<![\w.+\-])(?<!\d )(?:1[ .\-])?\(?([2-9]\d\d)\)?[ .\-](\d{3})[ .\-](\d{4})(?![\w\-]|[ .]\d)")
# How numbers are written inside a country, and which countries write them so.
NATIONAL = [
    (r"0\d{4} \d{3} ?\d{3}|0[1389]\d\d \d{3} \d{4}|0\d\d \d{4} \d{4}|07\d{9}", ("44", "49", "61")),
    (r"0\d(?: \d\d){4}|0\d(?:\.\d\d){4}", ("33",)),
    (r"\(?0 ?\d{1,2} ?\d{1,2}\)? ?/? ?\d\d \d\d ?\d*[\-–]\d+|0 \d\d \d\d ?/ ?\d\d \d\d \d\d", ("49",)),
    (r"030/\d[\d \-]{6,}\d|01\d\d \d{5} \d\d", ("49", "44", "61")),
    (r"0[4-9]\d \d{3} \d\d \d\d", ("41",)),
    (r"0[2-478]\d\d \d{3} \d{3}", ("61", "44")),
    (r"06[ \-]\d{8}", ("31",)),
    (r"070-\d{3} \d\d \d\d", ("46",)),
    (r"05\d\d \d{3} \d\d \d\d", ("90",)),
    (r"\(\d\d\) 9?\d{4}-\d{4}", ("55",)),
]
NATIONAL = [(re.compile(rf"(?<![\w+(./\-–])(?<!\d )(?:{shape})(?!\w| \d)"), lands) for shape, lands in NATIONAL]
SPANISH = re.compile(
    r"(?:tel[ée]fono|tfno\.?|m[óo]vil)\W{1,8}(?:p:)?(\d{3} \d{3} \d{3}|\d\d \d{3} \d\d \d\d)", re.IGNORECASE)

# Printed as the example in the registry of these numbers, in the handbook of an authority or of a payment service.
EXAMPLES = {
    "GB29NWBK60161331926819", "DE89370400440532013000", "DE02120300000000202051", "ES9121000418450200051332",
    "FR1420041010050500013M02606", "FR7630006000011234567890189", "IT60X0542811101000000123456",
    "PT50000201231234567890154",
    "5555555555554444", "5105105105105100", "4111111111111111", "4417123456789113",
    "532013000", "123456782",  # the account in the German IBAN, and what the Australian tax office tests with
    "00000000T", "99999999R", "X0000000T", "8112189876", "219099999", "078051120", "ZE184226B",
}


def digits(text):
    return [int(sign) for sign in text if sign in "0123456789"]


def weighted(numbers, weights):
    return sum(number * weight for number, weight in zip(numbers, weights))


def is_luhn(text):
    doubled = [n * (1 + i % 2) for i, n in enumerate(reversed(digits(text)))]
    return len(set(digits(text))) > 1 and sum(n - 9 if n > 9 else n for n in doubled) % 10 == 0


def is_iban(text):
    return int("".join(str(int(sign, 36)) for sign in text[4:] + text[:4])) % 97 == 1


def is_social_security(text):
    area, group, serial = text[:3], text[3:5], text[5:]
    # 987-65-4320 to 987-65-4329 are kept for advertisements, and none begins with 000, 666 or 9.
    return area not in ("000", "666") and area[0] != "9" and group != "00" and serial != "0000"


def is_social_insurance(text):
    # In Canada none begins with 0 or 8.
    return text[0] not in "08" and is_luhn(text)


def is_spanish(text):
    number = text[:-1].replace("X", "0").replace("Y", "1").replace("Z", "2")
    return "TRWAGMYFPDXBNJZSQVHLCKE"[int(number) % 23] == text[-1]


def is_italian(text):
    odd = dict(zip("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ", (
        1, 0, 5, 7, 9, 13, 15, 17, 19, 21, 1, 0, 5, 7, 9, 13, 15, 17, 19, 21, 2, 4, 18, 20, 11, 3, 6, 8,
        12, 14, 16, 10, 22, 25, 24, 23)))
    total = sum(odd[s] if i % 2 == 0 else int(s) if s.isdigit() else ord(s) - 65 for i, s in enumerate(text[:15]))
    return chr(65 + total % 26) == text[15]


def is_eleven_digits(text):
    all_of_them = digits(text)
    polish = (10 - weighted(all_of_them, (1, 3, 7, 9, 1, 3, 7, 9, 1, 3)) % 10) % 10 == all_of_them[10]
    is_day = 1 <= int(text[2:4]) % 20 <= 12 and 1 <= int(text[4:6]) <= 31
    tenth = (sum(all_of_them[0:9:2]) * 7 - sum(all_of_them[1:8:2])) % 10
    turkish = text[0] != "0" and [tenth, sum(all_of_them[:10]) % 10] == all_of_them[9:]
    return polish and is_day or turkish


def is_brazilian(text):
    first = weighted(digits(text), range(10, 1, -1)) * 10 % 11 % 10
    second = weighted(digits(text), range(11, 1, -1)) * 10 % 11 % 10
    return len(set(text)) > 1 and [first, second] == digits(text)[9:]


def is_swiss(text):
    return (10 - weighted(digits(text), (1, 3) * 6) % 10) % 10 == int(text[-1])


def is_french(text):
    # 99 is born in another country, and 999 is no town.
    return text[7:10] != "999" and text[0] in "12" and 97 - int(text[:13]) % 97 == int(text[13:])


def is_dutch(text):
    return weighted(digits(text), (9, 8, 7, 6, 5, 4, 3, 2, -1)) % 11 == 0


def is_irish(text):
    total = weighted(digits(text), range(8, 1, -1)) + (9 * (ord(text[8]) - 64) if len(text) > 8 else 0)
    return "WABCDEFGHIJKLMNOPQRSTUV"[total % 23] == text[7]


def is_british_licence(text):
    return 1 <= int(text[6:8]) % 50 <= 12


# What it is, how it is written, how to tell a real one, and what to use instead.
PEOPLE = [
    ("an IBAN", r"[A-Z]{2}\d\d(?: ?[A-Z0-9]{4}){2,7}(?: ?[A-Z0-9]{1,3})?", is_iban, "GB29 NWBK 6016 1331 9268 19"),
    ("a card", r"[2-6]\d{3}([ \-]?)\d{4}\1\d{4}\1\d{4}", is_luhn, "5555 5555 5555 4444, or change the last digit"),
    ("an American social security number", r"\d{3}([\-–‑ ])\d\d\1\d{4}", is_social_security,
     "987-65-4320 to 987-65-4329"),
    ("a Canadian social insurance number", r"\d{3}([ \-])\d{3}\1\d{3}", is_social_insurance, "046 454 286"),
    ("a British national insurance number",
     r"(?!QQ|BG|GB|NK|KN|TN|NT|ZZ|[DFIQUV]|.[DFIQUVO])[A-Z]{2} ?\d\d ?\d\d ?\d\d ?[A-D]",
     lambda text: True, "QQ 12 34 56 C"),
    ("a British driving licence", r"[A-Z9]{5} ?\d{6} ?[A-Z9]{2}\d[A-Z]{2}", is_british_licence, "a month such as 13"),
    ("a Spanish identity number", r"(?:\d{8}|[XYZ]\d{7})[A-Z]", is_spanish, "00000000T or X0000000T"),
    ("an Italian tax code", r"[A-Z]{6}\d\d[A-Z]\d\d[A-Z]\d{3}[A-Z]", is_italian, "one with another last letter"),
    ("a Polish or Turkish identity number", r"\d{11}", is_eleven_digits, "one with another last digit"),
    ("a Brazilian CPF", r"\d{3}\.\d{3}\.\d{3}-\d\d", is_brazilian, "000.000.001-90"),
    ("a Swiss AHV number", r"756\.?\d{4}\.?\d{4}\.?\d\d", is_swiss, "756.0000.0000.01"),
    ("a Swedish personal number", r"(?:19|20)?\d\d(?:0[1-9]|1[0-2])\d\d-\d{4}", lambda text: is_luhn(text[-10:]),
     "19811218-9876"),
    ("a French social security number", r"[12] ?\d\d ?\d\d ?\d\d ?\d{3} ?\d{3} ?\d\d", is_french, "a town such as 999"),
    ("a Dutch BSN", r"(?<=nummer \{t:)\d{9}|(?<=BSN )\d{9}", is_dutch, "000000011"),
    ("an Irish PPS number", r"\d{7}[A-W][A-I]", is_irish, "1234567TA"),
    ("an Indian PAN", r"[A-Z]{3}P[A-Z]\d{4}[A-Z]", lambda text: True, "one with X as its fourth letter"),
]
PEOPLE = [
    (what, re.compile(rf"(?<![\w.\-+(])(?<!\d )(?:{shape})(?!\w|-\d)"), check, use)
    for what, shape, check, use in PEOPLE
]
PHONES = "555-0100 to 555-0199 behind an area, 01632 960xxx, 07700 900xxx, 0221 4710 xxx or 01 99 00 xx xx"
LANDS = sorted(RESERVED.keys() | NEVER_GIVEN.keys(), key=len, reverse=True)


def is_free(land, number):
    """Whether nobody has this number. `number` is without its country and without the 0 before the area."""
    if land == "1":
        area, line = number[:3], number[3:]
        if re.fullmatch(r"55501\d\d", line) and area not in TOLL_FREE:
            return True
    return any(re.fullmatch(ranges[land], number) for ranges in (RESERVED, NEVER_GIVEN) if land in ranges)


def phones(line):
    """Each phone number of a line that somebody can have."""
    for match in COUNTRY.finditer(line):
        number = re.sub(r"\(0\)|\D", "", match.group(1))
        # The rest of an IBAN on its second line can begin with 00 as well.
        if any(number in example for example in EXAMPLES):
            continue
        land = next((land for land in LANDS if number.startswith(land)), None)
        if set(number) != {"0"} and 8 < len(number) < 16 and not (land and is_free(land, number[len(land):])):
            yield match.group()
    for match in AMERICAN.finditer(line):
        if not is_free("1", "".join(match.groups())):
            yield match.group()
    # Two countries can write a number the same way. It is nobody's if it is nobody's in one of them.
    said = {}
    for shape, lands in NATIONAL:
        for match in shape.finditer(line):
            said.setdefault(match.group(), set()).update(lands)
    for text, lands in said.items():
        number = re.sub(r"\D", "", text)
        number = number[1:] if number[0] == "0" else number
        if len(set(number)) > 1 and not any(is_free(land, number) for land in lands):
            yield text
    for match in SPANISH.finditer(line):
        if not is_free("34", match.group(1).replace(" ", "")):
            yield match.group(1)


def people(line):
    """Each number of a person, an account or a card that can be a real one, and what to use."""
    for what, shape, is_real, use in PEOPLE:
        for match in shape.finditer(line):
            plain = re.sub(r"[^A-Z0-9]", "", match.group())
            is_example = plain in EXAMPLES or plain[2:] in EXAMPLES or set(re.sub(r"\D", "", plain)) == {"0"}
            if not is_example and is_real(plain):
                yield match.group(), what, use


def main():
    root = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else ROOT
    command = ["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard"]
    listed = subprocess.run(command, cwd=root, check=True, stdout=subprocess.PIPE).stdout.decode().split("\0")
    # This file has patterns in it and no numbers.
    names = [
        name for name in listed
        if name.endswith(KINDS) and (name.startswith(LOOKED_AT) or "/" not in name)
        and name != "Scripts/check_numbers.py" and (root / name).is_file()
    ]
    problems = []
    for name in sorted(names):
        for place, line in enumerate((root / name).read_text(encoding="utf-8").splitlines(), 1):
            for number in phones(line):
                problems.append(f"{name}:{place}: {number} can be somebody's phone number. Use {PHONES}")
            for number, what, use in people(line):
                problems.append(f"{name}:{place}: {number} can be {what} of somebody. Use {use}")
    for problem in dict.fromkeys(problems):
        print(f"FAILED: {problem}", file=sys.stderr)
    if problems:
        raise SystemExit(1)
    print(f"Every phone and identity number that is known here, in {len(names)} files, is nobody's.")


if __name__ == "__main__":
    main()
