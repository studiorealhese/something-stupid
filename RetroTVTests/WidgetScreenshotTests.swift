import SwiftUI
import XCTest
@testable import RetroTV

/// Renders the real widget tile (`WidgetTileView`, the same view the widget
/// extension draws) for every device on a dark Home Screen-like background,
/// and keeps the pictures as test attachments so the look can be reviewed
/// before any build. Sizes are iPhone Pro Max widget sizes in points.
@MainActor
final class WidgetScreenshotTests: XCTestCase {
    static let small = CGSize(width: 170, height: 170)
    static let medium = CGSize(width: 364, height: 170)
    static let large = CGSize(width: 364, height: 382)
    static let extraLarge = CGSize(width: 715, height: 330)   // iPad only

    static func size(_ family: WidgetSize) -> CGSize {
        switch family {
        case .small: return small
        case .medium: return medium
        case .large: return large
        case .extraLarge: return extraLarge
        }
    }
    static let corner: CGFloat = 23
    static let gap: CGFloat = 22

    override func setUp() {
        super.setUp()
        ArtImage.maxPixels = 720   // draw art the way the widget extension does
    }

    override func tearDown() {
        ArtImage.maxPixels = nil
        super.tearDown()
    }

    func testSmallWidgetsEveryDevice() throws {
        try sheet("widgets-small", family: .small, skins: DeviceSkin.ordered.filter { $0.family == .square }, columns: 2)
        try sheet("widgets-small-wide-devices", family: .small, skins: DeviceSkin.ordered.filter { $0.family == .wide }, columns: 2)
    }

    func testMediumWidgetsEveryDevice() throws {
        try sheet("widgets-medium", family: .medium, skins: DeviceSkin.ordered.filter { $0.family == .wide }, columns: 1)
        try sheet("widgets-medium-square-devices", family: .medium, skins: DeviceSkin.ordered.filter { $0.family == .square }, columns: 1)
    }

    /// Old look (device in a white box) beside the new full-bleed tile.
    func testBeforeAndAfter() throws {
        let pairs: [(DeviceSkin, WidgetSize)] = [(DeviceSkinID.dualRedNavy.skin, .medium), (DeviceSkinID.pocketPink.skin, .small)]
        let view = Self.homeScreen {
            VStack(alignment: .leading, spacing: Self.gap) {
                ForEach(pairs.indices, id: \.self) { i in
                    HStack(spacing: Self.gap) {
                        Self.labelled("before") { Self.tile(pairs[i].0, family: pairs[i].1, oldWhiteBox: true) }
                        Self.labelled("after") { Self.tile(pairs[i].0, family: pairs[i].1) }
                    }
                }
            }
        }
        try attach(view, name: "widgets-before-after")
    }

    /// Lyrics on the widget (original test lines, never real lyrics) in a
    /// few of the original lyric styles, and a photo on the screen.
    func testLyricsAndPhotoWidgets() throws {
        var draft = ScreenContent(kind: .song, title: "Midnight Tape", subtitle: "Demo Artist", isPlaying: true)
        draft.lyricLine = "we left the radio on all night"
        draft.nextLyricLine = "and the city hummed along"
        draft.lineProgress = 0.55
        let song = draft
        let cases: [(DeviceSkinID, WidgetSize, LyricsPreset)] = [
            (.dualRedNavy, .medium, .classicKaraoke), (.dualClearPink, .medium, .neon),
            (.pocketPink, .small, .handwritten), (.crtSilver, .small, .softCinematic),
        ]
        let lyrics = Self.homeScreen {
            VStack(alignment: .leading, spacing: Self.gap) {
                ForEach(cases.indices, id: \.self) { i in
                    Self.labelled("lyrics · \(cases[i].2.displayName)") {
                        Self.tile(cases[i].0.skin, family: cases[i].1, content: song, style: .lyrics,
                                  lyricsStyle: .defaults(for: cases[i].2))
                    }
                }
            }
        }
        try attach(lyrics, name: "widgets-lyrics")

        let photos: [(DeviceSkinID, WidgetSize, ScreenStyle)] = [
            (.dualRedNavy, .medium, .photo), (.pocketPink, .small, .photo), (.crtBlack, .small, .song),
        ]
        let photoSheet = Self.homeScreen {
            VStack(alignment: .leading, spacing: Self.gap) {
                ForEach(photos.indices, id: \.self) { i in
                    Self.labelled(photos[i].2 == .photo ? "photo style" : "photo background") {
                        Self.tile(photos[i].0.skin, family: photos[i].1, content: song, style: photos[i].2,
                                  backdrop: .photo, photo: Self.photo)
                    }
                }
            }
        }
        try attach(photoSheet, name: "widgets-photos")
    }

