import Foundation
@testable import GamePresentation
import XCTest

// Decisions 1836 and 1844. Guards around testing purchases without real money:
//
// 1. The local store file Xcode's Run uses (`.storekit`) is named by the
//    scheme's Debug Run alone, and is in no target of the project.
// 2. A purchase cached under one store environment unlocks nothing in another,
//    and no save is closed over it.
// 3. Xcode's local store numbers its transactions from 0, and buying there
//    works; the same 0 from the sandbox or the App Store is still refused.
//
// Each guard also judges a deliberate violation, which it must report.

// MARK: - The project file

/// Just enough of the old-style property list a `project.pbxproj` is
/// (Foundation reads that format on Apple platforms only).
private struct ProjectFileParser {
    struct Malformed: Error { var offset: Int }

    private let bytes: [UInt8]
    private var at = 0

    /// The project's `objects`, by identifier.
    static func objects(of text: String) throws -> [String: [String: Any]] {
        var parser = ProjectFileParser(bytes: Array(text.utf8))
        let root = try parser.value() as? [String: Any]
        guard let objects = root?["objects"] as? [String: Any] else { throw Malformed(offset: 0) }
        return objects.compactMapValues { $0 as? [String: Any] }
    }

    private init(bytes: [UInt8]) { self.bytes = bytes }

    private func peek(_ ahead: Int = 0) -> UInt8? { at + ahead < bytes.count ? bytes[at + ahead] : nil }

    private mutating func skipBlanksAndComments() {
        while let byte = peek() {
            if byte == UInt8(ascii: "/"), peek(1) == UInt8(ascii: "/") {
                while let next = peek(), next != UInt8(ascii: "\n") { at += 1 }
            } else if byte == UInt8(ascii: "/"), peek(1) == UInt8(ascii: "*") {
                at += 2
                while peek() != nil, !(peek() == UInt8(ascii: "*") && peek(1) == UInt8(ascii: "/")) { at += 1 }
                at += 2
            } else if byte == UInt8(ascii: " ") || (9...13).contains(byte) {
                at += 1
            } else {
                return
            }
        }
    }

    private mutating func take(_ character: Unicode.Scalar) throws {
        skipBlanksAndComments()
        guard peek() == UInt8(ascii: character) else { throw Malformed(offset: at) }
        at += 1
    }

    private mutating func isNext(_ character: Unicode.Scalar) -> Bool {
        skipBlanksAndComments()
        return peek() == UInt8(ascii: character)
    }

    private mutating func value() throws -> Any {
        if isNext("{") {
            try take("{")
            var dictionary: [String: Any] = [:]
            while !isNext("}") {
                let key = try string()
                try take("=")
                dictionary[key] = try value()
                try take(";")
            }
            try take("}")
            return dictionary
        }
        if isNext("(") {
            try take("(")
            var array: [Any] = []
            while !isNext(")") {
                array.append(try value())
                if isNext(",") { try take(",") }
            }
            try take(")")
            return array
        }
        return try string()
    }

    private mutating func string() throws -> String {
        var collected: [UInt8] = []
        if isNext("\"") {
            at += 1
            while let byte = peek(), byte != UInt8(ascii: "\"") {
                if byte == UInt8(ascii: "\\") { at += 1 }
                guard let kept = peek() else { break }
                collected.append(kept)
                at += 1
            }
            try take("\"")
        } else {
            while let byte = peek(), byte > UInt8(ascii: " "), !Array("{}()=;,\"".utf8).contains(byte) {
                collected.append(byte)
                at += 1
            }
            guard !collected.isEmpty else { throw Malformed(offset: at) }
        }
        return String(decoding: collected, as: UTF8.self)
    }
}

