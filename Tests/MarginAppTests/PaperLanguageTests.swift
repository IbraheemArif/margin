import DeskKit
import Foundation
import MarginCore
import Testing

@testable import MarginApp

@Suite("The language of a paper")
struct PaperLanguageTests {
  private static let german = """
    Anmeldung zum Sommerkurs der Volkshochschule. Bitte füllen Sie dieses Formular vollständig aus und geben Sie es im \
    Büro ab. Der Kurs beginnt am ersten Montag im Juli und dauert sechs Wochen. Wer nicht kommen kann, sagt spätestens \
    eine Woche vorher ab, sonst wird die Gebühr nicht erstattet. Ich habe die Hinweise gelesen und bin einverstanden.
    """
  private static let french = """
    Inscription au cours d’été. Merci de remplir ce formulaire et de le rendre au bureau avant la fin du mois. Le cours \
    commence le premier lundi de juillet et dure six semaines. Les personnes qui ne peuvent pas venir doivent prévenir \
    une semaine avant, sinon les frais ne sont pas remboursés. J’ai lu les conditions et je les accepte.
    """
  private static let english = """
    Registration for the summer course. Please fill in this form and hand it in at the office before the end of the \
    month. The course begins on the first Monday in July and takes six weeks. Whoever can’t come has to say so a week \
    before, or the fee isn’t paid back. I have read the terms and agree to them. City, state and
    """
  private static let a4 = CGSize(width: 595, height: 842)
  private static let letter = CGSize(width: 612, height: 792)

  private func language(_ text: String, on size: CGSize = a4, mac: String = "en_CA") throws -> String? {
    let page = Packet(try SourceFile.blank(size)).pages[0]
    let words = text.split(whereSeparator: \.isWhitespace).enumerated().map { index, word in
      PageWord(String(word), in: CGRect(x: 40, y: 700 - CGFloat(index), width: 30, height: 10), line: index / 10)
    }
    return PaperLanguage.of(words, on: page, mac: Locale(identifier: mac))
  }

  @Test("It is only said if there are enough words, and never for the language of the Mac itself")
  func certain() throws {
    #expect(try language(Self.german) == "de_DE" && language(Self.french) == "fr_FR")
    #expect(try language(Self.german, on: Self.letter) == "de_DE", "nobody writes the month first in German")
    #expect(try language("Name Straße Ort Datum Unterschrift") == nil, "five words are none")
    #expect(try language(Self.german, mac: "de_AT") == nil, "the Mac knows how its person writes a date")
    #expect(try language(Self.german + " " + Self.english) == nil, "two languages are none")
  }

  @Test("Where a language is written in two ways, only what else is on the paper says which one it is")
  func order() throws {
    #expect(try language(Self.french, on: Self.letter) == nil, "it can be from Canada")
    #expect(try language(Self.english, mac: "de_DE") == nil)
    #expect(try language(Self.english, on: Self.letter, mac: "de_DE") == nil)
    #expect(try language(Self.english + " ZIP code", on: Self.letter, mac: "de_DE") == "en_US")
    #expect(try language(Self.english + " postcode", mac: "de_DE") == "en_GB")
    #expect(try language(Self.english + " ZIP code", mac: "de_DE") == nil, "an American word on other paper")
    #expect(try language(Self.english + " ZIP code", on: Self.letter) == nil)
  }

  @Test("Words that somebody typed say nothing about the paper")
  func typed() throws {
    let page = Packet(try SourceFile.blank(Self.a4)).pages[0]
    let words = Self.german.split(separator: " ").map {
      PageWord(String($0), in: CGRect(x: 40, y: 700, width: 30, height: 10), line: 0, isTyped: true)
    }
    #expect(PaperLanguage.of(words, on: page, mac: Locale(identifier: "en_CA")) == nil)
  }

  @Test("The date is written the way of the paper, and what the paper says itself still comes first")
  func dates() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
    let day = Date(timeIntervalSince1970: 1_809_604_800)  // 6 May 2027, noon in London
    func ways(_ kind: FormBlank.Kind, printed: String = "", cells: Int = 0, _ language: String?) -> [String] {
      var blank = FormBlank(
        id: "date", kind: kind, area: CGRect(x: 0, y: 0, width: 200, height: 20),
        cells: (0..<cells).map { CGRect(x: CGFloat($0) * 20, y: 0, width: 18, height: 18) }, name: "Datum")
      blank.date = DateAsked(label: "Datum", printed: printed)
      blank.date?.language = language
      return TodaysDate.ways(toFill: blank, on: day, locale: Locale(identifier: "en_US"), calendar: calendar)
    }
    #expect(ways(.line, "de_DE").first == "6. Mai 2027" && ways(.line, "fr_FR").first == "6 mai 2027")
    #expect(ways(.line, nil).first == "May 6, 2027")
    #expect(ways(.comb, cells: 8, "de_DE") == ["06052027"] && ways(.comb, cells: 8, nil) == ["05062027"])
    #expect(ways(.line, printed: "TT.MM.JJJJ", "de_DE") == ["06.05.2027"])
    #expect(ways(.line, printed: "MM/DD/YYYY", "de_DE") == ["05/06/2027"], "the order of the paper")
    #expect(ways(.comb, cells: 8, "sv_SE") == ["20270506"])
  }

  @Test("Dates that were kept before there was a language can be read, and older versions can read the new ones")
  func kept() throws {
    let old = try JSONDecoder().decode(DateAsked.self, from: Data(#"{"isPlain":true,"order":"dayFirst"}"#.utf8))
    #expect(old == DateAsked(order: .dayFirst, isPlain: true) && old.language == nil)
    var new = old
    new.language = "de_DE"
    let written = try JSONSerialization.jsonObject(with: JSONEncoder().encode(new)) as? [String: Any]
    #expect(written?["order"] as? String == "dayFirst" && written?["isPlain"] as? Bool == true)
  }
}
