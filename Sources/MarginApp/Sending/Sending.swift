import Foundation
import MarginCore
import MarginUI

// Making the copy, reading it back, and letting it go.

extension DocumentModel {
  /// Makes a copy and shows what is in it. One for the printer is only shown if something about it
  /// needs a look.
  ///
  /// - Parameter chosen: Some of the pages, for a PDF of their own. Nil for all that are sent.
  public func send(aim: MarginUI.LastLook.Aim? = nil, only chosen: [Page.ID]? = nil) {
    if let aim { (self.aim, sendingOnly) = (aim, chosen) }
    endTyping()
    sending?.cancel()
    checked = nil
    let isSilent = self.aim == .print && sheet == nil
    if !isSilent { sheet = .lastLook(.working) }
    let pages = outgoingPages
    let ids = Set(pages.map(\.id))
    // Whether a line is signed and a question answered is asked in other ways.
    let blanks = allBlanks.filter {
      ids.contains($0.place.page) && !$0.blank.isOptional && $0.blank.choice == nil
        && $0.blank.kind != .signature
    }.map {
      MarginCore.LastLook.Blank(page: $0.place.page, area: $0.blank.area, name: $0.blank.name)
    }
    // On a page that was turned since, they are somewhere else.
    let told = toldPlaces.filter { told in
      pages.contains { $0.id == told.place.page && $0.look == told.look }
    }.map(\.place)
    sending = Task { [weak self, engines] in
      if isSilent { self?.showSlipIfItTakesLonger() }
      let places = await engines.pages.placesOfHeldWords(on: pages) + told
      let work = Task.detached(priority: .userInitiated) {
        try CheckedCopy.make(of: pages, blanks: blanks, places: places)
      }
      do {
        let copy = try await withTaskCancellationHandler {
          try await work.value
        } onCancel: {
          work.cancel()
        }
        guard !Task.isCancelled, let self else { return }
        self.finish(copy)
      } catch {
        guard !Task.isCancelled, !(error is CancellationError), let self else { return }
        self.sending = nil
        self.sheet = .lastLook(.failed(message: error.localizedDescription))
      }
    }
  }

  private var outgoingPages: [Page] {
    guard let sendingOnly else { return packet.pages }
    return packet.pages.filter { sendingOnly.contains($0.id) }
  }

  /// What the copy is called until someone gives it another name.
  var outgoingName: String {
    guard let sendingOnly else { return name }
    let numbers = sendingOnly.compactMap { packet.index(of: $0) }.map { $0 + 1 }.sorted()
    return Words.current.look.part(name, numbers)
  }

  private func finish(_ copy: CheckedCopy) {
    sending = nil
    let state = state(of: copy)
    if aim == .print, case .ready = state {
      // Meanwhile another sheet may have been opened, which stays.
      if case .lastLook = sheet { sheet = nil }
      onPrint(copy)
    } else {
      checked = copy
      sheet = .lastLook(state)
    }
  }

