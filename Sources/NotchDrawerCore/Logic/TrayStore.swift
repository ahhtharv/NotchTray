import Foundation
import Observation

public struct SelectionModifiers: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let command = SelectionModifiers(rawValue: 1 << 0)
    public static let shift = SelectionModifiers(rawValue: 1 << 1)
}

@MainActor
@Observable
public final class TrayStore {
    public private(set) var items: [TrayItem] = [] {
        didSet {
            if oldValue.count != items.count {
                onItemsCountChanged?()
            }
        }
    }

    public var onItemsCountChanged: (@MainActor () -> Void)?
    public var onBannerStateChanged: (@MainActor () -> Void)?

    public var selectedIDs: Set<UUID> = []
    public var focusedItemID: UUID?
    public var renamingItemID: UUID?
    public private(set) var pulsingDuplicateID: UUID?

    public var isPinned: Bool = false {
        didSet {
            if isPinned {
                cancelAutoClear()
                cancelIdleTimer()
            } else if !items.isEmpty {
                resetIdleTimer()
            }
        }
    }

    public var isPointerOverTray: Bool = false
    public var isDraggingOut: Bool = false
    public var isQuickLookOpen: Bool = false
    public var isAirDropOpen: Bool = false
    /// ID of the tray-created ZIP card whose inline contents peek drawer is currently expanded.
    /// Intentionally NOT part of `isModalLocked` so moving away still auto-closes the tray.
    public var peekingZipID: UUID? = nil

    public private(set) var isCreatingZip: Bool = false {
        didSet {
            if oldValue != isCreatingZip { onBannerStateChanged?() }
        }
    }
    public private(set) var zipProgressLabel: String?
    public private(set) var pendingClearRemaining: TimeInterval? {
        didSet {
            if (oldValue == nil) != (pendingClearRemaining == nil) { onBannerStateChanged?() }
        }
    }
    public private(set) var pendingClearTotal: TimeInterval = 6.0
    public private(set) var pendingClearReason: String?
    public private(set) var canUndoClear: Bool = false
    public private(set) var toastMessage: String? {
        didSet {
            if (oldValue == nil) != (toastMessage == nil) { onBannerStateChanged?() }
        }
    }

    public var settings: TraySettings {
        didSet {
            saveSettings()
            if oldValue.idleTimeoutMinutes != settings.idleTimeoutMinutes {
                resetIdleTimer()
            }
        }
    }

    public let stagingManager: StagingManager
    private let fileManager: FileManager
    private let defaults: UserDefaults?

    private var lastSelectionAnchorID: UUID?
    private var undoSnapshot: [TrayItem] = []
    private var autoClearTask: Task<Void, Never>?
    private var idleClearTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var pulseTask: Task<Void, Never>?

    public init(
        stagingManager: StagingManager = StagingManager(),
        fileManager: FileManager = .default,
        defaults: UserDefaults? = .standard
    ) {
        self.stagingManager = stagingManager
        self.fileManager = fileManager
        self.defaults = defaults
        self.settings = Self.loadSettings(from: defaults)
    }

    // MARK: - Computed Properties

    public var isEmpty: Bool { items.isEmpty }

    public var isModalLocked: Bool {
        isPinned || renamingItemID != nil || isQuickLookOpen || isDraggingOut || isCreatingZip || isAirDropOpen
    }

    public var peekingZipItem: TrayItem? {
        guard let id = peekingZipID else { return nil }
        return items.first(where: { $0.id == id && $0.isTrayZipBundle })
    }

    public func toggleZipPeek(for id: UUID) {
        if peekingZipID == id {
            peekingZipID = nil
            return
        }
        if items.contains(where: { $0.id == id && $0.isTrayZipBundle }) {
            peekingZipID = id
            focusedItemID = id
        }
    }

    /// IDs of items currently packed inside any tray-created ZIP bundle in the tray.
    public var bundledIntoZipSourceIDs: Set<UUID> {
        var ids: Set<UUID> = []
        for item in items where item.isTrayZipBundle {
            ids.formUnion(item.bundledSourceIDs)
        }
        return ids
    }

