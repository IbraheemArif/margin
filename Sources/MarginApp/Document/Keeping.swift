import Foundation
import MarginCore
import MarginUI
import PrivateStore

// Keeping the work, and bringing back what was kept.

extension DocumentModel {
  /// Something was done. It is kept within about a second.
  func keepSoon() {
    changedAt = .now
    mayBeOlder = false
    saver.changed()
  }

  /// Whether something would be lost with the work, also if it is still being worked out.
  public var hasWork: Bool {
    hadWork || largeStep != nil || packet.canUndo || packet.heldPageCount > 0 || sentAt != nil
      || blankChanges != WorkState.Blanks()
      || known.signs.isMarked
  }

  package var contentToKeep: Saver.Content {
    let work = packet.savedWork
    let begun = beginning?.savedWork
    var seen: Set<ContentDigest> = [origin]
    let needed = Set((work.sources + (begun?.sources ?? [])).map(\.digest))
    var added = packet.sources.filter { needed.contains($0.digest) && seen.insert($0.digest).inserted }
      .map { (digest: $0.digest, name: $0.url.lastPathComponent, contents: $0.contents) }
    // The picture of a photo that was opened is kept as well. Another version of macOS may make
    // another one of the same file.
    let names = Dictionary(
      packet.originals.compactMap { file in file.picture.map { ($0, file.url.lastPathComponent) } },
      uniquingKeysWith: { first, _ in first })
    var pictures = packet.pictures
    for picture in beginning?.pictures ?? [] where !pictures.contains(where: { $0.digest == picture.digest }) {
      pictures.append(picture)
    }
    added += pictures.map { (digest: $0.digest, name: names[$0.digest] ?? "", contents: $0.data) }
    if let own = file.contents { added.append((own.digest, file.url.lastPathComponent, own.data)) }

    let first = packet.pages.first?.size ?? CGSize(width: 612, height: 792)
    var glance = WorkGlance()
    glance.hasWork = hasWork
    glance.waiting = waitingCount
    glance.heldDetails = heldDetailCount
    glance.heldPages = heldPageCount
    glance.sentAt = sentAt
    // Nobody should see a page of a locked PDF without its password.
    glance.cover = file.isLocked ? nil : cover?()
    glance.aspect = first.height / first.width
    (glance.continues, glance.continuedAt) = (continued, continuedAt)
    glance.changedAt = changedAt
    glance.pages = likenesses
    keptPlace = readingPlace.map { $0() } ?? keptPlace
    var state = WorkState(
      document: origin, work: work,
      originals: packet.originals.filter { $0.url.path != file.url.path },
      blanks: blankChanges, unanswered: unanswered, glance: glance, place: keptPlace)
    state.mayBeOlder = mayBeOlder
    state.formLook = formLook
    state.beginning = begun
    return Saver.Content(state: state, added: added, own: file.contents?.digest)
  }

  /// Where the person is reading is kept with whatever else has changed, and before the document goes. It
  /// alone is no reason to keep one that nothing is kept of.
  func rememberPlace() {
    guard saver.document != nil, let readingPlace, case let now = readingPlace(), now != keptPlace
    else { return }
    keptPlace = now
    saver.changed()
  }

  /// The small picture of the first page is ready, and is kept with the rest.
  func coverChanged() { if saver.isInUse { saver.touch() } }

  /// Reads what each page says, so that they are known again when the PDF has changed. It can take a few seconds for
  /// hundreds of pages, and nobody waits for it.
  func readLikenesses() {
    guard likenesses.isEmpty else { return }
    recognising = Task { [file, weak self] in
      guard let found = try? await aside(at: .utility, { try file.likenesses() }), let self else { return }
      likenesses = found
      if saver.isInUse { saver.touch() }
    }
  }

  func savingFailed(_ error: (any Error)?) {
    // It worked after all.
    guard let error else { return unsay("saving") }
    show(
      Notice.notKept(error) { [weak self] in
        guard let self else { return }
        if !engines.keeper.helpWithKey(after: error) { saver.keepAgain() }
      })
  }

  // MARK: Earlier work

  /// Shows what was found for this document, and asks about the rest.
  func use(_ found: FoundWork) {
    if let restored = found.work { take(restored) }
    ask(found.question)
  }

  /// Until someone answers, it is kept with the work that there is something to ask, and asked again the next time.
  func ask(_ question: WorkQuestion?) {
    self.question = question
    unanswered += (question?.works.map(\.id) ?? []).filter { !unanswered.contains($0) }
  }

