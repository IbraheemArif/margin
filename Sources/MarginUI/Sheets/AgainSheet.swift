import SwiftUI

/// Work that was done on a PDF earlier, as far as it is told before anything of it is on the pages.
public struct WorkOffer: Identifiable, Equatable {
  public let id: String
  /// *Today at 14:32*.
  public var moment: String
  /// *12 answers, a signature*.
  public var made: String
  /// The first page with it. Nil if there is none, as of a PDF with a password.
  public var image: Image?
  /// Height divided by width of that page.
  public var aspect: CGFloat

  public init(id: String, moment: String, made: String, image: Image? = nil, aspect: CGFloat = 792 / 612) {
    (self.id, self.moment, self.made, self.image, self.aspect) = (id, moment, made, image, aspect)
  }
}

/// Asks whether to go on with earlier work on the PDF that was opened, before any of it is shown.
public struct AgainSheet: View {
  /// Wide enough for the question on one line beside the picture.
  public static let width: CGFloat = 610

  private let offers: [WorkOffer]
  private let isOpening: Bool
  private let onContinue: (_ id: WorkOffer.ID, _ always: Bool) -> Void
  private let onFresh: (_ always: Bool) -> Void
  private let onClose: () -> Void

  @Themed private var theme
  /// Which of them is offered now.
  @State private var chosen: WorkOffer.ID?
  @State private var always = false
  @State private var menu = MenuAnchor()

  /// - Parameters:
  ///   - offers: The last one first. That one is offered, and the others stand in a list.
  ///   - isOpening: Something was chosen and is being read.
  ///   - always: Whether the same is to happen from now on without a question.
  ///   - onClose: The PDF isn't opened at all.
  public init(
    offers: [WorkOffer], isOpening: Bool = false, onContinue: @escaping (WorkOffer.ID, Bool) -> Void,
    onFresh: @escaping (Bool) -> Void, onClose: @escaping () -> Void
  ) {
    self.offers = offers
    self.isOpening = isOpening
    self.onContinue = onContinue
    self.onFresh = onFresh
    self.onClose = onClose
  }

  private var offer: WorkOffer? { offers.first { $0.id == chosen } ?? offers.first }

  public var body: some View {
    let words = Words.current.again
    VStack(alignment: .leading, spacing: 20) {
      HStack(alignment: .top, spacing: 22) {
        if let offer, offer.image != nil { picture(offer) }
        VStack(alignment: .leading, spacing: 10) {
          SheetHeading(title: words.title, detail: offer.map { "\($0.moment). \($0.made)." } ?? "")
            .padding(.trailing, 18)
          Text(words.isKept)
            .font(theme.font(.second))
            .foregroundStyle(theme.paperSoft.color)
            .fixedSize(horizontal: false, vertical: true)
          if offers.count > 1 {
            MarginButton(words.others, kind: .outlineOnPaper, size: .small) { menu.show(rest) }
              .background { MenuAnchorView(anchor: menu) }
              .padding(.top, 2)
          }
        }
      }
      VStack(alignment: .trailing, spacing: 14) {
        HStack(spacing: 8) {
          Spacer()
          MarginButton(words.startFresh, kind: .outlineOnPaper, size: .large) { onFresh(always) }
          MarginButton(words.goOn, kind: .deep, size: .large, key: .main, casts: CastShadow.next) {
            if let offer { onContinue(offer.id, always) }
          }
        }
        box
      }
      .disabled(isOpening)
    }
    .padding(EdgeInsets(top: 26, leading: 28, bottom: 18, trailing: 28))
    .overlay(alignment: .topTrailing) {
      QuietButton(
        name: Words.current.general.close, size: CGSize(width: Measure.press, height: Measure.press), ground: .paper,
        action: onClose
      ) {
        Icon(.close, size: 14).foregroundStyle(theme.paperSoft.color)
      }
      .padding(10)
    }
    .sheetCard(width: Self.width * min(theme.textScale, 1.3))
    .closes(onClose)
    .animation(theme.animation(.hover), value: chosen)
    .accessibilityLabel(words.title)
  }

  private func picture(_ offer: WorkOffer) -> some View {
    let size = CGSize(width: 108, height: min(PageShape.height(offer.aspect, at: 108), 150))
    return PagePicture(image: offer.image, whole: PageShape.whole(offer.aspect, filling: size))
      .frame(width: size.width, height: size.height, alignment: .topLeading)
      .clipped()
      .background(Palette.paper.color)
      .overlay { Rectangle().strokeBorder(theme.paperLine.color, lineWidth: 1) }
      .casting(CastShadow.small)
      .padding(.top, 3)
      .accessibilityElement()
      .accessibilityLabel(Words.current.again.picture)
      .accessibilityAddTraits(.isImage)
  }

  /// Quiet, because it isn't what they came for.
  private var box: some View {
    QuietButton(
      name: Words.current.again.always, help: "", size: CGSize(width: 28, height: 28), ground: .paper
    ) {
      always.toggle()
    } label: {
      HStack(spacing: 8) {
        MarginBox(isOn: always).scaleEffect(0.9)
        Text(Words.current.again.always).font(theme.font(.second)).foregroundStyle(theme.paperSoft.color)
      }
      .padding(.horizontal, 6)
    }
    .accessibilityRemoveTraits(.isButton)
    .accessibilityAddTraits(.isToggle)
    .accessibilityValue(always ? Words.current.general.on : Words.current.general.off)
    .padding(.trailing, -6)
  }

  private var rest: [MenuAnchor.Item] {
    offers.filter { $0.id != offer?.id }.map { other in
      .choice("\(other.moment): \(other.made)", isOn: false) { chosen = other.id }
    }
  }
}