    public var isCountdownPaused: Bool {
        isPointerOverTray || isPinned || isModalLocked
    }

    public var totalSizeBytes: Int64 {
        items.compactMap(\.fileSizeBytes).reduce(0, +)
    }

    public var hasUnknownRegularFileSizes: Bool {
        items.contains { !$0.isDirectory && $0.fileSizeBytes == nil }
    }

    public var duplicateFilenameIDs: Set<UUID> {
        SmartNamer.duplicateFilenameIDs(in: items)
    }

    /// Items targeted by Drag/ZIP/Copy/Staging actions: selected healthy items if any, else all healthy items.
    public var activeActionItems: [TrayItem] {
        let pool: [TrayItem]
        if !selectedIDs.isEmpty {
            pool = items.filter { selectedIDs.contains($0.id) }
        } else {
            pool = items
        }
        return pool.filter { $0.health != .missing }
    }

    /// True if all healthy items are selected or no subset selection is active.
    public var isTargetingSubset: Bool {
        !selectedIDs.isEmpty && selectedIDs.count < items.count
    }

    // MARK: - Adding Items

    @discardableResult
    public func addFileURL(_ url: URL) -> Bool {
        let nsURL = url as NSURL
        let resolved = (nsURL.isFileReferenceURL() ? nsURL.filePathURL : nil) ?? url
        let hasDirSlash = url.hasDirectoryPath || resolved.hasDirectoryPath
        let standardized = resolved.standardizedFileURL
        guard standardized.isFileURL else { return false }

        if let existing = items.first(where: { $0.url == standardized }) {
            triggerDuplicatePulse(for: existing.id)
            return false
        }

        let health = Self.evaluateHealth(for: standardized, fileManager: fileManager)
        guard health != .missing else {
            showToast("File no longer exists")
            return false
        }

        let size = Self.fileSize(at: standardized, fileManager: fileManager)
        let item = TrayItem(
            url: standardized,
            kind: .fileReference,
            fileSizeBytes: size,
            health: health,
            isDirectoryHint: hasDirSlash ? true : nil
        )
        appendItem(item)
        return true
    }

    @discardableResult
    public func addEphemeralFile(at url: URL, displayName: String? = nil) -> Bool {
        let standardized = url.standardizedFileURL
        if let existing = items.first(where: { $0.url == standardized }) {
            triggerDuplicatePulse(for: existing.id)
            return false
        }

        guard fileManager.fileExists(atPath: standardized.path) else {
            return false
        }

        let size = Self.fileSize(at: standardized, fileManager: fileManager)
        let item = TrayItem(
            url: standardized,
            displayName: displayName,
            kind: .ephemeralTemp,
            fileSizeBytes: size,
            health: .healthy
        )
        appendItem(item)
        return true
    }

    // MARK: - Selection & Keyboard Navigation

    public func selectItem(_ id: UUID, modifiers: SelectionModifiers = []) {
        guard let clickedIndex = items.firstIndex(where: { $0.id == id }) else { return }

        if modifiers.contains(.shift),
           let anchorID = lastSelectionAnchorID ?? focusedItemID,
           let anchorIndex = items.firstIndex(where: { $0.id == anchorID }) {
            let low = min(anchorIndex, clickedIndex)
            let high = max(anchorIndex, clickedIndex)
            let rangeIDs = items[low...high].map(\.id)
            if modifiers.contains(.command) {
                selectedIDs.formUnion(rangeIDs)
            } else {
                selectedIDs = Set(rangeIDs)
            }
            focusedItemID = id
            return
        }

        if modifiers.contains(.command) {
            if selectedIDs.contains(id) {
                selectedIDs.remove(id)
            } else {
                selectedIDs.insert(id)
            }
            lastSelectionAnchorID = id
            focusedItemID = id
            return
        }

        if modifiers.isEmpty && selectedIDs == [id] {
            selectedIDs.removeAll()
            lastSelectionAnchorID = nil
            focusedItemID = id
            return
        }

        selectedIDs = [id]
        lastSelectionAnchorID = id
        focusedItemID = id
    }

