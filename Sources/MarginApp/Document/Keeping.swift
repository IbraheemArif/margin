import Foundation
import MarginCore
import MarginUI
import PrivateStore

// Keeping the work, and bringing back what was kept.

extension DocumentModel {
  /// Something is different. It is kept within about a second.
  func keepSoon() { saver.changed() }

  /// Whether something would be lost with the work.
  public var hasWork: Bool {
    hadWork || packet.canUndo || !packet.heldBack.isEmpty || sentAt != nil
      || blankChanges != WorkState.Blanks() || packet.pages.contains { !$0.marks.isEmpty }
  }

  package var contentToKeep: Saver.Content {
    let work = packet.savedWork
    var seen: Set<ContentDigest> = [origin]
    let needed = Set(work.sources.map(\.digest))
    var added = packet.sources.filter { needed.contains($0.digest) && seen.insert($0.digest).inserted }
      .map { (digest: $0.digest, name: $0.url.lastPathComponent, contents: $0.contents) }
    // The picture of a photo that was opened is kept as well. Another version of macOS may make
    // another one of the same file.
    added += packet.pictures.map { (digest: $0.digest, name: "", contents: $0.data) }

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
    glance.continues = continued
    keptPlace = readingPlace.map { $0() } ?? keptPlace
    return Saver.Content(
      state: WorkState(
        document: origin, work: work,
        originals: packet.originals.map(\.path).filter { $0 != file.url.path },
        blanks: blankChanges, glance: glance, place: keptPlace),
      added: added)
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
  func coverChanged() {
    if saver.standing != .nothingYet { saver.changed() }
  }

  func savingFailed(_ error: (any Error)?) {
    // It worked after all.
    guard let error else { return unsay("saving") }
    show(Notice.notKept(error) { [weak self] in self?.saver.moveHouse() })
  }

  // MARK: Earlier work

  /// Shows what was found for this document, or asks about it.
  func use(_ found: FoundWork) {
    switch found {
    case .none: break
    case .work(let restored): take(restored)
    case .question(let asked): question = asked
    }
  }

  /// Puts earlier work in the place of what is here, which has been kept by then.
  private func take(_ restored: RestoredWork) {
    let state = restored.state
    endTyping()
    (selectedMarks, selectedPages, question) = ([], [], nil)
    (wordSelection, toldPlaces, sendingOnly) = (nil, [], nil)
    (readLooks, blanks, pageTitles) = ([:], [:], [:])
    origin = state.document
    blankChanges = state.blanks
    sentAt = state.glance.sentAt
    hadWork = state.glance.hasWork
    continued = state.glance.continues
    keptPlace = state.place
    saver.take(restored)
    typingPace.rest()
    packet = restored.packet
    currentPage = packet.pages.first?.id
    showChange(moves: false)
    // Their order isn't known any more.
    heldInOrder = []
  }

  func couldNotRestore(_ error: any Error) {
    show(Notice.notRestored(error) { [weak self] in Task { await self?.lookAgain() } })
  }

  /// The person answered the question about earlier work, or put it aside. Then nothing is kept
  /// before something is done, and it is asked again the next time.
  func endQuestion(_ answer: MarginMessage.Answer?) {
    guard let asked = question else { return }
    question = nil
    switch answer {
    case .action: carryOn(0, asked)
    case .choice(let index): carryOn(index, asked)
    // The earlier work is left alone, and this is kept beside it.
    case .otherAction: saver.changed()
    case nil: break
    }
  }

  private func carryOn(_ index: Int, _ asked: WorkQuestion) {
    guard asked.documents.indices.contains(index) else { return }
    let document = asked.documents[index].id
    Task {
      do {
        if case .changed = asked {
          let restored = try await engines.keeper.work.bring(document, to: file)
          guard try await exchange(for: restored) != nil else { return }
          saver.changed()
          let questions = Words.current.keeping.questions
          show(
            Notice(
              restored.left == 0
                ? questions.brought(heldDetailCount > 0) : questions.broughtWithout(restored.left)))
        } else {
          let restored = try await engines.keeper.work.restore(document, on: file)
          if try await exchange(for: restored) == true {
            show(Notice(Words.current.keeping.questions.keptApart, .notice))
          }
        }
      } catch let open as WorkIsOpen {
        question = asked
        if !onOpenElsewhere(open.document) { couldNotRestore(StoreProblem.openElsewhere) }
      } catch {
        question = Notice.mayPass(error) ? asked : asked.without(document)
        couldNotRestore(error)
      }
    }
  }

  /// Puts away the work that is open here, and goes on with another, as soon as no sheet lies over it:
  /// what is on a slip is what goes out.
  ///
  /// - Parameter onlyIfUntouched: Leaves everything as it is if something was done here by then.
  /// - Returns: Whether there was any work that is now kept apart. Nil if nothing was exchanged, also
  ///   because the document was closed.
  private func exchange(
    for restored: RestoredWork, onlyIfUntouched: Bool = false
  ) async throws -> Bool? {
    heldNames.merge(await engines.names(in: restored.packet)) { old, _ in old }
    func isInTheWay() -> Bool { onlyIfUntouched && hasWork }
    do {
      repeat {
        guard await sheetIsClosed(), !isInTheWay() else {
          try? await restored.work.close()
          return nil
        }
        try await saver.settle()
        // Saving takes a moment, in which another sheet may have been opened.
      } while sheet != nil || !saver.isSettled || isInTheWay()
    } catch {
      try? await restored.work.close()
      throw error
    }
    // From here until the other work is in its place nothing can be done that would be lost.
    let own = saver.release()
    let isApart = own != nil && hasWork
    take(restored)
    try? await own?.close()
    if let own, !isApart { try? await engines.keeper.work.forget(own.document) }
    return isApart
  }

  // MARK: Forgetting

  /// Really deletes the work on this document. If it throws, nothing was deleted.
  func forget() async throws {
    guard let document = saver.document else { return }
    try await Saver.stop([saver]) {
      do { try await engines.keeper.forget(document) } catch StoreProblem.noSuchDocument {
        // It was opened and never changed.
      }
    }
    outbox.empty()
  }
}

extension DocumentModel {
  /// Returns when everything up to now is safe, with the picture for the list of recent documents.
  func settle() async throws {
    rememberPlace()
    await finishCover?()
    try await saver.settle()
  }

