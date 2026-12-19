import Foundation
import MarginCore
import MarginUI

// Making the copy, reading it back, and letting it go.

extension DocumentModel {
  /// Makes a copy and shows what is in it.
  public func send(aim: MarginUI.LastLook.Aim? = nil) {
    if let aim { self.aim = aim }
    endTyping()
    sending?.cancel()
    checked = nil
    sheet = .lastLook(.working)
    let pages = packet.pages
    // Whether a line is signed and a question answered is asked in other ways.
    let blanks = allBlanks.filter {
      !$0.blank.isOptional && $0.blank.choice == nil && $0.blank.kind != .signature
    }.map { LastLook.Blank(page: $0.place.page, area: $0.blank.area, name: $0.blank.name) }
    let waiting = waitingCount
    sending = Task { [weak self] in
      let work = Task.detached(priority: .userInitiated) {
        try CheckedCopy.make(of: pages, blanks: blanks)
      }
      do {
        let copy = try await withTaskCancellationHandler {
          try await work.value
        } onCancel: {
          work.cancel()
        }
        guard !Task.isCancelled, let self else { return }
        self.checked = copy
        self.sheet = .lastLook(self.state(of: copy, waiting: waiting))
      } catch {
        guard !Task.isCancelled, !(error is CancellationError), let self else { return }
        self.sheet = .lastLook(.failed(message: error.localizedDescription))
      }
    }
  }

  public func closeSheet() {
    if case .lastLook = sheet {
      sending?.cancel()
      checked = nil
    }
    sheet = nil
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
    sentAt = .now
    sheet = nil
    checked = nil
    keepSoon()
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
  func state(of copy: CheckedCopy, waiting: Int) -> LookState {
    let report = copy.report
    let all = report.pages + heldPageCount
    let unseen = Set(report.unseenText.map(\.page)).sorted()
    let blanks = max(report.blanksLeft.count, waiting - unsigned)
    let rows = [
      LookRow("Pages", all == report.pages ? "\(all)" : "\(report.pages) of \(all)"),
      LookRow(
        "Signed", Self.pages(report.signedPages) ?? "No", needsLook: unsigned > 0),
      LookRow("Blanks left", blanks == 0 ? "None" : "\(blanks)", needsLook: blanks > 0),
      LookRow("Hidden text", Self.pages(unseen) ?? "None", needsLook: !unseen.isEmpty),
      LookRow("Held back", Self.held(report.blackAreas, heldPageCount)),
      LookRow("Size", Self.size(report.bytes), needsLook: report.bytes > Self.fitsInAnEmail),
    ]
    guard waiting > 0 || !unseen.isEmpty else { return .ready(rows) }
    let message =
      waiting > 0
      ? Words.current.margin.leftToFill(waiting) + ". You can still send it."
      : "There are words on it that nobody can see. They are in your PDF too."
    return .attention(rows, message: message, canSend: true)
  }

  /// Lines that are still to be signed.
  private var unsigned: Int {
    allBlanks.count {
      $0.blank.kind == .signature && !$0.blank.isOptional && isEmpty($0.blank, at: $0.place)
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