    public func selectAll() {
        selectedIDs = Set(items.map(\.id))
        if focusedItemID == nil {
            focusedItemID = items.first?.id
        }
    }

    public func clearSelection() {
        selectedIDs.removeAll()
        lastSelectionAnchorID = nil
    }

    public func moveFocus(delta: Int) {
        guard !items.isEmpty else { return }
        guard let currentID = focusedItemID,
              let index = items.firstIndex(where: { $0.id == currentID }) else {
            let first = items[0].id
            focusedItemID = first
            selectedIDs = [first]
            lastSelectionAnchorID = first
            return
        }

        let nextIndex = min(max(index + delta, 0), items.count - 1)
        let nextID = items[nextIndex].id
        focusedItemID = nextID
        selectedIDs = [nextID]
        lastSelectionAnchorID = nextID
    }

    // MARK: - Removal & Rename

    public func removeItem(id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        let removed = items.remove(at: index)
        selectedIDs.remove(id)
        if focusedItemID == id {
            focusedItemID = items.indices.contains(index) ? items[index].id : items.last?.id
        }
        if renamingItemID == id {
            renamingItemID = nil
        }
        if peekingZipID == id {
            peekingZipID = nil
        }
        if removed.kind == .ephemeralTemp {
            stagingManager.removeTempFile(at: removed.url)
        }
        if items.isEmpty {
            cancelAutoClear()
            cancelIdleTimer()
            isPinned = false
            selectedIDs.removeAll()
            focusedItemID = nil
        }
    }

    public func removeSelectedItems() {
        let targets = !selectedIDs.isEmpty
            ? Array(selectedIDs)
            : (focusedItemID.map { [$0] } ?? [])
        for id in targets {
            removeItem(id: id)
        }
    }

    public func beginRenaming(id: UUID) {
        guard let item = items.first(where: { $0.id == id }) else { return }
        if item.kind == .ephemeralTemp {
            renamingItemID = id
            focusedItemID = id
        } else {
            showToast("Only captured clips can be renamed here")
        }
    }

    public func cancelRenaming() {
        renamingItemID = nil
    }

    @discardableResult
    public func commitRename(id: UUID, newName: String) -> Bool {
        defer { renamingItemID = nil }
        guard let index = items.firstIndex(where: { $0.id == id }) else { return false }
        let item = items[index]
        guard item.kind == .ephemeralTemp else { return false }

        do {
            let newURL = try stagingManager.renameEphemeralFile(at: item.url, to: newName)
            items[index].url = newURL
            items[index].displayName = newURL.lastPathComponent
            items[index].hasCustomName = true
            showToast("Renamed to \(newURL.lastPathComponent)")
            return true
        } catch {
            showToast(error.localizedDescription)
            return false
        }
    }

    // MARK: - Live Disk & iCloud Health

    public func refreshFileHealth() {
        for index in items.indices {
            let url = items[index].url
            if ProtectedFolderGuard.isProtectedUserFolder(url) {
                if items[index].fileSizeBytes == nil,
                   let size = Self.fileSize(at: url, fileManager: fileManager) {
                    items[index].fileSizeBytes = size
                }
                continue
            }
            let updated = Self.evaluateHealth(for: url, fileManager: fileManager)
            if items[index].health != updated {
                items[index].health = updated
            }
            if updated == .healthy {
                items[index].fileSizeBytes = Self.fileSize(at: url, fileManager: fileManager)
            }
        }
    }

    // MARK: - Drag-Out & Partial Offload

