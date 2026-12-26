import CoreGraphics
import Foundation
import NotchDrawerCore

@MainActor
@main
struct NotchDrawerCoreTests {
    static var passed = 0
    static var failed = 0

    static func expect(_ condition: Bool, _ message: String, file: StaticString = #filePath, line: UInt = #line) {
        if condition {
            passed += 1
        } else {
            failed += 1
            print("FAIL [\(line)]: \(message)")
        }
    }

    static func main() async {
        print("Running NotchDrawerCoreTests...")

        testSmartNamer()
        testHoverStateMachine()
        testNotchGeometry()
        testStagingManager()
        await testTrayStore()
        await testDemoVideoPolishFixes()

        print("Results: \(passed) passed, \(failed) failed")
        if failed > 0 {
            exit(1)
        }
    }

    static func testSmartNamer() {
        let fixedDate = Date(timeIntervalSince1970: 1_766_400_000)

        let single = [TrayItem(url: URL(fileURLWithPath: "/tmp/Invoices/Q4_Report.pdf"), kind: .fileReference)]
        expect(SmartNamer.zipFileName(for: single, date: fixedDate) == "Q4_Report.zip", "Single item zip uses file stem")

        let sharedParent = [
            TrayItem(url: URL(fileURLWithPath: "/Users/test/Invoices/a.pdf"), kind: .fileReference),
            TrayItem(url: URL(fileURLWithPath: "/Users/test/Invoices/b.pdf"), kind: .fileReference)
        ]
        expect(
            SmartNamer.zipFileName(for: sharedParent, date: fixedDate) == "Invoices (2 files).zip",
            "Shared parent folder zip name"
        )

        let sharedPrefix = [
            TrayItem(url: URL(fileURLWithPath: "/a/DesignMock_v1.png"), kind: .fileReference),
            TrayItem(url: URL(fileURLWithPath: "/b/DesignMock_v2.png"), kind: .fileReference)
        ]
        expect(
            SmartNamer.zipFileName(for: sharedPrefix, date: fixedDate).contains("DesignMock"),
            "Shared filename prefix zip name"
        )

        let jsonName = SmartNamer.snippetFileName(for: "{\"hello\":\"world\"}", date: fixedDate)
        expect(jsonName.hasSuffix(".json"), "JSON snippet auto-detected (.json), got \(jsonName)")

        let mdName = SmartNamer.snippetFileName(for: "# Birthday Party List\n- Cake\n- Balloons", date: fixedDate)
        expect(mdName == "birthday-party-list.md", "Markdown snippet slugified, got \(mdName)")

        let txtName = SmartNamer.snippetFileName(for: "Pick up groceries before six pm tomorrow", date: fixedDate)
        expect(txtName == "pick-up-groceries-before-six.txt", "Text snippet slugified, got \(txtName)")

        let keptWeb = SmartNamer.webImageFileName(preferredName: "hero-banner.webp", fallbackExtension: "png", date: fixedDate)
        expect(keptWeb == "hero-banner.webp", "Clean web image filename preserved")

        let replacedGeneric = SmartNamer.webImageFileName(preferredName: "image.png", fallbackExtension: "png", date: fixedDate)
        expect(replacedGeneric.hasPrefix("image-") && replacedGeneric.hasSuffix(".png"), "Generic image.png gets timestamp")

        let twins = [
            TrayItem(url: URL(fileURLWithPath: "/work/ProjectA/logo.png"), kind: .fileReference),
            TrayItem(url: URL(fileURLWithPath: "/work/ProjectB/logo.png"), kind: .fileReference)
        ]
        let map = SmartNamer.disambiguatedNames(for: twins)
        expect(map[twins[0].id] == "logo (ProjectA).png", "Twin 1 disambiguated with parent folder")
        expect(map[twins[1].id] == "logo (ProjectB).png", "Twin 2 disambiguated with parent folder")
        expect(SmartNamer.duplicateFilenameIDs(in: twins).count == 2, "Both twins flagged as duplicate filenames")
    }

