import Foundation
import MarginCore
import MarginUI
import PrivateStore

/// What there is for a file that was opened.
struct FoundWork: Sendable {
  /// Work on this very file. It is shown at once.
  var work: RestoredWork?
  /// Other work that may belong to it. Only the person can say whether it does.
  var question: WorkQuestion?
  /// Work on this very file, the last one first. Somebody is asked whether to go on with it before anything is shown.
  var offer: [OfferedWork] = []
}

/// Work on the file that was opened, which somebody can go on with or leave alone.
struct OfferedWork: Equatable, Sendable {
  let work: EarlierWork
  let tally: WorkTally
}

/// Work that was kept, as far as one can tell without opening it.
public struct EarlierWork: Equatable, Identifiable, Sendable {
  let document: Document
  /// Nil if it can't be read.
  let glance: WorkGlance?

  public var id: DocumentID { document.id }
  /// False if the document was only looked at. Nobody is asked about that. What can't be read counts as work, or it
  /// would be gone without a word.
  var hasWork: Bool { glance?.hasWork ?? true }
  /// When something was last done to it, and not when it was last looked at.
  var changedAt: Date { glance?.changedAt ?? document.savedAt }
}

extension [EarlierWork] {
  /// When each was last worked on, with the seconds if that is what tells them apart.
  func moments(now: Date = .now) -> [String] {
    func all(_ isExact: Bool) -> [String] { map { Words.current.again.moment($0.changedAt, now, isExact) } }
    let short = all(false)
    return Set(short).count == short.count ? short : all(true)
  }
}

/// Asked before any earlier work is shown.
public enum WorkQuestion: Equatable, Sendable {
  /// PDFs that hold the same: this one, a copy, or the same blank form for someone else.
  case sameContents([EarlierWork])
  /// This very file was worked on more than once.
  case several([EarlierWork])
  /// An older version of this PDF.
  case changed(EarlierWork)
  /// A PDF that lay here under the same name. It may have been an older version of this one, or another document.
  case inItsPlace(EarlierWork)

  var works: [EarlierWork] {
    switch self {
    case .sameContents(let works), .several(let works): works
    case .changed(let work), .inItsPlace(let work): [work]
    }
  }

  /// What is left to ask without one of them.
  func without(_ gone: DocumentID?) -> WorkQuestion? {
    let left = works.filter { $0.id != gone }
    guard !left.isEmpty else { return nil }
    return switch self {
    case .sameContents: .sameContents(left)
    case .several: .several(left)
    case .changed, .inItsPlace: self
    }
  }
}

/// Work that was kept, back on its pages.
struct RestoredWork: Sendable {
  let work: any OpenWork
  let packet: Packet
  /// What *Revert to Original* goes back to, if not the pages of the file itself.
  var beginning: Packet?
  let state: WorkState
  /// It was copied from other work, and nothing of it is kept yet.
  var isCopy = false
  /// What didn't come along or may be in the wrong place, if the PDF is another version.
  var fitted: Fitted?
  /// The added files that can't be read any more, and whose pages are missing.
  var lost: [String] = []
  /// Nothing proves that this is the last state of it: see `Document.mayBeOlder`.
  var mayBeOlder: Bool { state.mayBeOlder }

  struct Fitted: Equatable, Sendable {
    var left = 0
    var doubtfulHeld: [Int] = []
    var doubtfulBlack: [Page.ID] = []
    /// Pages that were held back or had something blacked out, and aren't there any more.
    var lostHeld = 0
    var lostBlack = 0
  }
}

/// The work someone asked for by name.
struct WantedWork: Sendable {
  let document: Document
  /// They showed the file it belongs to as well, so there is nothing to ask.
  var isShown = false
}

// MARK: - Looking

