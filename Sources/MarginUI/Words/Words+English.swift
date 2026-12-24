import Foundation

extension Words {
  /// Canadian English.
  public static let english = Words(
    bar: Bar(
      saved: "Saved",
      saving: "Saving…",
      notSaved: "Not saved",
      notOnThisMac: "Not saved on this Mac",
      send: "Send a copy",
      find: "Find",
      findInDocument: "Find in this document",
      next: "Next",
      previous: "Previous",
      closeFind: "Close find",
      count: { "\($0) of \($1)" },
      countSoFar: { "\($0) of \($1) so far" },
      countMore: { "\($0) of more than \($1)" },
      nothingFound: "Not found",
      looking: "Looking",
      zoom: "Zoom",
      zoomHelp: "Click for sizes, drag, or type a number. Double-click to fit the window.",
      fitWidth: "Fit the width",
      fitPage: "Fit the page",
      actualSize: "Actual size",
      typeNumber: "Type a number…",
      smaller: "Smaller", larger: "Larger", undo: "Undo", redo: "Redo", pages: "Pages", margin: "Margin",
      sideHelp: { ($1 ? "Hide the " : "Show the ") + $0.lowercased() },
      view: "View", viewHelp: "How the pages are shown", print: "Print", save: "Save…",
      saveHelp: "Save a copy. Your PDF stays as it is"),
    tools: Tools(
      tools: "Tools",
      further: "More tools",
      names: {
        switch $0 {
        case .select: "Select"
        case .fill: "Fill in"
        case .text: "Add text"
        case .sign: "Sign"
        case .date: "Date"
        case .highlight: "Highlight"
        case .note: "Note"
        case .draw: "Draw"
        case .shapes: "Shapes"
        case .stamp: "Stamp"
        case .editText: "Edit text"
        case .whiteOut: "White out"
        case .blackOut: "Black out"
        case .findPrivate: "Find private"
        }
      },
      hints: {
        switch $0 {
        case .select: "Click anything to move it. Drag over words to select them."
        case .fill: "Click a blank, or press Tab."
        case .text: "Click on the page and type."
        case .sign: "Click where your name should go."
        case .date: "Click where today’s date should go."
        case .highlight: "Drag over words."
        case .note: "Drag over words, or click beside them, and write. Only you see it."
        case .draw: "Draw on the page."
        case .shapes: "Drag a shape onto the page."
        case .stamp: "Click where it should go."
        case .editText: "Click printed words and change them."
        case .whiteOut: "Drag over what should look empty. It is taken out of the copy."
        case .blackOut: "Drag over what nobody should read. It is taken out of the copy."
        case .findPrivate: "Click one on the page to leave it as it is."
        }
      },
      whoseLine: "Click the line that is yours.",
      pen: "Pen",
      highlighter: "Highlighter",
      arrow: "Arrow",
      box: "Box",
      circle: "Circle",
      line: "Line",
      star: "Star",
      hexagon: "Hexagon",
      bubble: "Speech bubble",
      lineStyle: "Dashes and fill",
      whole: "Whole line",
      dashed: "Dashed line",
      fills: {
        [
          "none": "Not filled", "white": "Filled white", "yellow": "Filled yellow", "green": "Filled green",
          "blue": "Filled blue",
        ][$0.rawValue] ?? ""
      },
      shape: "Shape",
      width: "Width",
      thin: "Thin",
      medium: "Medium",
      thick: "Thick",
      colour: "Colour",
      rust: "Rust",
      blue: "Blue",
      black: "Black",
      yellow: "Yellow",
      size: "Size",
      smaller: "Smaller",
      larger: "Larger",
      points: { "\($0) pt" },
      wordsOnly: "Words",
      wordsHelp: "Cover whole words",
      area: "Area",
      areaHelp: "Cover any part of the page",
      options: { "Options for \($0)" },
      matchPage: "Match the page",
      matchHelp: "Look like the print beside it: font, size and colour",
      matchForm: "Match the form",
      matchFormHelp: "Answers look like the form: font, size and colour",
      font: "Font", ownFont: "System", moreFonts: "All fonts", style: "Style", bold: "Bold", italic: "Italic",
      alignment: "Alignment",
      alignments: { ["left": "Left", "centre": "Centre", "right": "Right"][$0.rawValue] ?? "" },
      ground: "Background",
      grounds: {
        ["none": "No background", "white": "White", "yellow": "Yellow", "green": "Green", "blue": "Blue"][$0.rawValue]
          ?? ""
      }),
    pages: Pages(
      pages: "Pages",
      page: { "Page \($0)" },
      current: "the page you are on",
      chosen: "chosen",
      choose: "Choose",
      drawing: "not drawn yet",
      moveUp: "Move up",
      moveDown: "Move down",
      carried: { $0 == 1 ? "1 page" : "\($0) pages" },
      adding: { "Adding " + names($0) },
      notAdded: { names($0) + " can’t be added." },
      notAddedBecause: { "\(names($0)): \($1)" },
      lockedDetail: "Open it by itself, and send yourself a copy without a password.",
      add: "Add",
      addHelp: "Add pages",
      blank: "Blank page",
      fromFile: "From a file…",
      straighten: "Straighten",
      liesCrooked: "Lies crooked",
      straightening: { "Straightening page \($0) of \($1)" },
      straightened: { $0 == 1 ? "The page is straight now." : "\($0) pages are straight now." },
      isStraight: { $0 == 1 ? "This page is straight already." : "These pages are straight already." },
      notStraightened: { pages in
        let some = list(pages)
        return some.prefix(1).uppercased() + some.dropFirst() + " couldn’t be straightened."
      },
      hasNoLines: "There aren’t enough lines of text on it to tell which way is straight.",
      notDrawn: "macOS couldn’t draw it.",
      moreCrooked: { $0 == 1 ? "One more page lies crooked." : "\($0) more pages lie crooked." },
      straightenThem: "Straighten them",
      crop: "Crop…",
      cropThis: "Crop this page",
      cropAll: { "Crop all \($0) pages" },
      showWhole: "Show Whole Page",
      glance: "All pages at a glance",
      turn: "Turn",
      delete: "Delete",
      more: "More",
      turnThese: { $0 > 1 ? "Turn \($0) pages" : "Turn" },
      leaveOutThese: { $0 > 1 ? "Leave out \($0) pages" : "Leave out" },
      leaveOutHelp: { $0 > 1 ? "Leave these \($0) pages out of the copy" : "Leave this page out of the copy" },
      deleteThese: { $0 > 1 ? "Delete \($0) pages" : "Delete" },
      onPage: { "\($0), page \($1)" },
      leftOut: "Left out of the copy",
      leftOutHint:
        "Drag a page here, or press Leave out. It stays in your document, but not in the copy you send.",
      leftOutNote: "Still in your document, not in the copy."),
    margin: Margin(
      margin: "Margin",
      use: "Use",
      today: "Today",
      putBack: "Put back",
      useNamed: { "Use \($0) for \($1)" },
      saveNamed: { "Save \($0) for other forms" },
      othersNamed: { "Others you saved for \($0)" },
      putBackNamed: { "Put back \($0)" },
      fromDetails: { "\($0), from your details" },
      save: "Save",
      saveForLater: "Save it for other forms?",
      savedForLater: "Saved. You’ll be offered it on other forms.",
      savedIsFull: { "You have saved \($0) of these. Delete one to save another." },
      others: "Others you saved",
      editDetails: "Edit your details…",
      goThrough: { "Go through \($0)" },
      useTheRest: "Use all the rest",
      stop: "Stop",
      goingThroughHint: "Return uses it, Delete leaves it empty.",
      leaveEmpty: "Leave empty",
      leaveEmptyNamed: { "Leave \($0) empty" },
      useKey: "Return",
      leaveEmptyKey: "Delete or Tab",
      progress: { "\($0) of \($1)" },
      proposal: { "\($0) of \($1), \($2): \($3). Return uses it, Delete leaves it empty." },
      wentThrough: "That was the last one.",
      detailsFit: { known, left in
        left == 1
          ? "Your details fit it."
          : known < left
            ? "Your details fit \(spelled(known, capital: false)) of them." : "Your details fit all of them."
      },
      signatureIsMissing: { $0 == 1 ? "Your signature is missing." : "Your signatures are missing." },
      signAll: { count, hasDates, hasBegun, names in
        (hasDates ? "Sign and date" : "Sign")
          + (hasBegun ? " the other \(count == 1 ? "one" : "\(count)")" : count == 1 ? "" : " all \(count)")
          + (names.isEmpty ? "" : " as \(all(names))")
      },
      sign: "Sign",
      signHere: { "\(people($0)) sign\u{a0}here." },
      notAllNamed: "Not every line says who signs.",
      linesFor: { count, party, hasBegun in
        hasBegun ? "\(count) more for \(shortened(role: party))." : "All \(count) are for \(shortened(role: party))."
      },
      asSigner: { names in
        let short = all(names.map { shortened(role: $0) })
        return "As \(short)\(short.hasSuffix("…") ? "" : ".")"
      },
      stayEmpty: { "\(people($0)) \($0.count == 1 ? "stays" : "stay")\u{a0}empty." },
      leftToFill: { count in
        switch count {
        case ...0: "Ready to send"
        case 1: "One thing left"
        default: "\(spelled(count, capital: true)) left to fill"
        }
      },
      nextHint: "Press Tab to go to the next one.",
      oneHint: "Press Tab to go to it.",
      held: { details, pages in
        // Both together have one line, with no room for verbs.
        held(details, pages, saysAre: details == 0 || pages == 0).map { $0 + "." }
      },
      heldInShort: { details, pages in held(details, pages, saysAre: false) },
      heldAndFound: { details, pages in
        let what = pages > 0 ? "" : details == 1 ? " detail" : " details"
        let left = pages > 0 ? ", \(pages) \(pages == 1 ? "page" : "pages") left out" : ""
        return "\(details)\(what) blacked out\(left). Read it again."
      },
      heldPage: "A page",
      ready: "Nothing is waiting for you.",
      looksForBlanks: "Looking for blanks…",
      noBlanks: "No blanks found. Click to add one.",
      position: { $1 == 1 ? "One page" : "Page \($0) of \($1)" },
      above: { "\($0) more above" },
      below: { "\($0) more below" },
      further: { place in place.map { "Further down, \($0)" } ?? "Further down" },
      waiting: "waiting",
      beingFilled: "being filled",
      blackedOut: "blacked out",
      leftOut: "left out",
      goHint: "Goes to it on the page.",
      ignore: "Not needed",
      chosen: { "\($0) chosen" },
      notNeeded: "Not needed",
      choose: "Choose",
      chooseAll: "All",
      cancel: "Cancel"),
    elsewhere: Elsewhere(
      onPage: { "The same is written on page \($0)." },
      inPlaces: { "The same is written in \($0) more places." },
      wouldStay: { texts in
        let named = texts.prefix(2).map { "“\(shortened($0, to: texts.count == 1 ? 60 : 30))”" }
        let what =
          texts.count > 2
          ? named.joined(separator: ", ") + " and \(texts.count - 2) more" : named.joined(separator: " and ")
        return "\(what) would still be in the copy."
      },
      coverIt: "Cover it too",
      coverThem: "Cover them too"),
    look: Look(
      title: "One last look.",
      workingTitle: "One last look.",
      attentionTitle: "Look at this first.",
      failedTitle: "No copy was made.",
      cannotBeMade: "No copy can be made like this.",
      ready: "This is what is in the copy. Yours stays as it is.",
      working: "Making the copy and reading it back.",
      progress: { progress in
        let page = "page \(progress.page) of \(progress.count)"
        return switch progress.step {
        case .finding: "Checking \(page)."
        case .making: "Making \(page)."
        case .reading: "Reading \(page) back."
        }
      },
      signedAs: { pages, names in names.isEmpty ? pages : keepingLastTwo("\(pages), as \(all(names))") },
      notSigned: { names, more in
        let open = more.map { party, count in "\(count) more" + (party.map { " for \($0)" } ?? "") }
        let everything = names + open
        guard everything.count > 3 else { return keepingLastTwo("Not signed: " + everything.joined(separator: ", ")) }
        // The rest is counted by its lines, one for each party that is somebody else.
        let rest = max(names.count - 2, 0) + more.dropFirst(max(2 - names.count, 0)).reduce(0) { $0 + $1.count }
        return keepingLastTwo("Not signed: \(everything[0]), \(everything[1]), \(rest) more")
      },
      canStill: { aim, left in
        let can =
          switch aim {
          case .send: "send"
          case .save: "save"
          case .print: "print"
          }
        return "\(left). You can still \(can) it."
      },
      notSaved: "It wasn’t saved.",
      nameNotSaved: { "“\($0)” wasn’t saved." },
      notSent: "It wasn’t sent.",
      savingTitle: "Saving the copy.",
      saving: "This can take a moment. If you go back meanwhile, it goes on.",
      saved: { "Saved as “\($0)”." },
      send: "Send",
      sendAnyway: "Send anyway",
      save: "Save…",
      print: "Print…",
      printAnyway: "Print anyway",
      tryAgain: "Try again",
      goBack: "Go back",
      needsLook: "needs a look",
      blackedOut: "Blacked out",
      details: { $0 == 0 ? "Nothing" : $0 == 1 ? "1 detail" : "\($0) details" },
      leftOut: "Left out",
      alsoWritten: "Also written",
      alsoWrittenMessage: { text, pages in
        let what = text.map { "“\($0)” is blacked out" } ?? "Some things are blacked out"
        let (says, it) = (pages.count == 1 ? "says" : "say", text == nil ? "them" : "it")
        return "\(what), but \(list(pages)) still \(says) \(it). Go back to cover \(it) there too, or leave \(it)."
      },
      alsoWrittenPart: { part, pages in
        let (where_, says) = (list(pages), pages.count == 1 ? "says" : "say")
        return
          "\(where_.prefix(1).uppercased() + where_.dropFirst()) still \(says) “\(part)”, a part of what you blacked out. "
          + "Go back to cover it there too, or leave it."
      },
      behind: Behind(
        row: "Stays behind",
        links: "links",
        contents: "contents",
        comments: "comments",
        fields: "fields",
        attachments: "attachments",
        signature: "digital signature",
        password: "password"),
      part: { name, pages in
        guard !pages.isEmpty else { return name }
        // A name with more numbers than that says less than how many there are.
        guard PickedNumbers.rows(of: pages).count < 7 else { return "\(name), \(pages.count) pages" }
        return "\(name), page\(pages.count == 1 ? "" : "s") \(PickedNumbers.text(of: pages, dash: "–"))"
      },
      nameless: "Document",
      nameSays: { "The name of the file says \(names($0)). The copy goes out as:" },
      nameStillSays: { "This name says \(names($0)), which is blacked out." },
      nameOfCopy: "Name of the copy",
      notRead: { pages, leftOut in
        let which = [pages.isEmpty ? nil : list(pages), leftOut ? "a page you left out" : nil].compactMap { $0 }
          .joined(separator: " and ")
        return "\(which.prefix(1).uppercased() + which.dropFirst()) couldn’t be read, so nobody looked there."
      },
      staysHere: { pages in
        "Something you blacked out can still be read on \(list(pages)), so no \(pages.count == 1 ? "file was" : "files were") made."
      },
      lookAtIt: "Look…",
      show: "Show"),
    saving: Saving(
      format: "Format:",
      formats: { ["pdf": "PDF", "png": "PNG pictures", "jpeg": "JPEG pictures", "heic": "HEIC pictures"][$0] ?? $0 },
      size: "Size:",
      sizes: { ["whole": "As it is", "smaller": "Smaller", "smallest": "Smallest"][$0] ?? $0 },
      notSmaller: { "\($0): can’t get any smaller" },
      password: "Password:",
      noPassword: "None",
      passwordAgain: "Once more:",
      passwordHint: "The file can only be opened with it. Nobody can bring it back, so write it down.",
      passwordsDiffer: "The two passwords aren’t the same. Type both again.",
      sharpness: "Sharpness:",
      forScreen: "For the screen",
      usual: "Good",
      forPrint: "For printing",
      inFolder: { "\($0) pictures, in a folder with this name." }),
    finished: .english,
    standing: .english,
    again: .english,
    reverting: .english,
    card: Card(
      look: "Look", goTo: "Find your way",
      scroll: "Scroll", onePage: "One at a time", twoPages: "Side by side", allPages: "All", isOn: "on",
      titles: {
        switch $0 {
        case "lens": "Magnifier"
        case "dark": "Dark paper"
        case "width": "Fit the width"
        case "contents": "Contents"
        case "notes": "Your notes"
        case "goTo": "Go to a page…"
        default: nil
        }
      },
      details: {
        switch $0 {
        case "lens": "A glass over small print"
        case "dark": "Easier on the eyes at night"
        case "width": "Pages as wide as the window"
        case "contents": "Chapters and bookmarks"
        case "notes": "Highlights and comments"
        case "bookmark": "To come back here later"
        case "goTo": "By its number"
        default: nil
        }
      }),
    hiding: Hiding(
      title: "Private details",
      kinds: privateKinds,
      kindsInShort: { $0 == .tax ? "Social security" : privateKinds($0) },
      kind: {
        switch $0 {
        case .tax: "Social security or tax number"
        case .name: "Name"
        case .phone: "Phone"
        case .email: "Email"
        case .address: "Address"
        case .number: "Account or ID"
        case .date: "Date"
        case .amount: "Amount"
        }
      },
      looking: "Looking through all pages",
      question: "Is this private?", questionDetail: "Some are missed. Read the pages yourself too.",
      show: { "Show \($0) on page \($1)" },
      ready: { ($0 == 1 ? "One place is marked." : "\($0) places are marked.") + " Tab goes from one to the next." },
      goes: "will be blacked out", stays: "stays as it is",
      hide: { $0 == 0 ? "Black out" : "Black out \($0)" },
      done: {
        $0 == 1 ? "One detail is blacked out." : "\(spelled($0, capital: true)) details are blacked out."
      },
      readAgain: "Read the pages once more. Not everything is recognised.",
      unread: { pages in
        guard !pages.isEmpty else { return nil }
        let list = list(pages)
        return
          "\(list.prefix(1).uppercased() + list.dropFirst()) couldn’t be looked through. Read \(pages.count == 1 ? "it" : "them") yourself, and the others once more."
      },
      none: "Nothing was recognised as private.",
      outdated: "The pages have changed.",
      outdatedMeans: "Look for private details again. Nothing was blacked out.",
      noneMeans: "That doesn’t mean that nothing is there. Read the pages yourself."),
    labels: Labels(
      numbers: "Page numbers", numbersTool: "Numbers", numbersHelp: "Put a number on every page",
      watermarkHelp: "Put a pale word across every page",
      numbersHint: "Choose how the numbers look in the margin. Click a number on a page to change them all.",
      watermarkHint: "Choose how the watermark looks in the margin. Click it on a page to change it.",
      watermark: "Watermark", usualWord: "DRAFT",
      detail: "The pages show how it will look.", format: "Number",
      formats: { format, count in
        switch format {
        case .plain: "1, 2, 3"
        case .page: "Page 1"
        case .ofAll: "1 of \(count)"
        case .pageOfAll: "Page 1 of \(count)"
        case .slash: "1/\(count)"
        case .dashes: "– 1 –"
        case .romanLower: "i, ii, iii"
        case .romanUpper: "I, II, III"
        case .letters: "a, b, c"
        }
      },
      pattern: { format in
        switch format {
        case .plain, .romanLower, .romanUpper, .letters: "{n}"
        case .page: "Page {n}"
        case .ofAll: "{n} of {total}"
        case .pageOfAll: "Page {n} of {total}"
        case .slash: "{n}/{total}"
        case .dashes: "– {n} –"
        }
      }, own: "Your own words", wordsName: "Words",
      wordsHint: "{n} is the number of the page, {total} the last one.", angle: "Angle", across: "Across",
      straight: "Straight", strength: "Strength",
      strengths: {
        switch $0 {
        case .faint: "Faint"
        case .pale: "Pale"
        case .strong: "Clear"
        }
      }, place: "Where", side: "Side",
      edges: {
        switch $0 {
        case .top: "Top"
        case .middle: "Middle"
        case .bottom: "Bottom"
        }
      },
      sides: {
        switch $0 {
        case .left: "Left"
        case .centre: "Centre"
        case .right: "Right"
        case .outside: "Outside"
        case .inside: "Inside"
        }
      }, distance: "From edge", millimetres: "mm", inches: "in", pages: "Pages",
      pageKinds: {
        switch $0 {
        case .all: "All"
        case .allButFirst: "All but the first"
        case .range: "From … to …"
        case .odd: "Odd pages"
        case .even: "Even pages"
        }
      }, from: "From page", to: "to", toName: "To page", end: "End", start: "Start at", automatic: "Auto",
      countLeftOut: "Count pages that are left out", font: "Font", matchPage: "Match the page", macFont: "System",
      size: "Size", points: { "\(Double($0).formatted(.number.precision(.fractionLength(0...1)))) pt" },
      fits: "As large as fits", colour: "Colour", bold: "Bold", ground: "White behind it, for scans",
      add: { $0 == 1 ? "Add to 1 page" : "Add to \($0) pages" },
      change: { $0 == 1 ? "Change 1 page" : "Change \($0) pages" }, removeNumbers: "Remove page numbers",
      removeWatermark: "Remove watermark"),
    splitting: Splitting(
      split: "Split…", button: "Split", byChapter: { "By chapter (\($0) files)" },
      every: { $0 == 1 ? "Every page (\($1) files)" : "Every \($0) pages (\($1) files)" },
      working: "Splitting", workingOn: { "Making file \($0) of \($1)" },
      workingAgain: { "Making the files again: \($0) of \($1)" }, blackedOut: "Something was blacked out.",
      pagesChanged: "The pages were changed.",
      done: { "Split into \($0) files." }, inFolder: { "They are in the folder “\($0)”." },
      failed: "It wasn’t split.", onlyOneFile: "What is left would be only one file.",
      renamed: "Their names leave out what is blacked out.",
      someAreThere: { "\(names($0)) \($0.count == 1 ? "is" : "are") in the folder “\($1)” all the same." },
      stillSays: { "A word you blacked out can still be read in \(list($0, of: "part"))." },
      nothingYet: "No file was made yet. Cover it there too, or leave it.", splitAnyway: "Split anyway",
      copyTable: "Copy as Table",
      tableCopied: "Copied as a table. Paste it into Numbers or Excel."),
    picking: Picking(
      tool: "Pick pages", toolHelp: "Pick pages for a new PDF",
      hint: "Click the pages that go into the new PDF. Your document stays as it is.",
      question: "Which pages go into the new PDF?", numbers: "Page numbers", numbersHint: "1-3, 7-9",
      problem: { problem, count in
        switch problem {
        case .unreadable(let part): "“\(part.count > 14 ? part.prefix(12) + "…" : part)” isn’t a page number."
        case .missing: count == 1 ? "There is only one page." : "There are only pages 1 to \(count)."
        }
      },
      all: "All", none: "None",
      count: { count, leftOut in
        let pages = count == 0 ? "No page picked yet" : count == 1 ? "1 page" : "\(count) pages"
        return leftOut.isEmpty
          ? pages
          : leftOut.count == count
            ? "\(pages), which you left out" : "\(pages), with \(list(leftOut)) that you left out"
      },
      name: "Name of the new PDF", save: "Save as PDF…", send: "Send…", saved: { "Saved: \($0)" },
      sent: { "Sent: \($0)" }, leftOut: { "\($0), left out" }, picked: "picked"),
    comparing: Comparing(
      compare: "Compare With…", choose: "Choose the version from before.", button: "Compare", working: "Comparing",
      found: { $0 == 1 ? "One thing is different." : "\($0) things are different." },
      from: { "Compared with “\($0)”. Beside each place stands what it said before." },
      none: "Both say the same.",
      noneDetail: { "Every word is the same as in “\($0)”. Pictures and drawings were not compared." },
      failed: { "It can’t be compared with “\($0)”." }, done: "Done",
      added: "New", removed: "Taken out", changed: "Changed", before: { "Before: “\($0)”" }),
    signature: Signature(
      title: "Sign once.",
      explanation: "Hold the button down and write your name on the line.",
      fingerExplanation: "Write with one finger on the trackpad. Press it, or any key, to stop.",
      finished: "Keep it, or rub out small mistakes with the eraser.",
      full: { "You have \($0) signatures. Delete one to keep another." },
      useFinger: "Write with a finger",
      useMouse: "Use the pointer",
      cancel: "Cancel",
      clear: "Clear",
      erase: "Eraser",
      write: "Pen",
      undo: "Undo",
      eraserExplanation: "Hold the button down and rub out what went wrong. Press Pen to write again.",
      keep: "Keep this one",
      pad: "Signature",
      emptyPad: "empty",
      drawn: { $0 == 1 ? "1 stroke" : "\($0) strokes" },
      kept: "Or use one you kept",
      keptName: { "Signature \($0)" },
      delete: "Delete",
      noneKept: "No signature yet",
      noneKeptDetail: "The first time you sign, it is kept here for the next time.",
      noneKeptForNowDetail: "The first time you sign, it is kept here until you quit.",
      new: "Draw a new one",
      inUse: "Your signature",
      drawName: "Draw your name…",
      another: "Another…"),
    password: Password(
      title: "This PDF is locked.",
      explanation: "Type its password to open it. It isn’t kept.",
      wrong: "That password doesn’t open it. Check it and try again.",
      field: "Password",
      open: "Open"),
    empty: Empty(
      headline: ["What needs", "doing?"],
      explanation: "Drop a PDF here. A photo of a page works too.",
      open: "Open a PDF",
      openKey: "⌘O",
      newHere: "New here?",
      practiceLine: "This library card is made up. Fill it in, sign it and black something out.",
      practice: "Try it on a made-up form",
      drop: "Let go to open it.",
      opening: { "Opening \($0)" },
      recents: "Go on with"),
    practice: .english,
    details: Details(
      title: "Your details.",
      explanation: "Offered when a blank asks for one. They stay on this Mac.",
      forNowExplanation: "Offered when a blank asks for one. Right now they are kept only until you quit.",
      name: "Your name",
      givenName: "First name",
      familyName: "Last name",
      phone: "Phone",
      email: "Email",
      address: "Address",
      city: "City",
      postcode: "Postcode",
      birthDate: "Date of birth"),
    settings: Settings(
      settings: "Settings",
      details: "Your details",
      signatures: "Signatures",
      signaturesExplanation: "Click a line on a page and one of these sits on it.",
      kept: "Saved on this Mac",
      keptExplanation:
        "Your work is saved by itself, apart from your PDFs and never inside them, and locked with a key on this Mac.",
      keptForNowExplanation:
        "What was saved can’t be opened right now. What you do is kept only until you quit, and nothing is written down.",
      nothingKept: "Nothing is saved",
      nothingKeptDetail: "When you work on a PDF, it is listed here.",
      forget: "Forget",
      forgetNamed: { "Forget \($0)" },
      forgetEverything: "Forget everything…",
      everythingSummary: { documents, signatures, details in
        let parts = keptParts(documents: documents, signatures: signatures, details: details)
        return parts.isEmpty ? "Nothing is saved." : parts.joined(separator: ", ")
      },
      forgetQuestion: { "Forget \($0)?" },
      forgetDocumentGoes: [
        "What you filled in, drew and signed on it",
        "What you blacked out, and which pages you left out",
        "Its place in your recent documents",
      ],
      forgetOtherWork: { $0 == 1 ? "Your other work on this PDF" : "\($0) other pieces of work on this PDF" },
      forgetDocumentStays: { isOpen in
        "The PDF itself stays where it is\(isOpen ? ", and is closed here" : ""). This can’t be undone."
      },
      setAside: "What was set aside",
      setAsideDetail: "It was damaged or exchanged, or its key is gone.",
      forgetSetAside: "Forget what was set aside",
      forgetSetAsideQuestion: "Forget what was set aside?",
      forgetSetAsideGoes: [
        "What was damaged, exchanged or lost its key",
        "The files that were added to it",
      ],
      forgetSetAsideStays: "Everything that can still be opened stays. This can’t be undone.",
      everythingQuestion: "Forget everything?",
      everythingGoes: { documents, signatures, details in
        var goes: [String] = []
        if documents > 0 { goes.append("Your work on \(documents) \(documents == 1 ? "document" : "documents")") }
        if signatures > 0 { goes.append(signatures == 1 ? "Your signature" : "Your \(signatures) signatures") }
        if details > 0 { goes.append("Your details") }
        return goes
      },
      everythingClosed: "Your saved work, which can’t be opened right now",
      everythingStays: { open in
        let closes =
          open == 0 ? "" : " \(open == 1 ? "The document that is open is" : "The \(open) open documents are") closed."
        return "Your PDFs and the copies you saved stay where they are.\(closes) This can’t be undone."
      },
      signatureQuestion: "Delete this signature?",
      signatureGoes: "The signature you kept for the next time",
      signatureStays: "Where you signed with it, your name stays. This can’t be undone.",
      goes: "This goes:"),
    selecting: Selecting(
      noWords: "There are no words on this page.",
      noWordsDetail: "If it is a scan, nothing on it could be read. You can still draw on it.",
      allWords: "All words on this page are selected.",
      unread: { pages, isAll in
        let these = isAll ? (pages.count == 1 ? "this page" : "these pages") : list(pages)
        return "Find can’t read \(these)."
      },
      unreadDetail: { count in
        count == 1
          ? "There are no words on it. It may be a picture." : "There are no words on them. They may be pictures."
      },
      areScans: { pages, isAll in
        let some = list(pages)
        let these =
          isAll ? (pages.count == 1 ? "This page" : "These pages") : some.prefix(1).uppercased() + some.dropFirst()
        return pages.count == 1 ? "\(these) is a scan." : "\(these) are scans."
      },
      areScansDetail: "Words that are hard to read there may have been missed."),
    typing: Typing(
      noRoomInBlank: "There is no more room here.",
      noRoomOnPage: "There is no more room on this page."),
    links: Links(
      openQuestion: { "Open \($0) in your browser?" }, mailQuestion: { "Write an email to \($0)?" },
      open: "Open", nowOn: { "This is page \($0)." },
      back: { "Back to page \($0)" }),
    shelf: Shelf(
      title: "Yours", edit: "Add or change", add: "Add your details",
      empty: "Save your name, address and phone number once, and drag them onto any page.", today: "Today",
      help: { "\($0): drag it onto the page, or click it and then the place" },
      stamps: "Stamps", stampWords: ["PAID", "APPROVED", "DRAFT", "CONFIDENTIAL", "RECEIVED", "VOID"],
      whereToPut: "Click where it should go.",
      hint: "Drag onto the page, or click one, then the place.", close: "Hide Yours", signature: "Signature",
      addSignature: "Add your signature", switchHelp: "Your saved details, signatures and stamps"),
    remarks: Remarks(
      edit: "Edit", editWords: "Edit Words", highlight: "Highlight", note: "Note", hint: "Write a note",
      write: "Write a note", delete: "Delete",
      menu: "Add Note", comment: "Comment", staysHere: "Notes stay on this Mac. They are never in a copy.",
      isCovered: Saying(
        "Something on this line is covered.", "Take the cover away first, or cover the whole line and add text over it."
      ),
      isUpright: Saying("This line stands upright.", "Only lines that lie level can be changed. Turn the page first."),
      blackedOut: "[blacked out]", whitedOut: "[whited out]"),
    index: Index(
      contents: "Contents", marks: "Your notes", found: "Found", close: "Close",
      noContents: "This PDF brings no table of contents. Bookmarks you add are listed here.",
      noMarks: "Select some words and press Highlight or Note. They are all listed here.",
      addBookmark: "Bookmark this page", removeBookmark: "Remove bookmark", copyAll: "Copy all",
      copied: "Copied.", open: "Contents and notes"),
    blanks: Blanks(line: "Empty line", box: "Box to tick", signature: "Your signature"),
    goToPage: GoToPage(
      title: "Go to a page.",
      explanation: { "Type a number from 1 to \($0)." },
      field: "Page number",
      go: "Go"),
    menus: Menus(
      copy: "Copy",
      lookUp: { "Look Up “\($0)”" },
      highlight: "Highlight",
      deleteHighlight: "Delete Highlight",
      notABlank: "Not a Blank",
      signature: "Choose a Signature…",
      turnRight: { $0 > 1 ? "Turn \($0) Pages Right" : "Turn Page Right" },
      turnLeft: { $0 > 1 ? "Turn \($0) Pages Left" : "Turn Page Left" },
      moveUp: { $0 > 1 ? "Move \($0) Pages Up" : "Move Page Up" },
      moveDown: { $0 > 1 ? "Move \($0) Pages Down" : "Move Page Down" },
      leaveOut: { $0 > 1 ? "Leave Out \($0) Pages" : "Leave Out Page" },
      deletePages: { $0 > 1 ? "Delete \($0) Pages" : "Delete Page" },
      addBlankPage: "Add Blank Page",
      insertPages: "Insert Pages…",
      putBack: "Put Back",
      print: "Print…",
      savePages: { $0 > 1 ? "Save \($0) Pages as PDF…" : "Save Page as PDF…" },
      goToPage: "Go to Page…",
      choosePages: "Choose Pages",
      helpMenu: "Help",
      help: { "\($0) Help" },
      practice: "Open the Practice Form",
      report: "Report a Problem", reportSecurity: "Report a Security Problem", newer: "Look for a Newer Version",
      lens: "Magnifier", join: "Join Files…", joinButton: "Join",
      findPrivate: "Find Private Details", pickPages: "Pick Pages for a New PDF…", pageNumbers: "Page Numbers…",
      watermark: "Watermark…",
      addBookmark: "Bookmark This Page", removeBookmark: "Remove Bookmark",
      showPages: "Show Pages", hidePages: "Hide Pages", showMargin: "Show Margin", hideMargin: "Hide Margin",
      showYours: "Show Your Saved Things", hideYours: "Hide Your Saved Things", shape: "Shape", stampWith: "Stamp With"),
    help: englishHelp,
    about: About(
      title: { "About \($0)" },
      version: { version, day in "Version \(version)" + (day.map { ", \($0)" } ?? "") },
      sentence: "Fill in, sign, mark and black out PDFs, and choose which pages to send. All of it on this Mac.",
      licence:
        "This is free software under the GNU General Public License, version 3 or later. You can use it, change it "
        + "and share it, as long as what you share stays free too. It comes without any warranty. The whole licence "
        + "lies beside the source code.",
      font: "The serif is Margin Display, made from Source Serif 4. It has a licence of its own, the SIL Open Font "
        + "License 1.1.",
      source: "Source code",
      readFont: "Licence of the font"),
    keeping: .english,
    general: General(
      cancel: "Cancel",
      close: "Close",
      done: "Done",
      withKey: { "\($0) (\($1))" },
      on: "on", off: "off",
      message: "Message",
      problem: "Problem",
      question: "Question"))

