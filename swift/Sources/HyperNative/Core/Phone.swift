import Foundation

/// Phone numbers, the same in every client. web/test/phone-cases.json has what each must answer.
enum Phone {
  /// A country, its code, what comes before a number within the country, what comes before one abroad, and how
  /// numbers look. A look may be for some first digits only, and starts with 0 if numbers are written with one.
  private static let table = """
    US|1|1|011|(###) ###-####
    CA|1|1|011|(###) ###-####
    MX|52||00|33,55,56,81:## #### ####|### ### ####
    BR|55|0||##9:(##) #####-####|(##) ####-####
    GB|44|0|00|20,23,24,28,29:0## #### ####|11,1#1,3,8,9:0### ### ####|0#### ######
    IE|353|0|00|1:0# ### ####|0## ### ####
    FR|33|0|00|0# ## ## ## ##
    DE|49|0|00|15,16,17:0### ########|0### ### ### ###
    AT|43|0|00|0### ### ### ###
    CH|41|0|00|0## ### ## ##
    ES|34||00|### ## ## ##
    PT|351||00|### ### ###
    IT|39||00|3:### ### ####|## #### ####
    NL|31|0|00|6:0# ########|0## ### ####
    BE|32|0|00|4:0### ## ## ##|2,3,9:0# ### ## ##|0## ## ## ##
    SE|46|0|00|8:0# ### ### ##|0## ### ## ##
    NO|47||00|4,9:### ## ###|## ## ## ##
    DK|45||00|## ## ## ##
    FI|358|0|00|0## ### ####
    PL|48||00|### ### ###
    CZ|420||00|### ### ###
    TR|90|0|00|0### ### ## ##
    IL|972|0|00|5:0##-###-####|0#-###-####
    AE|971|0|00|5:0## ### ####|0# ### ####
    ZA|27|0|00|0## ### ####
    IN|91|0|00|##### #####
    SG|65||001|#### ####
    HK|852||001|#### ####
    CN|86|0|00|10:0## #### ####|1:### #### ####|0### #### ####
    JP|81|0|010|120:0###-###-###|50,70,80,90:0##-####-####|3,6:0#-####-####|0##-###-####
    KR|82|0|001|2:0#-####-####|0##-####-####
    AU|61|0|0011|4:0### ### ###|13,18:#### ### ###|0# #### ####
    NZ|64|0|00|2:0## ### ####|0# ### ####
    """

  private struct Country {
    let name: String
    let code: String
    let trunk: String
    let exit: String
    let looks: [(starts: [String], look: String)]

    init(_ line: Substring) {
      let parts = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
      (name, code, trunk, exit) = (parts[0], parts[1], parts[2], parts[3])
      looks = parts[4...].map {
        let halves = $0.split(separator: ":").map(String.init)
        return halves.count == 1 ? ([""], $0) : (halves[0].split(separator: ",").map(String.init), halves[1])
      }
    }

    func look(for digits: String) -> String {
      looks.first { $0.starts.contains { $0.count <= digits.count && zip($0, digits).allSatisfy { $0 == "#" || $0 == $1 } } }?
        .look ?? ""
    }

    /// The whole number without its plus, from one within the country.
    func whole(_ number: String) -> String {
      var number = number
      while !trunk.isEmpty, number.hasPrefix(trunk) { number.removeFirst(trunk.count) }
      return code + number
    }

    /// How a number within the country looks.
    func format(_ digits: String) -> String {
      let trunk = !trunk.isEmpty && digits.hasPrefix(trunk) ? trunk : ""
      let rest = String(digits.dropFirst(trunk.count))
      let look = look(for: rest)
      let isJoined = look.hasPrefix("0")
      return trunk + (trunk.isEmpty || rest.isEmpty || isJoined ? "" : " ") + fill(isJoined ? String(look.dropFirst()) : look, rest)
    }
  }

  private static let countries = table.split(separator: "\n").map(Country.init)

  private static func named(_ name: String?) -> Country? {
    name.flatMap { name in countries.first { $0.name == name.uppercased() } }
  }
  private static func called(by digits: String) -> Country? { countries.first { digits.hasPrefix($0.code) } }

