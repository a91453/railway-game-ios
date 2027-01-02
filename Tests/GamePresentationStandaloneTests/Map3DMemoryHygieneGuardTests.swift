import Foundation
import XCTest

/// Decision 2601: static source guards for iOS 3D/2D memory hygiene fixes
/// (`IOS-M4` full-screen cover pause and train garage teardown, `IOS-M6`
/// 8-bit standard-range photo crediting inside `autoreleasepool`, and `IOS-M2`
/// 2D MapLibre ambient-cache trim on memory warnings). The iOS app views are
/// outside SwiftPM, so these guards verify the source contracts on Linux and
/// macOS alike.
final class Map3DMemoryHygieneGuardTests: XCTestCase {
    private static let views = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("RailwayGameApp/Views")

    private static func readView(_ relativePath: String) throws -> String {
        try String(contentsOf: views.appendingPathComponent(relativePath), encoding: .utf8)
    }

    /// Extracts the brace-delimited body of the first declaration starting
    /// with `signature` in `source` (excluding comments/strings only lightly;
    /// sufficient for Swift declarations without unbalanced braces in strings).
    private static func declarationBody(startingWith signature: String, in source: String) -> String? {
        guard let start = source.range(of: signature) else { return nil }
        guard let openBrace = source[start.upperBound...].firstIndex(of: "{") else { return nil }
        var depth = 0
        var idx = openBrace
        while idx < source.endIndex {
            let ch = source[idx]
            if ch == "{" {
                depth += 1
            } else if ch == "}" {
                depth -= 1
                if depth == 0 {
                    return String(source[openBrace...idx])
                }
            }
            idx = source.index(after: idx)
        }
        return nil
    }

    private static func creditedMemoryHygieneIssues(in source: String) -> [String] {
        guard let body = declarationBody(startingWith: "static func credited(", in: source) else {
            return ["missing credited(_:_:) declaration"]
        }
        var issues: [String] = []
        if !body.contains("autoreleasepool") {
            issues.append("missing autoreleasepool")
        }
        guard let rangePos = body.range(of: "format.preferredRange = .standard") else {
            issues.append("missing format.preferredRange = .standard")
            return issues
        }
        if let rendererPos = body.range(of: "UIGraphicsImageRenderer("), rangePos.lowerBound > rendererPos.lowerBound {
            issues.append("preferredRange set after UIGraphicsImageRenderer creation")
        }
        return issues
    }

    // MARK: - IOS-M4: Map3DPreviewScreen pauses under all full-screen covers

    func testMap3DPreviewScreenPausesForStationCutawayAndMenuFullScreenCovers() throws {
        let source = try Self.readView("Map3D/Map3DPreviewScreen.swift")
        XCTAssertTrue(
            source.contains("isHidden: isHiddenByFullScreenCover"),
            "Map3DPreviewScreen must wire Map3DView.isHidden through isHiddenByFullScreenCover"
        )
        XCTAssertFalse(
            source.contains("isHidden: map3DScreen.showsStationCutaway,"),
            "Map3DView.isHidden must not check only showsStationCutaway"
        )

        let hiddenBody = try XCTUnwrap(Self.declarationBody(startingWith: "private var isHiddenByFullScreenCover: Bool", in: source))
        for flag in ["map3DScreen.showsStationCutaway", "showsMenuCover", "isMenuCoverPresented"] {
            XCTAssertTrue(hiddenBody.contains(flag), "isHiddenByFullScreenCover must check \(flag)")
        }

        let menuCoverBody = try XCTUnwrap(Self.declarationBody(startingWith: "private var showsMenuCover: Bool", in: source))
        XCTAssertTrue(menuCoverBody.contains("map3DScreen.showsTrainGarage"))
        XCTAssertTrue(menuCoverBody.contains("map3DScreen.cityPreview != nil"))
    }

    // MARK: - IOS-M6: credited(_:_:) forces 8-bit standard range in autoreleasepool

    func testCreditedPhotoUsesStandard8BitRangeInsideAutoreleasepool() throws {
        let source = try Self.readView("Map3D/Map3DPreviewScreen.swift")
        XCTAssertEqual(Self.creditedMemoryHygieneIssues(in: source), [])
    }

