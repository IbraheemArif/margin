import Foundation
import MarginCore

// Keeping the work, without anyone having to ask for it.

extension DocumentModel {
  /// Waits for a pause, so that a drag isn't written a hundred times.
  func keepSoon() {
    guard !isForgotten else { return }
    needsSaving = true
    guard saving == nil else { return }
    saving = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(600))
      guard let self else { return }
      self.saving = nil
      await self.keepNow()
    }
  }

  public func keepNow() async {
    guard needsSaving else { return }
    needsSaving = false
    do { try await engines.work.keep(keptWork) } catch {
      needsSaving = true
      show(error)
    }
  }

  /// Whether something would be lost with the work.
  public var hasWork: Bool {
    packet.canUndo || !packet.heldBack.isEmpty || packet.pages.contains { !$0.marks.isEmpty }
  }

  var keptWork: KeptWork {
    let first = packet.pages.first?.size ?? CGSize(width: 612, height: 792)
    return KeptWork(
      digest: digest, name: name, url: url, work: packet.savedWork,
      added: packet.sources.filter { $0.digest != digest }.map {
        .init(name: $0.url.lastPathComponent, digest: $0.digest, contents: $0.contents)
      }
        + packet.pictures.map {
          .init(name: "", digest: $0.digest, contents: $0.data)
        },
      blanks: blankChanges, waiting: waitingCount, heldDetails: heldDetailCount,
      heldPages: heldPageCount, sentAt: sentAt, changedAt: .now, cover: cover?(),
      aspect: first.height / first.width)
  }
}

extension DocumentModel {
  /// Really deletes the work on this document.
  func forget() async {
    saving?.cancel()
    needsSaving = false
    isForgotten = true
    do { try await engines.work.forget(digest) } catch { show(error) }
    outbox.empty()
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
