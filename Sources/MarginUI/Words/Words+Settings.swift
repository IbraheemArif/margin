import Foundation

extension Words {
  static let englishDetails = Details(
    title: "Your details",
    explanation:
      "When a form asks for one of these, the app offers it. Fill in only what you like. It all stays on this Mac.",
    forNowExplanation:
      "When a form asks for one of these, the app offers it. Right now they are kept only until you quit.",
    name: "Your name",
    givenName: "First name",
    familyName: "Last name",
    phone: "Phone",
    email: "Email",
    address: "Address",
    city: "City",
    postcode: "Postcode",
    birthDate: "Date of birth")

  static let englishSettings = Settings(
    settings: "Settings",
    details: "Your details",
    signatures: "Signatures",
    signaturesExplanation: "Click a line on a page and one of these sits on it.",
    kept: "Saved on this Mac",
    keptExplanation:
      "What you do is saved by itself, encrypted, on this Mac only. Your PDFs stay as they were.",
    keptForNowExplanation:
      "Your saved work can’t be opened. What you do is kept only until you quit, and nothing is written down.",
    nothingKeptDetail: "Nothing yet. A PDF is listed here once you’ve worked on it.",
    openHint: "Opens it with your work", search: "Find a document", noneFound: "No document is called that.",
    forget: "Forget",
    forgetNamed: { "Forget “\($0)”" },
    forgetEverything: "Forget everything…",
    everythingSummary: { documents, signatures, details in
      let parts = keptParts(documents: documents, signatures: signatures, details: details)
      return parts.isEmpty ? "Nothing is saved." : parts.joined(separator: ", ")
    },
    forgetQuestion: { "Forget “\($0)”?" },
    forgetDocumentGoes: [
      "What you filled in, drew and signed on it",
      "What you blacked out, and which pages you left out",
      "Its place in your recent documents",
    ],
    forgetOtherWork: { $0 == 1 ? "Your other work on this PDF" : "\($0) other pieces of work on this PDF" },
    forgetDocumentStays: { isOpen in
      "The PDF itself stays where it is\(isOpen ? ", and is closed here" : ""). This can’t be undone."
    },
    setAside: "Work that can’t be opened",
    setAsideDetail: "It was damaged or exchanged, or its key is gone.",
    forgetSetAside: "Forget work that can’t be opened",
    forgetSetAsideQuestion: "Forget work that can’t be opened?",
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
    goes: "This goes:")

  private static func keptParts(documents: Int, signatures: Int, details: Int) -> [String] {
    [
      documents > 0 ? "\(documents) \(documents == 1 ? "document" : "documents")" : nil,
      signatures > 0 ? "\(signatures) \(signatures == 1 ? "signature" : "signatures")" : nil,
      details > 0 ? "your details" : nil,
    ].compactMap { $0 }
  }
}
