import Foundation

public enum TrayItemKind: String, Equatable, Sendable {
    /// Zero-copy pointer to an existing file or folder on disk.
    case fileReference
    /// App-managed temporary file created from pasted/dropped image, promise, or text snippet.
    case ephemeralTemp
}

public enum TrayItemHealth: String, Equatable, Sendable {
    case healthy
    case missing
    case cloudOnly
}

public struct ZipBundleEntry: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let fileSizeBytes: Int64?
    public let isDirectory: Bool
    public let sourceURL: URL?

    public init(
        id: UUID = UUID(),
        name: String,
        fileSizeBytes: Int64? = nil,
        isDirectory: Bool = false,
        sourceURL: URL? = nil
    ) {
        self.id = id
        self.name = name
        self.fileSizeBytes = fileSizeBytes
        self.isDirectory = isDirectory
        self.sourceURL = sourceURL?.standardizedFileURL
    }
}

public enum ProtectedFolderGuard {
    /// Returns true if the URL lies inside macOS-protected user folders (`Desktop`, `Documents`, `Downloads`),
    /// where passive disk/thumbnail reads trigger repeated OS permission dialogs.
    public static func isProtectedUserFolder(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        let protectedRoots = [
            home + "/Desktop",
            home + "/Documents",
            home + "/Downloads"
        ]
        return protectedRoots.contains { root in
            path == root || path.hasPrefix(root + "/")
        }
    }

    /// Lightweight filename check for iCloud placeholder files (`.foo.pdf.icloud`) requiring zero disk reads.
    public static func looksLikeCloudPlaceholder(_ url: URL) -> Bool {
        let name = url.lastPathComponent
        return name.hasPrefix(".") && name.lowercased().hasSuffix(".icloud")
    }
}

public struct TrayItem: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var url: URL
    public var displayName: String
    public let kind: TrayItemKind
    public var fileSizeBytes: Int64?
    public let addedAt: Date
    public var isOffloaded: Bool
    public var health: TrayItemHealth
    public let parentFolderName: String
    public let isDirectoryHint: Bool
    public var hasCustomName: Bool
    /// Source item IDs packed inside this item when it was created by the tray's ZIP action.
    public var bundledSourceIDs: [UUID]
    /// Detailed entries packed inside this ZIP bundle for the Quick Look contents window.
    public var bundledEntries: [ZipBundleEntry]

    public var bundledFileNames: [String] {
        get { bundledEntries.map(\.name) }
        set {
            bundledEntries = newValue.map { ZipBundleEntry(name: $0) }
        }
    }

    public init(
        id: UUID = UUID(),
        url: URL,
        displayName: String? = nil,
        kind: TrayItemKind,
        fileSizeBytes: Int64? = nil,
        addedAt: Date = Date(),
        isOffloaded: Bool = false,
        health: TrayItemHealth = .healthy,
        parentFolderName: String? = nil,
        isDirectoryHint: Bool? = nil,
        hasCustomName: Bool = false,
        bundledSourceIDs: [UUID] = [],
        bundledEntries: [ZipBundleEntry] = [],
        bundledFileNames: [String] = []
    ) {
        let rawHasDirSlash = url.hasDirectoryPath
        let standardized = url.standardizedFileURL
        self.id = id
        self.url = standardized
        self.displayName = displayName ?? standardized.lastPathComponent
        self.kind = kind
        self.fileSizeBytes = fileSizeBytes
        self.addedAt = addedAt
        self.isOffloaded = isOffloaded
        self.health = health
        if let parentFolderName {
            self.parentFolderName = parentFolderName
        } else {
            let parent = standardized.deletingLastPathComponent().lastPathComponent
            self.parentFolderName = parent
        }
        if let isDirectoryHint {
            self.isDirectoryHint = isDirectoryHint
        } else if rawHasDirSlash {
            self.isDirectoryHint = true
        } else if ProtectedFolderGuard.isProtectedUserFolder(standardized) {
            // Avoid guessing from pathExtension on protected folders (e.g. `README`, `Makefile`).
            self.isDirectoryHint = false
        } else {
            var isDir: ObjCBool = false
            self.isDirectoryHint = FileManager.default.fileExists(atPath: standardized.path, isDirectory: &isDir) && isDir.boolValue
        }
        self.hasCustomName = hasCustomName
        self.bundledSourceIDs = bundledSourceIDs
        if !bundledEntries.isEmpty {
            self.bundledEntries = bundledEntries
        } else {
            self.bundledEntries = bundledFileNames.map { ZipBundleEntry(name: $0) }
        }
    }

    public var isDirectory: Bool {
        isDirectoryHint
    }

    public var isTrayZipBundle: Bool {
        !bundledSourceIDs.isEmpty
    }

    public var fileExtension: String {
        (displayName as NSString).pathExtension
    }

    public var stemName: String {
        (displayName as NSString).deletingPathExtension
    }
}
