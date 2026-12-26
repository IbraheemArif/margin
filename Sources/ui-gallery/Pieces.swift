import MarginUI
import SwiftUI

extension Gallery {
  /// Every piece alone, in every state it has.
  func drawPieces(_ stages: Stages) throws {
    try drawControls()
    try drawBar()
    try drawToolbar()
    try drawPages(stages)
    try drawMargin(stages)
    try drawSheets(stages)
    try drawSettings(stages)
    try drawHelp()
  }

  private func drawControls() throws {
    let poses: [(String, ControlPose)] = [
      ("Resting", []), ("Hover", .hovered), ("Press", .pressed), ("Focus", .focused),
    ]
    func buttons(_ kinds: [MarginButton.Kind], on ground: Ground) -> some View {
      Board(ground: ground) {
        ForEach(poses, id: \.0) { name, pose in
          Sample(name, on: ground) {
            HStack(spacing: 16) {
              ForEach(kinds, id: \.self) { kind in
                MarginButton("Put back", kind: kind, size: .small) {}
                MarginButton("Send a copy", kind: kind) {}
                MarginButton("Save…", kind: kind, size: .large) {}
              }
            }
            .environment(\.controlPose, pose)
          }
        }
        Sample("Disabled", on: ground) {
          HStack(spacing: 16) {
            ForEach(kinds, id: \.self) { kind in
              MarginButton("Put back", kind: kind, size: .small) {}
              MarginButton("Send a copy", kind: kind) {}
              MarginButton("Save…", kind: kind, size: .large) {}
            }
          }
          .disabled(true)
        }
      }
    }
    let size = CGSize(width: 720, height: 560)
    try picture("buttons-green", size: size) { buttons([.cream, .outlineOnGreen], on: .green) }
    try picture("buttons-paper", size: size) { buttons([.deep, .outlineOnPaper, .forGood], on: .paper) }
    try picture("buttons-margin", size: size) { buttons([.deep, .outlineOnMargin], on: .warm) }

    let icons = Board(ground: .green) {
      ForEach([18, 20, 24, 48] as [CGFloat], id: \.self) { side in
        Sample("\(Int(side)) points") {
          HStack(spacing: 14) {
            ForEach(IconArt.allCases.filter { $0 != .intoPage }, id: \.self) { art in
              Icon(art, size: side)
            }
            Icon(.intoPage, size: 31).foregroundStyle(Palette.pencilOnGreen.color)
          }
          .foregroundStyle(Palette.text.color)
        }
      }
    }
    try picture("icons", size: CGSize(width: 1280, height: 400)) { icons }
    try picture("icons-1x", size: CGSize(width: 1280, height: 400), scale: 1) { icons }
  }

  private func drawBar() throws {
    func bar(_ document: BarDocument?, find: FindState = FindState(), width: CGFloat = 900)
      -> some View
    {
      TitleBar(
        document: document, window: CGSize(width: width, height: 600), find: .constant(find), zoom: .constant(1.13)
      )
      .frame(width: width)
    }
    try picture("title-bar", size: CGSize(width: 972, height: 720)) {
      Board(ground: .green) {
        bar(BarDocument(name: "Rental agreement"))
        bar(BarDocument(name: "Rental agreement", status: "Saving…", canSend: false))
        bar(
          BarDocument(
            name:
              "Application for a residential tenancy, second floor, with both references and the annex"
          ))
        bar(BarDocument(name: "Rental agreement"), find: FindState(isOpen: true))
        bar(
          BarDocument(name: "Rental agreement"),
          find: FindState(isOpen: true, text: "deposit", result: .found(current: 3, total: 12)))
        bar(
          BarDocument(name: "Rental agreement"),
          find: FindState(isOpen: true, text: "garage", result: .nothing))
        bar(nil)
      }
    }
    try picture("title-bar-hover", size: CGSize(width: 972, height: 124)) {
      Board(ground: .green) { bar(BarDocument(name: "Rental agreement")) }
        .environment(\.controlPose, .hovered)
    }
  }