    public func handleDragOutCompleted(
        itemIDs: [UUID],
        succeeded: Bool,
        droppedInsideSelf: Bool
    ) {
        isDraggingOut = false

        // Escape hatch: cancel or drop back inside tray leaves items untouched.
        guard succeeded && !droppedInsideSelf else {
            return
        }

        let draggedSet = Set(itemIDs)

        // Option A: dragging out a tray-created ZIP clears BOTH the ZIP and its bundled source items,
        // while keeping Undo available and protecting the ZIP on disk for receiving apps.
        let draggedZips = items.filter { draggedSet.contains($0.id) && $0.isTrayZipBundle }
        if !draggedZips.isEmpty {
            for zip in draggedZips {
                stagingManager.protectForDeferredRemoval(zip.url, after: 60)
            }

            let bundledIDs = Set(draggedZips.flatMap(\.bundledSourceIDs))
            let idsToClear = draggedSet.union(bundledIDs)

            // Snapshot full pre-drag tray so Undo restores both the ZIP and all its sources cleanly.
            let currentURLs = Set(items.map(\.url))
            purgeEphemeralItems(undoSnapshot.filter { !currentURLs.contains($0.url) })
            undoSnapshot = items
            canUndoClear = true

            let clearedSourceCount = items.filter { bundledIDs.contains($0.id) }.count
            items.removeAll { idsToClear.contains($0.id) }
            selectedIDs.subtract(idsToClear)
            if let focused = focusedItemID, idsToClear.contains(focused) {
                focusedItemID = items.first?.id
            }
            if let renaming = renamingItemID, idsToClear.contains(renaming) {
                renamingItemID = nil
            }
            if let peeking = peekingZipID, idsToClear.contains(peeking) {
                peekingZipID = nil
            }

            if items.isEmpty {
                cancelAutoClear()
                cancelIdleTimer()
                isPinned = false
            }

            if clearedSourceCount > 0 {
                showToast("Sent & cleared ZIP + \(clearedSourceCount) source item\(clearedSourceCount == 1 ? "" : "s")")
            } else {
                showToast("Sent & cleared ZIP")
            }
            return
        }

        var sentCount = 0
        for index in items.indices where draggedSet.contains(items[index].id) {
            items[index].isOffloaded = true
            sentCount += 1
        }
        guard sentCount > 0 else { return }

        let healthyItems = items.filter { $0.health != .missing }
        let allSent = !healthyItems.isEmpty && healthyItems.allSatisfy(\.isOffloaded)

        if allSent {
            selectedIDs.removeAll()
            scheduleAutoClear(reason: "All sent")
        } else {
            let remainingCount = healthyItems.filter { !$0.isOffloaded }.count
            showToast("Sent \(sentCount) — \(remainingCount) remaining")
        }
    }

    // MARK: - Auto-Clear, Undo & Idle Lifecycle

