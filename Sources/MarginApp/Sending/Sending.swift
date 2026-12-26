import Foundation
import MarginCore
import MarginUI
import PrivateStore

// Making the copy, reading it back, and letting it go.

extension DocumentModel {
  /// Makes a copy and shows what is in it. One for the printer is only shown if something about it
  /// needs a look.
  ///
  /// - Parameter chosen: Some of the pages, for a PDF of their own. Nil for all that are sent.
  public func send(aim: MarginUI.LastLook.Aim? = nil, only chosen: [Page.ID]? = nil) {
    finishLargeStep()
    // Somebody has pressed for more to be covered, and a page is still looked at for that.
    if offerPressed != nil {
      Task { [weak self] in
        await self?.offerIsTaken()
        if self?.isClosed == false { self?.send(aim: aim, only: chosen) }
      }
      return
    }
    // Whoever presses again while this copy is being made waits for it, and not twice as long for another one. If the pages
    // changed meanwhile, it is made anew by itself once it is there.
    if let aim, aim == self.aim, chosen == sendingOnly, sheet == .lastLook(.working), sending != nil { return }
    // A name that was typed is only kept if the same copy is made again.
    if let aim { (self.aim, sendingOnly, naming) = (aim, chosen, nil) }
    // What the pages show is what goes out.
    takeLabels(asSeen: true)
    endUnchangedRewriting()
    // What is being typed is on the page already, and goes on after the last look.
    typingPace.rest()
    sending?.cancel()
    (checked, lookProblem, lookProgress) = (nil, nil, nil)
    unsay(Self.noCopy)
    let isSilent = self.aim == .print && sheet == nil
    let pages = outgoingPages
    let facts = LookFacts(of: pages, in: self)
    lookLines = facts.names
    if !isSilent { sheet = .lastLook(.working) }
    let ids = Set(pages.map(\.id))
    let numbers = numbers(of: pages.map(\.id))
    // What can't be made is said at once, and not after the words on thousands of pages were read.
    if let problem = Export.problem(with: pages)?.counted(as: numbers) {
      sending = nil
      sheet = .lastLook(
        .failed(
          message: problem.localizedDescription, canRetry: Self.mayPass(problem),
          step: stepOut(of: problem, count: pages.count)))
      return
    }
    let quiet = signedByOthers(on: pages)
    // Whether a line is signed and a question answered is asked in other ways.
    let blanks = allBlanks.filter {
      ids.contains($0.place.page) && !$0.blank.isOptional && $0.blank.choice == nil
        && $0.blank.kind != .signature && !quiet.contains($0.place) && !facts.notAsked.contains($0.place)
    }.map {
      MarginCore.LastLook.Blank(page: $0.place.page, area: $0.blank.area, name: $0.blank.name)
    }
    // What is hidden on one page is meant to be hidden on the others as well, also if those go by themselves, or if
    // the page itself is left out.
    let copy = UUID()
    copyBegun = copy
    let pace = CopyPace(pages, looksFirst: Hidden.isAnything(in: packet)) { [weak self] progress in
      Task { @MainActor in self?.show(progress, of: copy) }
    }
    sending = Task { [weak self, engines, packet] in
      if isSilent { self?.showSlipIfItTakesLonger() }
      do {
        let hidden = try await engines.pages.hidden(in: packet, leaving: pages) { pace.reached(.finding, $0) }
        let copy = try await CheckedCopy.apart {
          try CheckedCopy.make(of: pages, numbered: numbers, blanks: blanks, hidden: hidden, progress: pace.reached)
        }
        guard !Task.isCancelled, let self else { return }
        self.finish(copy)
      } catch {
        guard !Task.isCancelled, !(error is CancellationError), let self else { return }
        self.sending = nil
        let page = (error as? CopyMismatch)?.page.flatMap { numbers.contains($0) ? $0 : nil }
        self.sheet = .lastLook(
          .failed(
            message: error.localizedDescription, canRetry: Self.mayPass(error),
            step: page.map(LookStep.show) ?? self.stepOut(of: error, count: pages.count)))
      }
    }
  }

  /// What would help if there can be no copy with one of the pages. Of some that were picked nothing is left out, because
  /// that would be about the document.
  private func stepOut(of error: any Error, count: Int) -> LookStep? {
    guard case .tooLargeToBlackOut(let page)? = error as? Problem, sendingOnly == nil, count > 1 else { return nil }
    return .leaveOut(page: page)
  }