  /// Puts earlier work in the place of what is here, which has been kept by then, and says at once what there is to say
  /// about it. If it is a copy, nothing of it is kept before that.
  private func take(_ restored: RestoredWork, isApart: Bool = false) {
    let state = restored.state
    endTyping()
    let isCopying = putAwayCopy()
    let chosen = sendingOnly.map { ids in ids.compactMap { page($0)?.source }.map { ($0.file.digest, $0.index) } }
    let wanted = sendingOnly?.count
    (selectedMarks, selectedPages, question) = ([], [], nil)
    (wordSelection, sendingOnly) = (nil, nil)
    blanks.removeAll()
    (readLooks, pageTitles) = ([:], [:])
    (clearForms, unreadForms, heldBefore) = ([], [], [:])
    origin = state.document
    blankChanges = state.blanks
    formLook = state.formLook
    sentAt = state.glance.sentAt
    hadWork = state.glance.hasWork
    (continued, continuedAt) = (state.glance.continues, state.glance.continuedAt)
    mayBeOlder = state.mayBeOlder
    keptPlace = state.place
    changedAt = state.glance.changedAt
    unanswered = state.unanswered
    if likenesses.isEmpty { likenesses = state.glance.pages }
    typingPace.rest()
    let changes = replacePages(with: restored.packet)
    (beginning, reverts) = (restored.beginning, [:])
    currentPage = packet.pages.first?.id
    saver.take(restored)
    showChange(changes, moves: false)
    // Their order isn't known any more.
    heldInOrder = []
    if let notice = Notice.brought(restored, to: packet, isApart: isApart) { show(notice) }
    // Whoever was looking at a copy gets one of what is here now.
    guard isCopying else { return }
    // The same pages as before, and never more than were chosen. If they can't all be found, nobody gets a copy that
    // they didn't ask for.
    if let chosen {
      let ids = chosen.compactMap { digest, index in
        packet.pages.first { $0.source.map { $0.file.digest == digest && $0.index == index } ?? false }?.id
      }
      guard ids.count == wanted, !ids.isEmpty else { return }
      sendingOnly = ids
    }
    send()
  }

  /// A copy of what was here must not go out once something else is. Returns whether there was one, or one was being
  /// made.
  private func putAwayCopy() -> Bool {
    var isLooking = sending != nil
    if case .lastLook = sheet { isLooking = true }
    sending?.cancel()
    (sending, checked, lookProblem, lookProgress) = (nil, nil, nil, nil)
    outbox.empty()
    // A signature is about the person and not about the document, and there may be ink on the pad. Its line is gone.
    if case .signature = sheet { sheet = .signature(nil) } else { sheet = nil }
    return isLooking
  }

  func couldNotRestore(_ error: any Error) {
    show(Notice.notRestored(error) { [weak self] in Task { await self?.lookAgain() } })
  }

  /// The person answered the question about earlier work, or put it aside. Then it is asked again the next time, also if
  /// something was done here in between.
  func endQuestion(_ answer: MarginMessage.Answer?) {
    guard let asked = question else { return }
    question = nil
    guard let answer else { return }
    let work = asked.work(for: answer)
    // Until that work is here there is still something to ask: the app may end before.
    unanswered.removeAll { id in id != work?.id && asked.works.contains { $0.id == id } }
    if let work {
      carryOn(with: work.id, asked)
    } else {
      // The earlier work is left alone, and this is kept beside it.
      saver.touch()
    }
  }

  /// - Parameter asked: Nil if nobody was asked, and somebody wants it by themselves.
  private func carryOn(with document: DocumentID, _ asked: WorkQuestion?) {
    // What was done here before is kept beside it, and there is nothing left to ask about that.
    if saver.document != nil { saver.changed() }
    let work = engines.keeper.work
    Task {
      do {
        // Only work on this very file is gone on with. Any other file gets a copy of it, so that what was done on the first
        // one stays as it is.
        let restored =
          switch asked {
          case nil, .several: try await work.restore(document, on: file)
          case .sameContents, .changed, .inItsPlace: try await work.bring(document, to: file)
          }
        try await exchange(for: restored)
      } catch {
        if let open = error as? WorkIsOpen {
          if let asked { ask(asked) }
          if !onOpenElsewhere(open.document) { couldNotRestore(StoreProblem.openElsewhere) }
        } else {
          let mayPass = Notice.mayPass(error)
          if !mayPass { unanswered.removeAll { $0 == document } }
          if let asked { ask(mayPass ? asked : asked.without(document)) }
          couldNotRestore(error)
        }
        if saver.document != nil { saver.changed() }
      }
    }
  }

  /// Finds out what other work there is on this very file.
  func lookForEarlier() {
    Task {
      let works = try? await engines.keeper.work.earlier(on: file, besides: saver.document)
      // It may have been saved for the first time, or exchanged, while that was read.
      if let works { earlier = works.filter { $0.id != saver.document } }
    }
  }