extension WorkKeeping {
  /// What there is for a file. Whatever needs a decision is asked about, and nothing of it is shown before that.
  ///
  /// - Parameter asks: Whether work on this very file needs one too. Otherwise the last of it is gone on with.
  func look(for file: ReadFile, wanted: WantedWork? = nil, asks: Bool = false) async throws -> FoundWork {
    let match = try await find(file.opened)
    if let wanted {
      let isThisFile = match.same.contains { $0.id == wanted.document.id }
      let holdsTheSame = match.sameContents.contains { $0.id == wanted.document.id }
      if isThisFile || holdsTheSame && wanted.isShown {
        return try await opened(wanted.document, on: file)
      }
    }
    let same = asks || match.same.count > 1 ? try await worksToOffer(match.same) : []
    if wanted == nil, asks || same.count > 1, let offer = try await offer(same, on: file), let last = offer.first {
      return asks ? FoundWork(offer: offer) : try await opened(last.work.document, on: file)
    }
    // One that was only looked at is gone on with as well.
    let own = same.count > 1 ? nil : same.first?.document ?? match.same.first
    var found = if let own { try await opened(own, on: file) } else { FoundWork() }
    if let wanted, let work = try await works([wanted.document]).first, work.hasWork {
      found.question = try await question(about: work, for: file)
    } else if own == nil {
      found.question = try await question(for: file, match, same: same)
    }
    return found
  }

  /// What can be gone on with, the last one first. Nil if there is nothing, and also if something else has to be said or
  /// asked about any of it: then that comes instead, and never after this.
  private func offer(_ works: [EarlierWork], on file: ReadFile) async throws -> [OfferedWork]? {
    var offer: [OfferedWork] = []
    for work in works.sorted(by: { $0.changedAt > $1.changedAt }) {
      let state: WorkState
      do { state = try await self.state(of: work.id) } catch StoreProblem.storeReplaced {
        throw StoreProblem.storeReplaced
      } catch { return nil }
      guard try await unanswered(in: state, of: work.document, on: file) == nil else { return nil }
      offer.append(OfferedWork(work: work, tally: WorkTally(state.work)))
    }
    return offer.isEmpty ? nil : offer
  }

  /// Other work on this very file than the one that is open, the last one first. What can't be read can't be gone back to.
  func earlier(on file: ReadFile, besides open: DocumentID?) async throws -> [EarlierWork] {
    try await worksToOffer(try await find(file.opened).same)
      .filter { $0.id != open && $0.glance != nil }.sorted { $0.changedAt > $1.changedAt }
  }

  /// What to ask about a file that has work of its own already, which was begun before anyone could look.
  func question(for file: ReadFile) async throws -> WorkQuestion? {
    let match = try await find(file.opened)
    return try await question(for: file, match, same: try await worksToOffer(match.same))
  }

  private func question(
    for file: ReadFile, _ match: Match, same: [EarlierWork]
  ) async throws -> WorkQuestion? {
    guard same.isEmpty else { return .several(same) }
    let alike = try await worksToOffer(match.sameContents)
    guard alike.isEmpty else { return .sameContents(alike) }
    guard let changed = try await worksToOffer(match.changed).first else { return nil }
    return try await question(about: changed, for: file)
  }

  private func question(about work: EarlierWork, for file: ReadFile) async throws -> WorkQuestion {
    if work.document.holdsTheSame(as: file.opened) { return .sameContents([work]) }
    return try await isVersion(of: work, file) ? .changed(work) : .inItsPlace(work)
  }

  /// Whether a PDF with other contents is another version of the one that was worked on. They have pages in common then.
  /// Work from before that was noted only knows which file it was, and most apps make a new one when they save.
  fileprivate func isVersion(of work: EarlierWork, _ file: ReadFile) async throws -> Bool {
    let known = Set((work.glance?.pages ?? []).compactMap { $0 })
    guard !known.isEmpty else { return work.document.isSameFile(as: file.opened) }
    return try await aside { try file.hasPage(in: known) }
  }

  /// Goes on with the work on this very file, and asks again about what was never answered.
  private func opened(_ own: Document, on file: ReadFile) async throws -> FoundWork {
    let restored = try await restore(own.id, on: file)
    return FoundWork(work: restored, question: try await unanswered(in: restored.state, of: own, on: file))
  }