    static func testHoverStateMachine() {
        var sm = HoverStateMachine(
            dwellSeconds: 0.25,
            maxHorizontalHoverVelocity: 280,
            collapseGraceSeconds: 0.30,
            collapseSafeMargin: 24
        )
        let zones = HoverZones(
            notchTriggerRect: CGRect(x: 400, y: 970, width: 200, height: 30),
            anticipationRect: CGRect(x: 300, y: 850, width: 400, height: 150),
            pillRect: CGRect(x: 420, y: 940, width: 160, height: 60),
            expandedRect: CGRect(x: 250, y: 760, width: 500, height: 240)
        )

        // Fast sweep should NOT open tray.
        var res = sm.step(
            currentState: .hidden,
            sample: PointerSample(location: CGPoint(x: 500, y: 985), horizontalVelocity: 600, deltaTime: 0.30),
            zones: zones
        )
        expect(res.nextState == .hidden, "Fast horizontal sweep ignored")

        // Deliberate slow dwell opens tray after 0.25s.
        res = sm.step(
            currentState: .hidden,
            sample: PointerSample(location: CGPoint(x: 500, y: 985), horizontalVelocity: 10, deltaTime: 0.15),
            zones: zones
        )
        expect(res.nextState == .hidden, "Dwell below threshold stays hidden")
        res = sm.step(
            currentState: .hidden,
            sample: PointerSample(location: CGPoint(x: 500, y: 985), horizontalVelocity: 10, deltaTime: 0.12),
            zones: zones
        )
        expect(res.nextState == .expanded, "Dwell reaching 0.25s opens expanded tray")

        // Hover pause, menu dropdown, and hidden cursor suppress opening.
        sm.resetTimers()
        res = sm.step(
            currentState: .hidden,
            sample: PointerSample(location: CGPoint(x: 500, y: 985), deltaTime: 0.5, isHoverPaused: true),
            zones: zones
        )
        expect(res.nextState == .hidden, "Hover pause suppresses opening")

        res = sm.step(
            currentState: .hidden,
            sample: PointerSample(location: CGPoint(x: 500, y: 985), deltaTime: 0.5, isMenuDropdownOpen: true),
            zones: zones
        )
        expect(res.nextState == .hidden, "Open menu dropdown suppresses opening")

        res = sm.step(
            currentState: .hidden,
            sample: PointerSample(location: CGPoint(x: 500, y: 985), deltaTime: 0.5, isCursorVisible: false),
            zones: zones
        )
        expect(res.nextState == .hidden, "Hidden cursor suppresses opening")

        // System drag approach triggers .anticipating + haptic, then notch opens in 0ms!
        sm.resetTimers()
        res = sm.step(
            currentState: .hidden,
            sample: PointerSample(location: CGPoint(x: 500, y: 900), deltaTime: 0.016, isSystemDragActive: true),
            zones: zones
        )
        expect(res.nextState == .anticipating && res.shouldTriggerAnticipationHaptic, "Drag in anticipation zone wakes magnetic lip with haptic")

        res = sm.step(
            currentState: .anticipating,
            sample: PointerSample(location: CGPoint(x: 500, y: 985), deltaTime: 0.016, isSystemDragActive: true),
            zones: zones
        )
        expect(res.nextState == .expanded, "Drag over notch expands immediately (0ms dwell)")

        // Collapse hysteresis: safe margin keeps tray open, exit timer holds for 0.30s.
        res = sm.step(
            currentState: .expanded,
            sample: PointerSample(location: CGPoint(x: 240, y: 750), deltaTime: 0.50),
            zones: zones
        )
        expect(res.nextState == .expanded, "24px safe margin prevents slam-shut")

        res = sm.step(
            currentState: .expanded,
            sample: PointerSample(location: CGPoint(x: 100, y: 500), deltaTime: 0.15),
            zones: zones
        )
        expect(res.nextState == .expanded, "Exit grace timer holds tray open below 0.30s")

        res = sm.step(
            currentState: .expanded,
            sample: PointerSample(location: CGPoint(x: 100, y: 500), deltaTime: 0.20, isModalLocked: true),
            zones: zones
        )
        expect(res.nextState == .expanded, "Modal lock prevents collapse")

        res = sm.step(
            currentState: .expanded,
            sample: PointerSample(location: CGPoint(x: 100, y: 500), deltaTime: 0.35, hasItems: true),
            zones: zones
        )
        expect(res.nextState == .loadedPill, "After exit grace elapsed, collapses to loadedPill when items exist")

        // Post-drop 5-second linger holds tray open even outside safe margin.
        sm.resetTimers()
        sm.triggerPostDropLinger()
        res = sm.step(
            currentState: .expanded,
            sample: PointerSample(location: CGPoint(x: 100, y: 500), deltaTime: 4.5, hasItems: true),
            zones: zones
        )
        expect(res.nextState == .expanded && sm.lingerRemaining > 0, "Post-drop linger keeps tray open before 5s")

        res = sm.step(
            currentState: .expanded,
            sample: PointerSample(location: CGPoint(x: 100, y: 500), deltaTime: 0.6, hasItems: true),
            zones: zones
        )
        expect(res.nextState == .expanded && sm.lingerRemaining == 0, "Linger expires after 5s, exit grace still protects briefly")

        res = sm.step(
            currentState: .expanded,
            sample: PointerSample(location: CGPoint(x: 100, y: 500), deltaTime: 0.35, hasItems: true),
            zones: zones
        )
        expect(res.nextState == .loadedPill, "Collapses cleanly once linger + exit grace expire")

        sm.triggerPostDropLinger()
        sm.cancelLinger()
        expect(sm.lingerRemaining == 0, "cancelLinger clears active linger immediately")
    }

    static func testNotchGeometry() {
        let notched = ScreenMetrics(
            frame: CGRect(x: 0, y: 0, width: 1470, height: 956),
            visibleFrame: CGRect(x: 0, y: 50, width: 1470, height: 874),
            safeAreaTop: 32,
            auxiliaryTopLeftArea: CGRect(x: 0, y: 924, width: 642, height: 32),
            auxiliaryTopRightArea: CGRect(x: 828, y: 924, width: 642, height: 32)
        )
        let l1 = NotchGeometry.layout(for: notched, itemCount: 1)
        let l5 = NotchGeometry.layout(for: notched, itemCount: 5)
        expect(l1.hasHardwareNotch, "Detects hardware notch")
        expect(l1.notchWidth == 186, "Computes exact notch width")
        expect(l1.expandedRect.width >= 464, "Expanded minimum width accommodates 4 untruncated action buttons")
        expect(l5.expandedRect.width > l1.expandedRect.width, "Dynamic width grows for more items")
        expect(l5.expandedRect.maxY == notched.frame.maxY, "Expanded notched tray is top-flush with physical screen top")

        let l5Peek = NotchGeometry.layout(for: notched, itemCount: 5, extraHeight: 116)
        expect(l5Peek.expandedRect.height == l5.expandedRect.height + 116, "extraHeight expands tray cleanly for ZIP peek drawer")

        let external = ScreenMetrics(
            frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            visibleFrame: CGRect(x: 0, y: 40, width: 1920, height: 1015)
        )
        let extLayout = NotchGeometry.layout(for: external, itemCount: 3)
        expect(!extLayout.hasHardwareNotch, "External display detected as non-notch")
        let floated = NotchGeometry.floatingRect(
            centeredNear: CGPoint(x: 1915, y: 1070),
            size: CGSize(width: 500, height: 220),
            in: external.visibleFrame
        )
        expect(external.visibleFrame.contains(floated), "Floating tray clamped strictly inside visible frame")
    }