  /// Goes back to other work on this file. What is here now is kept beside it, if anything was done.
  func goBack(to work: EarlierWork) { carryOn(with: work.id, nil) }

  /// Puts away the work that is open here, and goes on with another. What was done here before is kept apart.
  private func exchange(for restored: RestoredWork) async throws {
    let keeper = engines.keeper
    heldNames.merge(await engines.names(in: restored.packet)) { old, _ in old }
    // The window goes on while this waits, and what is done in it meanwhile belongs to the work that is put away.
    do { try await finishAndSettle() } catch {
      if restored.isCopy { try? await keeper.work.forget([restored.work.document]) }
      await restored.work.abandon()
      throw error
    }
    // From here until the other work is in its place nothing can be done that would be lost.
    let own = saver.release()
    let isApart = own != nil && hasWork
    take(restored, isApart: isApart)
    defer { lookForEarlier() }
    guard let own else { return }
    do { try await own.close() } catch { await own.abandon() }
    if !isApart { try? await keeper.work.forget([own.document]) }
    // The store may have opened just now, and nobody but the keeper has that work any more.
    await keeper.moveWhatIsClosed()
  }
}

extension DocumentModel {
  /// Returns when everything up to now is safe, with the picture for the list of recent documents.
  func settle() async throws {
    hurry()
    endRemark()
    takeLabels()
    rememberPlace()
    await finishCover?()
    // For one or two pages this is over long before. For hundreds nobody should wait.
    if let recognising { await finished(within: .milliseconds(500)) { await recognising.value } }
    try await finishAndSettle()
  }

  /// Other work was forgotten. It can't be offered any more.
  func forgot(_ documents: Set<DocumentID>) {
    unanswered.removeAll(where: documents.contains)
    for document in documents { question = question?.without(document) }
    earlier.removeAll { documents.contains($0.id) }
  }

  /// Looks for earlier work once more. The store may be open now, or what stopped it before may have passed.
  func lookAgain() async {
    ask(nil)
    let keeper = engines.keeper
    do {
      guard hasWork || saver.document != nil else {
        let found = try await keeper.look(for: file, asks: asks)
        // Something may have been done while it was read.
        guard !hasWork else {
          await found.work?.work.abandon()
          return await lookAgain()
        }
        if let restored = found.work {
          try await exchange(for: restored)
        } else if !found.offer.isEmpty {
          // The pages are here already, so it is asked over them.
          return ask(.several(found.offer.map(\.work)))
        } else if found.question == nil {
          saver.touch()
        }
        return ask(found.question)
      }
      // What was done since can't be put together with earlier work, so it is kept beside it.
      let asked = try await keeper.work.question(for: file)
      ask(asked?.without(saver.document))
      if question != nil { saver.touch() }
    } catch let open as WorkIsOpen {
      if !onOpenElsewhere(open.document) { couldNotRestore(StoreProblem.openElsewhere) }
    } catch { couldNotRestore(error) }
  }
}

extension DocumentModel: KeeperListening {
  /// What was done while the store was closed moves into it with the next save. A document that was only looked at lets
  /// go first, because there may be work on it in the store, which is shown then.
  func storeOpened() async {
    if hasWork {
      saver.follow()
    } else if let own = saver.release(), own.lastsAfterQuitting {
      // It was quicker than this, and nothing is lost with it.
      await own.abandon()
      try? await engines.keeper.work.forget([own.document])
    }
    await lookAgain()
  }

  /// What is open stays open, and goes into the store that is there now.
  func storeWasReplaced() {
    if saver.document != nil { saver.changed() }
  }

  func keyMayBeThere() { saver.tryAgain() }

  /// It may have been the one of this document, and only this window has its last state then.
  func recordWasLost() {
    guard saver.document != nil else { return }
    if hasWork { saver.changed() } else { saver.touch() }
  }
}

extension URL {
  /// The file itself rather than its name, so that a link or other capitals don't open it twice.
  func isSameFile(as other: URL) -> Bool {
    let keys: Set<URLResourceKey> = [.fileResourceIdentifierKey, .volumeIdentifierKey]
    func facts(_ url: URL) -> (any NSObjectProtocol)? {
      // Asked anew each time. The file may have been replaced since.
      var url = url.resolvingSymlinksInPath()
      url.removeAllCachedResourceValues()
      return try? url.resourceValues(forKeys: keys).fileResourceIdentifier
    }
    if standardizedFileURL.resolvingSymlinksInPath()
      == other.standardizedFileURL.resolvingSymlinksInPath()
    {
      return true
    }
    guard let here = facts(self), let there = facts(other) else { return false }
    return here.isEqual(there)
  }
}