  @Sendable private static func privateKinds(_ kind: PrivateKind) -> String {
    switch kind {
    case .tax: "Social security and tax"
    case .name: "Names"
    case .phone: "Phone"
    case .email: "Email"
    case .address: "Addresses"
    case .number: "Account and ID"
    case .date: "Dates"
    case .amount: "Amounts"
    }
  }

  /// *page 2*, *pages 2 and 3*, and pages that follow one another as *pages 2 to 9*.
  /// What is too long loses its middle, as names of files do.
  /// *Tenant, Landlord and Witness*. Of more than three only the first two are named.
  private static func people(_ names: [String]) -> String {
    let first = names.prefix(names.count > 3 ? 2 : 3)
    // Three lines are as many as there are in the margin.
    let isLong = first.reduce(0) { $0 + $1.count } > 86
    let named = first.map { shortened(role: $0, to: isLong ? 28 : 48) }
    let text = all(names.count > 3 ? named + ["\(names.count - 2) others"] : named)
    return text.prefix(1).uppercased() + text.dropFirst()
  }

  private static func all(_ names: [String]) -> String {
    (names.count > 1 ? names.dropLast().joined(separator: ", ") + " and " : "") + (names.last ?? "")
  }

  /// No word stands alone on the last line.
  private static func keepingLastTwo(_ text: String) -> String {
    guard let gap = text.lastIndex(of: " ") else { return text }
    return text.replacingCharacters(in: gap...gap, with: "\u{a0}")
  }

