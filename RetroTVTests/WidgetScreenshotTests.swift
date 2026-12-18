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
        let pairs: [(DeviceSkin, BlendFamily)] = [(DeviceSkinID.dualRedNavy.skin, .medium), (DeviceSkinID.pocketPink.skin, .small)]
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

    // MARK: Drawing

    private func sheet(_ name: String, family: BlendFamily, skins: [DeviceSkin], columns: Int) throws {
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
    private static func tile(_ skin: DeviceSkin, family: BlendFamily, oldWhiteBox: Bool = false) -> some View {
        let size = family == .small ? Self.small : Self.medium
        let content = ScreenContent(kind: .song, title: "Midnight Tape", subtitle: "Demo Artist", isPlaying: true)
        Group {
            if oldWhiteBox {
                // What 0.1.0 drew: the device fitted inside a white tile.
                SkinDeviceView(skin: skin, stickers: []) { index, size in
                    DeviceScreenView(content: content, look: .starter(for: skin.id), index: index, size: size,
                                     artwork: Self.artwork)
                }
                .padding(skin.family == .wide && family == .small ? 6 : 0)
                .frame(width: size.width, height: size.height)
                .background(Color.white)
            } else {
                WidgetTileView(family: family, skin: skin, look: .starter(for: skin.id), content: content,
                               artwork: Self.artwork)
                    .frame(width: size.width, height: size.height)
                    .background(WidgetTileView.tileBackground(for: skin))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Self.corner, style: .continuous))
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