  /// A short document is at the printer before anyone has waited.
  private func showSlipIfItTakesLonger() {
    Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(350))
      guard let self, self.sending != nil, self.aim == .print, self.sheet == nil else { return }
      self.sheet = .lastLook(.working)
    }
  }

  public func closeSheet() {
    if case .lastLook = sheet {
      sending?.cancel()
      checked = nil
    }
    // Without a signature there is nothing to do with Sign, and it would only ask again.
    let isWithout = sheet == .signature(nil) && tool == .sign && person.signatures.isEmpty
    sheet = nil
    if isWithout { choose(nil) }
  }

  /// The copy on the slip, if it may go out.
  public var copyToSend: CheckedCopy? {
    guard case .lastLook(let state) = sheet else { return nil }
    switch state {
    case .ready, .attention(_, _, canSend: true): return checked
    case .working, .failed, .attention: return nil
    }
  }

  /// A copy has left. The original and the work on it stay as they are.
  public func wasSent() {
    // A few pages of it are not the document.
    if sendingOnly == nil { sentAt = .now }
    sheet = nil
    checked = nil
    keepSoon()
  }

  /// Prints the copy from the slip, although something about it needed a look.
  func printAnyway() {
    guard let copy = copyToSend else { return }
    sheet = nil
    checked = nil
    onPrint(copy)
  }

  /// Saves the copy from the slip under a name the person chose.
  public func save(to file: URL) {
    guard let copy = copyToSend else { return }
    do {
      try packet.save(copy.data, to: file)
      wasSent()
      say("Saved as “\(file.deletingPathExtension().lastPathComponent)”.")
    } catch { show(error) }
  }

  // MARK: The slip

  /// Says what was read in the file, and not what was asked for.
  func state(of copy: CheckedCopy) -> LookState {
    let words = Words.current.look
    let report = copy.report
    let ids = Set(copy.pages.map(\.id))
    let waiting = waitingCount(on: ids)
    let unsigned = unsigned(on: ids)
    let all = packet.pages.count + heldPageCount
    let unseen = Set(report.unseenText.map(\.page)).sorted()
    let also = Set(report.alsoWritten.map(\.page)).sorted()
    let blanks = max(report.blanksLeft.count, waiting - unsigned)
    var rows = [
      LookRow("Pages", all == report.pages ? "\(all)" : "\(report.pages) of \(all)"),
      LookRow(
        "Signed", Self.pages(report.signedPages) ?? "No", needsLook: unsigned > 0),
      LookRow("Blanks left", blanks == 0 ? "None" : "\(blanks)", needsLook: blanks > 0),
      LookRow("Hidden text", Self.pages(unseen) ?? "None", needsLook: !unseen.isEmpty),
      LookRow("Held back", Self.held(report.blackAreas, heldPageCount)),
    ]
    if let also = Self.pages(also) {
      rows.append(LookRow(words.alsoWritten, also, needsLook: true))
    }
    rows.append(
      LookRow("Size", Self.size(report.bytes), needsLook: report.bytes > Self.fitsInAnEmail))

    // What is blacked out comes first. Nothing else can't be put right later.
    if !also.isEmpty {
      let texts = Set(report.alsoWritten.map { $0.text.withoutLoosePunctuation })
      let text = texts.count == 1 ? texts.first : nil
      let message = words.alsoWrittenMessage(text, also)
      return .attention(rows, message: message, canSend: true)
    }
    // Blanks can be filled in with a pen, and what nobody sees isn't on paper.
    guard aim != .print, waiting > 0 || !unseen.isEmpty else { return .ready(rows) }
    let message =
      waiting > 0
      ? Words.current.margin.leftToFill(waiting) + ". You can still send it."
      : "There are words on it that nobody can see. They are in your PDF too."
    return .attention(rows, message: message, canSend: true)
  }

  /// Lines that are still to be signed.
  private func unsigned(on pages: Set<Page.ID>) -> Int {
    allBlanks.count {
      pages.contains($0.place.page) && $0.blank.kind == .signature && !$0.blank.isOptional
        && isEmpty($0.blank, at: $0.place)
    }
  }

  static let fitsInAnEmail = 20_000_000

  static func pages(_ numbers: [Int]) -> String? {
    guard let last = numbers.last else { return nil }
    guard numbers.count > 1 else { return "Page \(last)" }
    guard numbers.count < 5 else { return "\(numbers.count) pages" }
    return "Pages " + numbers.dropLast().map(String.init).joined(separator: ", ") + " and \(last)"
  }

  static func held(_ details: Int, _ pages: Int) -> String {
    let parts = [
      details > 0 ? "\(details) detail\(details == 1 ? "" : "s")" : nil,
      pages > 0 ? "\(pages) page\(pages == 1 ? "" : "s")" : nil,
    ].compactMap { $0 }
    return parts.isEmpty ? "Nothing" : parts.joined(separator: ", ")
  }

  static func size(_ bytes: Int) -> String {
    let text =
      bytes < 999_500
      ? "\(max((bytes + 500) / 1000, 1)) KB"
      : (Double(bytes) / 1_000_000).formatted(
        .number.precision(.fractionLength(bytes < 10_000_000 ? 1 : 0))
          .locale(Locale(identifier: "en_CA"))) + " MB"
    return text + (bytes <= fitsInAnEmail ? ", fits in an email" : ", large for an email")
  }
}