  /// What somebody is stands at the beginning, and the rest says whose or of what.
  private static func shortened(role: String, to most: Int = 48) -> String {
    guard role.count > most else { return role }
    var words = role.prefix(most).split(separator: " ")
    // The last one is cut through, and nothing ends with `of the`.
    if words.count > 1 { words.removeLast() }
    while words.count > 1, let last = words.last, last.count < 4 { words.removeLast() }
    return words.joined(separator: " ") + "…"
  }

  private static func shortened(_ text: String, to most: Int) -> String {
    text.count > most
      ? "\(text.prefix(most / 2).trimmingCharacters(in: .whitespaces))…\(text.suffix(most / 2 - 1).trimmingCharacters(in: .whitespaces))"
      : text
  }

  private static func list(_ pages: [Int], of name: String = "page") -> String {
    guard let first = pages.first, let last = pages.last else { return "" }
    if pages.count == 1 { return "\(name) \(first)" }
    if pages.count > 2, last - first == pages.count - 1 { return "\(name)s \(first) to \(last)" }
    if pages.count > 6 { return "\(pages.count) \(name)s" }
    return "\(name)s " + pages.dropLast().map(String.init).joined(separator: ", ") + " and \(last)"
  }

  /// *“A.pdf”, “B.pdf” and “C.pdf”*. More names than a few would make a message nobody reads.
  private static func names(_ files: [String]) -> String {
    let names = files.prefix(files.count > 4 ? 3 : 4).map { "“\($0)”" }
    let all = files.count > 4 ? names + ["\(files.count - 3) more"] : names
    return (all.count > 1 ? all.dropLast().joined(separator: ", ") + " and " : "") + (all.last ?? "")
  }