  /// What was asked while somebody did this work, and never answered.
  private func unanswered(
    in state: WorkState, of own: Document, on file: ReadFile
  ) async throws -> WorkQuestion? {
    let unanswered = Set(state.unanswered)
    guard !unanswered.isEmpty else { return nil }
    let all = try await documents()
    // The answer may have been given, and the work brought, in the moment before the app ended.
    var newer: [Document] = []
    for other in all where other.id != own.id {
      if await other.liesWhere(own, ifSilent: true) { newer.append(other) }
    }
    // Also if it was work on another file. It lies beside this one then, and can be chosen there.
    let brought = try await self.works(newer).filter(\.hasWork)
    let works = try await worksToOffer(all.filter { unanswered.contains($0.id) }, besides: newer)
      .filter { old in !brought.contains { $0.wasBegunWithAll(of: old) } }
    let alike = works.filter { $0.document.holdsTheSame(as: file.opened) }
    if !alike.isEmpty { return .sameContents(alike) }
    guard let changed = works.first else { return nil }
    return try await question(about: changed, for: file)
  }

  private func works(_ documents: [Document]) async throws -> [EarlierWork] {
    var works: [EarlierWork] = []
    for document in documents {
      do { works.append(EarlierWork(document: document, glance: try await glance(at: document.id))) } catch {
        switch error as? StoreProblem {
        case .storeReplaced: throw error
        case .noSuchDocument: continue
        default: works.append(EarlierWork(document: document, glance: nil))
        }
      }
    }
    return works
  }

  /// Those where something was done, without the ones that a newer one has everything from.
  private func worksToOffer(_ documents: [Document], besides others: [Document] = []) async throws -> [EarlierWork] {
    let works = try await works(documents).filter(\.hasWork)
    let newer = works + (others.isEmpty ? [] : try await self.works(others).filter(\.hasWork))
    var left: [EarlierWork] = []
    for old in works {
      if await !newer.haveEverything(of: old, ifSilent: true) { left.append(old) }
    }
    return left
  }

  /// What goes when a document is forgotten: its work, any other work on the very same file, and whatever those were
  /// brought from. Otherwise what was forgotten would be there again the next time the file is opened.
  func family(of document: DocumentID) async throws -> [Document] {
    let all = try await documents()
    guard let first = all.first(where: { $0.id == document }) else { return [] }
    var family = [first] + all.filter { $0.id != document && $0.isSameFile(as: first) }
    var next = 0
    while next < family.count {
      let work = try await works([family[next]]).first
      next += 1
      let older = all.filter { older in
        older.id == work?.glance?.continues && !family.contains { $0.id == older.id }
      }
      for older in try await works(older) {
        // Nothing is deleted on a guess. If nobody can say whether its file was moved, and belongs to somebody of its own
        // by now, the work stays. It is in the list of recent documents then, and can be forgotten there.
        if let work, await [work].haveEverything(of: older, ifSilent: false) { family.append(older.document) }
      }
    }
    return family
  }
}

extension Document {
  /// Whether their files lay in the same place, see `isInSamePlace`. For that the disk of the other one may be asked,
  /// which can be any that was ever worked on.
  ///
  /// - Parameter guess: The answer if that disk says nothing. For what is only shown or offered the file counts as still
  ///   there, as when anybody last saw it.
  fileprivate func liesWhere(_ other: Document, ifSilent guess: Bool) async -> Bool {
    if wasSameFile(as: other) { return true }
    guard wasInSamePlace(as: other) else { return false }
    let answer = try? await DiskThreads.run {
      SilentDisk.answer(about: other.id.description) {
        SilentDisk.isAsked(other.lastPlace)
        return self.isInSamePlace(as: other)
      }
    }
    return (answer ?? nil) ?? guess
  }
}

