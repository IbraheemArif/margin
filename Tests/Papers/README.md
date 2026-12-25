# Test papers for Find private

Twenty invented papers that look like what people really get, two of them once more as scans, and beside each its right answers. Written before the feature and without a look at its code. Every person and company in them is invented. Phones, SSN, cards and IBANs come from the ranges and lists kept for tests, or are numbers that can't be given to anybody. The W-9 and the T4 are redrawn after the forms, without logos or seals, and say on the page that they are samples.

**Make them again:** `./make.sh` (all) or `./make.sh lease w9`. Needs a headless Chrome, `swiftc`, and `python3` with Pillow. The source of a paper is its `.html`; the `.pdf` and `.json` are made from it.

**The answers** (`<name>.json`):
- `mustFind`: each detail with its kind, spellings and every place. `lines` = the place runs over several lines, `sharedWith` = it belongs to two people, `firstNameAlone` = only the first name stands there.
- `foundButOff`: companies, and the public phone of an office at the edge of every page. Dates and amounts are only counted: a date has a day and a month (not a birthday, not in a law), an amount has a currency or two decimals in a column of money.
- `mustNotFind`: must never be proposed as private. A shop among them may be listed as a company, off. With `"as": "name"` it is only wrong as a name.
- A label isn't a part of a number: *60-22817*, without *VENDOR*.
- `unclear`: reasonable people disagree, with the reason. Don't count it either way. Always here: routing numbers, sort codes and BSB (they name a bank), and addresses of companies, offices and shops.

**How they were checked:** every private word was marked by hand in the HTML. `tools/check.py` then reads only the finished PDF: it takes each place away, on its page and as often as it is named, then looks in what is left for each part of each name (also without accents), each number without its spaces and its last four, each street, postcode and email. All capitals and long numbers that were left were read by eye once. For the scans it says how many places the Mac's text recognition can read at all.

**The five hardest traps**
1. `lab-result`: the patient is called *Ng*, and `ng/mL` and *NG tube* are not her.
2. `club-minutes`: *Rose Gardner, Basil Thorne, Heath Fields, Olive Branch* in a garden club full of roses, basil, heath and olives.
3. `bank-statement`: *KIM LEE NAILS 0417* is a shop, *KIM LEE* the next day is a friend; *Grace Young* beside *Grace Period* and *YOUNG'S BAKERY*.
4. `power-of-attorney`: *Grace Period-Lindqvist* is a person; mother and daughter are both *Luz Hernández* in part.
5. `tenancy-reference`: names, phones and accounts broken over two lines inside narrow cells, *Wesley Church* beside *St Brannock's Church*.

**How the app does on them** is measured by `PrivatePapersTests`, against the sums in `measured/sums.json`. [Testing](../../docs/TESTING.md#what-find-private-misses) says how.
