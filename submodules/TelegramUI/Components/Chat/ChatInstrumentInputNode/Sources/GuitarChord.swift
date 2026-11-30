import Foundation

/// A guitar chord as fingered on six strings in standard tuning.
public struct GuitarChord: Equatable {
    /// Open-string MIDI pitches, string 0 (low E) to string 5 (high E): E2 A2 D3 G3 B3 E4.
    public static let openStrings: [Int] = [40, 45, 50, 55, 59, 64]

    public let name: String
    /// The fret held on each string, low E first; nil for a string the chord does not play.
    public let frets: [Int?]

    public init(name: String, frets: [Int?]) {
        precondition(frets.count == 6)
        self.name = name
        self.frets = frets
    }

    /// The chord from a shape written low E first, `x` for a muted string ("x32010").
    init(_ name: String, _ shape: String) {
        self.init(name: name, frets: shape.map { character -> Int? in
            return character.wholeNumberValue
        })
    }

    /// The pitch the string sounds in this chord, or nil when the chord mutes it.
    public func pitch(string: Int) -> Int? {
        guard string >= 0, string < 6, let fret = self.frets[string] else {
            return nil
        }
        return GuitarChord.openStrings[string] + fret
    }

    public static let defaultChord: GuitarChord = GuitarChord.all[0]

    /// The chord column: the design's six first, then major, minor and seventh chords on every root.
    public static let all: [GuitarChord] = {
        let first: [GuitarChord] = [
            GuitarChord("C", "x32010"),
            GuitarChord("G", "320003"),
            GuitarChord("Am", "x02210"),
            GuitarChord("F", "133211"),
            GuitarChord("D", "xx0232"),
            GuitarChord("Em", "022000")
        ]
        let rest: [GuitarChord] = [
            GuitarChord("C7", "x32310"),
            GuitarChord("Cm", "x35543"),
            GuitarChord("C#", "x46664"),
            GuitarChord("C#m", "x46654"),
            GuitarChord("C#7", "x46464"),
            GuitarChord("Dm", "xx0231"),
            GuitarChord("D7", "xx0212"),
            GuitarChord("Eb", "x68886"),
            GuitarChord("Ebm", "x68876"),
            GuitarChord("Eb7", "x68686"),
            GuitarChord("E", "022100"),
            GuitarChord("E7", "020100"),
            GuitarChord("Fm", "133111"),
            GuitarChord("F7", "131211"),
            GuitarChord("F#", "244322"),
            GuitarChord("F#m", "244222"),
            GuitarChord("F#7", "242322"),
            GuitarChord("Gm", "355333"),
            GuitarChord("G7", "320001"),
            GuitarChord("Ab", "466544"),
            GuitarChord("Abm", "466444"),
            GuitarChord("Ab7", "464544"),
            GuitarChord("A", "x02220"),
            GuitarChord("A7", "x02020"),
            GuitarChord("Bb", "x13331"),
            GuitarChord("Bbm", "x13321"),
            GuitarChord("Bb7", "x13131"),
            GuitarChord("B", "x24442"),
            GuitarChord("Bm", "x24432"),
            GuitarChord("B7", "x21202")
        ]
        return first + rest
    }()
}
