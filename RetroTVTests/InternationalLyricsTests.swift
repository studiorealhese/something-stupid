import SwiftUI
import XCTest
@testable import RetroTV

/// Lyrics in any language: direction, typesetting language, karaoke and
/// typewriter splits, preservation of the original text, and rendering.
final class InternationalLyricsTests: XCTestCase {

    // MARK: Direction (first strong character)

    func testDirection() {
        XCTAssertEqual(LyricText.direction(of: "أدر القرص وابحث عني"), .rightToLeft)
        XCTAssertEqual(LyricText.direction(of: "סובב את הכפתור"), .rightToLeft)
        XCTAssertEqual(LyricText.direction(of: "10:30 בלילה ואני עוד כאן"), .rightToLeft, "digits are weak")
        XCTAssertEqual(LyricText.direction(of: "الساعة ١٠:٣٠ وما زلت هنا"), .rightToLeft)
        XCTAssertEqual(LyricText.direction(of: "١٠:٣٠ الساعة"), .rightToLeft, "Arabic-Indic digits are weak")
        XCTAssertEqual(LyricText.direction(of: "مرحبا my friend"), .rightToLeft)
        XCTAssertEqual(LyricText.direction(of: "Hello, مرحبا, שלום"), .leftToRight)
        XCTAssertEqual(LyricText.direction(of: "다이얼을 돌려"), .leftToRight)
        XCTAssertEqual(LyricText.direction(of: "夜のラジオ"), .leftToRight)
        XCTAssertEqual(LyricText.direction(of: "یک آهنگ کوچک"), .rightToLeft, "Persian")
        XCTAssertEqual(LyricText.direction(of: "\u{200F}OK"), .rightToLeft, "explicit RLM wins")
        XCTAssertEqual(LyricText.direction(of: "🎧 ♪ 123"), .leftToRight, "no letters: fallback")
        XCTAssertEqual(LyricText.direction(of: "🎧 ♪", fallback: .rightToLeft), .rightToLeft)
        XCTAssertEqual(LyricText.direction(of: ""), .leftToRight)
    }

    // MARK: Typesetting language

    func testLanguagePerLine() {
        XCTAssertEqual(LyricText.language(of: "今夜 雨 静か", song: "ja"), "ja", "Han-only line keeps the Japanese song's language")
        XCTAssertEqual(LyricText.language(of: "今夜 雨 静", song: "zh-Hant"), "zh-Hant")
        XCTAssertEqual(LyricText.language(of: "今夜 雨 静", song: "mul"), "zh-Hans")
        XCTAssertEqual(LyricText.language(of: "ダイヤルを回して", song: "en"), "ja", "kana means Japanese")
        XCTAssertEqual(LyricText.language(of: "東京 to Seoul, 서울에서", song: "mul"), "ko", "Hangul means Korean")
        XCTAssertEqual(LyricText.language(of: "שלום", song: "mul"), "he")
        XCTAssertEqual(LyricText.language(of: "یک آهنگ", song: "fa"), "fa", "Arabic script keeps Persian")
        XCTAssertEqual(LyricText.language(of: "مرحبا", song: nil), "ar")
        XCTAssertEqual(LyricText.language(of: "หมุนหน้าปัด", song: nil), "th")
        XCTAssertEqual(LyricText.language(of: "नमस्ते", song: "mr"), "mr")
        XCTAssertEqual(LyricText.language(of: "Hola mundo", song: "es"), "es")
        XCTAssertNil(LyricText.language(of: "Hello", song: nil))
    }

    // MARK: Karaoke / typewriter split

