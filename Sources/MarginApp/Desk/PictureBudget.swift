import Foundation

/// How much memory the small pictures of all windows may take together.
@MainActor
final class PictureBudget {
  static let shared = PictureBudget(limit: 100_000_000)

  /// In bytes. The tiny ones of pages that were seen aren't counted. A page takes 6 KB of them.
  let limit: Int
  /// Memory is short, so only what is in view is drawn.
  private(set) var isTight = false
  private var members: [Member] = []
  private var pressure: (any DispatchSourceMemoryPressure)?

  private struct Member { weak var pictures: PagePictures? }
  private var all: [PagePictures] { members.compactMap(\.pictures) }

  init(limit: Int) {
    self.limit = limit
    let source = DispatchSource.makeMemoryPressureSource(eventMask: .all, queue: .main)
    source.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.follow(source.data) } }
    source.activate()
    pressure = source
  }

  deinit { pressure?.cancel() }

  func join(_ pictures: PagePictures) {
    guard !all.contains(where: { $0 === pictures }) else { return }
    members = (all + [pictures]).map(Member.init)
    changed(by: pictures)
  }

  func leave(_ pictures: PagePictures) {
    members = all.filter { $0 !== pictures }.map(Member.init)
    changed(by: pictures)
  }

  /// One of them needs more now, or less.
  func changed(by one: PagePictures) { for other in all where other !== one { other.plan() } }

  /// What is in view in a window it has in any case. What is left then is for all of them alike.
  func share(of pictures: PagePictures) -> Int {
    let all = all
    let left = limit - all.reduce(0) { $0 + $1.needed }
    return pictures.needed + max(left, 0) / max(all.count, 1)
  }

  /// What macOS says about the memory of the whole Mac.
  func follow(_ event: DispatchSource.MemoryPressureEvent) {
    isTight = !event.isDisjoint(with: [.warning, .critical])
    for pictures in all { pictures.giveBackWhatIsNotSeen(alsoTiny: event.contains(.critical)) }
  }
}