@MainActor
final class AppStoreSandboxGuardTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private static let storeFile = "StoreKit/RailwayGame.storekit"

    private func read(_ path: String) throws -> String {
        try String(contentsOf: Self.root.appendingPathComponent(path), encoding: .utf8)
    }

    // MARK: Guard 1: the store file is in no target

    private func mentionsStoreFile(_ text: String) -> Bool {
        text.lowercased().contains("storekit/") || text.lowercased().contains(".storekit")
    }

    /// Every way a target of the project could carry the store file, as
    /// "target: how". Names in comments count for nothing: identifiers are
    /// followed from the target to the file.
    private func targetsCarryingStoreFile(_ project: String) throws -> [String] {
        let objects = try ProjectFileParser.objects(of: project)

        /// Whether the object is the store file, its folder, or a group with either.
        func isStoreFile(_ identifier: String, seen: Set<String> = []) -> Bool {
            guard let object = objects[identifier], !seen.contains(identifier) else { return false }
            for key in ["path", "name"] {
                guard let name = object[key] as? String else { continue }
                if name.lowercased().hasSuffix(".storekit") || name.split(separator: "/").last == "StoreKit" { return true }
            }
            let children = object["children"] as? [String] ?? []
            return children.contains { isStoreFile($0, seen: seen.union([identifier])) }
        }

        var found: [String] = []
        for target in objects.values where (target["isa"] as? String)?.hasSuffix("Target") == true {
            let name = target["name"] as? String ?? "?"
            for identifier in target["fileSystemSynchronizedGroups"] as? [String] ?? [] where isStoreFile(identifier) {
                found.append("\(name): synchronized group")
            }
            for identifier in target["buildPhases"] as? [String] ?? [] {
                guard let phase = objects[identifier], let kind = phase["isa"] as? String else { continue }
                for file in phase["files"] as? [String] ?? [] {
                    if let reference = objects[file]?["fileRef"] as? String, isStoreFile(reference) { found.append("\(name): \(kind)") }
                }
                let script = [phase["shellScript"] as? String ?? ""] + (phase["inputPaths"] as? [String] ?? [])
                if script.contains(where: mentionsStoreFile) { found.append("\(name): \(kind)") }
            }
        }
        return found.sorted()
    }

    /// The lines of one top-level section of `project.yml`, without comments.
    private func section(_ name: String, of spec: String) -> [String] {
        var isInside = false
        var lines: [String] = []
        for line in spec.components(separatedBy: "\n") {
            let code = line.replacingOccurrences(of: #"(^|\s)#.*$"#, with: "", options: .regularExpression)
            guard !code.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            if !code.hasPrefix(" ") {
                isInside = code.hasPrefix(name + ":")
            } else if isInside {
                lines.append(code)
            }
        }
        return lines
    }

    /// The lines of `project.yml`'s targets that bring the store file in, by
    /// its name or through a folder it is in.
    private func targetLinesCarryingStoreFile(_ spec: String) -> [String] {
        section("targets", of: spec).filter { line in
            if mentionsStoreFile(line) { return true }
            let words = line.trimmingCharacters(in: CharacterSet(charactersIn: " -")).components(separatedBy: ": ")
            guard words.count == 2, words[0] == "path" else { return false }
            let path = words[1].trimmingCharacters(in: CharacterSet(charactersIn: "\"'/ "))
            return path == "." || Self.storeFile == path || Self.storeFile.hasPrefix(path + "/")
        }
    }

    /// The scheme's actions that name a store file, with the configuration
    /// each builds and the file.
    private func schemeActionsWithStoreFile(_ scheme: String) throws -> [String] {
        let action = try NSRegularExpression(pattern: #"(?s)<(\w+Action)\b(.*?)</\1>"#)
        let text = scheme as NSString
        return action.matches(in: scheme, range: NSRange(location: 0, length: text.length)).compactMap { match in
            let body = text.substring(with: match.range(at: 2))
            func attribute(_ pattern: String) -> String? {
                guard let range = body.range(of: pattern, options: .regularExpression) else { return nil }
                return body[range].components(separatedBy: "\"").dropFirst().first
            }
            guard body.contains("StoreKitConfigurationFileReference") else { return nil }
            let configuration = attribute(#"buildConfiguration = "[^"]*""#) ?? "?"
            let file = attribute(#"(?s)<StoreKitConfigurationFileReference\s+identifier = "[^"]*""#) ?? "?"
            return "\(text.substring(with: match.range(at: 1))) \(configuration) \(file)"
        }
    }

    private static let expectedSchemeAction = "LaunchAction Debug ../../StoreKit/RailwayGame.storekit"

    func testStoreFileIsNamedByTheDebugRunAlone() throws {
        let run = section("schemes", of: try read("RailwayGameApp/project.yml")).map { $0.trimmingCharacters(in: .whitespaces) }
        let start = try XCTUnwrap(run.firstIndex(of: "run:"))
        XCTAssertEqual(Array(run[start...].prefix(3)), ["run:", "config: Debug", "storeKitConfiguration: \(Self.storeFile)"])
        XCTAssertEqual(run.filter(mentionsStoreFile).count, 1)

        let scheme = try read("RailwayGameApp/RailwayGame.xcodeproj/xcshareddata/xcschemes/RailwayGame.xcscheme")
        XCTAssertEqual(try schemeActionsWithStoreFile(scheme), [Self.expectedSchemeAction])
    }

    func testStoreFileIsInNoTarget() throws {
        XCTAssertEqual(targetLinesCarryingStoreFile(try read("RailwayGameApp/project.yml")), [])

        let project = try read("RailwayGameApp/RailwayGame.xcodeproj/project.pbxproj")
        // The parser really read the project, not an empty one.
        let kinds = try ProjectFileParser.objects(of: project).values.compactMap { $0["isa"] as? String }
        XCTAssertGreaterThanOrEqual(kinds.filter { $0 == "PBXNativeTarget" }.count, 3)
        XCTAssertGreaterThanOrEqual(kinds.filter { $0 == "PBXResourcesBuildPhase" }.count, 2)
        XCTAssertGreaterThan(kinds.filter { $0 == "PBXBuildFile" }.count, 100)
        XCTAssertEqual(try targetsCarryingStoreFile(project), [])
    }

    /// One anywhere else (in `Resources`, say) would go along with its folder.
    func testThereIsOneStoreFileAndItIsOutsideEverySourceFolder() throws {
        var found: [String] = []
        for folder in ["RailwayGameApp", "Sources"] {
            let base = Self.root.appendingPathComponent(folder)
            let files = try XCTUnwrap(FileManager.default.enumerator(atPath: base.path))
            for case let file as String in files where file.lowercased().hasSuffix(".storekit") { found.append("\(folder)/\(file)") }
        }
        XCTAssertEqual(found, ["RailwayGameApp/\(Self.storeFile)"])
    }

    /// A project whose app copies the store file, in each way there is.
    private func project(reference: String, phase: String = "PBXResourcesBuildPhase", files: String = "BUILD", extra: String = "", target: String = "") -> String {
        """
        // !$*UTF8*$!
        {
            objects = {
                BUILD /* harmless.json in Resources */ = {isa = PBXBuildFile; fileRef = FILE /* harmless.json */; };
                FILE /* harmless.json */ = {isa = PBXFileReference; \(reference) sourceTree = "<group>"; };
                PHASE /* Resources */ = {isa = \(phase); files = (\(files)); \(extra) };
                APP /* RailwayGame */ = {isa = PBXNativeTarget; buildPhases = (PHASE /* Resources */, ); name = RailwayGame; \(target) };
            };
        }
        """
    }

    func testAStoreFileInATargetIsReported() throws {
        let file = #"lastKnownFileType = text; path = RailwayGame.storekit;"#
        let folder = "lastKnownFileType = folder; path = StoreKit;"
        let other = "lastKnownFileType = text.json; path = GameBrand.json;"

        // Not in any phase, or another file: nothing to report.
        XCTAssertEqual(try targetsCarryingStoreFile(project(reference: file, files: "")), [])
        XCTAssertEqual(try targetsCarryingStoreFile(project(reference: other)), [])

        for phase in ["PBXResourcesBuildPhase", "PBXSourcesBuildPhase", "PBXCopyFilesBuildPhase"] {
            XCTAssertEqual(try targetsCarryingStoreFile(project(reference: file, phase: phase)), ["RailwayGame: \(phase)"])
            XCTAssertEqual(try targetsCarryingStoreFile(project(reference: folder, phase: phase)), ["RailwayGame: \(phase)"])
        }
        XCTAssertEqual(
            try targetsCarryingStoreFile(project(
                reference: other, phase: "PBXShellScriptBuildPhase", files: "",
                extra: #"shellScript = "cp \"$SRCROOT/StoreKit/RailwayGame.storekit\" \"$TARGET_BUILD_DIR\"\n";"#
            )),
            ["RailwayGame: PBXShellScriptBuildPhase"]
        )
        XCTAssertEqual(
            try targetsCarryingStoreFile(project(reference: folder, files: "", target: "fileSystemSynchronizedGroups = (FILE, );")),
            ["RailwayGame: synchronized group"]
        )
    }

    /// The same with the real project: its app's own Resources phase given
    /// one more file.
    func testAStoreFileAddedToTheRealResourcesPhaseIsReported() throws {
        let real = try read("RailwayGameApp/RailwayGame.xcodeproj/project.pbxproj")
        let phase = "isa = PBXResourcesBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n\t\t\tfiles = ("
        XCTAssertEqual(real.components(separatedBy: phase).count, 3)
        let broken = real
            .replacingOccurrences(of: phase, with: phase + "\n\t\t\t\tBADBUILD,")
            .replacingOccurrences(of: "\tobjects = {", with: """
            \tobjects = {
            \t\tBADBUILD = {isa = PBXBuildFile; fileRef = BADFILE; };
            \t\tBADFILE = {isa = PBXFileReference; path = StoreKit/RailwayGame.storekit; sourceTree = SOURCE_ROOT; };
            """)
        XCTAssertEqual(
            try targetsCarryingStoreFile(broken),
            ["RailwayGame: PBXResourcesBuildPhase", "RailwayGameUITests: PBXResourcesBuildPhase"]
        )
    }

    func testAStoreFileInTheSpecOrAnotherSchemeActionIsReported() throws {
        for line in ["- path: StoreKit", "- path: StoreKit/RailwayGame.storekit", "- path: .", "- \"StoreKit/RailwayGame.storekit\""] {
            let spec = "targets:\n  RailwayGame:\n    sources:\n      - path: App\n      \(line)\nschemes:\n  RailwayGame:\n    run:\n"
            XCTAssertEqual(targetLinesCarryingStoreFile(spec).count, 1, line)
        }
        XCTAssertEqual(targetLinesCarryingStoreFile("targets:\n  A:\n    # StoreKit/RailwayGame.storekit\n    sources:\n      - path: App\n"), [])

        let scheme = try read("RailwayGameApp/RailwayGame.xcodeproj/xcshareddata/xcschemes/RailwayGame.xcscheme")
        let release = scheme.replacingOccurrences(of: #"buildConfiguration = "Debug""#, with: #"buildConfiguration = "Release""#)
        XCTAssertNotEqual(try schemeActionsWithStoreFile(release), [Self.expectedSchemeAction])
        let reference = "<StoreKitConfigurationFileReference\n identifier = \"../../StoreKit/RailwayGame.storekit\">\n</StoreKitConfigurationFileReference>"
        let archived = scheme.replacingOccurrences(of: "</ArchiveAction>", with: reference + "</ArchiveAction>")
        XCTAssertEqual(try schemeActionsWithStoreFile(archived).count, 2)
    }

    // MARK: What the store file sells

    private struct StoreFile: Decodable {
        struct Product: Decodable {
            struct Localization: Decodable {
                var locale: String
                var displayName: String
                var description: String
            }

            var productID: String
            var type: String
            var displayPrice: String
            var familyShareable: Bool
            var localizations: [Localization]
        }

        var products: [Product]
    }

    func testStoreFileSellsTheProductTheGameAsksFor() throws {
        let store = try JSONDecoder().decode(StoreFile.self, from: Data(try read("RailwayGameApp/\(Self.storeFile)").utf8))
        XCTAssertEqual(store.products.count, 1)
        let product = try XCTUnwrap(store.products.first)
        XCTAssertEqual(product.productID, IAPStoreConfiguration.current.allRegionsProductID)
        XCTAssertEqual(product.familyShareable, IAPStoreConfiguration.current.familySharingEnabled)
        XCTAssertEqual(product.type, "NonConsumable")
        XCTAssertEqual(product.displayPrice, "4.99")
        XCTAssertEqual(
            Dictionary(uniqueKeysWithValues: product.localizations.map { ($0.locale, $0.displayName) }),
            ["en_US": "Unlock All Maps", "zh_Hant": "全地圖解鎖", "ja": "全地図解放"]
        )
        XCTAssertTrue(product.localizations.allSatisfy { !$0.description.isEmpty })
    }

    // MARK: Guard 2: a cache from another store environment

    private typealias Environment = AppStoreTransactionEnvironment

    private func transaction(_ id: UInt64, revoked: Int64? = nil) -> IAPStoreTransactionEvent {
        .verified(IAPVerifiedTransaction(
            productID: AppStoreIAPCoordinatorTests.productID, transactionID: id, originalID: id, purchaseDate: 5000, revocationDate: revoked
        ))
    }

    private func app(_ environment: Environment) -> IAPStoreAppTransactionResult {
        .verified(originalAppVersion: "1.0", environment: environment)
    }

    private func launch(
        _ keychain: InMemoryIAPKeychainStore,
        app appTransaction: IAPStoreAppTransactionResult,
        store: IAPStoreEntitlementsResult = .entitlements([]),
        evidence: AppStoreStarterInferenceInput = AppStoreStarterInferenceInput(),
        mode: IAPKeychainIOMode = .inline
    ) async -> (AppStoreIAPCoordinator, MockIAPStoreClient) {
        let client = MockIAPStoreClient()
        client.appTransactionResult = appTransaction
        client.entitlementsResult = store
        let coordinator = AppStoreIAPCoordinator(
            configuration: AppStoreIAPCoordinatorTests.paywalled, client: client, keychain: keychain,
            clock: ManualIAPClock(now: AppStoreIAPCoordinatorTests.startTime), keychainIOMode: mode
        )
        await coordinator.start(localEvidence: evidence)
        coordinator.stop()
        return (coordinator, client)
    }

    /// A Keychain as a launch that bought in `environment` leaves it.
    private func keychain(boughtIn environment: Environment, _ events: [IAPStoreTransactionEvent]? = nil) async -> InMemoryIAPKeychainStore {
        let keychain = InMemoryIAPKeychainStore()
        _ = await launch(keychain, app: app(environment), store: .entitlements(events ?? [transaction(1001)]))
        return keychain
    }

    /// What must hold when a cache from another environment met a store that
    /// lists no purchase. Empty when it does.
    private func violations(_ coordinator: AppStoreIAPCoordinator) -> [String] {
        let snapshot = coordinator.snapshot()
        var found: [String] = []
        for access in snapshot.regions {
            if [.purchasedBundle, .familySharedBundle].contains(access.origin) { found.append("\(access.region.rawValue) unlocked") }
            if !access.canOpenExistingSave || !access.canSaveExistingGame { found.append("\(access.region.rawValue) save closed") }
        }
        if snapshot.unlockOrigin != .locked { found.append("origin \(snapshot.unlockOrigin.rawValue)") }
        if !snapshot.revokedRegions.isEmpty { found.append("revoked regions") }
        if snapshot.entitlementLossNotice != nil { found.append("loss notice") }
        if !snapshot.canPurchase { found.append("cannot buy") }
        return found
    }

    func testAPurchaseUnlocksNothingInAnotherEnvironment() async {
        for bought in Environment.allCases {
            for current in Environment.allCases where current != bought {
                for mode in [IAPKeychainIOMode.inline, .background] {
                    let keychain = await keychain(boughtIn: bought)
                    let (coordinator, _) = await launch(keychain, app: app(current), mode: mode)
                    XCTAssertEqual(violations(coordinator), [], "\(bought) to \(current), \(mode)")
                    XCTAssertEqual(coordinator.snapshot().storeEnvironment, current)

                    // Written down too: offline afterwards nothing comes back.
                    let (offline, _) = await launch(keychain, app: .unavailable, store: .networkError)
                    XCTAssertEqual(violations(offline), [], "\(bought) to \(current), offline")
                }
            }
        }
    }

    /// The same launch with the environment kept from the coordinator, which
    /// is what builds before decision 1836 did: the guard must report it.
    func testTheGuardReportsACacheThatCrossesOver() async {
        let keychain = await keychain(boughtIn: .sandbox)
        let (coordinator, _) = await launch(keychain, app: .unavailable)
        let found = violations(coordinator)
        for region in IAPRegion.allCases { XCTAssertTrue(found.contains("\(region.rawValue) unlocked")) }
        XCTAssertTrue(found.contains("cannot buy"))
        XCTAssertFalse(found.contains { $0.hasSuffix("save closed") })
    }

    func testTheSameEnvironmentKeepsThePurchase() async {
        for environment in Environment.allCases {
            let keychain = await keychain(boughtIn: environment)
            let (coordinator, _) = await launch(keychain, app: app(environment), store: .networkError)
            XCTAssertEqual(coordinator.snapshot().unlockOrigin, .purchased, "\(environment)")
        }
    }

    /// Not knowing the environment is no evidence: a buyer who is offline, or
    /// whose app transaction does not verify, keeps what they bought, and such
    /// an answer unlocks nothing either.
    func testAnUnknownEnvironmentNeitherTakesNorGives() async {
        for unknown in [IAPStoreAppTransactionResult.unavailable, .unverified] {
            let (buyer, _) = await launch(await keychain(boughtIn: .production), app: unknown, store: .networkError)
            XCTAssertEqual(buyer.snapshot().unlockOrigin, .purchased, "\(unknown)")
            let (other, _) = await launch(InMemoryIAPKeychainStore(), app: unknown)
            XCTAssertEqual(violations(other), [], "\(unknown)")
        }
    }

    /// The store's own answer in the new environment still counts, whenever
    /// it arrives.
    func testAPurchaseTheNewEnvironmentListsUnlocks() async {
        let (listed, _) = await launch(await keychain(boughtIn: .sandbox), app: app(.production), store: .entitlements([transaction(2002)]))
        XCTAssertEqual(listed.snapshot().unlockOrigin, .purchased)

        // Delivered before the environment is known, then the store goes quiet.
        let client = MockIAPStoreClient()
        client.appTransactionResult = .unavailable
        let coordinator = AppStoreIAPCoordinator(
            configuration: AppStoreIAPCoordinatorTests.paywalled, client: client, keychain: await keychain(boughtIn: .sandbox),
            clock: ManualIAPClock(now: AppStoreIAPCoordinatorTests.startTime)
        )
        await coordinator.start()
        await coordinator.handleTransactionUpdate(transaction(2002))
        client.appTransactionResult = app(.production)
        client.entitlementsResult = .networkError
        await coordinator.refreshEntitlements()
        XCTAssertEqual(coordinator.snapshot().unlockOrigin, .purchased)
        await coordinator.handleTransactionUpdate(transaction(2002, revoked: 9000))
        XCTAssertEqual(coordinator.snapshot().unlockOrigin, .locked, "only the new environment's purchase was left")
        coordinator.stop()
    }

    func testARefundInAnotherEnvironmentLeavesNoTrace() async {
        let keychain = await keychain(boughtIn: .sandbox, [transaction(1001)])
        _ = await launch(keychain, app: app(.sandbox), store: .entitlements([transaction(1001, revoked: 9000)]))
        let (coordinator, _) = await launch(keychain, app: app(.production))
        XCTAssertEqual(violations(coordinator), [])
    }

    func testTheFreeRegionStaysAcrossEnvironments() async {
        let keychain = InMemoryIAPKeychainStore()
        let (first, _) = await launch(keychain, app: app(.sandbox))
        guard case .claimed = first.claimStarterRegion(.taiwan) else { return XCTFail("the free pick was refused") }
        await first.handleTransactionUpdate(transaction(1001))
        XCTAssertEqual(first.snapshot().unlockOrigin, .purchased)

        let (second, _) = await launch(keychain, app: app(.production))
        XCTAssertEqual(violations(second), [])
        XCTAssertEqual(second.snapshot().newGameRegions, [.taiwan])
    }

    /// A Keychain that could not be read at launch and turns out to hold
    /// another environment's cache.
    func testACacheReadLateFromAnotherEnvironmentIsNotTakenOver() async {
        let keychain = await keychain(boughtIn: .sandbox)
        keychain.failReads = true
        let (coordinator, _) = await launch(keychain, app: app(.production))
        keychain.failReads = false
        await coordinator.refreshEntitlements()
        XCTAssertEqual(coordinator.snapshot().storageHealth, .healthy)
        XCTAssertEqual(violations(coordinator), [])
    }

    func testTheEnvironmentIsAskedOncePerLaunch() async {
        let (coordinator, client) = await launch(await keychain(boughtIn: .production), app: app(.production))
        await coordinator.refreshEntitlements()
        XCTAssertEqual(client.appTransactionCallCount, 1)
    }

    // MARK: Guard 3: transaction numbers of Xcode's local store

    /// A transaction with the store's own numbers, as `LiveStoreKit2Client`
    /// hands it to the coordinator in `environment`.
    private func delivered(_ id: UInt64, original: UInt64? = nil, in environment: Environment, revoked: Int64? = nil) -> IAPStoreTransactionEvent {
        .verified(IAPVerifiedTransaction(
            productID: AppStoreIAPCoordinatorTests.productID,
            transactionID: environment.transactionNumber(id), originalID: environment.transactionNumber(original ?? id),
            purchaseDate: 5000, revocationDate: revoked
        ))
    }

    /// Buys once, with the store answering `event`.
    private func buy(
        _ event: IAPStoreTransactionEvent, in environment: Environment, _ keychain: InMemoryIAPKeychainStore = InMemoryIAPKeychainStore()
    ) async -> (IAPPurchaseFlowResult, AppStoreIAPCoordinator, MockIAPStoreClient) {
        let (coordinator, client) = await launch(keychain, app: app(environment))
        client.purchaseResult = event
        return (await coordinator.purchaseAllRegions(), coordinator, client)
    }

    func testTheFirstXcodePurchaseIsGrantedSavedFinishedAndRestored() async {
        XCTAssertEqual(Environment.xcode.transactionNumber(0), 1)
        let keychain = InMemoryIAPKeychainStore()
        let (result, coordinator, client) = await buy(delivered(0, in: .xcode), in: .xcode, keychain)
        XCTAssertEqual(result, .purchased)
        XCTAssertEqual(coordinator.snapshot().unlockOrigin, .purchased)
        XCTAssertEqual(client.finishedTransactionIDs, [1])
        XCTAssertEqual(client.releasedTransactionIDs, [])

        // In the ledger: the next launch has it without the store.
        let (offline, _) = await launch(keychain, app: app(.xcode), store: .networkError)
        XCTAssertEqual(offline.snapshot().unlockOrigin, .purchased)

        // Restored here, and on a device that never had it.
        for restoring in [keychain, InMemoryIAPKeychainStore()] {
            let (restored, store) = await launch(restoring, app: app(.xcode))
            store.syncResult = .synced([delivered(0, in: .xcode)])
            guard case .completed = await restored.restorePurchases() else { return XCTFail("the restore did not complete") }
            XCTAssertEqual(restored.snapshot().unlockOrigin, .purchased)
            XCTAssertEqual(store.finishedTransactionIDs, [1])
        }

        // Its refund lands on the same purchase.
        await coordinator.handleTransactionUpdate(delivered(0, in: .xcode, revoked: 9000))
        XCTAssertEqual(coordinator.snapshot().unlockOrigin, .locked)
    }

    func testXcodePurchasesZeroAndOneStayApart() async {
        let (_, coordinator, client) = await buy(delivered(0, in: .xcode), in: .xcode)
        await coordinator.handleTransactionUpdate(delivered(1, in: .xcode))
        XCTAssertEqual(client.finishedTransactionIDs, [1, 2])
        await coordinator.handleTransactionUpdate(delivered(0, in: .xcode, revoked: 9000))
        XCTAssertEqual(coordinator.snapshot().unlockOrigin, .purchased, "the refund of 0 took 1 away")
        await coordinator.handleTransactionUpdate(delivered(1, in: .xcode, revoked: 9000))
        XCTAssertEqual(coordinator.snapshot().unlockOrigin, .locked)
    }

    /// Never the same number twice, and never the pending placeholder, up to
    /// the ends of both integer types.
    func testXcodeNumbersNeverMeet() {
        let placeholder = UInt64(AppStoreIAPCoordinator.pendingPlaceholderTransactionID)
        let stored = Array(0...1000) + Array(placeholder - 1000...placeholder + 1000) + Array(UInt64.max - 1000...UInt64.max)
        XCTAssertEqual(Set(stored.map(Environment.xcode.transactionNumber)).count, stored.count)
        XCTAssertEqual(stored.filter { Environment.xcode.transactionNumber($0) == placeholder }, [placeholder])
        XCTAssertEqual(stored.filter { Environment.xcode.transactionNumber($0) == 0 }, [placeholder - 1])
    }

    /// The deliberate violation: 0 from a real store is a malformed number,
    /// and so is Xcode's own 0 when nothing moves it.
    func testZeroFromARealStoreIsStillRefused() async {
        for environment in Environment.allCases where environment != .xcode {
            for id in [0, 1, 2_000_000_000_000_000, UInt64(Int64.max) - 1, UInt64(Int64.max), .max] {
                XCTAssertEqual(environment.transactionNumber(id), id, "\(environment)")
            }
        }
        let refused = [
            (Environment.sandbox, delivered(0, in: .sandbox)), (.production, delivered(0, in: .production)),
            (.sandbox, delivered(7, original: 0, in: .sandbox)), (.production, delivered(7, original: 0, in: .production)),
            (.xcode, transaction(0)),
        ]
        for (environment, event) in refused {
            let (result, coordinator, client) = await buy(event, in: environment)
            XCTAssertEqual(result, .failed(.purchaseNotGranted), "\(environment)")
            XCTAssertEqual(coordinator.snapshot().unlockOrigin, .locked, "\(environment)")
            XCTAssertTrue(coordinator.snapshot().auditTrail.contains { $0.kind == .malformedRejected }, "\(environment)")
            XCTAssertEqual(client.finishedTransactionIDs, [], "\(environment)")
            XCTAssertEqual(client.releasedTransactionIDs.count, 1, "\(environment)")
        }
    }

    /// Linux does not compile `LiveStoreKit2Client`, so its text is read: a
    /// store number leaves StoreKit in two places, both through
    /// `transactionNumber`, or `finish` would not find what `record` kept.
    private func rawNumberLines(_ source: String) throws -> [String] {
        let start = try XCTUnwrap(source.range(of: "public actor LiveStoreKit2Client"))
        return source[start.lowerBound...].components(separatedBy: "\n")
            .filter { $0.range(of: #"\btransaction\.(id|originalID)\b"#, options: .regularExpression) != nil }
            .filter { !$0.contains("environment(transaction.environment).transactionNumber(transaction.") }
    }

    func testTheLiveClientHandsOutNoRawNumber() throws {
        let source = try read("Sources/GamePresentation/AppStoreIAPCoordinator.swift")
        XCTAssertEqual(try rawNumberLines(source), [])
        XCTAssertEqual(source.components(separatedBy: ".transactionNumber(transaction.").count, 3)

        let kept = "delivered[transactionID] = transaction"
        XCTAssertTrue(source.contains(kept))
        let broken = source.replacingOccurrences(of: kept, with: "delivered[transaction.id] = transaction")
        XCTAssertEqual(try rawNumberLines(broken).count, 1)
    }
}