  /// Only the digits, in any of the scripts that phone keypads have, and a plus in front of them.
  static func digits(_ text: some StringProtocol) -> String {
    var digits = ""
    for unit in text.utf16 {
      if digits.isEmpty, unit == 0x2B || unit == 0xFF0B {
        digits = "+"
      } else if let zero = [0x30, 0x660, 0x6F0, 0xFF10].first(where: { $0..<$0 + 10 ~= Int(unit) }) {
        digits += String(Int(unit) - zero)
      }
    }
    return digits
  }

  private static func threes(_ digits: String) -> String {
    digits.enumerated().map { $0 > 0 && $0 % 3 == 0 ? " \($1)" : "\($1)" }.joined()
  }

  /// Fills in a look. What doesn't fit follows at the end.
  private static func fill(_ look: String, _ digits: String) -> String {
    var text = ""
    var between = ""
    var left = digits[...]
    for character in look {
      if left.isEmpty { return text }
      if character == "#" {
        text += between + String(left.removeFirst())
        between = ""
      } else {
        between.append(character)
      }
    }
    return text + left
  }

  private static func abroad(_ digits: String) -> String {
    let country = called(by: digits)
    let twos = /^(2[07]|3[0-469]|4[013-9]|5[1-8]|6[0-6]|8[1246]|9[0-58])/
    let length = country?.code.count ?? (digits.hasPrefix("7") ? 1 : digits.firstMatch(of: twos) != nil ? 2 : 3)
    let rest = String(digits.dropFirst(length))
    return digits.prefix(length) + (rest.isEmpty ? "" : " ") + (country?.format(rest) ?? threes(rest))
  }

  private static func look(_ digits: String, _ country: Country?) -> String {
    if digits.hasPrefix("+") { return "+" + abroad(String(digits.dropFirst())) }
    guard let country else { return threes(digits) }
    if !country.exit.isEmpty, digits.hasPrefix(country.exit) {
      let rest = String(digits.dropFirst(country.exit.count))
      return country.exit + (rest.isEmpty ? "" : " ") + abroad(rest)
    }
    return country.format(digits)
  }

  /// Formats a number while it is typed, and says where the cursor goes, in UTF-16: after the same digit, or if it
  /// `skips`, before the next one. It never adds, drops or moves a digit.
  static func format(_ text: String, cursor: Int, country: String?, skips: Bool = false) -> (text: String, cursor: Int) {
    let formatted = look(digits(text), named(country))
    let before = digits(String(decoding: text.utf16.prefix(cursor), as: UTF16.self)).count
    var (count, at) = (0, 0)
    for character in formatted {
      let isDigit = character.isNumber || character == "+"
      if count == before, isDigit || !skips { break }
      if isDigit { count += 1 }
      at += 1
    }
    return (formatted, at)
  }

  /// What the server gets: `+`, the country's code and the number, or only the digits if the country isn't known.
  static func sent(_ text: String, country: String?) -> String {
    let digits = digits(text)
    var rest: String
    if digits.hasPrefix("+") {
      rest = String(digits.dropFirst())
    } else {
      guard let home = named(country) else { return digits }
      if !home.exit.isEmpty, digits.hasPrefix(home.exit) {
        rest = String(digits.dropFirst(home.exit.count))
      } else {
        rest = home.whole(digits)
        return rest == home.code ? "" : "+" + rest
      }
    }
    if let other = called(by: rest) { rest = other.whole(String(rest.dropFirst(other.code.count))) }
    return rest.isEmpty ? "" : "+" + rest
  }

  /// How a number from the server looks: as people in the country write it, or with its code if it is from another one.
  static func shown(_ value: String, country: String?) -> String {
    if let home = named(country), value.hasPrefix("+" + home.code) {
      let number = String(value.dropFirst(1 + home.code.count))
      let text = home.format((home.look(for: number).hasPrefix("0") ? "0" : "") + number)
      if sent(text, country: country) == value { return text }
    }
    return format(value, cursor: 0, country: country).text
  }
}

extension Element {
  var isPhone: Bool { tag == "text-field" && self["kind"] == "phone" }

  /// An input's value as the server gets it.
  func normalized(_ value: String) -> String { isPhone ? Phone.sent(value, country: self["country"]) : value }
}
