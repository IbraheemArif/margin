import AVFoundation
import AppKit
import MarginCore
import MarginUI

// *Start Speaking* and *Stop Speaking*, for the words on the pages. Someone who types has both from the text view.

/// Reads a text aloud.
@MainActor
package protocol Voice: AnyObject {
  var isSpeaking: Bool { get }
  /// Begins anew, also in the middle of another text.
  func speak(_ text: String)
  func stop()
}

/// The voice of the Mac. All windows share it, so that two never speak at once.
@MainActor
final class SystemVoice: Voice {
  static let shared = SystemVoice()
  private lazy var synthesizer = AVSpeechSynthesizer()

  var isSpeaking: Bool { synthesizer.isSpeaking }

  func speak(_ text: String) {
    stop()
    let words = AVSpeechUtterance(string: text)
    // Whoever listens to VoiceOver has chosen a voice and how fast it goes.
    words.prefersAssistiveTechnologySettings = true
    synthesizer.speak(words)
  }

  func stop() { synthesizer.stopSpeaking(at: .immediate) }
}

extension DocumentWindowController {
  /// The window whose words are read. Another one that closes doesn't end that.
  private static weak var speaker: DocumentWindowController?

  @objc func startSpeaking(_ sender: Any?) {
    model?.withWordsToSpeak { [weak self] text in
      // It may have been closed while its words were still being read.
      guard let self, self.model != nil, self.window?.isVisible == true else { return }
      Self.speaker = self
      self.voice.speak(text)
    }
  }

  @objc func stopSpeaking(_ sender: Any?) { voice.stop() }

  /// The document goes, and its words with it.
  func fallSilent() {
    if Self.speaker === self { voice.stop() }
  }
}

extension DocumentModel {
  /// The page whose words are read if none are selected.
  private var pageToSpeak: Page? { (gridIsOpen ? chosenPages.first : currentPage).flatMap { page($0) } }

  /// A page that nobody has read yet may have words.
  var hasWordsToSpeak: Bool {
    guard !hasSelectedWords else { return true }
    guard let page = pageToSpeak else { return false }
    return texts.text(on: page)?.isEmpty != true
  }

  /// The words that are selected, or else those of the page in front, without what is blacked out.
  func withWordsToSpeak(_ use: @escaping (String) -> Void) {
    let isSomething = { (text: String) in text.contains { $0.isLetter || $0.isNumber } }
    if hasSelectedWords { return withSelectedText { if isSomething($0) { use($0) } } }
    guard let page = pageToSpeak else { return }
    Task { [weak self, texts] in
      let text = await texts.text(of: page)
      let words = text.text(of: 0..<text.count, except: self?.blackAreas(onRead: page) ?? page.blackAreas)
      if isSomething(words) { return use(words) }
      let saying = Words.current.selecting
      self?.say(saying.noWords, saying.noWordsDetail)
    }
  }
}
