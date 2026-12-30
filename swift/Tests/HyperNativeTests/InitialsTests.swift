import Testing

@testable import HyperNative

@Test(arguments: [
  ("Ada Lovelace", "AL"), ("Ada King  Lovelace", "AL"), (" ada ", "A"), ("Zoë", "Z"), ("élodie du Pont", "ÉP"),
  ("山田 太郎", "山太"), ("👩‍🚀 Sally", "👩‍🚀S"), ("", ""), (" ", ""),
])
func initialsComeFromTheFirstAndLastWord(name: String, letters: String) {
  #expect(initials(of: name) == letters)
}