    /// The large size: square devices fill it; wide ones sit on top of a big
    /// screen showing lyrics. Plus the iPad-only extra large.
    func testLargeAndExtraLargeWidgets() throws {
        try sheet("widgets-large", family: .large, skins: DeviceSkin.ordered.filter { $0.family == .square }, columns: 2)
        let song = Self.lyricSong
        let wide = Self.homeScreen {
            VStack(alignment: .leading, spacing: Self.gap) {
                ForEach(Array(stride(from: 0, to: 6, by: 2)), id: \.self) { r in
                    HStack(spacing: Self.gap) {
                        ForEach(DeviceSkin.ordered.filter { $0.family == .wide }[r..<r + 2]) { skin in
                            Self.labelled(skin.name + " · lyrics") {
                                Self.tile(skin, family: .large, content: song, style: .lyrics,
                                          lyricsStyle: .defaults(for: .classicKaraoke))
                            }
                        }
                    }
                }
            }
        }
        try attach(wide, name: "widgets-large-wide-devices")
        let xl = Self.homeScreen {
            VStack(alignment: .leading, spacing: Self.gap) {
                Self.labelled("Extra large (iPad) · Red & Navy") { Self.tile(DeviceSkinID.dualRedNavy.skin, family: .extraLarge) }
                Self.labelled("Extra large (iPad) · Pink Pocket") { Self.tile(DeviceSkinID.pocketPink.skin, family: .extraLarge) }
            }
        }
        try attach(xl, name: "widgets-extra-large-ipad")
    }

    /// Lock Screen widgets, drawn white over a dark photo-like background the
    /// way iOS tints them.
    func testLockScreenWidgets() throws {
        let song = Self.lyricSong
        var plain = song
        plain.lyricLine = nil
        plain.nextLyricLine = nil
        let noLyrics = plain
        let view = Self.homeScreen {
            VStack(alignment: .leading, spacing: 18) {
                Text("9:41").font(.system(size: 80, weight: .semibold, design: .rounded)).foregroundStyle(.white)
                HStack(spacing: 14) {
                    LockScreenWidgetView(kind: .circular, content: song).frame(width: 76, height: 76)
                    LockScreenWidgetView(kind: .rectangular, content: song).frame(width: 172, height: 76)
                }
                Self.labelled("lyric line playing") { EmptyView() }
                HStack(spacing: 14) {
                    LockScreenWidgetView(kind: .circular, content: noLyrics).frame(width: 76, height: 76)
                    LockScreenWidgetView(kind: .rectangular, content: noLyrics).frame(width: 172, height: 76)
                }
                Self.labelled("song without lyrics") { EmptyView() }
                LockScreenWidgetView(kind: .inline, content: song).frame(width: 260, height: 26, alignment: .leading)
                LockScreenWidgetView(kind: .inline, content: noLyrics).frame(width: 260, height: 26, alignment: .leading)
                Self.labelled("inline (above the clock)") { EmptyView() }
            }
            .foregroundStyle(.white)
        }
        try attach(view, name: "widgets-lock-screen")
    }

    static let lyricSong: ScreenContent = {
        var c = ScreenContent(kind: .song, title: "Midnight Tape", subtitle: "Demo Artist", isPlaying: true)
        c.lyricLine = "we left the radio on all night"
        c.nextLyricLine = "and the city hummed along"
        c.lineProgress = 0.55
        return c
    }()

    /// Two ways for the wide consoles to fill the medium tile: A grows them
    /// to the edges (the side grips are cut a little), B keeps the whole
    /// console with the shell colour around it.
    func testWideConsoleOptions() throws {
        let wide = DeviceSkin.ordered.filter { $0.family == .wide }
        let view = Self.homeScreen {
            VStack(alignment: .leading, spacing: Self.gap) {
                ForEach(wide) { skin in
                    HStack(spacing: Self.gap) {
                        Self.labelled("A · " + skin.name) { Self.tile(skin, family: .medium) }
                        Self.labelled("B · " + skin.name) { Self.tile(skin, family: .medium, wideZoom: 1) }
                    }
                }
            }
        }
        try attach(view, name: "widgets-wide-options")
    }

    /// The Studio preview as in the app (Ice screen colour, nothing playing),
    /// to check the screen glass on every square device.
    func testStudioScreens() throws {
        var look = DeviceLook()
        look.palette = .ice
        let idle = ScreenContent.idle
        let screenLook = look
        let view = Self.homeScreen {
            VStack(spacing: Self.gap) {
                ForEach(Array(stride(from: 0, to: 8, by: 2)), id: \.self) { r in
                    HStack(spacing: Self.gap) {
                        ForEach(DeviceSkin.ordered.filter { $0.family == .square }[r..<r + 2]) { skin in
                            Self.labelled(skin.name) {
                                SkinDeviceView(skin: skin) { index, size in
                                    DeviceScreenView(content: idle, look: screenLook, index: index, size: size)
                                }
                                .frame(width: 300, height: 300)
                            }
                        }
                    }
                }
            }
            .background(Color.white)
        }
        try attach(view, name: "studio-screens-glass")
    }

    // MARK: Drawing

