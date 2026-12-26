import Foundation

public enum StagingError: LocalizedError, Sendable {
    case noHealthyItems
    case zipFailed(String)
    case renameOutsideManagedRoot
    case renameCollision(String)

    public var errorDescription: String? {
        switch self {
        case .noHealthyItems:
            return "No available files to package."
        case .zipFailed(let message):
            return "ZIP creation failed: \(message)"
        case .renameOutsideManagedRoot:
            return "Only temporary tray captures can be renamed in place."
        case .renameCollision(let name):
            return "A file named \"\(name)\" already exists."
        }
    }
}

public final class StagingManager: @unchecked Sendable {
    public let rootDirectory: URL
    private let fileManager: FileManager
    private let lock = NSLock()
    private var managedDirectories: Set<URL> = []
    private var managedFiles: Set<URL> = []
    private var deferredRemovalTokens: [String: UUID] = [:]

    public init(
        rootDirectory: URL? = nil,
        fileManager: FileManager = .default
    ) {
        self.fileManager = fileManager
        self.rootDirectory = (rootDirectory
            ?? fileManager.temporaryDirectory.appendingPathComponent("NotchDrawer", isDirectory: true))
            .standardizedFileURL
        try? fileManager.createDirectory(at: self.rootDirectory, withIntermediateDirectories: true)
    }

    /// Purges leftover artifacts from previous sessions while preserving the root directory.
    public func cleanupOrphanedArtifacts() {
        guard let contents = try? fileManager.contentsOfDirectory(
            at: rootDirectory,
            includingPropertiesForKeys: nil
        ) else { return }

        for entry in contents {
            try? fileManager.removeItem(at: entry)
        }
        lock.withLock {
            managedDirectories.removeAll()
            managedFiles.removeAll()
            deferredRemovalTokens.removeAll()
        }
    }

    /// Creates a tracked temporary directory for incoming promised files (Photos, Mail, browsers).
    public func makePromiseDirectory() throws -> URL {
        try makeSubdirectory(prefix: "promise")
    }

    /// Writes binary data into an app-managed temporary file.
    public func saveEphemeralData(_ data: Data, fileName: String) throws -> URL {
        let dir = try makeSubdirectory(prefix: "clip")
        let safeName = SmartNamer.sanitizeFileName(fileName, fallback: "clip.dat")
        let destination = uniqueDestination(in: dir, preferredName: safeName)
        try data.write(to: destination, options: .atomic)
        lock.withLock { _ = managedFiles.insert(destination.standardizedFileURL) }
        return destination.standardizedFileURL
    }

    /// Writes a text snippet using content-aware slug & extension detection.
    public func saveEphemeralText(_ text: String, date: Date = Date()) throws -> URL {
        let name = SmartNamer.snippetFileName(for: text, date: date)
        return try saveEphemeralData(Data(text.utf8), fileName: name)
    }

    /// Safely renames an app-managed ephemeral capture on disk, preserving extension if omitted.
    public func renameEphemeralFile(at url: URL, to newDisplayName: String) throws -> URL {
        let source = url.standardizedFileURL
        guard isManagedPath(source) else {
            throw StagingError.renameOutsideManagedRoot
        }

        let trimmed = newDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return source }

        let originalExt = source.pathExtension
        var targetName = SmartNamer.sanitizeFileName(trimmed, fallback: source.lastPathComponent)
        if !originalExt.isEmpty && !targetName.lowercased().hasSuffix(".\(originalExt.lowercased())") {
            targetName = "\(targetName).\(originalExt)"
        }

        let destination = source.deletingLastPathComponent().appendingPathComponent(targetName).standardizedFileURL
        if destination.path == source.path {
            return source
        }

        // Allow case-only renames on APFS (e.g. `notes.txt` -> `Notes.txt`).
        let isCaseOnlyChange = destination.path.lowercased() == source.path.lowercased()
        if !isCaseOnlyChange && fileManager.fileExists(atPath: destination.path) {
            throw StagingError.renameCollision(targetName)
        }

        if isCaseOnlyChange {
            let temp = source.deletingLastPathComponent()
                .appendingPathComponent(".\(UUID().uuidString)-\(targetName)")
            try fileManager.moveItem(at: source, to: temp)
            try fileManager.moveItem(at: temp, to: destination)
        } else {
            try fileManager.moveItem(at: source, to: destination)
        }