  private func drawToolbar() throws {
    func board(_ window: CGSize, _ tools: [ToolbarTool]) -> some View {
      let measure = ToolbarMeasure(window: window)
      return VStack(spacing: 30) {
        ForEach(tools) { tool in
          Toolbar(
            measure, lit: .tool(tool), hint: Words.current.tools.hints(tool), hasOptions: ToolOptionsRow.isFor(tool),
            onChoose: { _ in }
          ) {
            ToolOptionsRow(tool: tool, options: .constant(ToolOptions()), stamp: "PAID")
          }
        }
      }
      .frame(width: window.width)
    }
    for window in [Measure.smallestWindow, Measure.openingWindow, CGSize(width: 2505, height: 1303)] {
      let all = board(window, ToolbarTool.allCases)
      let height = 14 * (ToolbarMeasure(window: window).height + 30)
      try picture("toolbar-\(Int(window.width))", size: CGSize(width: window.width, height: height)) { all }
    }
  }

  private func drawPages(_ stages: Stages) throws {
    let shown = [stages.leaseThumb, stages.secondThumb, stages.formThumb]
    let pages = (1...9).map { number in
      PageItem(
        id: "\(number)", number: number,
        image: number == 6 ? nil : number == 4 ? stages.photo : shown[number % 3],
        aspect: number == 4 ? 2800.0 / 3600 : 792.0 / 612)
    }
    func strip(_ pages: [PageItem], staying: [StayingPage] = [], selection: Set<String>) -> PageStrip<EmptyView> {
      Stage.strip(pages, staying: staying, current: "2", selection: selection, notes: stages.notesPage)
    }
    let layout = 155.0
    try picture("pages", size: CGSize(width: 620, height: 620)) {
      HStack(spacing: 24) {
        strip(Array(pages.prefix(2)), staying: Stage.notes, selection: ["2"])
        strip(Array(pages.suffix(from: 1)), selection: ["2", "3", "5"])
        strip(pages, selection: ["2"]).carrying(["4"], held: "4", top: layout * 1.3, gap: 1)
        strip(pages, selection: ["1", "3", "4"]).carrying(
          ["1", "3", "4"], held: "3", top: layout * 1.4, gap: 1)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(Palette.desk.color)
    }
  }

  private func drawMargin(_ stages: Stages) throws {
    func column(
      _ head: MarginHead, _ notes: [MarginNote], active: String? = nil, scroll: CGFloat = 0
    ) -> some View {
      MarginSheet(paperTop: -scroll) {
        MarginColumn(
          head: head, notes: notes, active: active, scroll: scroll, onGo: { _ in }, onUse: { _ in },
          onPutBack: { _ in })
      }
      .padding(.leading, 40)
      .background(Palette.paper.color)
      .clipped()
    }
    let words = Words.current.margin
    let kinds = [
      stages.note("waiting", .waiting, "Date of birth", y: 150),
      stages.note("suggestion", .suggestion("PE4 7LN"), "Postcode", y: 200),
      stages.note("active", .suggestion("Port Ellery"), "City", y: 250),
      stages.note("detail", .heldDetail, "Passport, birth date", "5550104728, 9 June 1994", y: 310),
      stages.note(
        "long", .suggestion("14 Alder Lane, Apartment 3, Port Ellery"),
        "Address of the person to call in an emergency, if not the same", y: 460),
    ]
    let many = (0..<40).map { index in
      stages.note(
        "\(index)", index % 5 == 2 ? .suggestion("PE4 7LN") : .waiting, "Line \(index + 1)",
        y: 160 + CGFloat(index / 3) * 52)
    }
    try picture("margin", size: CGSize(width: 1128, height: 640)) {
      HStack(spacing: 24) {
        column(
          MarginHead(title: words.leftToFill(3), detail: words.nextHint), kinds, active: "active")
        column(
          MarginHead(title: words.leftToFill(40), detail: words.nextHint), many, active: "13",
          scroll: 240)
        column(MarginHead(title: words.leftToFill(0), detail: words.done(true, 0), words: .plain, isDone: true), [])
      }
      .background(Palette.desk.color)
    }
    try picture("margin-hover", size: CGSize(width: 352, height: 640)) {
      column(
        MarginHead(title: words.leftToFill(3), detail: words.nextHint), kinds, active: "active"
      )
      .environment(\.controlPose, .hovered)
    }
  }

  private func drawSheets(_ stages: Stages) throws {
    let words = Words.current.look
    let black = "Rental agreement, blacked out"
    let name = LookName(says: [], text: black, proposed: black, stillSays: [])
    func look(_ state: LookState, _ aim: LastLook.Aim = .send) -> some View {
      LastLook(
        state: state, aim: aim, lines: Stages.rows.map(\.label), name: aim == .print ? nil : name, onSend: { _ in },
        onSave: {}, onRetry: {}, onClose: {})
    }
    var waiting = Stages.rows
    waiting.insert(LookRow("Blanks left", "2", needsLook: true, step: .fillIn(count: 2)), at: 2)
    var also = Stages.rows
    also[2] = LookRow("Blacked out", "2 areas")
    also.insert(LookRow("Also written", "Page 2", needsLook: true, step: .show(page: 2)), at: 4)
    var unseen = Stages.rows
    unseen.insert(LookRow("Invisible words", "Page 1", needsLook: true, step: .show(page: 1)), at: 2)
    let left = words.alsoWrittenMessage("Nora Ellis", [2])
    try picture("last-look", size: CGSize(width: 1640, height: 1240)) {
      Grid(horizontalSpacing: 28, verticalSpacing: 28) {
        GridRow(alignment: .top) {
          look(.working)
          look(.ready(Stages.rows))
          look(
            .failed(
              message:
                "Page 4 is too large for a copy with something blacked out. Leave it out, and the others can go.",
              canRetry: false, step: .leaveOut(page: 4)))
          look(.attention(also, message: left, steps: [.blackOut]), .print)
        }
        GridRow(alignment: .top) {
          look(.attention(waiting, message: words.blanksEmpty(2), steps: [.fillIn(count: 2)]))
          look(.attention(unseen, message: words.invisibleMessage([1]), steps: [.show(page: 1)]))
          look(.attention(also, message: left, steps: [.blackOut, .leaveOut(page: 2)]))
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(Palette.desk.color)
    }

    let kept = [
      KeptSignature(id: "1", strokes: stages.name),
      KeptSignature(id: "2", strokes: Handwriting.strokes(tremble: 0.5)),
    ]
    try picture("signature-pad", size: CGSize(width: 1400, height: 620)) {
      HStack(spacing: 40) {
        SignaturePad(onKeep: { _ in }, onClose: {})
        SignaturePad(
          ink: Handwriting.strokes(tremble: 0.5), kept: kept, onKeep: { _ in }, onClose: {})
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(Palette.desk.color)
    }
    try picture("signature-ink", size: CGSize(width: 900, height: 560)) { InkStudy() }

    try picture("forget", size: CGSize(width: 1348, height: 440)) {
      HStack(alignment: .top, spacing: 28) {
        ForgetSheet(request: .document(name: "Rental agreement"), onForget: {}, onCancel: {})
        ForgetSheet(
          request: .everything(documents: 4, signatures: 2, details: 6, open: 2), onForget: {}, onCancel: {})
        ForgetSheet(request: .setAside, onForget: {}, onCancel: {})
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(Palette.desk.color)
    }

    try picture("messages", size: CGSize(width: 720, height: 560)) {
      VStack(spacing: 24) {
        ForEach(Self.messages) { MessageStrip(message: $0, onAnswer: { _ in }, onClose: {}) }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(Palette.paper.color)
    }
  }

  static let messages = [
    MarginMessage(id: "1", kind: .notice, title: "Page 3 is in the margin.", action: "Put back"),
    MarginMessage(id: "2", kind: .notice, title: "Saved beside the original."),
    MarginMessage(
      id: "3", kind: .problem, title: "This copy would replace the PDF you opened.",
      detail: "Choose another name.",
      action: "Choose…"),
    MarginMessage(
      id: "4", kind: .problem, title: "Page 4 can’t be blacked out yet.",
      detail:
        "It has a picture that this version can’t read. Take the page out, or send the rest without it.",
      action: "Go to page 4"),
    MarginMessage(
      id: "5", kind: .question, title: "You worked on a PDF just like this one on Tuesday.",
      detail: "Starting fresh leaves that work as it is.", action: "Continue", otherAction: "Start fresh"),
    MarginMessage(
      id: "6", kind: .question, title: "You worked on this PDF more than once.",
      detail: "Starting fresh leaves that work as it is.", action: "Continue with…",
      choices: ["Today at 2:05 p.m.", "Tuesday at 9:40 a.m."], otherAction: "Start fresh"),
  ]

  private func drawHelp() throws {
    let keys = [
      HelpKeyGroup("File", [HelpKey("Save a Copy", "⌘S"), HelpKey("Send a Copy", "⇧⌘S")])
    ]
    let larger = Theme(textScale: 1.45)
    func help(_ section: HelpSection) -> some View {
      HelpView(section: .constant(section), keys: keys, onReport: {})
    }
    let size = HelpView.size
    try picture("help", size: CGSize(width: size.width * 2 + 24, height: size.height * 4 + 72)) {
      Grid(horizontalSpacing: 24, verticalSpacing: 24) {
        GridRow {
          help(.tools)
          help(.margin)
        }
        GridRow {
          help(.sending)
          help(.keys)
        }
        GridRow {
          help(.pages)
          help(.tools).environment(\.themeOverride, larger)
        }
        GridRow {
          help(.keys).environment(\.themeOverride, Theme(increasesContrast: true))
        }
      }
      .background(Color.black)
    }
    func about(reads: Bool = false) -> some View {
      AboutView(
        name: "margin.", version: "0.1", day: "21 December 2026", icon: nil, licence: DisplayFont.licence,
        isReading: reads,
        onSource: {})
    }
    let page = AboutView.size
    try picture("about", size: CGSize(width: page.width * 3 + 48, height: page.height)) {
      HStack(spacing: 24) {
        about()
        about(reads: true)
        about().environment(\.themeOverride, larger)
      }
      .background(Color.black)
    }
    try picture("go-to-page", size: CGSize(width: 780, height: 240)) {
      HStack(alignment: .top, spacing: 28) {
        GoToPageSheet(current: 3, count: 12, onGo: { _ in }, onCancel: {})
        GoToPageSheet(current: 40, count: 12, onGo: { _ in }, onCancel: {})
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(Palette.desk.color)
    }
  }

  private func drawSettings(_ stages: Stages) throws {
    let fields = DetailField.standard([
      "name": "Nora Ellis", "phone": "555-0104", "address": "14 Alder Lane, Apartment 3",
      "city": "Port Ellery", "postcode": "PE4 7LN", "birthDate": "9 June 1994",
    ])
    let documents = [
      KeptDocument(
        id: "1", name: "Rental agreement", detail: "Open now. Two areas blacked out, a page left out"),
      KeptDocument(id: "2", name: "Statement", detail: "Yesterday. Two areas blacked out"),
      KeptDocument(id: "3", name: "Invoice", detail: "Sent on Tuesday"),
      KeptDocument(id: "4", name: "New patient", detail: "12 December. Five left to fill"),
    ]
    let kept = [
      KeptSignature(id: "1", strokes: stages.name),
      KeptSignature(id: "2", strokes: Handwriting.strokes(tremble: 0.5)),
    ]
    func settings(
      _ section: SettingsSection, _ fields: [DetailField], _ signatures: [KeptSignature],
      _ documents: [KeptDocument], hasSetAside: Bool = false, lasts: Bool = true
    ) -> some View {
      SettingsView(
        section: .constant(section), fields: .constant(fields), signatures: signatures,
        documents: documents, hasSetAside: hasSetAside, lastsAfterQuitting: lasts,
        onNewSignature: {}, onDeleteSignature: { _ in }, onForget: { _ in }, onForgetEverything: {})
    }
    let size = SettingsView.size
    try picture("settings", size: CGSize(width: size.width * 2 + 24, height: size.height * 2 + 24)) {
      Grid(horizontalSpacing: 24, verticalSpacing: 24) {
        GridRow {
          settings(.details, fields, kept, documents)
          settings(.signatures, fields, kept, documents)
        }
        GridRow {
          settings(.kept, fields, kept, documents)
          settings(.kept, [], [], [])
        }
      }
      .background(Color.black)
    }
    // What can't be opened can still be forgotten.
    try picture("settings-set-aside", size: CGSize(width: size.width * 2 + 24, height: size.height)) {
      HStack(spacing: 24) {
        settings(.kept, [], [], [], hasSetAside: true)
        settings(.kept, [], [], [], lasts: false)
      }
      .background(Color.black)
    }
    try picture("your-details", size: CGSize(width: 560, height: 420)) {
      DetailsEditor(fields: .constant(fields), shown: "postcode")
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Palette.paper.color)
    }
  }
}
