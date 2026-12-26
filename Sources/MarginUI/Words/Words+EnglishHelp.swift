import Foundation

extension Words {
  /// The help, which is longer than everything else the interface says.
  static let englishHelp = Help(
    help: "Help",
    tools: Help.Page(
      name: "Tools", title: "The tools",
      explanation: "They are in the row above the page. Click one, or press its letter. Escape puts it away."),
    about: { tool in
      switch tool {
      case .fill:
        "Click a blank and type. Return goes to the next blank, Tab to the next empty one. If a blank wasn’t found, "
          + "click where it should be."
      case .text:
        "Click anywhere and type on the page itself. It looks like the print beside it until you choose otherwise."
      case .sign:
        "Write your name once. After that, a click on a line puts it there, and a drag moves it. If the line is somebody "
          + "else’s, it asks who signs."
      case .date:
        "Click a blank to put in today’s date, written the way the form asks for it. It works anywhere else on the page "
          + "too."
      case .highlight:
        "Drag over words. It takes whole words, also if you begin a little beside them. Words you selected first are "
          + "highlighted at once."
      case .note:
        "Drag over words, or click beside them, and write. What you write is for you alone, and never in a copy."
      case .draw:
        "A pen. Draw a line, an arrow or a shape roughly and hold still at the end, and it becomes a clean one."
      case .shapes: "Arrows, boxes, circles and more, as clean as if they were printed. They can be dashed or filled."
      case .stamp: "Paid, approved, draft and others. Click where it should go."
      case .editText:
        "Click a printed line and type. It keeps its font and its size, and the old words are gone from the copy. On a "
          + "scan the new words are in a plain font."
      case .whiteOut:
        "Whites anything out in the colour of the paper, to write something else there. What was there isn’t in the copy."
      case .blackOut:
        "Click a word, or drag over words or any part of a page. What is under the black isn’t in the copy."
      case .findPrivate:
        "Looks for names and numbers on all pages, and lists each one beside the page. Look through them, and then black "
          + "them out together."
      case .select: "Nothing in hand. Drag over words to select them, and drag anything you added to move it."
      }
    },
    aboutYours:
      "Opens what you kept: your details, your signatures and today’s date. Drag one onto the page, or click "
      + "it and then the place.",
    aboutPicking:
      "Shows all pages. Click the ones you want, and save or send them as a PDF of their own. Afterwards you can pick "
      + "others for the next one. Your document stays as it is.",
    aboutNumbers:
      "Puts a number on the pages, where and how you choose, and the pages show it while you choose. Click one later "
      + "to change all of them.",
    aboutWatermark:
      "Puts a word such as DRAFT, or a name, pale across the pages or straight. Click it later to change it.",
    pages: Help.Page(
      name: "Pages", title: "The pages",
      explanation: "They are at the left. Click one to go to it. Drag one to move it.",
      parts: [
        Help.Part(
          name: "Turn, leave out, delete",
          text: "Point at a page to turn it or leave it out. Delete is under the pages. Hold ⌘ and click to choose "
            + "several pages. Undo brings everything back."),
        Help.Part(
          name: "Add pages",
          text: "Press Add under the last page, or drag a PDF or a photo between two pages."),
        Help.Part(
          name: "Leaving a page out",
          text:
            "Press Leave out, or drag a page to the top of the list. It stays in your document, but isn’t in the copy you "
            + "send. How many are left out stands over the pages. Click that to see them, and press Put back."),
        Help.Part(
          name: "Crop and more",
          text: "At the foot are Turn, Delete and Leave out. Under More you can crop a page, straighten a scan, add an "
            + "empty page and split the file."),
        Help.Part(
          name: "More room for the page",
          text: "Hide Pages and Hide Margin are in the View menu, and each has a button in the title bar."),
      ]),
    margin: Help.Page(
      name: "The margin", title: "The margin",
      explanation: "The sheet beside the page. It shows what is left to do, and nobody you send the copy to sees it.",
      parts: [
        Help.Part(
          name: "What to do next",
          text:
            "It stands at the top. Go through leads you to every blank that waits, up to your signature, with your "
            + "details where they fit. Return uses them or keeps what you typed, and goes on. In a large blank it "
            + "begins a line once you have typed something. Tab always goes on, and Delete in an empty blank says that "
            + "it isn’t needed."),
        Help.Part(
          name: "What still needs you",
          text: "Every blank that waits for you has a note in the margin. Click one to go there. The small cross says "
            + "that a blank isn’t needed."),
        Help.Part(
          name: "Your details",
          text:
            "When a blank asks for your name or address, its note offers it. Press Use. While you type something new, "
            + "press Keep, and the next form offers it."),
        Help.Part(
          name: "Your notes",
          text:
            "Select words and press N, or click the bare margin, and write. What you write there is never in a copy."),
        Help.Part(
          name: "What is blacked out",
          text: "Every black area has a note with its words. Press Put back, and it is as it was."),
      ]),
    sending: Help.Page(
      name: "Sending", title: "Saving and sending",
      explanation: "Your PDF is never changed. What goes out is always a new copy.",
      parts: [
        Help.Part(
          name: "Your work is saved",
          text: "It happens by itself, and Saved beside the name says so. Press it to see when, and to find your "
            + "original. Quit whenever you like, and the next time everything is where it was."),
        Help.Part(
          name: "One last look",
          text:
            "Press Send a copy or Save…. The copy is opened again and read back to you beside the page. If it isn’t "
            + "what you asked for, it isn’t sent or saved. Print checks the copy too, and stops only if something is "
            + "wrong."),
        Help.Part(
          name: "One folder for finished PDFs",
          text: "The first time you save a copy, you’re asked where finished PDFs go. From then on Save in “margin” "
            + "puts them there, and never in the place of another file. You can change the folder in the settings."),
        Help.Part(
          name: "Under another name, or smaller",
          text: "With Save as… you choose the name and the place. The copy can also be made smaller, locked with a "
            + "password or saved as pictures."),
        Help.Part(
          name: "Blacked out means gone",
          text:
            "In the copy, the pages become pictures with the black in them. The covered words are gone, and the rest can "
            + "still be searched. If the same words are somewhere else, you are told."),
        Help.Part(
          name: "Nothing leaves by itself",
          text: "This app has no permission to use the internet. A copy leaves your Mac when you send it."),
      ]),
    keys: Help.Page(
      name: "Keys", title: "Every key", explanation: "First the ones that no menu shows, and then the menu bar."),
    toolKeys: [
      HelpKey("Put the tool away, or clear the selection", "Esc"),
      HelpKey("Next empty blank, or next part of the window", "⇥"),
      HelpKey("Next blank", "↩"), HelpKey("Previous blank", "⇧⇥"),
      HelpKey("Tick a box, or sign a line", "Space"),
    ],
    otherKeys: [
      HelpKeyGroup(
        "Drawing",
        [
          HelpKey("Level arrow, even box or circle", "⇧ drag"), HelpKey("Box or circle from its middle", "⌥ drag"),
          HelpKey("Highlight or black out freely", "⌥ drag"),
        ]),
      HelpKeyGroup(
        "Marks",
        [
          HelpKey("Pick several", "⌘ click"), HelpKey("Move by 1 point", "← → ↑ ↓"),
          HelpKey("Move by 10 points", "⇧ ← → ↑ ↓"), HelpKey("Delete", "⌫"),
          HelpKey("Edit", "↩"),
        ]),
      HelpKeyGroup(
        "Words on the page",
        [
          HelpKey("Select a word", "Double click"), HelpKey("Select a line", "Triple click"),
          HelpKey("Select more or less", "⇧ click"), HelpKey("The same by letters and lines", "⇧ ← → ↑ ↓"),
          HelpKey("The same by words", "⌥⇧ ← →"), HelpKey("Select what was found", "Esc"),
        ]),
      HelpKeyGroup(
        "Pages at the left",
        [
          HelpKey("Choose a row of pages", "⇧ click"), HelpKey("Choose one more, or let go of it", "⌘ click"),
          HelpKey("Go from page to page", "↑ ↓"), HelpKey("Choose them on the way", "⇧ ↑ ↓"),
          HelpKey("Move pages", "⌥ ↑ ↓"), HelpKey("Leave out", "⌫"),
        ]),
      HelpKeyGroup(
        "Moving about",
        [
          HelpKey("One window further", "Space"), HelpKey("One window back", "⇧ Space"), HelpKey("Zoom", "⌘ scroll"),
        ]),
    ],
    spoken: { key in
      let names: [Character: String] = [
        "⌘": "Command", "⇧": "Shift", "⌥": "Option", "⌃": "Control", "⇥": "Tab", "↩": "Return", "⌫": "Delete",
        "←": "Left Arrow", "→": "Right Arrow", "↑": "Up Arrow", "↓": "Down Arrow", "+": "Plus", "-": "Minus",
        "[": "Left Bracket", "]": "Right Bracket", ",": "Comma", "?": "Question Mark",
      ]
      var words: [String] = []
      for letter in key {
        if let name = names[letter] {
          words.append(name)
        } else if letter == " " {
          words.append("")
        } else if let last = words.last, !last.isEmpty, !names.values.contains(last) {
          words[words.count - 1] = last + String(letter)
        } else {
          words.append(String(letter))
        }
      }
      return words.filter { !$0.isEmpty }.joined(separator: " ")
    },
    findKey: "Find a key",
    noKey: { "No key has “\($0)” in its name." },
    more: "More below",
    practice: "Try the practice form",
    report: "Report a problem",
    reportExplanation:
      "The practice form isn’t real, so nothing can go wrong there. Reporting a problem opens GitHub in your browser, and "
      + "you need a free account there. Anyone can read it, so leave out names and documents.")
}