        lock.withLock {
            _ = managedFiles.remove(source)
            _ = managedFiles.insert(destination)
        }
        return destination
    }

    /// Creates a flat temporary folder containing hard-links (or copies) with disambiguated filenames.
    public func createStagingFolder(for items: [TrayItem], date: Date = Date()) throws -> URL {
        let healthy = items.filter { fileManager.fileExists(atPath: $0.url.path) }
        guard !healthy.isEmpty else {
            throw StagingError.noHealthyItems
        }

        let container = try makeSubdirectory(prefix: "staging")
        let folderName = SmartNamer.stagingFolderName(for: healthy, date: date)
        let stagingDir = container.appendingPathComponent(folderName, isDirectory: true).standardizedFileURL
        try fileManager.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        lock.withLock { _ = managedDirectories.insert(stagingDir) }

        try populateFolder(stagingDir, with: healthy)
        return stagingDir
    }

    /// Packages healthy items into an on-the-fly `.zip` using `/usr/bin/ditto` with smart naming.
    public func createZipArchive(for items: [TrayItem], date: Date = Date()) throws -> URL {
        let healthy = items.filter { fileManager.fileExists(atPath: $0.url.path) }
        guard !healthy.isEmpty else {
            throw StagingError.noHealthyItems
        }

        var singleDirURL: URL?
        if healthy.count == 1 {
            var isDir: ObjCBool = false
            if fileManager.fileExists(atPath: healthy[0].url.path, isDirectory: &isDir), isDir.boolValue {
                singleDirURL = healthy[0].url
            }
        }

        let workContainer: URL?
        let sourceToArchive: URL
        if let singleDirURL {
            workContainer = nil
            sourceToArchive = singleDirURL
        } else {
            let container = try makeSubdirectory(prefix: "zipwork")
            workContainer = container
            let bundleName = SmartNamer.stagingFolderName(for: healthy, date: date)
            let bundleDir = container.appendingPathComponent(bundleName, isDirectory: true)
            try fileManager.createDirectory(at: bundleDir, withIntermediateDirectories: true)
            try populateFolder(bundleDir, with: healthy)
            sourceToArchive = bundleDir
        }

        defer {
            if let workContainer {
                try? fileManager.removeItem(at: workContainer)
                lock.withLock { _ = managedDirectories.remove(workContainer.standardizedFileURL) }
            }
        }

        let outDir = try makeSubdirectory(prefix: "zip")
        let zipFileName = SmartNamer.zipFileName(for: healthy, date: date)
        let zipURL = outDir.appendingPathComponent(zipFileName).standardizedFileURL

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-c", "-k", "--sequesterRsrc", "--keepParent", sourceToArchive.path, zipURL.path]

        let errorPipe = Pipe()
        process.standardError = errorPipe
        do {
            try process.run()
        } catch {
            try? fileManager.removeItem(at: outDir)
            lock.withLock { _ = managedDirectories.remove(outDir.standardizedFileURL) }
            throw StagingError.zipFailed(error.localizedDescription)
        }

        // Drain stderr BEFORE waiting for exit so large warning output never deadlocks the pipe.
        let errData = errorPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            try? fileManager.removeItem(at: outDir)
            lock.withLock { _ = managedDirectories.remove(outDir.standardizedFileURL) }
            let message = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "ditto failed"
            throw StagingError.zipFailed(message.isEmpty ? "ditto exited with status \(process.terminationStatus)" : message)
        }

        lock.withLock { _ = managedFiles.insert(zipURL) }
        return zipURL
    }

    /// Deletes a single managed file (and removes its empty parent clip folder if safe).
    /// Respects active deferred-removal protection unless `force` is true.
    public func removeTempFile(at url: URL, force: Bool = false) {
        let standardized = url.standardizedFileURL
        guard isManagedPath(standardized) else { return }

        if !force {
            let resolvedPath = standardized.resolvingSymlinksInPath().path
            let isProtected = lock.withLock {
                deferredRemovalTokens[standardized.path] != nil || deferredRemovalTokens[resolvedPath] != nil
            }
            if isProtected { return }
        }

        try? fileManager.removeItem(at: standardized)
        lock.withLock {
            _ = managedFiles.remove(standardized)
            _ = deferredRemovalTokens.removeValue(forKey: standardized.path)
            _ = deferredRemovalTokens.removeValue(forKey: standardized.resolvingSymlinksInPath().path)
        }

        let parent = standardized.deletingLastPathComponent()
        if parent != rootDirectory,
           let contents = try? fileManager.contentsOfDirectory(atPath: parent.path),
           contents.isEmpty {
            try? fileManager.removeItem(at: parent)
            lock.withLock { _ = managedDirectories.remove(parent) }
        }
    }

    /// Cancels any pending deferred deletion for a URL (e.g. when Undo restores a dragged ZIP).
    public func cancelDeferredRemoval(for url: URL) {
        let standardized = url.standardizedFileURL
        let resolvedPath = standardized.resolvingSymlinksInPath().path
        lock.withLock {
            _ = deferredRemovalTokens.removeValue(forKey: standardized.path)
            _ = deferredRemovalTokens.removeValue(forKey: resolvedPath)
        }
    }

    /// Protects an artifact from immediate cleanup so receiving apps finish reading it.
    /// Uses a cancellation token so Undo or re-activation never gets deleted out from under the user.
    public func protectForDeferredRemoval(_ url: URL, after delay: TimeInterval) {
        let target = url.standardizedFileURL
        guard isManagedPath(target) else { return }

        let token = UUID()
        lock.withLock { deferredRemovalTokens[target.path] = token }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            let shouldDelete = self.lock.withLock { () -> Bool in
                guard self.deferredRemovalTokens[target.path] == token else {
                    return false
                }
                self.deferredRemovalTokens.removeValue(forKey: target.path)
                return true
            }
            guard shouldDelete else { return }

            try? self.fileManager.removeItem(at: target)
            let parent = target.deletingLastPathComponent()
            if parent != self.rootDirectory,
               let contents = try? self.fileManager.contentsOfDirectory(atPath: parent.path),
               contents.isEmpty {
                try? self.fileManager.removeItem(at: parent)
                self.lock.withLock { _ = self.managedDirectories.remove(parent) }
            }
            self.lock.withLock {
                _ = self.managedFiles.remove(target)
                _ = self.managedDirectories.remove(target)
            }
        }
    }

    /// Cleans all managed artifacts except explicitly excluded or deferred-removal paths.
    public func cleanupManagedArtifacts(excluding excludedURLs: Set<URL> = []) {
        let (dirs, files, deferred) = lock.withLock {
            (Array(managedDirectories), Array(managedFiles), Set(deferredRemovalTokens.keys))
        }

        let protectedPaths = deferred.union(excludedURLs.map { $0.standardizedFileURL.path })

        for file in files {
            let path = file.standardizedFileURL.path
            let isProtected = protectedPaths.contains { path == $0 || path.hasPrefix($0 + "/") }
            if !isProtected {
                try? fileManager.removeItem(at: file)
                lock.withLock { _ = managedFiles.remove(file) }
            }
        }

        // Remove deepest directories first.
        for dir in dirs.sorted(by: { $0.path.count > $1.path.count }) {
            let dirPath = dir.standardizedFileURL.path
            let isProtected = protectedPaths.contains {
                $0 == dirPath || $0.hasPrefix(dirPath + "/") || dirPath.hasPrefix($0 + "/")
            }
            if !isProtected {
                try? fileManager.removeItem(at: dir)
                lock.withLock { _ = managedDirectories.remove(dir) }
            }
        }
    }

    /// Returns true if the URL lives inside this manager's root directory (handling `/var` vs `/private/var`).
    public func isManagedPath(_ url: URL) -> Bool {
        let rootPath = rootDirectory.resolvingSymlinksInPath().standardizedFileURL.path
        let candidate = url.resolvingSymlinksInPath().standardizedFileURL.path
        return candidate == rootPath || candidate.hasPrefix(rootPath + "/")
    }

    // MARK: - Helpers

    private func populateFolder(_ folder: URL, with items: [TrayItem]) throws {
        let names = SmartNamer.disambiguatedNames(for: items)
        for item in items {
            let targetName = names[item.id] ?? item.url.lastPathComponent
            let destination = uniqueDestination(in: folder, preferredName: targetName)

            var isDir: ObjCBool = false
            guard fileManager.fileExists(atPath: item.url.path, isDirectory: &isDir) else { continue }

            if !isDir.boolValue {
                // Hard-link avoids duplicating large files on the same APFS volume.
                if (try? fileManager.linkItem(at: item.url, to: destination)) != nil {
                    continue
                }
            }
            try fileManager.copyItem(at: item.url, to: destination)
        }
    }

    private func makeSubdirectory(prefix: String) throws -> URL {
        let name = "\(prefix)-\(UUID().uuidString.prefix(8))"
        let dir = rootDirectory.appendingPathComponent(name, isDirectory: true).standardizedFileURL
        try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        lock.withLock { _ = managedDirectories.insert(dir) }
        return dir
    }

    private func uniqueDestination(in directory: URL, preferredName: String) -> URL {
        let baseURL = directory.appendingPathComponent(preferredName)
        if !fileManager.fileExists(atPath: baseURL.path) {
            return baseURL
        }

        let ext = baseURL.pathExtension
        let stem = baseURL.deletingPathExtension().lastPathComponent
        var counter = 2
        while true {
            let name = ext.isEmpty ? "\(stem) (\(counter))" : "\(stem) (\(counter)).\(ext)"
            let candidate = directory.appendingPathComponent(name)
            if !fileManager.fileExists(atPath: candidate.path) {
                return candidate
            }
            counter += 1
        }
    }
}
