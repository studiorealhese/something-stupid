import Foundation

/// Script-aware helpers for lyric lines in any language. Shared by the app and
/// the widget. Text is never translated, transliterated or normalized here:
/// the original lyric is shown exactly as written.
enum LyricText {
    enum Direction: Equatable { case leftToRight, rightToLeft }

    // MARK: Direction

    /// Base direction of a line by the Unicode rule of the first strong
    /// character (UAX #9, P2/P3): "10:30 בלילה" is right-to-left, "Hello مرحبا"
    /// is left-to-right. Lines with no letters fall back to `fallback`.
    static func direction(of text: String, fallback: Direction = .leftToRight) -> Direction {
        for scalar in text.unicodeScalars {
            // Explicit marks win: LRM, LRE, LRO, LRI vs RLM, ALM, RLE, RLO, RLI.
            switch scalar.value {
            case 0x200E, 0x202A, 0x202D, 0x2066: return .leftToRight
            case 0x200F, 0x061C, 0x202B, 0x202E, 0x2067: return .rightToLeft
            default: break
            }
            if isRightToLeft(scalar) { return .rightToLeft }
            if isStrongLeftToRight(scalar) { return .leftToRight }
        }
        return fallback
    }

    /// Hebrew, Arabic (incl. Persian/Urdu), Syriac, Thaana, N'Ko, Samaritan,
    /// Mandaic and their presentation forms. Arabic-Indic digits are not
    /// strong, so they are left out.
    static func isRightToLeft(_ s: Unicode.Scalar) -> Bool {
        switch s.value {
        case 0x0660...0x0669, 0x06F0...0x06F9: return false
        case 0x0590...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFF,
             0x10800...0x10FFF, 0x1E800...0x1EFFF: return true
        default: return false
        }
    }

    static func isStrongLeftToRight(_ s: Unicode.Scalar) -> Bool {
        guard s.properties.isAlphabetic, !isRightToLeft(s) else { return false }
        // Combining marks take the direction of their base letter.
        return s.properties.generalCategory != .nonspacingMark
            && s.properties.generalCategory != .enclosingMark
    }

    // MARK: Language

    /// BCP 47 language to typeset a line with. Picks the language from the
    /// line's own script when that is unambiguous (kana → Japanese, Hangul →
    /// Korean, Hebrew letters → Hebrew); otherwise keeps the song's language.
    /// Han-only lines need it: the same character is drawn differently in
    /// Japanese and Chinese, so a Japanese song must stay Japanese.
    static func language(of line: String, song: String?) -> String? {
        var hasKana = false, hasHangul = false, hasHan = false, hasHebrew = false, hasArabic = false
        var hasThai = false, hasDevanagari = false
        for s in line.unicodeScalars {
            switch s.value {
            case 0x3040...0x30FF, 0x31F0...0x31FF, 0xFF66...0xFF9D: hasKana = true
            case 0x1100...0x11FF, 0x3130...0x318F, 0xAC00...0xD7AF: hasHangul = true
            case 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0x20000...0x2FA1F: hasHan = true
            case 0x0590...0x05FF, 0xFB1D...0xFB4F: hasHebrew = true
            case 0x0600...0x06FF, 0x0750...0x077F, 0x08A0...0x08FF, 0xFB50...0xFDFF, 0xFE70...0xFEFF: hasArabic = true
            case 0x0E00...0x0E7F: hasThai = true
            case 0x0900...0x097F: hasDevanagari = true
            default: break
            }
        }
        let songBase = song.map { String($0.split(separator: "-").first ?? "") }
        if hasKana { return "ja" }
        if hasHangul { return "ko" }
        if hasHan {
            if songBase == "ja" || songBase == "zh" { return song }
            return "zh-Hans"
        }
        if hasHebrew { return songBase == "yi" ? song : "he" }
        // Arabic script also writes Persian, Urdu, Kurdish…: keep the song's
        // language when it is one of those.
        if hasArabic { return ["fa", "ur", "ps", "ku", "ckb", "sd", "ug"].contains(songBase ?? "") ? song : "ar" }
        if hasThai { return "th" }
        if hasDevanagari { return ["mr", "ne", "sa"].contains(songBase ?? "") ? song : "hi" }
        return song
    }

    // MARK: Karaoke / typewriter

    /// Splits a line into the part already sung and the rest, by whole
    /// characters (grapheme clusters), so an emoji, a Korean syllable, an
    /// Arabic letter with its vowel marks or a Devanagari conjunct is never cut.
    /// Progress is spread over visible characters only (spaces don't count).
    static func split(_ line: String, progress: Double) -> (sung: Substring, rest: Substring) {
        let p = min(max(progress, 0), 1)
        let visible = line.filter { !$0.isWhitespace }.count
        guard visible > 0 else { return (line[...], "") }
        let target = Int((Double(visible) * p).rounded(.down))
        if target >= visible { return (line[...], "") }
        var seen = 0
        var index = line.startIndex
        while index < line.endIndex, seen < target {
            if !line[index].isWhitespace { seen += 1 }
            index = line.index(after: index)
        }
        return (line[..<index], line[index...])
    }
}