  private static func keptParts(documents: Int, signatures: Int, details: Int) -> [String] {
    [
      documents > 0 ? "\(documents) \(documents == 1 ? "document" : "documents")" : nil,
      signatures > 0 ? "\(signatures) \(signatures == 1 ? "signature" : "signatures")" : nil,
      details > 0 ? "your details" : nil,
    ].compactMap { $0 }
  }

  /// What is blacked out, and how many pages are left out. Nil if nothing is.
  private static func held(_ details: Int, _ pages: Int, saysAre: Bool) -> String? {
    func part(_ count: Int, _ one: String, _ name: String, _ what: String) -> String? {
      guard count > 0 else { return nil }
      let verb = saysAre ? (count == 1 ? " is" : " are") : ""
      return (count == 1 ? one : spelled(count, capital: false)) + " \(name)\(count == 1 ? "" : "s")\(verb) \(what)"
    }
    let parts = [part(details, "one", "detail", "blacked out"), part(pages, "a", "page", "left out")].compactMap { $0 }
    guard !parts.isEmpty else { return nil }
    let all = parts.joined(separator: ", ")
    return all.prefix(1).uppercased() + all.dropFirst()
  }

  /// Small numbers are words, as they would be in a letter.
  private static func spelled(_ number: Int, capital: Bool) -> String {
    guard (0...20).contains(number) else { return String(number) }
    let formatter = NumberFormatter()
    formatter.locale = Locale(identifier: "en_CA")
    formatter.numberStyle = .spellOut
    let word = formatter.string(from: NSNumber(value: number)) ?? String(number)
    return capital ? word.prefix(1).uppercased() + word.dropFirst() : word
  }
}