  /// - Parameter copy: Which one says it. One that was called off finishes the page it is at, and by then the next one may
  ///   have begun, with other pages.
  func show(_ progress: LookProgress, of copy: UUID) {
    // Nothing goes backwards.
    guard copy == copyBegun, sheet == .lastLook(.working), progress.part >= lookProgress?.part ?? 0 else { return }
    lookProgress = progress
  }

  /// Whether the same pages may work the next time. What is wrong with them stays wrong, and the last look
  /// says what can be changed.
  private static func mayPass(_ error: any Error) -> Bool {
    switch error as? Problem {
    case .copyFailed, .pageFailed: true
    case nil: !(error is CopyMismatch)
    default: false
    }
  }

  var outgoingPages: [Page] { pages(only: sendingOnly) }

  /// - Parameter chosen: They may be pages that were left out. Nil for all that are sent.
  private func pages(only chosen: [Page.ID]?) -> [Page] {
    guard let chosen = chosen.map(Set.init) else { return packet.pages }
    return packet.pagesInOrder.filter { chosen.contains($0.id) }
  }

  private func finish(_ copy: CheckedCopy) {
    sending = nil
    finishLargeStep()
    // Something was blacked out while it was made, or the words under some black are known only now. Nobody would expect
    // the copy from before, and it is made again by itself.
    guard copy.isStill(in: packet, as: outgoingPages) else { return send() }
    // What was read for this one needn't be read for the next.
    learn(from: copy.hidden)
    let state = state(of: copy)
    let isUnread = !copy.hidden.unread(in: copy.pages).isEmpty
    checked = copy
    beginNaming(copy)
    if aim == .print, !isUnread, case .ready = state {
      let name = outgoingName(of: copy)
      (checked, naming) = (nil, nil)
      // Meanwhile another sheet may have been opened, which stays.
      if case .lastLook = sheet { sheet = nil }
      onPrint(copy, name)
    } else {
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

  /// The person went back from a sheet. What a last look had them look at is offered to them once more.
  public func leaveSheet() {
    if asksForFolder { return asksForFolder = false }
    var copy: CheckedCopy?
    if case .lastLook = sheet { copy = checked }
    closeSheet()
    if let copy { offerAgain(after: copy) }
  }

  public func closeSheet() {
    if case .lastLook = sheet {
      sending?.cancel()
      (checked, lookProblem, lookProgress, naming, nameToGoOnWith) = (nil, nil, nil, nil, nil)
    }
    switch sheet {
    // Without an answer nobody has said whose line it is, and the next one asks again.
    case .whoSigns, .signature(.some): takenSignature = nil
    default: break
    }
    // Without a signature there is nothing to do with Sign, and it would only ask again.
    let isWithout = sheet == .signature(nil) && tool == .sign && person.signatures.isEmpty
    sheet = nil
    signsAll = false
    if isWithout { choose(nil) }
  }

  /// Returns once nothing lies over the document, which stays as it is until then: what is in a last look
  /// is what goes out. Returns false if the document was closed.
  func sheetIsClosed() async -> Bool {
    while sheet != nil, !isClosed { await withCheckedContinuation { afterSheet.append($0) } }
    return !isClosed
  }

  /// The copy in the last look, if it may go out.
  public var copyToSend: CheckedCopy? {
    guard case .lastLook(let state) = sheet else { return nil }
    switch state {
    case .ready, .attention:
      // It is put away when something else comes to the pages. Should that ever be forgotten, it still stays here.
      return checked.flatMap { $0.isStill(in: packet, as: outgoingPages) ? $0 : nil }
    case .working, .failed: return nil
    }
  }

  /// A copy was handed over, which can take a while after the last look has gone. The original and the work
  /// on it stay as they are.
  ///
  /// - Parameter service: What it was handed to, such as *Mail*. Whether that has sent it nobody knows here.
  func wasSent(_ copy: CheckedCopy.ID, of pages: [Page], named name: CopyName, to service: String) {
    handedOver[name.text] = pages
    // Some pages of it aren't the document, nor is it what it was before something else was done.
    if packet.pages.showTheSame(as: pages) {
      sentAt = .now
      keepSoon()
    }
    if checked?.id == copy { closeSheet() }
    // It may have led on to something else while Mail was still taking the copy.
    if nameToGoOnWith?.pages == Set(pages.map(\.id)) { nameToGoOnWith = nil }
    // The message says it, and the next pages can be picked.
    if wentFromPicking(pages.map(\.id), "") { picking?.said = nil }
    let words = Words.current.look
    sayOnThePaper { $0.say(words.handedOver(service), words.staysHereAsItIs, id: "handed over") }
  }

  /// It is still in the last look, and can go another way.
  func couldNotSend(_ copy: CheckedCopy.ID, _ error: any Error) {
    let words = Words.current.look
    if checked?.id == copy {
      lookProblem = Words.Saying(words.notSent, error.localizedDescription)
    } else {
      say(words.notSent, error.localizedDescription, kind: .problem, id: Self.noCopy, isDanger: true)
    }
  }

  /// Prints the copy from the last look, although something about it needed a look.
  func printAnyway() {
    guard let copy = copyToSend else { return }
    let name = outgoingName(of: copy)
    closeSheet()
    onPrint(copy, name)
  }

  /// Saves the copy from the last look under a name the person chose. That isn't sending it.
  public func save(to file: URL) { save(to: file, as: SaveChoice()) }

  func save(to file: URL, as choice: SaveChoice) {
    // Nobody can press it twice, but another try may be on its way to the same file.
    guard let copy = copyToSend, saves[copy.id] == nil else { return }
    save(CopyToSave(copy: copy, only: sendingOnly, goal: .file(file, choice)))
  }

  /// Saves the copy from the last look in the folder for finished PDFs, under the name of the document. A name that is
  /// taken there gets a number.
  func saveInFolder() {
    guard let copy = copyToSend, saves[copy.id] == nil, let folder = Settled.finished.folder else { return }
    save(CopyToSave(copy: copy, only: sendingOnly, goal: .folder(folder, name: outgoingName(of: copy))))
  }

  private func save(_ job: CopyToSave) {
    switch job.goal {
    case .file(let file, let choice): save(job, to: file, as: choice)
    case .folder(let folder, let name): save(job, in: folder, named: name)
    }
  }

  private func save(_ job: CopyToSave, in folder: KeptFolder, named name: CopyName) {
    if checked?.id == job.copy.id { lookProblem = nil }
    // One of them could take the name that this one gets, and replace it although it was saved before. The other way round
    // nothing waits: a copy for a chosen file would then always replace what this one has just made.
    let before = Self.onTheirWay(into: folder)
    saves[job.copy.id] = Task { [copy = job.copy, waitForDisk] in
      for other in before { await other.value }
      let result = await Self.result {
        try await DiskThreads.run {
          waitForDisk()
          return try folder.use { try NewFile.write(copy.data, named: name, in: $0) }
        }
      }
      saves[copy.id] = nil
      switch result {
      case .success(let saved):
        Settled.finished.wasSeen(folder, as: saved.folder)
        wasSaved(job, in: saved.folder, at: saved.answer)
      case .failure(let error): couldNotSave(job, in: folder, error)
      }
    }
  }

  /// Where it went can't be seen, so that is said. Whoever picked pages for it is back among them, where the line under
  /// the question says what it is called.
  private func wasSaved(_ job: CopyToSave, in folder: KeptFolder, at file: URL) {
    if checked?.id == job.copy.id { closeSheet() }
    let words = Words.current.finished
    let name = file.deletingPathExtension().lastPathComponent
    let isPicked = job.only.map { wentFromPicking($0, Words.current.picking.saved(name)) } ?? false
    let isCalledSo = file.lastPathComponent == Outbox.fileName(for: job.name)
    let called = isCalledSo || isPicked ? nil : words.called(name)
    sayOnThePaper { model in
      model.say(words.savedIn(folder.name), called, id: "saved \(file.lastPathComponent)", button: words.show) {
        [weak model] in model?.onReveal(file)
      }
    }
  }

  /// While the last look is there, the Mac's window opens over it, so that the copy can go elsewhere. Later on that is
  /// offered, because nobody expects a window then.
  private func couldNotSave(_ job: CopyToSave, in folder: KeptFolder, _ error: any Error) {
    let words = Words.current.finished
    failedWrites += 1
    let problem = Self.folderProblem(folder, error)
    if checked?.id == job.copy.id {
      lookProblem = Words.Saying(
        problem.title, [problem.detail, words.chooseNow].compactMap { $0 }.joined(separator: " "))
      onChoosePlace()
      return
    }
    askToSaveAgain(job.copy.id, only: job.only, called: job.name, [problem.title, problem.detail].compactMap { $0 })
  }

  private func askToSaveAgain(_ copy: CheckedCopy.ID, only: [Page.ID]?, called name: String, _ why: [String]) {
    sayOnThePaper { model in
      let look = Words.current.look
      model.say(
        look.nameNotSaved(name), why.joined(separator: " "), kind: .question, id: Self.notSaved + "\(copy)",
        button: look.tryAgain
      ) { [weak model] in model?.send(aim: .save, only: only) }
    }
  }

  /// Why nothing could be written into the folder.
  static func folderProblem(_ folder: KeptFolder, _ error: any Error) -> Words.Saying {
    let words = Words.current.finished
    if error is KeptFolder.Gone { return words.gone(folder.name) }
    switch (error as? CocoaError)?.code {
    case .fileWriteNoPermission, .fileWriteVolumeReadOnly: return words.closed(folder.name)
    default: return Words.Saying(Words.current.look.notSaved, error.localizedDescription)
    }
  }

  /// The copies that go into the same file, whichever window they come from. The last one that somebody saved is the one
  /// that stays, so each waits for the one before. By the name of the file in small letters, because most disks take two
  /// names for one if only their capitals differ.
  private static var onTheirWay: [String: Task<Void, Never>] = [:]
  private static func way(to file: URL) -> String { file.path.lowercased() }

  /// Those that are on their way to a file that somebody has chosen in this folder.
  private static func onTheirWay(into folder: KeptFolder) -> [Task<Void, Never>] {
    let folder = way(to: folder.lastPlace)
    return onTheirWay.filter { ($0.key as NSString).deletingLastPathComponent == folder }.map(\.value)
  }

  /// The disk may take its time, also only for saying whether the file is one that nothing may be saved over.
  private func save(_ job: CopyToSave, to file: URL, as choice: SaveChoice) {
    let copy = job.copy
    if checked?.id == copy.id { lookProblem = nil }
    let place = Self.way(to: file)
    let writing = Task { [packet, waitForDisk, before = Self.onTheirWay[place]] in
      await before?.value
      let result = await Self.result {
        // Made before it is asked about the file, so that hardly any time lies between the answer and the writing.
        let data = choice.format == .pdf ? try await DiskThreads.run { try copy.pdf(choice) } : nil
        guard await !isOpenSomewhere(file) else { throw Problem.wouldReplaceSource }
        try await DiskThreads.run {
          waitForDisk()
          if let data { return try packet.save(data, to: file) }
          guard !packet.isOriginal(file) else { throw Problem.wouldReplaceSource }
          try copy.writePictures(choice, to: file)
        }
      }
      saves[copy.id] = nil
      switch result {
      case .success: wasSaved(job, at: file)
      case .failure(let error): couldNotSave(job, error)
      }
    }
    (saves[copy.id], Self.onTheirWay[place]) = (writing, writing)
    Task {
      await writing.value
      if Self.onTheirWay[place] == writing { Self.onTheirWay[place] = nil }
    }
  }

  private static func result<Answer: Sendable>(
    of work: () async throws -> Answer
  ) async -> Result<Answer, any Error> {
    do { return .success(try await work()) } catch { return .failure(error) }
  }

  /// Makes the folder for finished PDFs where the person has said in the Mac's window, and saves the copy from the last
  /// look in it: that one, whatever is in the last look by then.
  func save(inNew folder: URL) {
    guard let copy = copyToSend, saves[copy.id] == nil else { return }
    let (only, name) = (sendingOnly, outgoingName(of: copy))
    lookProblem = nil
    saves[copy.id] = Task {
      let result = await Self.result { try await Settled.finished.use(folder) }
      switch result {
      // It takes the place of this one, so that it is one save for whoever waits.
      case .success(let kept): save(CopyToSave(copy: copy, only: only, goal: .folder(kept, name: name)))
      case .failure(let error):
        saves[copy.id] = nil
        failedWrites += 1
        let words = Words.current.finished
        guard checked?.id == copy.id else {
          return askToSaveAgain(copy.id, only: only, called: name.text, [words.notMade, error.localizedDescription])
        }
        couldNotSave(error, words.notMade)
        onChoosePlace()
      }
    }
  }

  /// Something in the window for saving wasn't right. The copy is still in the last look.
  func couldNotSave(_ error: any Error, _ title: String = Words.current.look.notSaved) {
    lookProblem = Words.Saying(title, error.localizedDescription)
  }

  /// Whether the copy in the last look is on its way into a file.
  var isSaving: Bool { checked.map { saves[$0.id] != nil } ?? false }

  /// Whether the last look says so. Mostly the file is there before anybody could read that.
  var saysSaving: Bool { checked.map { slowSaves.contains($0.id) } ?? false }

  private static let patience = Duration.milliseconds(300)

  /// Once it is said that a copy is being saved, it is said until the copy is written or can't be.
  func followSaves(from before: [CheckedCopy.ID: Task<Void, Never>]) {
    for id in saves.keys where before[id] == nil {
      savePatience[id] = Task { [weak self] in
        try? await Task.sleep(for: Self.patience)
        if !Task.isCancelled { self?.slowSaves.insert(id) }
      }
    }
    for id in before.keys where saves[id] == nil {
      savePatience.removeValue(forKey: id)?.cancel()
      if slowSaves.contains(id) { slowSaves.remove(id) }
    }
  }

  /// The last look goes if it is still there. Whatever else is open by now stays, and it is said afterwards.
  private func wasSaved(_ job: CopyToSave, at file: URL) {
    if checked?.id == job.copy.id { closeSheet() }
    if let pages = job.only { _ = wentFromPicking(pages, Words.current.picking.saved(job.name)) }
    // As the Mac calls it, which may be in another language than its path.
    let folder = FileManager.default.displayName(atPath: file.deletingLastPathComponent().path)
    sayOnThePaper { model in
      model.say(
        Words.current.look.saved(job.name, folder), id: "saved \(job.name)", button: Words.current.finished.show
      ) { [weak model] in model?.onReveal(file) }
    }
  }

  /// While the last look is there it says why, and the copy can go another way. Later on it is a question, because somebody
  /// counts on a file that isn't there.
  private func couldNotSave(_ job: CopyToSave, _ error: any Error) {
    let words = Words.current.look
    failedWrites += 1
    if checked?.id == job.copy.id {
      lookProblem = Words.Saying(words.notSaved, error.localizedDescription)
      return
    }
    // The same name would only be refused again.
    let canRetry = error as? Problem != .wouldReplaceSource
    sayOnThePaper { model in
      model.say(
        words.nameNotSaved(job.name), error.localizedDescription, kind: canRetry ? .question : .problem,
        id: Self.notSaved + "\(job.copy.id)", button: canRetry ? words.tryAgain : nil, isDanger: true
      ) { [weak model] in model?.saveAgain(job) }
    }
  }

  private func saveAgain(_ job: CopyToSave) {
    // What was asked to be black meanwhile is black first.
    finishLargeStep()
    if job.copy.isStill(in: packet, as: pages(only: job.only)) {
      save(job)
    } else {
      // Something may have been blacked out since, also on another page, and nobody would expect a file without it.
      send(aim: .save, only: job.only)
    }
  }

  /// Under a sheet it could be gone before anybody has read it.
  private func sayOnThePaper(_ say: @escaping (DocumentModel) -> Void) {
    guard sheet != nil else { return say(self) }
    Task { [weak self] in if let self, await self.sheetIsClosed() { say(self) } }
  }

  /// Which files couldn't be written, and why, as far as that is still said here.
  var saidNotWritten: [Words.Saying] {
    messages.all.map(\.message).filter {
      $0.id.hasPrefix(Self.notSaved) || $0.id == Self.notSplit && $0.kind == .problem
    }
    .map { Words.Saying($0.title, $0.detail) }
  }

  /// How the name of every message begins that says that a copy wasn't saved.
  private static let notSaved = "save "

  package var isWriting: Bool { !saves.isEmpty || splitting != nil }

  /// Returns when no file is being written any more. False if one couldn't be, which has been said by then.
  ///
  /// - Parameter before: `failedWrites` at the moment when somebody decided to wait. It may take a while until this runs,
  ///   and what fails in between would be forgotten.
  func hasWritten(since before: Int? = nil) async -> Bool {
    let before = before ?? failedWrites
    while let next = saves.values.first ?? splitting { await next.value }
    return failedWrites == before
  }
}

/// A copy on its way into a file, with all that is needed for another try.
private struct CopyToSave {
  let copy: CheckedCopy
  /// The pages that were chosen. Nil for all of them.
  let only: [Page.ID]?
  let goal: Goal

  enum Goal {
    /// Where the person said in the Mac's window.
    case file(URL, SaveChoice)
    /// The folder for finished PDFs.
    case folder(KeptFolder, name: CopyName)
  }

  /// As the person knows it. A folder has no ending, and a full stop in its name is part of it.
  var name: String {
    switch goal {
    case .file(let file, let choice):
      choice.isFolder(for: copy.report.pages) ? file.lastPathComponent : file.deletingPathExtension().lastPathComponent
    case .folder(_, let name): name.text
    }
  }
}

extension [Page] {
  /// Whether these are the same pages with the same on them.
  func showTheSame(as other: [Page]) -> Bool {
    count == other.count
      && zip(self, other).allSatisfy {
        $0.id == $1.id && $0.look == $1.look && $0.number == $1.number && $0.watermark == $1.watermark
          && $0.marks.elementsEqual($1.marks) { $0.looksLike($1) }
      }
  }
}