    static let samples = [
        "Turn the dial and find me there",
        "يَا قَمَرُ، غَنِّ مَعِي في هواء المساء",
        "10:30 בלילה ואני עוד כאן",
        "שָׁלוֹם עֲלֵיכֶם",
        "다이얼을 돌려 나를 찾아줘",
        "今夜 雨 静か ダイヤルを回して",
        "转动旋钮 找到我",
        "Hello, مرحبا, שלום, 안녕 ✨",
        "หมุนหน้าปัดแล้วหาฉันให้เจอ",
        "नमस्ते, static on the line",
        "👩🏽‍🎤🎧 Turn the dial 📻 🇰🇷🇯🇵",
        "Ça va? Ünïcödé, Ελληνικά, Кириллица",
        "e\u{301}cole",
    ]

    func testSplitNeverCutsACharacterAndKeepsEverything() {
        for line in Self.samples {
            for step in 0...20 {
                let (sung, rest) = LyricText.split(line, progress: Double(step) / 20)
                XCTAssertEqual(String(sung) + String(rest), line, "split lost text: \(line)")
                if let first = rest.unicodeScalars.first {
                    let category = first.properties.generalCategory
                    XCTAssertFalse(category == .nonspacingMark || category == .spacingMark || category == .enclosingMark,
                                   "rest starts with a combining mark in \(line) at \(step)")
                    XCTAssertNotEqual(first.value, 0x200D, "split inside an emoji ZWJ sequence: \(line)")
                    XCTAssertFalse((0xFE00...0xFE0F).contains(first.value), "split before a variation selector")
                    XCTAssertFalse((0x1F3FB...0x1F3FF).contains(first.value), "split before a skin tone")
                }
            }
        }
    }

    func testSplitEnds() {
        let line = "다이얼을 돌려"
        XCTAssertEqual(String(LyricText.split(line, progress: 0).sung), "")
        XCTAssertEqual(String(LyricText.split(line, progress: 1).sung), line)
        XCTAssertEqual(String(LyricText.split(line, progress: 0.5).sung), "다이얼", "6 visible syllables, spaces don't count")
        XCTAssertEqual(String(LyricText.split("👩🏽‍🎤🎧", progress: 0.5).sung), "👩🏽‍🎤", "one emoji is one character")
        XCTAssertEqual(String(LyricText.split("غَنِّ", progress: 0.5).sung), "غَ", "letter keeps its vowel mark")
    }

    func testStyledTextKeepsTheExactLine() {
        for line in Self.samples {
            for motion in LyricMotion.allCases {
                let styled = LyricLineView.attributed(line, progress: 0.4, motion: motion, ink: .black)
                XCTAssertEqual(String(styled.characters), line, "\(motion) changed \(line)")
            }
        }
    }

    // MARK: Original language preserved

    func testLyricsKeepTheirOriginalTextAndLanguage() throws {
        let lines = Self.samples.enumerated().map { LyricLine(timeMs: $0.offset * 1000, text: $0.element) }
        let lyrics = Lyrics(lines: lines, isSynced: true, attribution: "test", providerID: "test", language: "mul")
        let back = try JSONDecoder().decode(Lyrics.self, from: JSONEncoder().encode(lyrics))
        XCTAssertEqual(back, lyrics)
        XCTAssertEqual(back.lines.map(\.text).joined().unicodeScalars.map(\.value),
                       Self.samples.joined().unicodeScalars.map(\.value), "scalars changed (normalization?)")
        for (i, sample) in Self.samples.enumerated() {
            let p = LyricsEngine.position(in: lyrics, atMs: i * 1000 + 10, durationMs: 60_000)
            XCTAssertEqual(p.line, sample)
        }
    }

    func testOlderLyricsWithoutLanguageDecode() throws {
        let json = #"{"lines":[{"timeMs":0,"text":"hi"}],"isSynced":true,"attribution":"a","providerID":"p"}"#
        let lyrics = try JSONDecoder().decode(Lyrics.self, from: Data(json.utf8))
        XCTAssertNil(lyrics.language)
    }

