import Foundation

extension Words {
  /// The help, which is longer than everything else the interface says.
  static let englishHelp = Help(
    help: "Help",
    tools: Help.Page(
      name: "Tools", title: "Five tools.",
      explanation: "Press a letter to pick one up, and Escape to put it down."),
    about: { tool in
      switch tool {
      case .draw:
        "Pen, highlighter, lines, arrows and shapes. Draw one roughly and hold still at the end, and it becomes a clean "
          + "one. The highlighter takes whole words."
      case .text:
        "Click anywhere and type on the page itself. It looks like the print beside it until you choose otherwise."
      case .fill:
        "Tab goes to what waits next, and Return to the next blank. Where none was found, click to make one. The small "
          + "cross beside a note says that a blank isn’t needed."
      case .sign: "Draw your name once. After that, a click on a line puts it there, and a drag moves it."
      case .blackOut:
        "Click a word, or drag over words or any part of a page. Find Private Details looks for names and numbers on "
          + "all pages, and shows you each one first. What is under the black isn’t in the copy."
      }
    },
    margin: Help.Page(
      name: "The margin", title: "The margin.",
      explanation: "Each note stands level with the place on the page that it is about.",
      parts: [
        Help.Part(
          name: "What still needs you",
          text: "Blanks and lines to sign. Click a note to go there, or press Tab to take one after the other."),
        Help.Part(
          name: "Your details",
          text:
            "When a blank asks for your name or address, the margin offers it. Press Use, or Fill in all. While you "
            + "type something new, Save keeps it for the next form."),
        Help.Part(
          name: "Your notes",
          text: "Select words and press N, or click the bare margin, and write. What you write there is for you alone, "
            + "and never in a copy."),
        Help.Part(
          name: "What is held back",
          text:
            "Everything you black out waits here. Press Put back, and it is as it was. Pages that aren’t in the copy lie "
            + "under the others, in the place called Stays here."),
      ]),
    sending: Help.Page(
      name: "Sending", title: "Sending.",
      explanation: "Your PDF is never changed. What goes out is always a new copy.",
      parts: [
        Help.Part(
          name: "One last look",
          text: "Before a copy can leave, it is opened again and read back to you. If it isn’t what you asked for, it "
            + "isn’t sent, saved or printed."),
        Help.Part(
          name: "Send, save or print",
          text: "All three use the same kind of copy. Pages you held back aren’t in it, and black areas are black."),
        Help.Part(
          name: "Blacked out means gone",
          text:
            "The copy is made of pictures then, with the black in them. Its words can still be found, except the ones "
            + "you covered. If the same words stand somewhere else, you are told."),
        Help.Part(
          name: "Nothing leaves by itself",
          text: "This app has no permission to use the internet. A copy leaves your Mac when you send it."),
      ]),
    keys: Help.Page(
      name: "Keys", title: "Every key.", explanation: "First the ones that no menu shows, and then the menu bar."),
    toolKeys: [
      HelpKey("Put it down, or let go", "Esc"), HelpKey("What waits next, or next part of the window", "⇥"),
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
          HelpKey("Edit text", "↩"),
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
          HelpKey("Choose a row of pages", "⇧ click"), HelpKey("Add a page, or take it away", "⌘ click"),
          HelpKey("Go from page to page", "↑ ↓"), HelpKey("Choose them on the way", "⇧ ↑ ↓"),
          HelpKey("Move pages", "⌥ ↑ ↓"), HelpKey("Hold back", "⌫"),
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
    report: "Report a problem",
    reportExplanation:
      "Something isn’t right? This opens the project’s page in your browser. Please don’t attach a private document.")
}