  /// Other work was forgotten. It can't be offered any more.
  func forgot(_ document: DocumentID) { question = question?.without(document) }

  /// Looks for earlier work once more, because it couldn't be opened before.
  /// - Parameter hasMoved: Until now this was kept in another place, which is gone.
  func lookAgain(hasMoved: Bool = false) async {
    question = nil
    let keeper = engines.keeper
    do {
      guard hasWork || (saver.document != nil && !hasMoved) else {
        let found = try await keeper.look(for: file)
        // Something may have been done while it was read.
        guard !hasWork else {
          if case .work(let restored) = found { try await restored.work.close() }
          return await lookAgain(hasMoved: hasMoved)
        }
        switch found {
        case .none: saver.moveHouse()
        case .work(let restored):
          let isDone = try await exchange(for: restored, onlyIfUntouched: true) != nil
          if !isDone, !isClosed { return await lookAgain(hasMoved: hasMoved) }
        case .question(let asked):
          _ = saver.release()
          question = asked
        }
        return
      }
      // What was done since can't be put together with earlier work, so it is kept beside it.
      if hasMoved { saver.moveHouse() }
      question = WorkQuestion(try await keeper.work.find(file.opened))
      if let own = saver.document { question = question?.without(own) }
    } catch let open as WorkIsOpen {
      if !onOpenElsewhere(open.document) { couldNotRestore(StoreProblem.openElsewhere) }
    } catch { couldNotRestore(error) }
  }
}

extension DocumentModel: KeeperListening {
  var openDocument: DocumentID? { saver.document }
  func storeOpened() async { await lookAgain(hasMoved: true) }

  /// What is open stays open, and goes into the store that is there now.
  func storeWasReplaced() {
    if saver.document != nil { saver.changed() }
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
