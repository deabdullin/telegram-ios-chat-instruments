import XCTest
import TextFormat
import ChatPresentationInterfaceState

/// The composer turns into an instrument while its whole text is exactly that instrument's emoji, and back to the
/// keyboard once it is not. Only the keyboard (`.text`) gives way; other inputs stay.
final class ChatInstrumentInputTests: XCTestCase {
    private let all = ChatInstrumentKind.allCases

    private func text(_ string: String) -> NSAttributedString {
        return NSAttributedString(string: string)
    }

    func testSingleEmojiIsItsInstrument() {
        XCTAssertEqual(chatInstrumentKind(inputText: self.text("\u{1F3B9}"), available: self.all), .piano)
        XCTAssertEqual(chatInstrumentKind(inputText: self.text("\u{1F941}"), available: self.all), .drums)
        XCTAssertEqual(chatInstrumentKind(inputText: self.text("\u{1F3B8}"), available: self.all), .guitar)
    }

    func testSurroundingWhitespaceAndVariationSelectorAreIgnored() {
        XCTAssertEqual(chatInstrumentKind(inputText: self.text("  \u{1F3B9}\n"), available: self.all), .piano)
        XCTAssertEqual(chatInstrumentKind(inputText: self.text("\u{1F3B9}\u{FE0F}"), available: self.all), .piano)
    }

    func testAnythingMoreIsNotAnInstrument() {
        XCTAssertNil(chatInstrumentKind(inputText: self.text(""), available: self.all))
        XCTAssertNil(chatInstrumentKind(inputText: self.text("   "), available: self.all))
        XCTAssertNil(chatInstrumentKind(inputText: self.text("\u{1F3B9}\u{1F3B9}"), available: self.all))
        XCTAssertNil(chatInstrumentKind(inputText: self.text("a\u{1F3B9}"), available: self.all))
        XCTAssertNil(chatInstrumentKind(inputText: self.text("\u{1F3B9} hi"), available: self.all))
        XCTAssertNil(chatInstrumentKind(inputText: self.text("\u{1F600}"), available: self.all))
    }

    func testCustomEmojiWithTheSameFallbackIsNotAnInstrument() {
        let string = NSMutableAttributedString(string: "\u{1F3B9}")
        string.addAttribute(ChatTextInputAttributes.customEmoji, value: ChatTextInputTextCustomEmojiAttribute(interactivelySelectedFromPackId: nil, fileId: 1, file: nil), range: NSRange(location: 0, length: string.length))
        XCTAssertNil(chatInstrumentKind(inputText: string, available: self.all))
    }

    func testOnlyAvailableInstrumentsCount() {
        XCTAssertEqual(chatInstrumentKind(inputText: self.text("\u{1F3B9}"), available: [.piano]), .piano)
        XCTAssertNil(chatInstrumentKind(inputText: self.text("\u{1F941}"), available: [.piano]))
        XCTAssertEqual(ChatInstrumentKind.available, [.piano, .drums, .guitar])
    }

    func testKeyboardTurnsIntoTheInstrumentAndBack() {
        XCTAssertEqual(chatInputMode(.text, applyingInstrumentKind: .piano), .instrument(.piano))
        XCTAssertEqual(chatInputMode(.instrument(.piano), applyingInstrumentKind: nil), .text)
        XCTAssertEqual(chatInputMode(.instrument(.piano), applyingInstrumentKind: .drums), .instrument(.drums))
        XCTAssertEqual(chatInputMode(.text, applyingInstrumentKind: nil), .text)
    }

    func testOtherInputsStay() {
        XCTAssertEqual(chatInputMode(.none, applyingInstrumentKind: .piano), .none)
        XCTAssertEqual(chatInputMode(.inputButtons(persistent: false), applyingInstrumentKind: .piano), .inputButtons(persistent: false))
        XCTAssertEqual(chatInputMode(.media(mode: .other, expanded: nil, focused: false), applyingInstrumentKind: .piano), .media(mode: .other, expanded: nil, focused: false))
    }
}