    private func sheet(_ name: String, family: WidgetSize, skins: [DeviceSkin], columns: Int) throws {
        let rows = stride(from: 0, to: skins.count, by: columns).map { Array(skins[$0..<min($0 + columns, skins.count)]) }
        let view = Self.homeScreen {
            VStack(alignment: .leading, spacing: Self.gap) {
                ForEach(rows.indices, id: \.self) { r in
                    HStack(spacing: Self.gap) {
                        ForEach(rows[r]) { skin in
                            Self.labelled(skin.name) { Self.tile(skin, family: family) }
                        }
                    }
                }
            }
        }
        try attach(view, name: name)
    }

    @ViewBuilder
    private static func tile(_ skin: DeviceSkin, family: WidgetSize, oldWhiteBox: Bool = false,
                             content: ScreenContent = ScreenContent(kind: .song, title: "Midnight Tape", subtitle: "Demo Artist", isPlaying: true),
                             style: ScreenStyle? = nil, lyricsStyle: LyricsStyle? = nil,
                             backdrop: ScreenBackdrop? = nil, photo: CGImage? = nil,
                             wideZoom: CGFloat? = nil) -> some View {
        let size = Self.size(family)
        let look = Self.look(skin, style: style, backdrop: backdrop)
        Group {
            if oldWhiteBox {
                // What 0.1.0 drew: the device fitted inside a white tile.
                SkinDeviceView(skin: skin, stickers: []) { index, size in
                    DeviceScreenView(content: content, look: .starter(for: skin.id), index: index, size: size,
                                     artwork: Self.artwork)
                }
                .padding(skin.family == .wide && !family.isWide ? 6 : 0)
                .frame(width: size.width, height: size.height)
                .background(Color.white)
            } else {
                WidgetTileView(family: family, skin: skin, look: look, content: content,
                               artwork: Self.artwork, photo: photo, lyricsStyle: lyricsStyle, wideZoom: wideZoom)
                    .frame(width: size.width, height: size.height)
                    .background(WidgetTileView.tileBackground(for: skin))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Self.corner, style: .continuous))
    }

    private static func look(_ skin: DeviceSkin, style: ScreenStyle?, backdrop: ScreenBackdrop?) -> DeviceLook {
        var look = DeviceLook.starter(for: skin.id)
        if let style { look.style = style }
        if let backdrop { look.backdrop = backdrop }
        return look
    }

    private static func labelled<V: View>(_ text: String, @ViewBuilder _ v: () -> V) -> some View {
        VStack(spacing: 6) {
            v()
            Text(text).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
        }
    }

    private static func homeScreen<V: View>(@ViewBuilder _ v: () -> V) -> some View {
        v()
            .padding(28)
            .background(LinearGradient(colors: [Color(white: 0.16), Color(red: 0.12, green: 0.08, blue: 0.10), Color(white: 0.05)],
                                       startPoint: .top, endPoint: .bottom))
    }

    private func attach<V: View>(_ view: V, name: String) throws {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 3
        let image = try XCTUnwrap(renderer.uiImage, name)
        XCTAssertGreaterThan(image.size.width, 100, name)
        let attachment = XCTAttachment(image: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// An original stand-in "photo" (sky, sun, hills): no real picture.
    static let photo: CGImage? = {
        let size = CGSize(width: 400, height: 300)
        let image = UIGraphicsImageRenderer(size: size).image { ctx in
            let c = ctx.cgContext
            let sky = [UIColor(red: 1, green: 0.72, blue: 0.55, alpha: 1).cgColor, UIColor(red: 0.55, green: 0.45, blue: 0.85, alpha: 1).cgColor] as CFArray
            c.drawLinearGradient(CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: sky, locations: [0, 1])!,
                                 start: CGPoint(x: 0, y: size.height), end: .zero, options: [])
            UIColor(red: 1, green: 0.9, blue: 0.6, alpha: 1).setFill()
            c.fillEllipse(in: CGRect(x: 240, y: 60, width: 90, height: 90))
            UIColor(red: 0.25, green: 0.2, blue: 0.4, alpha: 1).setFill()
            c.fillEllipse(in: CGRect(x: -80, y: 200, width: 360, height: 220))
            UIColor(red: 0.35, green: 0.25, blue: 0.5, alpha: 1).setFill()
            c.fillEllipse(in: CGRect(x: 160, y: 220, width: 360, height: 200))
        }
        return image.cgImage
    }()

    /// Original placeholder cover art (a soft gradient), no real album art.
    static let artwork: CGImage? = {
        let size = CGSize(width: 200, height: 200)
        let image = UIGraphicsImageRenderer(size: size).image { ctx in
            let colors = [UIColor(red: 0.98, green: 0.62, blue: 0.78, alpha: 1).cgColor,
                          UIColor(red: 0.35, green: 0.30, blue: 0.75, alpha: 1).cgColor] as CFArray
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
            ctx.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
        }
        return image.cgImage
    }()
}
