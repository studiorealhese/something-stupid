import XCTest
@testable import RetroTV

/// V3 devices share the 1200 × 1200 canvas: screens must sit inside their art,
/// inside the canvas, and inside the widget crop.
final class DeviceGeometryTests: XCTestCase {
    private let canvas = CGRect(origin: .zero, size: TVCanvasSpec.canvasSize)

    func testEveryDeviceFitsTheCanvas() {
        for device in DeviceID.allCases {
            for g in [DeviceGeometry.stage(device), DeviceGeometry.widget(device)] {
                XCTAssertTrue(canvas.contains(g.screenRect), "\(device) screen outside the canvas: \(g.screenRect)")
                if device.isRaster {
                    XCTAssertTrue(g.artRect.insetBy(dx: -1, dy: -1).contains(g.screenRect), "\(device) screen outside its art")
                    XCTAssertTrue(canvas.insetBy(dx: -1, dy: -1).contains(g.artRect), "\(device) art outside the canvas")
                }
                for size in TVWidgetSize.allCases {
                    let region = g.widgetRegion(for: size)
                    XCTAssertTrue(region.insetBy(dx: -1, dy: -1).contains(g.screenRect), "\(device) \(size) widget crops the screen")
                }
            }
        }
    }

    func testLayeredTVKeepsItsGeometry() {
        let g = DeviceGeometry.stage(.studio)
        XCTAssertEqual(g.screenRect, TVCanvasSpec.screenBounds)
        XCTAssertEqual(g.screenDesignSize, TVCanvasSpec.screenDesignSize)
        XCTAssertEqual(g.widgetRegion(for: .small), TVCanvasSpec.widgetRegion(for: .small))
    }

    func testScreenLayoutKeepsTheScreenAspect() {
        for device in DeviceID.allCases where device.isRaster {
            let g = DeviceGeometry.stage(device)
            let design = g.screenDesignSize
            XCTAssertEqual(design.width / design.height, g.screenRect.width / g.screenRect.height, accuracy: 0.01, "\(device)")
            XCTAssertEqual(design.width * g.screenContentScale, g.screenRect.width, accuracy: 0.5)
        }
    }

    func testGlossyHasADrawerAndDialConsolesGetANativeDrawer() {
        let glossy = DeviceGeometry.stage(.glossy)
        XCTAssertNotNil(glossy.drawerRect)
        XCTAssertNotNil(glossy.knobRect)
        XCTAssertGreaterThan(glossy.drawerRect!.minY, glossy.screenRect.maxY, "the drawer is below the screen")
        for device in [DeviceID.crt, .arcade, .handheld, .flip, .pager, .music] {
            let g = DeviceGeometry.stage(device)
            XCTAssertNotNil(g.nativeDrawerRect, "\(device)")
            XCTAssertTrue(canvas.contains(g.nativeDrawerRect!), "\(device) drawer outside the canvas")
            XCTAssertNil(DeviceGeometry.widget(device).nativeDrawerRect, "no drawer in the widget")
        }
    }

    func testOldSavesDecodeToTheGlossyTVAndKeepTheirStickers() throws {
        let json = #"{"bodyColor":{"red":1,"green":1,"blue":1},"shape":"cat","canvasVersion":2,"decorations":[]}"#
        let appearance = try JSONDecoder().decode(TVAppearance.self, from: Data(json.utf8))
        XCTAssertEqual(appearance.device, .glossy)
        XCTAssertEqual(appearance.shape, .cat)
        var studio = appearance
        studio.device = .studio
        let round = try JSONDecoder().decode(TVAppearance.self, from: JSONEncoder().encode(studio))
        XCTAssertEqual(round.device, .studio)
    }

    func testWidgetStateWithoutDeviceStillDecodes() throws {
        var state = WidgetState()
        state.device = .arcade
        let data = try JSONEncoder().encode(state)
        XCTAssertEqual(try JSONDecoder().decode(WidgetState.self, from: data).device, .arcade)
        state.device = nil
        XCTAssertNil(try JSONDecoder().decode(WidgetState.self, from: JSONEncoder().encode(state)).device)
    }
}
