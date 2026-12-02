import Foundation
import TelegramCore
import TextFormat

/// A music instrument that replaces the system keyboard while the composer holds exactly its emoji.
public enum ChatInstrumentKind: Equatable, CaseIterable {
    case piano
    case drums
    case guitar

    public var emoji: String {
        switch self {
        case .piano:
            return "\u{1F3B9}"
        case .drums:
            return "\u{1F941}"
        case .guitar:
            return "\u{1F3B8}"
        }
    }

    /// The bundled animation sent as the melody's sticker (`<name>.tgs` in the app bundle).
    public var animationName: String {
        switch self {
        case .piano:
            return "InstrumentPiano"
        case .drums:
            return "InstrumentDrums"
        case .guitar:
            return "InstrumentGuitar"
        }
    }

    /// The pitches the instrument plays, bottom to top of the note strip. Drums use General MIDI drum numbers:
    /// the kick lowest, the cymbals highest.
    public var pitchRange: ClosedRange<Int> {
        switch self {
        case .piano:
            // A0, a grand piano's lowest key, to C6: the keyboard's whole reach, eight keys of it on screen at a time.
            return 21 ... 84
        case .guitar:
            return 40 ... 70
        case .drums:
            return 36 ... 57
        }
    }

    /// The instruments that have a panel so far. Typing another instrument's emoji leaves the keyboard alone.
    public static let available: [ChatInstrumentKind] = [.piano, .drums, .guitar]
}

/// The instrument whose emoji is the composer's whole text: one emoji, with no other characters but surrounding
/// whitespace. A custom emoji whose fallback text is that emoji does not count: it is a sticker, not the emoji.
public func chatInstrumentKind(inputText: NSAttributedString, available: [ChatInstrumentKind] = ChatInstrumentKind.available) -> ChatInstrumentKind? {
    let string = inputText.string
    let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty {
        return nil
    }
    let normalized = trimmed.replacingOccurrences(of: "\u{FE0F}", with: "")
    guard let kind = available.first(where: { $0.emoji == normalized }) else {
        return nil
    }
    var hasCustomEmoji = false
    inputText.enumerateAttribute(ChatTextInputAttributes.customEmoji, in: NSRange(location: 0, length: inputText.length), options: []) { value, _, stop in
        if value != nil {
            hasCustomEmoji = true
            stop.pointee = true
        }
    }
    if hasCustomEmoji {
        return nil
    }
    return kind
}

/// The input mode once the instrument rule is applied. Only the keyboard gives way to an instrument: a hidden input
/// (`.none`), the sticker and emoji keyboard or a bot's buttons stay as they are. An instrument goes back to the
/// keyboard once its emoji is no longer the whole text (or the chat no longer allows it).
public func chatInputMode(_ mode: ChatInputMode, applyingInstrumentKind kind: ChatInstrumentKind?) -> ChatInputMode {
    switch mode {
    case .text:
        if let kind {
            return .instrument(kind)
        } else {
            return mode
        }
    case .instrument:
        if let kind {
            return .instrument(kind)
        } else {
            return .text
        }
    case .none, .media, .inputButtons:
        return mode
    }
}

/// Whether the chat can take a melody now: it is sent as a sticker and a voice message, so both must be allowed, and
/// nothing else may hold the composer (an edit, a recorded voice draft, a recording in progress).
public func chatCanUseInstrumentInput(_ state: ChatPresentationInterfaceState) -> Bool {
    if state.interfaceState.editMessage != nil || state.interfaceState.mediaDraftState != nil || state.inputTextPanelState.mediaRecordingState != nil {
        return false
    }
    if case .customChatContents = state.subject {
        return false
    }
    // Scheduled messages send through the scheduler, which takes one composed message, not a sticker and a voice.
    if case .scheduledMessages = state.subject {
        return false
    }
    guard let peer = state.renderedPeer?.peer else {
        return false
    }
    if peer is TelegramSecretChat {
        return false
    }
    if !canSendMessagesToChat(state) || state.isPremiumRequiredForMessaging || !state.voiceMessagesAvailable {
        return false
    }
    // Slow mode lets one message through: the sticker would go and the voice message would not.
    if state.slowmodeState != nil {
        return false
    }
    let canBypassRestrictions = canBypassRestrictions(chatPresentationInterfaceState: state)
    if let channel = peer as? TelegramChannel {
        if channel.hasBannedPermission(.banSendVoice, ignoreDefault: canBypassRestrictions) != nil || channel.hasBannedPermission(.banSendStickers, ignoreDefault: canBypassRestrictions) != nil {
            return false
        }
    } else if let group = peer as? TelegramGroup {
        if group.hasBannedPermission(.banSendVoice) || group.hasBannedPermission(.banSendStickers) {
            return false
        }
    }
    return true
}