    func testCreditedGuardCatchesMissingStandardRangeOrAutoreleasepool() {
        let missingBoth = """
            static func credited(_ image: UIImage, _ credit: String) -> UIImage {
                let format = UIGraphicsImageRendererFormat()
                return UIGraphicsImageRenderer(size: image.size, format: format).image { _ in }
            }
            """
        XCTAssertEqual(
            Self.creditedMemoryHygieneIssues(in: missingBoth),
            ["missing autoreleasepool", "missing format.preferredRange = .standard"]
        )

        let wrongOrder = """
            static func credited(_ image: UIImage, _ credit: String) -> UIImage {
                return autoreleasepool {
                    let format = UIGraphicsImageRendererFormat()
                    let img = UIGraphicsImageRenderer(size: image.size, format: format).image { _ in }
                    format.preferredRange = .standard
                    return img
                }
            }
            """
        XCTAssertEqual(
            Self.creditedMemoryHygieneIssues(in: wrongOrder),
            ["preferredRange set after UIGraphicsImageRenderer creation"]
        )
    }

    // MARK: - IOS-M4: TrainShowcaseStage actively tears down second Map3DMetalView

    func testTrainShowcaseStageDismantleClearsChunksPausesAndReleasesDrawables() throws {
        let source = try Self.readView("Map3D/TrainShowcaseScreen.swift")
        let body = try XCTUnwrap(Self.declarationBody(startingWith: "static func dismantleUIView(", in: source))
        for required in [
            "coordinator.turn(false)",
            "cameraLink?.attach(nil)",
            "view.trains = nil",
            "view.remove([Self.groundKey])",
            "view.setFramePacing(coveredBySheet: false, hidden: true, isPaused: true, isDriving: false)",
            "view.isPaused = true",
            "view.releaseDrawables()",
        ] {
            XCTAssertTrue(body.contains(required), "TrainShowcaseStage.dismantleUIView must perform \(required)")
        }

        let removePos = try XCTUnwrap(body.range(of: "view.remove([Self.groundKey])"))
        let pacingPos = try XCTUnwrap(body.range(of: "view.setFramePacing("))
        let releasePos = try XCTUnwrap(body.range(of: "view.releaseDrawables()"))
        XCTAssertLessThan(
            removePos.lowerBound, pacingPos.lowerBound,
            "remove chunks before switching pacing to hidden so hidden-state retired-buffer flushes drain them"
        )
        XCTAssertLessThan(
            pacingPos.lowerBound, releasePos.lowerBound,
            "pause frame pacing before releasing Metal drawables"
        )
    }

    // MARK: - IOS-M2: FollowingMapLibreView trims ambient cache on memory warning

    func testFollowingMapLibreViewObservesMemoryWarningClearsAmbientCacheAndRemovesObserverInDeinit() throws {
        let source = try Self.readView("OSMMapBackground.swift")
        let classStart = try XCTUnwrap(source.range(of: "final class FollowingMapLibreView: MLNMapView"))
        let classSource = String(source[classStart.lowerBound...])

        let initBody = try XCTUnwrap(Self.declarationBody(startingWith: "override init(frame: CGRect)", in: classSource))
        XCTAssertTrue(
            initBody.contains("UIApplication.didReceiveMemoryWarningNotification"),
            "FollowingMapLibreView.init must observe UIApplication.didReceiveMemoryWarningNotification"
        )
        XCTAssertTrue(
            initBody.contains("#selector(handleMemoryWarning)"),
            "FollowingMapLibreView.init must register handleMemoryWarning selector"
        )
        XCTAssertTrue(
            initBody.contains("[weak self]"),
            "StyleObserver closure must keep [weak self] so FollowingMapLibreView.deinit can run"
        )

        let deinitBody = try XCTUnwrap(Self.declarationBody(startingWith: "deinit", in: classSource))
        XCTAssertTrue(
            deinitBody.contains("NotificationCenter.default.removeObserver"),
            "FollowingMapLibreView.deinit must remove its NotificationCenter observer"
        )
        XCTAssertTrue(
            deinitBody.contains("UIApplication.didReceiveMemoryWarningNotification"),
            "FollowingMapLibreView.deinit must remove only its memory-warning observer without stripping MLNMapView internals"
        )

        let handlerBody = try XCTUnwrap(Self.declarationBody(startingWith: "@objc private func handleMemoryWarning()", in: classSource))
        XCTAssertTrue(
            handlerBody.contains("MLNOfflineStorage.shared.clearAmbientCache(completionHandler:"),
            "handleMemoryWarning must clear MapLibre ambient cache"
        )
        XCTAssertFalse(
            handlerBody.contains("completionHandler: nil"),
            "MapLibre 7.1.0 declares clearAmbientCacheWithCompletionHandler as nonnull in Swift 6; pass an empty closure, not nil"
        )
    }
}
