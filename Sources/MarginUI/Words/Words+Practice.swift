import Foundation

extension Words {
  /// What is printed on the made-up form that the app draws for trying things out.
  public struct Practice: Sendable {
    public var title: String
    public var library: String
    /// Says at the top that it isn't a real form.
    public var purpose: String
    public var name: String
    public var phone: String
    public var address: String
    public var city: String
    public var postcode: String
    public var email: String
    public var born: String
    public var mayWeWrite: String
    public var yes: String
    public var no: String
    public var reading: String
    /// With the number itself, because that is there to be blacked out.
    public var oldNumber: String
    public var blackOut: String
    public var signature: String
    public var date: String
    public var foot: String
  }
}

extension Words.Practice {
  static let english = Words.Practice(
    title: "Library card",
    library: "Alder Lane Library",
    purpose: "A made-up form to practise on",
    name: "Your name",
    phone: "Phone",
    address: "Address",
    city: "City",
    postcode: "Postcode",
    email: "Email",
    born: "Born (day, month, year)",
    mayWeWrite: "May we write to you?",
    yes: "Yes",
    no: "No",
    reading: "What do you like to read?",
    oldNumber: "Old card number 4071 5520 8836",
    blackOut: "Black this out before you send it.",
    signature: "Your signature",
    date: "Date",
    foot: "Nobody runs this library. What you write here stays on your Mac until you send it yourself.")
}