    static func testStagingManager() {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("NotchDrawerTest-\(UUID().uuidString)", isDirectory: true)
        let dirA = tempRoot.appendingPathComponent("ProjectA", isDirectory: true)
        let dirB = tempRoot.appendingPathComponent("ProjectB", isDirectory: true)
        let stageRoot = tempRoot.appendingPathComponent("Managed", isDirectory: true)
        try? fm.createDirectory(at: dirA, withIntermediateDirectories: true)
        try? fm.createDirectory(at: dirB, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        let fileA = dirA.appendingPathComponent("logo.png")
        let fileB = dirB.appendingPathComponent("logo.png")
        try? Data("AAA".utf8).write(to: fileA)
        try? Data("BBB".utf8).write(to: fileB)

        let manager = StagingManager(rootDirectory: stageRoot)

        // Ephemeral text save & rename.
        if let saved = try? manager.saveEphemeralText("Hello world from NotchDrawer") {
            expect(fm.fileExists(atPath: saved.path), "Ephemeral text saved")
            expect(saved.lastPathComponent == "hello-world-from-notchdrawer.txt", "Ephemeral snippet auto-named cleanly")
            if let renamed = try? manager.renameEphemeralFile(at: saved, to: "meeting-notes") {
                expect(renamed.lastPathComponent == "meeting-notes.txt", "Rename preserves extension when omitted")
                expect(fm.fileExists(atPath: renamed.path), "Renamed file exists on disk")
                expect(!fm.fileExists(atPath: saved.path), "Old ephemeral file removed after rename")
            } else {
                expect(false, "renameEphemeralFile failed")
            }
        } else {
            expect(false, "saveEphemeralText failed")
        }

        // Disambiguated staging folder.
        let items = [
            TrayItem(url: fileA, kind: .fileReference),
            TrayItem(url: fileB, kind: .fileReference)
        ]
        if let folder = try? manager.createStagingFolder(for: items) {
            let names = (try? fm.contentsOfDirectory(atPath: folder.path)) ?? []
            expect(names.contains("logo (ProjectA).png"), "Staging folder disambiguates ProjectA twin")
            expect(names.contains("logo (ProjectB).png"), "Staging folder disambiguates ProjectB twin")
        } else {
            expect(false, "createStagingFolder failed")
        }

        // Real ditto ZIP archive.
        if let zipURL = try? manager.createZipArchive(for: items) {
            expect(zipURL.pathExtension == "zip", "Created archive is a .zip")
            let attrs = try? fm.attributesOfItem(atPath: zipURL.path)
            let size = (attrs?[.size] as? NSNumber)?.intValue ?? 0
            expect(size > 100, "Created zip archive is non-empty (\(size) bytes)")

            // Deferred removal protects ZIP from immediate cleanup.
            manager.protectForDeferredRemoval(zipURL, after: 10)
            manager.cleanupManagedArtifacts()
            expect(fm.fileExists(atPath: zipURL.path), "Protected ZIP survives immediate cleanup")
        } else {
            expect(false, "createZipArchive failed")
        }
    }

    @MainActor
    static func testTrayStore() async {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("NotchDrawerStoreTest-\(UUID().uuidString)", isDirectory: true)
        let stageRoot = tempRoot.appendingPathComponent("Managed", isDirectory: true)
        try? fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        let f1 = tempRoot.appendingPathComponent("one.txt")
        let f2 = tempRoot.appendingPathComponent("two.txt")
        let f3 = tempRoot.appendingPathComponent("three.txt")
        try? Data("1".utf8).write(to: f1)
        try? Data("2".utf8).write(to: f2)
        try? Data("3".utf8).write(to: f3)

        let manager = StagingManager(rootDirectory: stageRoot)
        let store = TrayStore(stagingManager: manager, defaults: nil)
        store.settings.autoClearDelaySeconds = 1.0

        expect(store.addFileURL(f1), "Adds first file")
        expect(!store.addFileURL(f1), "Rejects duplicate file")
        expect(store.pulsingDuplicateID == store.items[0].id, "Duplicate triggers pulse on existing card")
        expect(store.addFileURL(f2), "Adds second file")
        expect(store.addFileURL(f3), "Adds third file")

        // Multi-select: plain, toggle off, command toggle, shift range.
        let id1 = store.items[0].id
        let id2 = store.items[1].id
        let id3 = store.items[2].id
        store.selectItem(id1)
        expect(store.selectedIDs == [id1], "Plain click selects single item")
        store.selectItem(id1)
        expect(store.selectedIDs.isEmpty, "Plain click on sole selected item toggles selection off")
        store.selectItem(id1)
        store.selectItem(id3, modifiers: [.command])
        expect(store.selectedIDs == [id1, id3], "Command click toggles into selection")
        store.selectItem(id1)
        store.selectItem(id3, modifiers: [.shift])
        expect(store.selectedIDs == [id1, id2, id3], "Shift click selects range")

        // Escape hatch: failed or self-drop leaves items untouched.
        store.handleDragOutCompleted(itemIDs: [id1, id2], succeeded: false, droppedInsideSelf: false)
        expect(!store.items[0].isOffloaded && store.pendingClearRemaining == nil, "Canceled drag triggers no dim or clear")
        store.handleDragOutCompleted(itemIDs: [id1, id2], succeeded: true, droppedInsideSelf: true)
        expect(!store.items[0].isOffloaded && store.pendingClearRemaining == nil, "Drop back inside tray triggers no dim or clear")

        // Partial offload dims sent items without starting auto-clear.
        store.handleDragOutCompleted(itemIDs: [id1], succeeded: true, droppedInsideSelf: false)
        expect(store.items[0].isOffloaded && !store.items[1].isOffloaded, "Partial drag dims only sent item")
        expect(store.pendingClearRemaining == nil, "Partial offload keeps remaining items active")

        // Final offload starts auto-clear; hover pauses countdown!
        store.isPointerOverTray = true
        store.handleDragOutCompleted(itemIDs: [id2, id3], succeeded: true, droppedInsideSelf: false)
        expect(store.pendingClearRemaining != nil, "Final offload starts auto-clear countdown")
        let initialRemaining = store.pendingClearRemaining ?? 0
        try? await Task.sleep(for: .milliseconds(350))
        expect(store.pendingClearRemaining == initialRemaining, "Countdown pauses while pointer hovers over tray")

        // Pin locks tray open.
        store.isPinned = true
        expect(store.pendingClearRemaining == nil, "Pin cancels active countdown")
        expect(store.isModalLocked, "Pin locks tray open (isModalLocked)")
        store.isPinned = false
        expect(!store.isModalLocked, "Unpin releases tray open lock")
        store.isPointerOverTray = false

        // Selectable ZIP adds archive directly into the tray with source lineage tracking.
        let f4 = tempRoot.appendingPathComponent("four.txt")
        try? Data("4".utf8).write(to: f4)

        store.selectItem(id1)
        store.selectItem(id3, modifiers: [.command])
        var createdZipID: UUID?
        var createdZipURL: URL?
        if let zipItem = try? await store.createZipIntoTray() {
            createdZipID = zipItem.id
            createdZipURL = zipItem.url
            expect(zipItem.kind == .ephemeralTemp, "Created ZIP is tracked as ephemeralTemp")
            expect(zipItem.displayName.hasSuffix(".zip"), "Created ZIP item has .zip extension")
            expect(zipItem.displayName.contains("2 files"), "Created ZIP reflects selected subset count (got \(zipItem.displayName))")
            expect(store.items.contains(where: { $0.id == zipItem.id }), "Created ZIP added directly to tray")
            expect(store.selectedIDs == [zipItem.id], "Created ZIP is selected after creation")
            expect(zipItem.isTrayZipBundle && zipItem.bundledSourceIDs == [id1, id3], "ZIP stores bundled source lineage")
            expect(zipItem.bundledFileNames == ["one.txt", "three.txt"], "ZIP stores disambiguated packed filenames")
            expect(zipItem.bundledEntries.count == 2 && zipItem.bundledEntries[0].fileSizeBytes == 1, "ZIP stores rich entry metadata for Quick Look popup")
            expect(store.bundledIntoZipSourceIDs == [id1, id3], "Store tracks bundled source IDs")
            let attrs = try? fm.attributesOfItem(atPath: zipItem.url.path)
            let size = (attrs?[.size] as? NSNumber)?.intValue ?? 0
            expect(size > 100, "Created tray ZIP is non-empty on disk (\(size) bytes)")
        } else {
            expect(false, "createZipIntoTray failed")
        }

        // Drop-to-add-to-ZIP repacks the archive in place and cleans up superseded temp ZIP.
        var updatedZipURL: URL?
        if let zipID = createdZipID, let oldURL = createdZipURL,
           let updated = try? await store.addItemsToZipBundle(zipItemID: zipID, newURLs: [f4]) {
            updatedZipURL = updated.url
            expect(updated.bundledSourceIDs.count == 3, "Repacked ZIP tracks all 3 source items")
            expect(updated.bundledFileNames.contains("four.txt"), "Repacked ZIP includes newly dropped file")
            expect(!fm.fileExists(atPath: oldURL.path), "Superseded old ZIP temp file removed")
            expect(fm.fileExists(atPath: updated.url.path), "Updated ZIP exists on disk")
            expect(store.bundledIntoZipSourceIDs.count == 3, "Store tracks newly bundled source item")
        } else {
            expect(false, "addItemsToZipBundle failed")
        }
        store.clearSelection()

        // Inline ZIP contents peek toggles cleanly and does NOT wedge auto-close (isModalLocked).
        if let zipID = createdZipID {
            store.toggleZipPeek(for: zipID)
            expect(store.peekingZipItem?.id == zipID, "toggleZipPeek opens inline peek drawer")
            expect(!store.isModalLocked, "Inline ZIP peek does NOT lock tray open against auto-close")
            store.toggleZipPeek(for: zipID)
            expect(store.peekingZipItem == nil, "toggleZipPeek closes inline peek drawer on second toggle")
        }

        // Option A: canceling ZIP drag leaves everything untouched.
        if let zipID = createdZipID {
            store.handleDragOutCompleted(itemIDs: [zipID], succeeded: false, droppedInsideSelf: false)
            expect(store.items.count == 5, "Canceled ZIP drag keeps ZIP + sources + unrelated item")
            store.handleDragOutCompleted(itemIDs: [zipID], succeeded: true, droppedInsideSelf: true)
            expect(store.items.count == 5, "Self-dropped ZIP drag keeps ZIP + sources + unrelated item")

            // Successful ZIP drag clears BOTH the ZIP and its bundled sources, leaving unrelated f2 intact.
            store.handleDragOutCompleted(itemIDs: [zipID], succeeded: true, droppedInsideSelf: false)
            expect(store.items.count == 1 && store.items[0].id == id2, "Dragging ZIP out clears ZIP + 3 sources, leaves unrelated f2")
            expect(store.canUndoClear, "Undo is available after ZIP drag-out clear")
            if let zURL = updatedZipURL {
                expect(fm.fileExists(atPath: zURL.path), "Dragged ZIP stays protected on disk for receiving apps")
            }

            // Undo restores full pre-drag batch (f1, f2, f3, f4, ZIP).
            store.undoLastClear()
            expect(store.items.count == 5 && !store.items[0].isOffloaded, "Undo restores ZIP + sources + unrelated item")
        }

        // Clear + Undo restores items and clears offloaded state.
        store.clearTray(saveForUndo: true)
        expect(store.isEmpty && store.canUndoClear, "Clear empties tray and enables Undo")
        store.undoLastClear()
        expect(store.items.count == 5 && !store.items[0].isOffloaded, "Undo restores batch including ZIP and resets offloaded state")

        // Missing-file guard detects deleted file on disk.
        try? fm.removeItem(at: f2)
        store.refreshFileHealth()
        expect(store.items[1].health == .missing, "Deleted disk file flagged as missing")
        expect(store.activeActionItems.count == 4, "Missing file excluded from active action items")

        // Protected user folder guard recognizes Desktop/Documents/Downloads without probing disk.
        let home = FileManager.default.homeDirectoryForCurrentUser
        let fakeDesktopFolder = home.appendingPathComponent("Desktop/NotchDrawerFakeTestFolder", isDirectory: true)
        expect(ProtectedFolderGuard.isProtectedUserFolder(fakeDesktopFolder), "Desktop subpath recognized as protected user folder")
        expect(!ProtectedFolderGuard.isProtectedUserFolder(f1), "Temp directory is not flagged as protected user folder")
        expect(TrayStore.evaluateHealth(for: fakeDesktopFolder) == .healthy, "Protected folder URL accepted without disk probe")
        let fakeCloud = home.appendingPathComponent("Desktop/.report.pdf.icloud")
        expect(TrayStore.evaluateHealth(for: fakeCloud) == .cloudOnly, "Cloud placeholder detected from filename without disk probe")

        // File-reference URLs resolve to real paths; unresolvable reference URLs are safely rejected.
        let refTestFile = tempRoot.appendingPathComponent("ref-target.txt")
        try? Data("ref".utf8).write(to: refTestFile)
        if let refURL = (refTestFile as NSURL).fileReferenceURL() {
            let addedRef = store.addFileURL(refURL)
            expect(addedRef, "File-reference URL accepted into tray")
            if let last = store.items.last {
                expect(last.url.path == refTestFile.standardizedFileURL.path, "Stored URL uses real file path, not /.file/id=...")
                expect(!last.url.path.contains("/.file/id="), "Stored path contains no file-reference ID")
            } else {
                expect(false, "Expected item added from file-reference URL")
            }
        } else {
            expect(false, "Could not create file-reference URL for temp file")
        }
        if let bogusRef = URL(string: "file:///.file/id=6571367.999999999") {
            let countBefore = store.items.count
            expect(!store.addFileURL(bogusRef), "Unresolvable file-reference URL safely rejected")
            expect(store.items.count == countBefore, "Rejected bogus reference URL does not mutate tray")
        }

        await testPreBetaAuditRegressions()
    }

    static func testPreBetaAuditRegressions() async {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("NotchDrawerRegTest-\(UUID().uuidString)", isDirectory: true)
        let stageRoot = tempRoot.appendingPathComponent("Managed", isDirectory: true)
        try? fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        // 1. SmartNamer: dotfiles preserved, slashes replaced cleanly, long names clamped safely.
        expect(SmartNamer.sanitizeFileName(".env", fallback: "file") == ".env", "Dotfile .env preserves leading dot")
        expect(SmartNamer.sanitizeFileName(".gitignore", fallback: "file") == ".gitignore", "Dotfile .gitignore preserves leading dot")
        expect(SmartNamer.sanitizeFileName("Q1/Q2 Report.pdf", fallback: "file") == "Q1-Q2 Report.pdf", "Slash replaced instead of stripping prefix")
        let superLong = String(repeating: "a", count: 270) + ".png"
        let clamped = SmartNamer.sanitizeFileName(superLong, fallback: "file.png")
        expect(clamped.utf8.count <= 240 && clamped.hasSuffix(".png"), "Overlong filename clamped safely keeping extension (\(clamped.utf8.count) bytes)")

        // 2. Rename preserves extension even when new name contains a dot (`Release v1.2`).
        let manager = StagingManager(rootDirectory: stageRoot)
        if let savedZip = try? manager.saveEphemeralData(Data("PK".utf8), fileName: "bundle.zip") {
            if let renamed = try? manager.renameEphemeralFile(at: savedZip, to: "Release v1.2") {
                expect(renamed.lastPathComponent == "Release v1.2.zip", "Rename with dot preserves .zip extension (got \(renamed.lastPathComponent))")
            } else {
                expect(false, "renameEphemeralFile with dot failed")
            }
            if let renamedSlash = try? manager.renameEphemeralFile(at: savedZip, to: "Q1/Q2") {
                expect(renamedSlash.lastPathComponent == "Q1-Q2.zip", "Slash rename fallback check")
            }
        }
        // Tracked promise directory + /var vs /private/var symlink check.
        if let promiseDir = try? manager.makePromiseDirectory() {
            expect(manager.isManagedPath(promiseDir), "Promise directory is tracked as managed path")
            let unprefixed = URL(fileURLWithPath: promiseDir.path.replacingOccurrences(of: "/private/var/", with: "/var/"))
            expect(manager.isManagedPath(unprefixed), "isManagedPath handles /var vs /private/var symlinks")
        } else {
            expect(false, "makePromiseDirectory failed")
        }

        // 3. Single-folder ZIP avoids double-nesting (`Photos/Photos/...`).
        let singleFolder = tempRoot.appendingPathComponent("Photos", isDirectory: true)
        try? fm.createDirectory(at: singleFolder, withIntermediateDirectories: true)
        try? Data("img".utf8).write(to: singleFolder.appendingPathComponent("pic.jpg"))
        if let folderZip = try? manager.createZipArchive(for: [TrayItem(url: singleFolder, kind: .fileReference)]) {
            let unzipDir = tempRoot.appendingPathComponent("UnzippedFolder", isDirectory: true)
            try? fm.createDirectory(at: unzipDir, withIntermediateDirectories: true)
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            p.arguments = ["-x", "-k", folderZip.path, unzipDir.path]
            try? p.run()
            p.waitUntilExit()
            expect(fm.fileExists(atPath: unzipDir.appendingPathComponent("Photos/pic.jpg").path), "Single-folder ZIP extracts to Photos/pic.jpg")
            expect(!fm.fileExists(atPath: unzipDir.appendingPathComponent("Photos/Photos").path), "Single-folder ZIP is not double-nested")
        } else {
            expect(false, "Single-folder createZipArchive failed")
        }

        // 4. Deferred removal cancellation keeps undone ZIP alive past deferred timer.
        let store = TrayStore(stagingManager: manager, defaults: nil)
        let fA = tempRoot.appendingPathComponent("alpha.txt")
        let fB = tempRoot.appendingPathComponent("beta.txt")
        let fC = tempRoot.appendingPathComponent("gamma.txt")
        try? Data("A".utf8).write(to: fA)
        try? Data("B".utf8).write(to: fB)
        try? Data("C".utf8).write(to: fC)
        store.addFileURL(fA)
        store.addFileURL(fB)

        // Selectable AirDrop / action targeting: subset vs none selected.
        expect(store.activeActionItems.count == 2 && !store.isTargetingSubset, "No selection targets all healthy items")
        store.selectItem(store.items[0].id)
        expect(store.activeActionItems.count == 1 && store.isTargetingSubset, "Single selection targets only selected item")
        store.isAirDropOpen = true
        expect(store.isModalLocked, "Open AirDrop sheet locks tray open against auto-close")
        store.isAirDropOpen = false
        expect(!store.isModalLocked, "Closing AirDrop sheet releases modal lock")
        store.clearSelection()

        // Create ZIP, protect with short 0.25s deferred removal, clear, undo immediately, wait 0.45s -> must survive!
        if let zipItem = try? await store.createZipIntoTray() {
            let zipURL = zipItem.url
            manager.protectForDeferredRemoval(zipURL, after: 0.25)
            store.clearTray(saveForUndo: true)
            store.undoLastClear()
            try? await Task.sleep(for: .milliseconds(450))
            expect(fm.fileExists(atPath: zipURL.path), "Undone ZIP survives past deferred removal delay")

            // Double-click ZIP guard: selecting sole ZIP returns itself instead of nesting.
            store.selectItem(zipItem.id)
            if let secondZip = try? await store.createZipIntoTray() {
                expect(secondZip.id == zipItem.id, "Clicking ZIP on a sole ZIP does not nest ZIP-in-ZIP")
            } else {
                expect(false, "Double-click ZIP guard threw unexpectedly")
            }

            // Custom rename + remove one source card + repack keeps BOTH custom name & removed source!
            let renamedOK = store.commitRename(id: zipItem.id, newName: "My Pack v1.2")
            expect(renamedOK, "Renamed tray ZIP cleanly")
            store.removeItem(id: store.items[0].id) // remove alpha.txt card
            if let repacked = try? await store.addItemsToZipBundle(zipItemID: zipItem.id, newURLs: [fC]) {
                expect(repacked.displayName == "My Pack v1.2.zip", "Repacked ZIP keeps custom name (got \(repacked.displayName))")
                expect(repacked.bundledFileNames.contains("alpha.txt"), "Repacked ZIP retains source whose card was removed")
                expect(repacked.bundledFileNames.contains("gamma.txt"), "Repacked ZIP includes newly added file")
            } else {
                expect(false, "Repack after rename + source removal failed")
            }
        } else {
            expect(false, "createZipIntoTray failed in regression suite")
        }

        // 5. Async staging folder creation works off the main thread.
        if let asyncFolder = try? await store.createStagingFolderForActionItemsAsync() {
            expect(fm.fileExists(atPath: asyncFolder.path), "Async staging folder created on disk")
        } else {
            expect(false, "createStagingFolderForActionItemsAsync failed")
        }

        // 6. ProtectedFolderGuard does not guess extensionless files as folders.
        let home = fm.homeDirectoryForCurrentUser
        let readmeDesktop = home.appendingPathComponent("Desktop/README")
        expect(!TrayItem(url: readmeDesktop, kind: .fileReference).isDirectory, "Extensionless Desktop/README is not guessed as folder")

        // 7. HoverStateMachine ignores negative / NaN deltaTime safely.
        var sm = HoverStateMachine()
        let z = HoverZones(
            notchTriggerRect: CGRect(x: 400, y: 970, width: 200, height: 30),
            anticipationRect: CGRect(x: 300, y: 850, width: 400, height: 150),
            pillRect: CGRect(x: 420, y: 940, width: 160, height: 60),
            expandedRect: CGRect(x: 250, y: 760, width: 500, height: 240)
        )
        _ = sm.step(currentState: .hidden, sample: PointerSample(location: CGPoint(x: 500, y: 985), deltaTime: -1.0), zones: z)
        expect(sm.dwellElapsed == 0, "Negative deltaTime ignored safely")
        _ = sm.step(currentState: .hidden, sample: PointerSample(location: CGPoint(x: 500, y: 985), deltaTime: .nan), zones: z)
        expect(sm.dwellElapsed == 0, "NaN deltaTime ignored safely")

        testSmartWakeupAndPredictiveDrag()
    }

    static func testSmartWakeupAndPredictiveDrag() {
        // 1. Geometry produces expanded invisible loadedHoverRect (+48 wide, +12 deep) & widened dragOpenRect.
        let notched = ScreenMetrics(
            frame: CGRect(x: 0, y: 0, width: 1470, height: 956),
            visibleFrame: CGRect(x: 0, y: 50, width: 1470, height: 874),
            safeAreaTop: 32,
            auxiliaryTopLeftArea: CGRect(x: 0, y: 924, width: 642, height: 32),
            auxiliaryTopRightArea: CGRect(x: 828, y: 924, width: 642, height: 32)
        )
        let layout = NotchGeometry.layout(for: notched, itemCount: 2)
        expect(layout.loadedHoverRect.width == layout.loadedPillRect.width + 48, "Loaded hover hitbox adds 24pt on each side")
        expect(layout.loadedHoverRect.height == layout.loadedPillRect.height + 12, "Loaded hover hitbox adds 12pt below pill")
        expect(layout.loadedHoverRect.maxY == layout.loadedPillRect.maxY, "Loaded hover hitbox keeps top edge aligned")
        expect(layout.dragOpenRect.width > layout.sensorRect.width, "Drag-open zone is widened beyond tight notch sensor")
        expect(layout.dragOpenRect.height > layout.sensorRect.height, "Drag-open zone is deepened for fast drags")

        let zones = layout.hoverZones()
        var sm = HoverStateMachine()

        // 2. Loaded pill opens quickly (0.08s) inside the expanded invisible cushion (outside visual pill).
        let cushionPoint = CGPoint(x: zones.pillRect.maxX + 14, y: zones.pillRect.minY - 6)
        expect(!zones.pillRect.contains(cushionPoint) && zones.loadedHoverRect.contains(cushionPoint), "Test point sits in expanded invisible cushion")
        var res = sm.step(
            currentState: .loadedPill,
            sample: PointerSample(location: cushionPoint, horizontalVelocity: 0, verticalVelocity: 0, deltaTime: 0.05, hasItems: true),
            zones: zones
        )
        expect(res.nextState == .loadedPill, "Loaded pill waits below 0.08s threshold")
        res = sm.step(
            currentState: .loadedPill,
            sample: PointerSample(location: cushionPoint, horizontalVelocity: 0, verticalVelocity: 0, deltaTime: 0.04, hasItems: true),
            zones: zones
        )
        expect(res.nextState == .expanded, "Loaded pill opens smoothly in 0.08s from expanded hitbox")

        // 3. Loaded pill accepts fast upward/diagonal flicks while STILL blocking pure sideways menu-bar sweeps.
        sm.resetTimers()
        res = sm.step(
            currentState: .loadedPill,
            sample: PointerSample(
                location: CGPoint(x: zones.pillRect.midX, y: zones.pillRect.midY),
                horizontalVelocity: 700,
                verticalVelocity: 0,
                deltaTime: 0.12,
                hasItems: true
            ),
            zones: zones
        )
        expect(res.nextState == .loadedPill, "Pure sideways menu-bar sweep stays blocked on loaded pill")

        sm.resetTimers()
        res = sm.step(
            currentState: .loadedPill,
            sample: PointerSample(
                location: CGPoint(x: zones.pillRect.midX, y: zones.pillRect.midY),
                horizontalVelocity: 380,
                verticalVelocity: 320,
                deltaTime: 0.09,
                hasItems: true
            ),
            zones: zones
        )
        expect(res.nextState == .expanded, "Upward/diagonal flick onto loaded pill opens promptly")

        // 4. Empty tray (.hidden) keeps full strict accidental-swipe protection.
        sm.resetTimers()
        res = sm.step(
            currentState: .hidden,
            sample: PointerSample(
                location: CGPoint(x: zones.notchTriggerRect.midX, y: zones.notchTriggerRect.midY),
                horizontalVelocity: 450,
                verticalVelocity: 400,
                deltaTime: 0.20,
                hasItems: false
            ),
            zones: zones
        )
        expect(res.nextState == .hidden, "Empty tray ignores fast swipe even when moving upward")

        // 5. 5-shield predictive pre-open fires for fast upward droppable drag aimed directly at the notch.
        let runwayPoint = CGPoint(x: zones.dragOpenRect.midX, y: zones.dragOpenRect.minY - 60)
        expect(zones.anticipationRect.contains(runwayPoint) && !zones.dragOpenRect.contains(runwayPoint), "Runway point sits in anticipation zone below dragOpenRect")

        sm.resetTimers()
        res = sm.step(
            currentState: .hidden,
            sample: PointerSample(
                location: runwayPoint,
                horizontalVelocity: 20,
                verticalVelocity: 500,
                deltaTime: 0.016,
                isSystemDragActive: true,
                isDroppableDrag: true,
                isDraggingOutOfTray: false
            ),
            zones: zones
        )
        expect(res.nextState == .expanded && sm.openedPredictively, "Predictive pre-open fires for fast upward droppable drag aimed at notch")

        // 6. Shield #5: abandoned predictive pre-open retreats cleanly in 0.22s.
        res = sm.step(
            currentState: .expanded,
            sample: PointerSample(
                location: CGPoint(x: 100, y: 400),
                deltaTime: 0.23,
                isSystemDragActive: false,
                hasItems: false
            ),
            zones: zones
        )
        expect(res.nextState == .hidden && !sm.openedPredictively, "Abandoned predictive pre-open retreats quickly in ~0.22s")

        // 7. Shield #1: window/tab drag (isDroppableDrag == false) NEVER triggers predictive pre-open.
        sm.resetTimers()
        res = sm.step(
            currentState: .hidden,
            sample: PointerSample(
                location: runwayPoint,
                horizontalVelocity: 0,
                verticalVelocity: 600,
                deltaTime: 0.016,
                isSystemDragActive: true,
                isDroppableDrag: false,
                isDraggingOutOfTray: false
            ),
            zones: zones
        )
        expect(res.nextState == .anticipating && !sm.openedPredictively, "Non-droppable window/tab drag cannot trigger predictive pre-open")

        // 8. Shield #2: fast drag aimed away from the notch NEVER triggers predictive pre-open.
        sm.resetTimers()
        res = sm.step(
            currentState: .hidden,
            sample: PointerSample(
                location: CGPoint(x: zones.dragOpenRect.minX - 60, y: zones.dragOpenRect.minY - 60),
                horizontalVelocity: -450,
                verticalVelocity: 400,
                deltaTime: 0.016,
                isSystemDragActive: true,
                isDroppableDrag: true,
                isDraggingOutOfTray: false
            ),
            zones: zones
        )
        expect(res.nextState == .anticipating && !sm.openedPredictively, "Fast drag aimed away from notch stays in anticipating")

        // 9. Shield #4: dragging OUT of NotchDrawer never wakes or re-opens tray.
        sm.resetTimers()
        res = sm.step(
            currentState: .loadedPill,
            sample: PointerSample(
                location: runwayPoint,
                horizontalVelocity: 0,
                verticalVelocity: 600,
                deltaTime: 0.016,
                isSystemDragActive: true,
                isDroppableDrag: true,
                isDraggingOutOfTray: true,
                hasItems: true
            ),
            zones: zones
        )
        expect(res.nextState == .loadedPill, "Dragging out of NotchDrawer never triggers wakeup")

        // 10. Holding a real droppable drag briefly inside anticipation lip auto-opens after 0.11s.
        sm.resetTimers()
        res = sm.step(
            currentState: .hidden,
            sample: PointerSample(
                location: runwayPoint,
                horizontalVelocity: 0,
                verticalVelocity: 40,
                deltaTime: 0.06,
                isSystemDragActive: true,
                isDroppableDrag: true,
                isDraggingOutOfTray: false
            ),
            zones: zones
        )
        expect(res.nextState == .anticipating, "Holding drag in lip waits before auto-opening")
        res = sm.step(
            currentState: .anticipating,
            sample: PointerSample(
                location: runwayPoint,
                horizontalVelocity: 0,
                verticalVelocity: 40,
                deltaTime: 0.06,
                isSystemDragActive: true,
                isDroppableDrag: true,
                isDraggingOutOfTray: false
            ),
            zones: zones
        )
        expect(res.nextState == .expanded, "Holding droppable drag in lip for 0.11s auto-opens full tray")
    }

    @MainActor
    static func testDemoVideoPolishFixes() async {
        let fixedDate = Date(timeIntervalSince1970: 1_766_400_000)

        // 1. Opaque web image names (MD5 hex, UUID, long numeric IDs) replaced while preserving extension.
        let md5Name = SmartNamer.webImageFileName(preferredName: "b05c4816a3b4d1d0c57e2a67592b5084.jpg", fallbackExtension: "png", date: fixedDate)
        expect(md5Name.hasPrefix("image-") && md5Name.hasSuffix(".jpg"), "MD5 hash JPEG gets clean default name keeping .jpg (got \(md5Name))")
        let uuidName = SmartNamer.webImageFileName(preferredName: "550e8400-e29b-41d4-a716-446655440000.webp", fallbackExtension: "png", date: fixedDate)
        expect(uuidName.hasPrefix("image-") && uuidName.hasSuffix(".webp"), "UUID WebP gets clean default name keeping .webp (got \(uuidName))")
        let numName = SmartNamer.webImageFileName(preferredName: "1234567890123.jpg", fallbackExtension: "png", date: fixedDate)
        expect(numName.hasPrefix("image-") && numName.hasSuffix(".jpg"), "Long numeric ID JPEG gets clean default name (got \(numName))")
        expect(SmartNamer.webImageFileName(preferredName: "hero-banner.webp", fallbackExtension: "png", date: fixedDate) == "hero-banner.webp", "Clean web filename hero-banner.webp preserved")
        expect(SmartNamer.webImageFileName(preferredName: "IMG_4821.HEIC", fallbackExtension: "png", date: fixedDate) == "IMG_4821.heic", "Camera filename IMG_4821 preserved (extension lowercased)")
        expect(SmartNamer.webImageFileName(preferredName: "Penguin.jpg", fallbackExtension: "png", date: fixedDate) == "Penguin.jpg", "Normal filename Penguin.jpg preserved")

        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("NotchDrawerDemoFixTest-\(UUID().uuidString)", isDirectory: true)
        let stageRoot = tempRoot.appendingPathComponent("Managed", isDirectory: true)
        let subDir = tempRoot.appendingPathComponent("SampleFolder", isDirectory: true)
        try? fm.createDirectory(at: subDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        let file1 = tempRoot.appendingPathComponent("alpha.txt")
        let file2 = tempRoot.appendingPathComponent("beta.txt")
        try? Data("hello world".utf8).write(to: file1)
        try? Data(repeating: 0x42, count: 2048).write(to: file2)

        let manager = StagingManager(rootDirectory: stageRoot)
        let store = TrayStore(stagingManager: manager, defaults: nil)

        // 2. Adding a new file after Clear retires stale Undo Clear.
        store.addFileURL(file1)
        store.clearTray(saveForUndo: true)
        expect(store.canUndoClear, "Undo Clear enabled right after clearing")
        store.addFileURL(file2)
        expect(!store.canUndoClear, "Adding a new file clears stale Undo Clear state")

        // 3. hasUnknownRegularFileSizes ignores folders with nil size, flags unknown regular files.
        store.addFileURL(subDir)
        expect(!store.hasUnknownRegularFileSizes, "Folder with nil size does not mark regular sizes as unknown")
        let unknownFile = tempRoot.appendingPathComponent("unknown.bin")
        try? Data("xyz".utf8).write(to: unknownFile)
        store.addFileURL(unknownFile)
        // Simulate a nil size by mutating via ephemeral file removal before zip? Instead verify known regular files stay false,
        // and verify live ZipBundleEntry size resolution for all files.
        expect(!store.hasUnknownRegularFileSizes, "Readable regular files all have known sizes")

        // 4. createZipIntoTray resolves live fileSizeBytes on every non-directory ZipBundleEntry.
        if let zipItem = try? await store.createZipIntoTray() {
            for entry in zipItem.bundledEntries where !entry.isDirectory {
                expect(entry.fileSizeBytes != nil && (entry.fileSizeBytes ?? 0) > 0, "ZIP entry \(entry.name) has live non-zero fileSizeBytes")
            }
            let betaEntry = zipItem.bundledEntries.first(where: { $0.name == "beta.txt" })
            expect(betaEntry?.fileSizeBytes == 2048, "ZIP entry beta.txt reports exact 2048 bytes (got \(String(describing: betaEntry?.fileSizeBytes)))")
        } else {
            expect(false, "createZipIntoTray failed in testDemoVideoPolishFixes")
        }

        // 5. Verify hasUnknownRegularFileSizes returns true when a regular file lacks size metadata.
        let sizeStore = TrayStore(stagingManager: manager, defaults: nil)
        expect(!sizeStore.hasUnknownRegularFileSizes, "Empty store has no unknown regular file sizes")
        let fakeProtectedMissing = fm.homeDirectoryForCurrentUser.appendingPathComponent("Desktop/NotchDrawerNonExistentSizeTest.pdf")
        expect(sizeStore.addFileURL(fakeProtectedMissing), "Protected URL without disk attributes added for size test")
        expect(sizeStore.hasUnknownRegularFileSizes, "Regular file with nil size flags hasUnknownRegularFileSizes as true")
    }
}