extension [EarlierWork] {
  /// Whether any of them was begun with everything that is in another one, and lies in the same place.
  ///
  /// - Parameter guess: What to say if nobody can tell where the older one lies, because its disk says nothing.
  func haveEverything(of older: EarlierWork, ifSilent guess: Bool) async -> Bool {
    for work in self where work.wasBegunWithAll(of: older) {
      if await work.document.liesWhere(older.document, ifSilent: guess) { return true }
    }
    return false
  }
}

extension EarlierWork {
  /// Whether it was begun with everything that is in another one, wherever they lie.
  fileprivate func wasBegunWithAll(of older: EarlierWork) -> Bool {
    guard let glance, glance.continues == older.id else { return false }
    // Someone may have gone on in the old window.
    if let then = glance.continuedAt, let last = older.glance?.changedAt, last > then { return false }
    return true
  }
}

// MARK: - Opening

extension WorkKeeping {
  /// Goes on with work that was kept, and puts it back or leaves it as it is.
  func restore(_ document: DocumentID, on file: ReadFile) async throws -> RestoredWork {
    // Before it is opened, because that saves it again.
    let known = try await documents().first { $0.id == document }
    let work: any OpenWork
    do { work = try await resume(document, in: file.opened) } catch StoreProblem.openElsewhere {
      throw WorkIsOpen(document: document, file: file)
    }
    do {
      guard var state = work.restored else { throw Problem.savedWorkDamaged }
      // The first version didn't say when it was changed, and opening it makes it look like today.
      if state.glance.changedAt == nil { state.glance.changedAt = known?.savedAt }
      let added = try await added(to: state, from: work)
      guard added.lost.isEmpty else {
        // It stays as it is, with everything that can't be shown without them.
        try? await work.close()
        return try await bring(document, to: file)
      }
      var fitted: RestoredWork.Fitted?
      // The first version wrote down work for a new version of a PDF before it was fitted to that.
      if state.needsFitting(to: file, holdsTheSame: true, added) { fitted = try await state.fit(to: file) }
      state.mayBeOlder = state.mayBeOlder || known?.mayBeOlder == true
      var restored = try await Self.restored(state, added, from: work, on: file)
      restored.fitted = fitted
      return restored
    } catch {
      // It was only opened. What was kept is as it was.
      try? await work.close()
      throw error
    }
  }

  /// Begins with a copy of other work: for another file with the same contents, another version of the PDF, or without
  /// the files that were lost. The other work stays as it is.
  ///
  /// Nothing of it is kept until the window shows it and says what there is to say about it. If the app is stopped before
  /// that, the question is asked again.
  func bring(_ document: DocumentID, to file: ReadFile) async throws -> RestoredWork {
    let older = try await works(try await documents().filter { $0.id == document }).first
    let work = try await begin(file.opened, copying: document)
    do {
      guard var state = work.restored, let older else { throw Problem.savedWorkDamaged }
      let added = try await added(to: state, from: work)
      if !added.lost.isEmpty {
        state.work = try state.work.without(Set(added.lost.map(\.digest))).work
      }
      var fitted: RestoredWork.Fitted?
      let holdsTheSame = older.document.holdsTheSame(as: file.opened)
      let isSameDocument = if holdsTheSame { true } else { try await isVersion(of: older, file) }
      if state.needsFitting(to: file, holdsTheSame: holdsTheSame, added) { fitted = try await state.fit(to: file) }
      // Nobody has sent this one.
      state.glance.sentAt = nil
      // And bringing it was the last thing that was done to it. Otherwise what was done in between would be taken for the
      // last work on this file, and nobody would hear of what is black in this one.
      state.glance.changedAt = .now
      state.glance.continues = isSameDocument && fitted?.left ?? 0 == 0 ? document : nil
      state.glance.continuedAt = state.glance.continues == nil ? nil : older.glance?.changedAt
      state.mayBeOlder = state.mayBeOlder || older.document.mayBeOlder
      var restored = try await Self.restored(state, added, from: work, on: file)
      (restored.isCopy, restored.fitted) = (true, fitted)
      restored.lost = added.lost.map(\.name)
      return restored
    } catch {
      try? await forget([work.document])
      throw error
    }
  }

