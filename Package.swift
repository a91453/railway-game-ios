// swift-tools-version: 6.0
import PackageDescription

// Decision 544: on Linux (CI and the cloud sessions) GameCore and its tests
// build with -O, even in the debug configuration `swift build` and
// `swift test` use. Debug code ran the long simulations and the property
// campaigns' reference models about ten times slower; GamePresentation
// stays unoptimized there, as -O costs it more build time than it saves.
// -O keeps every check the tests rely on (preconditions, overflow traps,
// XCTest's assertions; the package has no assert or #if DEBUG).
//
// Decision 624: Xcode's builds of the app for iOS optimize GameCore and
// GamePresentation in the Debug configuration too (the app references
// this package by path, so its unsafe flags apply). The Debug app on the
// Simulator, which the UI tests and the website's screenshots run, opened
// a demo at 07:00 and stood still for seconds; Release was already -O.
let core: [SwiftSetting] = [.unsafeFlags(["-O"], .when(platforms: [.linux, .iOS]))]
let presentation: [SwiftSetting] = [.unsafeFlags(["-O"], .when(platforms: [.iOS]))]
let coreTests: [SwiftSetting] = [.unsafeFlags(["-O"], .when(platforms: [.linux]))]

let package = Package(
    name: "RailwayGame",
    platforms: [
        // Decision 676. A string, not `.v26`: tools version 6.0 has no such case.
        .iOS("26.0"),
        .macOS(.v14),
    ],
    products: [
        .library(name: "GameCore", targets: ["GameCore"]),
        .library(name: "GamePresentation", targets: ["GamePresentation"]),
        // Decision 1117: GameCore behind a C interface, the library the
        // Android app loads (Android/, tools/android-probe/build-jnilibs.sh).
        .library(name: "GameCoreC", type: .dynamic, targets: ["GameCoreC"]),
    ],
    targets: [
        .target(name: "GameCore", swiftSettings: core),
        // Decision 1366: shared pure-Swift metric quad-track layout, static
        // geometry solver, and per-car vehicle pose (GameCore-only; zero
        // Foundation / UIKit / Metal / ICU) shared by iOS and Android.
        .target(name: "Map3DTrackLayout", dependencies: ["GameCore"]),
        // Decision 1220: generated Base64 3D mesh data separated from
        // GamePresentation so editing presentation code does not recompile
        // ~239k lines of static mesh strings.
        // Decision 2367: `Packs` holds meshes as binary `M3MP` packs, read in
        // place through `Bundle.module` (Map3DMeshPack).
        .target(name: "Map3DMeshData", resources: [.copy("Packs")]),
        // Decision 415's amendment: the next build's news, a text file each,
        // read by WhatsNewTests and moved into the code at a release.
        // Decision 1228: five-language common cab announcer audio phrases (87 `.m4a`
        // files) bundled in `GamePresentation` so both SPM tests and the iOS app
        // resolve them cleanly through `Bundle.module`.
        // Decision 1240: Taiwan real station-name `.m4a` clips (1,034 files)
        // bundled under `Resources/CabStations` via `Bundle.module`.
        // Decision 2483: leaf module holding `DisplayLanguage`,
        // `DisplayTextTemplate`, `TranslationTable` and the Japanese shards
        // (GamePresentation split Phase 1). Kept under
        // `Sources/GamePresentation/Translations` so CI tiering, release-notes
        // fast lane, translation tools and cross-platform checks keep their
        // existing paths.
        .target(
            name: "GameText",
            path: "Sources/GamePresentation/Translations",
            swiftSettings: presentation
        ),
        // Decision 2508: what every 3D model and landmark is built on (the
        // mesh, the colours, a landmark's registration), GamePresentation
        // split Phase 3b. Under `Sources/GamePresentation/Map3DKit` for the
        // reasons GameText is under `Translations`.
        .target(
            name: "Map3DKit",
            dependencies: ["Map3DMeshData"],
            path: "Sources/GamePresentation/Map3DKit",
            swiftSettings: presentation
        ),
        .target(
            name: "GamePresentation",
            dependencies: ["GameText", "Map3DKit", "GameCore", "Map3DTrackLayout", "Map3DMeshData"],
            exclude: ["WhatsNewNext", "Translations", "Map3DKit"],
            resources: [.copy("Resources/CabAnnouncer"), .copy("Resources/CabStations")],
            swiftSettings: presentation
        ),
        // Decision 260: the game with no screen, for tools (`swift run GameSim --help`).
        .executableTarget(name: "GameSim", dependencies: ["GamePresentation"]),
        // Decision 1117: the C interface (`@c`), and on Android the JNI
        // functions Kotlin calls, which is C and needs the NDK's jni.h.
        .target(name: "GameCoreJNI"),
        .target(
            name: "GameCoreC",
            dependencies: ["GameCore", "Map3DTrackLayout", .target(name: "GameCoreJNI", condition: .when(platforms: [.android]))],
            swiftSettings: core
        ),
        .testTarget(name: "GameCoreCTests", dependencies: ["GameCoreC", "GamePresentation"]),
        .testTarget(name: "GameCoreTests", dependencies: ["GameCore"], swiftSettings: coreTests),
        // Decision 1967: GamePresentation's tests are two targets. On Linux
        // SwiftPM writes one test_entry_point.swift a target, and type-checking
        // it took 14 to 16 GB at 1,568 classes (about 2.7 GB at 800): keep each
        // under 1,000 classes. A test file that uses no other test file's
        // helpers goes in the second.
        .testTarget(name: "GamePresentationTests", dependencies: ["GamePresentation", "GameText"]),
        .testTarget(name: "GamePresentationStandaloneTests", dependencies: ["GamePresentation", "GameText"]),
    ]
)