    public func scheduleAutoClear(reason: String = "Sent") {
        guard !isPinned, !items.isEmpty else { return }

        let delay = max(1.0, settings.autoClearDelaySeconds)
        pendingClearTotal = delay
        pendingClearRemaining = delay
        pendingClearReason = reason

        autoClearTask?.cancel()
        autoClearTask = Task { [weak self] in
            let step: TimeInterval = 0.1
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, !Task.isCancelled else { return }
                guard let current = self.pendingClearRemaining else { return }

                // Pause countdown cleanly while hovering, dragging, renaming, Quick Looking, or pinned.
                if self.isCountdownPaused {
                    continue
                }

                let next = current - step
                if next <= 0 {
                    self.clearTray(saveForUndo: true)
                    return
                }
                self.pendingClearRemaining = next
            }
        }
    }

    public func cancelAutoClear() {
        autoClearTask?.cancel()
        autoClearTask = nil
        pendingClearRemaining = nil
        pendingClearReason = nil
    }

    public func clearTray(saveForUndo: Bool = true) {
        cancelAutoClear()
        cancelIdleTimer()
        renamingItemID = nil
        peekingZipID = nil
        selectedIDs.removeAll()
        focusedItemID = nil

        guard !items.isEmpty else { return }

        if saveForUndo {
            let activeURLs = Set(items.map(\.url))
            purgeEphemeralItems(undoSnapshot.filter { !activeURLs.contains($0.url) })
            undoSnapshot = items
            canUndoClear = true
        } else {
            purgeEphemeralItems(items)
            purgeEphemeralItems(undoSnapshot)
            undoSnapshot = []
            canUndoClear = false
        }

        let excluded = Set(undoSnapshot.filter { $0.kind == .ephemeralTemp }.map(\.url))
        stagingManager.cleanupManagedArtifacts(excluding: excluded)
        items.removeAll()
        isPinned = false
    }

    public func undoLastClear() {
        guard canUndoClear, !undoSnapshot.isEmpty else { return }
        items = undoSnapshot
        for index in items.indices {
            items[index].isOffloaded = false
            stagingManager.cancelDeferredRemoval(for: items[index].url)
        }
        refreshFileHealth()
        undoSnapshot = []
        canUndoClear = false
        showToast("Restored \(items.count) item\(items.count == 1 ? "" : "s")")
        resetIdleTimer()
    }

    public func handleSystemWillSleep() {
        guard settings.clearOnSleep, !isPinned, !items.isEmpty else { return }
        clearTray(saveForUndo: false)
    }

    // MARK: - Packaging Actions (Lazy On-Demand)

    public func buildZipForActionItems() async throws -> URL {
        let targets = activeActionItems
        guard !targets.isEmpty else {
            throw StagingError.noHealthyItems
        }

        isCreatingZip = true
        zipProgressLabel = "Zipping \(targets.count) item\(targets.count == 1 ? "" : "s")…"
        defer {
            isCreatingZip = false
            zipProgressLabel = nil
        }

        let manager = stagingManager
        let zipURL = try await Task.detached(priority: .userInitiated) {
            try manager.createZipArchive(for: targets)
        }.value

        stagingManager.protectForDeferredRemoval(zipURL, after: 60)
        return zipURL
    }

    /// Zips currently targeted items (selected subset if any, else all healthy non-ZIP items)
    /// and adds the archive into the tray with source lineage tracking.
    @discardableResult
    public func createZipIntoTray() async throws -> TrayItem {
        guard !isCreatingZip else {
            throw StagingError.zipFailed("Already creating a ZIP archive.")
        }

        let targets: [TrayItem]
        if !selectedIDs.isEmpty {
            targets = activeActionItems
        } else {
            let nonBundles = activeActionItems.filter { !$0.isTrayZipBundle }
            targets = nonBundles.isEmpty ? activeActionItems : nonBundles
        }
        guard !targets.isEmpty else {
            throw StagingError.noHealthyItems
        }

        // Prevent accidental ZIP-inside-ZIP when the user clicks ZIP on an already-bundled ZIP.
        if targets.count == 1 && targets[0].isTrayZipBundle {
            showToast("Already a ZIP")
            return targets[0]
        }

        let disambiguated = SmartNamer.disambiguatedNames(for: targets)
        let sourceIDs = targets.map(\.id)
        let entries = targets.map { item -> ZipBundleEntry in
            let isDir = item.isDirectory || Self.isDirectoryOnDisk(item.url, fileManager: fileManager)
            let resolvedSize = isDir ? nil : (item.fileSizeBytes ?? Self.fileSize(at: item.url, fileManager: fileManager))
            if let resolvedSize,
               let srcIdx = items.firstIndex(where: { $0.id == item.id }),
               items[srcIdx].fileSizeBytes == nil {
                items[srcIdx].fileSizeBytes = resolvedSize
            }
            return ZipBundleEntry(
                id: item.id,
                name: disambiguated[item.id] ?? item.displayName,
                fileSizeBytes: resolvedSize,
                isDirectory: isDir,
                sourceURL: item.url
            )
        }

        isCreatingZip = true
        zipProgressLabel = "Zipping \(targets.count) item\(targets.count == 1 ? "" : "s")…"
        defer {
            isCreatingZip = false
            zipProgressLabel = nil
        }

        let manager = stagingManager
        let zipURL = try await Task.detached(priority: .userInitiated) {
            try manager.createZipArchive(for: targets)
        }.value

        guard addEphemeralFile(at: zipURL),
              let index = items.firstIndex(where: { $0.url == zipURL.standardizedFileURL }) else {
            throw StagingError.zipFailed("Could not add archive to tray.")
        }

        items[index].bundledSourceIDs = sourceIDs
        items[index].bundledEntries = entries
        let created = items[index]

        selectedIDs = [created.id]
        lastSelectionAnchorID = created.id
        focusedItemID = created.id
        return created
    }

    /// Drops additional file URLs directly onto an existing tray ZIP card, adding them to the tray
    /// and repacking the ZIP bundle in place with updated source lineage.
    @discardableResult
    public func addItemsToZipBundle(zipItemID: UUID, newURLs: [URL]) async throws -> TrayItem {
        guard !isCreatingZip else {
            throw StagingError.zipFailed("Already updating a ZIP archive.")
        }
        guard let zipIndex = items.firstIndex(where: { $0.id == zipItemID }),
              items[zipIndex].isTrayZipBundle else {
            throw StagingError.noHealthyItems
        }

        let oldZipURL = items[zipIndex].url
        let preserveCustomName = items[zipIndex].hasCustomName
        let previousDisplayName = items[zipIndex].displayName
        let existingIDs = items[zipIndex].bundledSourceIDs
        let existingEntries = items[zipIndex].bundledEntries
        var addedIDs: [UUID] = []

        for rawURL in newURLs {
            let nsURL = rawURL as NSURL
            let resolved = (nsURL.isFileReferenceURL() ? nsURL.filePathURL : nil) ?? rawURL
            let standardized = resolved.standardizedFileURL
            guard standardized.isFileURL, standardized != oldZipURL else { continue }

            if let existing = items.first(where: { $0.url == standardized }) {
                if !existingIDs.contains(existing.id) && !addedIDs.contains(existing.id) {
                    addedIDs.append(existing.id)
                }
            } else {
                let didAdd = stagingManager.isManagedPath(standardized)
                    ? addEphemeralFile(at: standardized)
                    : addFileURL(standardized)
                if didAdd, let newlyAdded = items.first(where: { $0.url == standardized }) {
                    addedIDs.append(newlyAdded.id)
                }
            }
        }

        guard !addedIDs.isEmpty else {
            return items[zipIndex]
        }

        var combinedIDs = existingIDs
        for id in addedIDs where !combinedIDs.contains(id) {
            combinedIDs.append(id)
        }

        // Preserve any previously bundled source even if the user removed its card with `×`.
        var targets: [TrayItem] = []
        var seenURLs = Set<URL>()
        for id in combinedIDs {
            if let live = items.first(where: { $0.id == id && $0.health != .missing }) {
                if seenURLs.insert(live.url.standardizedFileURL).inserted {
                    targets.append(live)
                }
            } else if let prevEntry = existingEntries.first(where: { $0.id == id }),
                      let prevURL = prevEntry.sourceURL,
                      fileManager.fileExists(atPath: prevURL.path),
                      seenURLs.insert(prevURL.standardizedFileURL).inserted {
                let kind: TrayItemKind = stagingManager.isManagedPath(prevURL) ? .ephemeralTemp : .fileReference
                targets.append(
                    TrayItem(
                        id: prevEntry.id,
                        url: prevURL,
                        displayName: prevEntry.name,
                        kind: kind,
                        fileSizeBytes: prevEntry.fileSizeBytes,
                        health: .healthy,
                        isDirectoryHint: prevEntry.isDirectory
                    )
                )
            }
        }

        guard !targets.isEmpty else {
            throw StagingError.noHealthyItems
        }

        let disambiguated = SmartNamer.disambiguatedNames(for: targets)
        let entries = targets.map { item -> ZipBundleEntry in
            let isDir = item.isDirectory || Self.isDirectoryOnDisk(item.url, fileManager: fileManager)
            let resolvedSize = isDir ? nil : (item.fileSizeBytes ?? Self.fileSize(at: item.url, fileManager: fileManager))
            if let resolvedSize,
               let srcIdx = items.firstIndex(where: { $0.id == item.id }),
               items[srcIdx].fileSizeBytes == nil {
                items[srcIdx].fileSizeBytes = resolvedSize
            }
            return ZipBundleEntry(
                id: item.id,
                name: disambiguated[item.id] ?? item.displayName,
                fileSizeBytes: resolvedSize,
                isDirectory: isDir,
                sourceURL: item.url
            )
        }

        isCreatingZip = true
        zipProgressLabel = "Updating ZIP (\(targets.count) files)…"
        defer {
            isCreatingZip = false
            zipProgressLabel = nil
        }

        let manager = stagingManager
        var newZipURL = try await Task.detached(priority: .userInitiated) {
            try manager.createZipArchive(for: targets)
        }.value

        if preserveCustomName,
           let renamed = try? stagingManager.renameEphemeralFile(at: newZipURL, to: previousDisplayName) {
            newZipURL = renamed
        }

        guard let currentIndex = items.firstIndex(where: { $0.id == zipItemID }) else {
            throw StagingError.zipFailed("ZIP bundle was removed during update.")
        }

        let isOldInUndo = undoSnapshot.contains { $0.url == oldZipURL }
        if !isOldInUndo {
            stagingManager.removeTempFile(at: oldZipURL)
        }

        let finalZipURL = newZipURL.standardizedFileURL
        stagingManager.cancelDeferredRemoval(for: finalZipURL)
        items[currentIndex].url = finalZipURL
        items[currentIndex].displayName = finalZipURL.lastPathComponent
        items[currentIndex].hasCustomName = preserveCustomName
        items[currentIndex].fileSizeBytes = Self.fileSize(at: finalZipURL, fileManager: fileManager)
        items[currentIndex].bundledSourceIDs = targets.map(\.id)
        items[currentIndex].bundledEntries = entries

        let updated = items[currentIndex]
        selectedIDs = [updated.id]
        lastSelectionAnchorID = updated.id
        focusedItemID = updated.id
        return updated
    }

    public func createStagingFolderForActionItems() throws -> URL {
        let targets = activeActionItems
        guard !targets.isEmpty else {
            throw StagingError.noHealthyItems
        }
        let folderURL = try stagingManager.createStagingFolder(for: targets)
        stagingManager.protectForDeferredRemoval(folderURL, after: 600)
        return folderURL
    }

    public func createStagingFolderForActionItemsAsync() async throws -> URL {
        let targets = activeActionItems
        guard !targets.isEmpty else {
            throw StagingError.noHealthyItems
        }
        let manager = stagingManager
        let folderURL = try await Task.detached(priority: .userInitiated) {
            try manager.createStagingFolder(for: targets)
        }.value
        stagingManager.protectForDeferredRemoval(folderURL, after: 600)
        return folderURL
    }

    // MARK: - Hover Pause (Do Not Disturb)

    public func pauseHover(for duration: TimeInterval?) {
        if let duration {
            settings.hoverPausedIndefinitely = false
            settings.hoverPausedUntil = Date().addingTimeInterval(duration)
            showToast("Notch hover paused for \(Int(duration / 60)) min")
        } else {
            settings.hoverPausedIndefinitely = true
            settings.hoverPausedUntil = nil
            showToast("Notch hover paused")
        }
    }

    public func resumeHover() {
        settings.hoverPausedIndefinitely = false
        settings.hoverPausedUntil = nil
        showToast("Notch hover resumed")
    }

    // MARK: - Feedback Helpers

    public func showToast(_ message: String, duration: TimeInterval = 2.0) {
        toastMessage = message
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(Int(duration * 1000)))
            guard let self, !Task.isCancelled else { return }
            self.toastMessage = nil
        }
    }

    public func triggerDuplicatePulse(for id: UUID) {
        pulsingDuplicateID = id
        focusedItemID = id
        showToast("Already in tray", duration: 1.5)
        pulseTask?.cancel()
        pulseTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(900))
            guard let self, !Task.isCancelled else { return }
            self.pulsingDuplicateID = nil
        }
    }

    // MARK: - Private Helpers

    private func appendItem(_ item: TrayItem) {
        discardUndoSnapshot()
        cancelAutoClear()
        items.append(item)
        focusedItemID = item.id
        resetIdleTimer()
    }

    private func discardUndoSnapshot() {
        guard canUndoClear || !undoSnapshot.isEmpty else { return }
        let activeURLs = Set(items.map(\.url))
        purgeEphemeralItems(undoSnapshot.filter { !activeURLs.contains($0.url) })
        undoSnapshot = []
        canUndoClear = false
    }

    private func purgeEphemeralItems(_ list: [TrayItem]) {
        for item in list where item.kind == .ephemeralTemp {
            stagingManager.removeTempFile(at: item.url)
        }
    }

    private func resetIdleTimer() {
        idleClearTask?.cancel()
        guard !isPinned, !items.isEmpty, settings.idleTimeoutMinutes > 0 else { return }
        let seconds = max(30, settings.idleTimeoutMinutes * 60)
        idleClearTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(seconds))
                guard let self, !Task.isCancelled else { return }
                guard !self.isPinned, !self.items.isEmpty else { return }
                if self.isPointerOverTray || self.isModalLocked {
                    // Retry cleanly instead of permanently abandoning idle auto-clear.
                    continue
                }
                self.clearTray(saveForUndo: true)
                return
            }
        }
    }

    private func cancelIdleTimer() {
        idleClearTask?.cancel()
        idleClearTask = nil
    }

    public static func evaluateHealth(for url: URL, fileManager: FileManager = .default) -> TrayItemHealth {
        if ProtectedFolderGuard.looksLikeCloudPlaceholder(url) {
            return .cloudOnly
        }
        if ProtectedFolderGuard.isProtectedUserFolder(url) {
            return .healthy
        }

        var st = stat()
        if lstat(url.path, &st) != 0 {
            let err = errno
            // If permission was denied rather than missing, keep the URL usable for drag-out.
            if err == EACCES || err == EPERM {
                return .healthy
            }
            return .missing
        }

        if let values = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]),
           values.ubiquitousItemDownloadingStatus == .notDownloaded {
            return .cloudOnly
        }
        return .healthy
    }

    private static func isDirectoryOnDisk(_ url: URL, fileManager: FileManager) -> Bool {
        var isDir: ObjCBool = false
        return fileManager.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }

    private static func fileSize(at url: URL, fileManager: FileManager) -> Int64? {
        guard let attrs = try? fileManager.attributesOfItem(atPath: url.path),
              let type = attrs[.type] as? FileAttributeType,
              type == .typeRegular,
              let size = attrs[.size] as? NSNumber else {
            return nil
        }
        return size.int64Value
    }

    private static let keyAutoClear = "NotchDrawer.autoClearDelaySeconds"
    private static let keyIdleMinutes = "NotchDrawer.idleTimeoutMinutes"
    private static let keyClearOnSleep = "NotchDrawer.clearOnSleep"
    private static let keyHoverDwell = "NotchDrawer.hoverDwellMilliseconds"
    private static let keyEnableHaptics = "NotchDrawer.enableHaptics"

    private static func loadSettings(from defaults: UserDefaults?) -> TraySettings {
        guard let defaults else { return TraySettings() }
        var s = TraySettings()
        if defaults.object(forKey: keyAutoClear) != nil {
            s.autoClearDelaySeconds = max(1, defaults.double(forKey: keyAutoClear))
        }
        if defaults.object(forKey: keyIdleMinutes) != nil {
            s.idleTimeoutMinutes = max(1, defaults.double(forKey: keyIdleMinutes))
        }
        if defaults.object(forKey: keyClearOnSleep) != nil {
            s.clearOnSleep = defaults.bool(forKey: keyClearOnSleep)
        }
        if defaults.object(forKey: keyHoverDwell) != nil {
            s.hoverDwellMilliseconds = max(50, defaults.integer(forKey: keyHoverDwell))
        }
        if defaults.object(forKey: keyEnableHaptics) != nil {
            s.enableHaptics = defaults.bool(forKey: keyEnableHaptics)
        }
        return s
    }

    private func saveSettings() {
        guard let defaults else { return }
        defaults.set(settings.autoClearDelaySeconds, forKey: Self.keyAutoClear)
        defaults.set(settings.idleTimeoutMinutes, forKey: Self.keyIdleMinutes)
        defaults.set(settings.clearOnSleep, forKey: Self.keyClearOnSleep)
        defaults.set(settings.hoverDwellMilliseconds, forKey: Self.keyHoverDwell)
        defaults.set(settings.enableHaptics, forKey: Self.keyEnableHaptics)
    }
}