  /// Reads the files that were put among the pages, and says which of them are lost.
  private func added(to state: WorkState, from work: any OpenWork) async throws -> AddedFiles {
    var added = AddedFiles()
    // The document itself is read from its own file.
    for item in state.added where state.needs(item) && item.id != state.glance.file {
      do { added.files.append((item, try await work.attachment(item.id))) } catch let problem as StoreProblem
        where problem.isGone
      {
        // The picture of a photo that was opened can be made again from its file.
        if item.digest == state.document { added.hasOwnPicture = false } else { added.lost.append(item) }
      }
    }
    return added
  }

  private static func restored(
    _ state: WorkState, _ added: AddedFiles, from work: any OpenWork, on file: ReadFile
  ) async throws -> RestoredWork {
    // Another version of a photo has a picture of its own.
    let files = added.files.filter { state.needs($0.item) }
    let (packet, beginning) = try await DiskThreads.read { [state] in
      try file.packets(
        with: state.work, beginning: state.beginning, added: files.map { ($0.item.name, $0.contents) },
        originals: state.originals)
    }
    var state = state
    state.added = state.added.filter { $0.id == state.glance.file } + files.map(\.item)
    if beginning == nil { state.beginning = nil }
    // Nothing can be undone yet, so nothing can need the others any more.
    try? await work.keepOnly(Set(state.added.map(\.id)))
    return RestoredWork(work: work, packet: packet, beginning: beginning, state: state)
  }
}

private struct AddedFiles: Sendable {
  var files: [(item: WorkState.Added, contents: Data)] = []
  var lost: [WorkState.Added] = []
  var hasOwnPicture = true
}

extension WorkState {
  /// Whether any page comes from it.
  fileprivate func needs(_ item: Added) -> Bool {
    [work, beginning].compactMap { $0 }.contains { work in
      work.pictures.contains(item.digest) || work.sources.contains { $0.digest == item.digest }
    }
  }

  /// Another version of macOS may make another picture of the same photo. The one that was kept is as good.
  fileprivate func needsFitting(to file: ReadFile, holdsTheSame: Bool, _ added: AddedFiles) -> Bool {
    document != file.digest && !(file.isPhoto && holdsTheSame && added.hasOwnPicture)
  }

  /// Makes it the state of another version of the PDF, and returns what has to be said about that.
  fileprivate mutating func fit(to file: ReadFile) async throws -> RestoredWork.Fitted {
    let (work, known, old) = (work, glance.pages, document)
    let (fitted, pages) = try await aside {
      let pages = try file.likenesses()
      return (try work.fitted(to: file.packet, insteadOf: old, known: (known, pages)), pages)
    }
    (document, self.work, glance.pages, glance.sentAt) = (file.digest, fitted.work, pages, nil)
    // It was joined to another version of the file. This one is the original now.
    beginning = nil
    return RestoredWork.Fitted(
      left: fitted.left, doubtfulHeld: fitted.doubtfulHeld, doubtfulBlack: fitted.doubtfulBlack,
      lostHeld: fitted.lostHeld,
      lostBlack: fitted.lostBlack)
  }
}

/// Does something slow away from the main thread, and stops when nobody waits for it any more.
func aside<Result: Sendable>(
  at priority: TaskPriority = .userInitiated, _ work: @escaping @Sendable () throws -> Result
) async throws -> Result {
  let task = Task.detached(priority: priority, operation: work)
  return try await withTaskCancellationHandler {
    try await task.value
  } onCancel: {
    task.cancel()
  }
}

extension Words.Made {
  init(_ tally: WorkTally) {
    self.init(
      answers: tally.answers, signatures: tally.signatures, blackouts: tally.blackouts, others: tally.others,
      heldPages: tally.heldPages)
  }
}