    func testLRCInRightToLeftAndCJK() {
        let lrc = "[00:01.00]أدر القرص\n[00:02.50]סובב את הכפתור\n[00:04.00]다이얼을 돌려\n[00:05.00]夜のラジオ"
        let lines = LyricsEngine.parseLRC(lrc)
        XCTAssertEqual(lines.map(\.text), ["أدر القرص", "סובב את הכפתור", "다이얼을 돌려", "夜のラジオ"])
        XCTAssertEqual(lines.map(\.timeMs), [1000, 2500, 4000, 5000])
    }

    func testInternationalDemoSongsHaveLanguages() {
        let expected = ["demo-ar": "ar", "demo-he": "he", "demo-ko": "ko", "demo-ja": "ja", "demo-zh": "zh-Hans", "demo-mixed": "mul"]
        for (id, language) in expected {
            let lyrics = DemoCatalog.lyrics[id]
            XCTAssertEqual(lyrics?.language, language, id)
            XCTAssertTrue(lyrics?.isSynced ?? false, id)
            XCTAssertNotNil(DemoCatalog.tracks.first { $0.id == id }, "\(id) track missing")
        }
        XCTAssertEqual(LyricText.direction(of: DemoCatalog.lyrics["demo-ar"]!.lines[0].text), .rightToLeft)
        XCTAssertEqual(LyricText.direction(of: DemoCatalog.lyrics["demo-he"]!.lines[0].text), .rightToLeft)
    }

    // MARK: Rendering

    /// Every script, in every font and motion, draws visible glyphs (fonts
    /// without a script fall back to the system font instead of drawing
    /// nothing).
    @MainActor
    func testEveryScriptRendersInEveryFont() throws {
        for line in Self.samples {
            for font in ScreenFont.allCases {
                for motion in [LyricMotion.fade, .karaoke, .typewriter] {
                    let view = LyricLineView(line: line, progress: 0.6, motion: motion,
                                             font: font.font(size: 22), ink: .black, songLanguage: "mul")
                        .frame(width: 260, height: 120)
                        .background(Color.white)
                    let renderer = ImageRenderer(content: view)
                    renderer.scale = 2
                    let image = try XCTUnwrap(renderer.cgImage, "\(font) \(line)")
                    XCTAssertGreaterThan(Self.darkPixels(image), 40, "nothing drawn: \(font) \(motion) \(line)")
                }
            }
        }
    }

    /// Right-to-left lines are drawn on the right; left-to-right on the left.
    @MainActor
    func testRightToLeftLinesAlignRight() throws {
        func inkCenterX(_ line: String) throws -> Double {
            let view = LyricLineView(line: line, progress: 1, motion: .none, font: .system(size: 16), ink: .black)
                .frame(width: 400, height: 60)
                .background(Color.white)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 1
            return Self.inkCenterX(try XCTUnwrap(renderer.cgImage))
        }
        XCTAssertGreaterThan(try inkCenterX("שלום"), 0.6, "Hebrew should sit on the right")
        XCTAssertGreaterThan(try inkCenterX("مرحبا"), 0.6, "Arabic should sit on the right")
        XCTAssertLessThan(try inkCenterX("Hello"), 0.4, "English should sit on the left")
    }

    private static func pixels(_ image: CGImage) -> (data: [UInt8], width: Int, height: Int) {
        let w = image.width, h = image.height
        var data = [UInt8](repeating: 255, count: w * h * 4)
        let ctx = CGContext(data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        ctx?.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx?.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx?.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return (data, w, h)
    }

    private static func darkPixels(_ image: CGImage) -> Int {
        let p = pixels(image)
        var count = 0
        for i in stride(from: 0, to: p.data.count, by: 4) where p.data[i] < 128 { count += 1 }
        return count
    }

    private static func inkCenterX(_ image: CGImage) -> Double {
        let p = pixels(image)
        var sum = 0.0, count = 0.0
        for y in 0..<p.height {
            for x in 0..<p.width where p.data[(y * p.width + x) * 4] < 128 {
                sum += Double(x); count += 1
            }
        }
        return count == 0 ? 0.5 : sum / count / Double(p.width)
    }
}
