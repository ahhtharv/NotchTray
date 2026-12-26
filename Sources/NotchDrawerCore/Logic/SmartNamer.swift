import Foundation

public enum SmartNamer {
    private static let genericImageStems: Set<String> = [
        "image", "img", "download", "downloaded", "untitled", "photo", "picture", "file", "paste", "clipboard", "blob"
    ]

    private static let ignoredParentNames: Set<String> = [
        "", "/", "NotchDrawer", "Clips", "Staging", "Zip", "tmp", "TemporaryItems"
    ]

    /// Produces a human-friendly, content-aware `.zip` archive filename.
    public static func zipFileName(for items: [TrayItem], date: Date = Date()) -> String {
        guard !items.isEmpty else {
            return "NotchDrawer-\(dateStamp(date)).zip"
        }
        if items.count == 1 {
            let stem = sanitizeComponent(items[0].stemName.isEmpty ? items[0].displayName : items[0].stemName)
            return "\(stem.isEmpty ? "NotchDrawer-Bundle" : stem).zip"
        }

        // Check if all items share a meaningful common parent folder.
        let realParents = items
            .filter { $0.kind == .fileReference }
            .map(\.parentFolderName)
            .filter { !isIgnoredParent($0) }
        if realParents.count == items.count,
           let firstParent = realParents.first,
           realParents.allSatisfy({ $0.caseInsensitiveCompare(firstParent) == .orderedSame }) {
            let clean = sanitizeComponent(firstParent)
            if !clean.isEmpty {
                return "\(clean) (\(items.count) files).zip"
            }
        }

        // Check if all items share a meaningful filename prefix (>= 4 alphanumeric characters).
        let stems = items.map { $0.stemName.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let prefix = commonMeaningfulPrefix(in: stems) {
            let clean = sanitizeComponent(prefix)
            if !clean.isEmpty {
                return "\(clean) (\(items.count) files).zip"
            }
        }

        return "NotchDrawer (\(items.count) files - \(shortDate(date))).zip"
    }

    /// Produces a clean folder name for a file-picker staging directory.
    public static func stagingFolderName(for items: [TrayItem], date: Date = Date()) -> String {
        let zipName = zipFileName(for: items, date: date)
        if zipName.lowercased().hasSuffix(".zip") {
            return String(zipName.dropLast(4))
        }
        return zipName
    }

    /// Derives a readable slug and obvious file extension (`.json`, `.md`, or `.txt`) from dropped text.
    public static func snippetFileName(for text: String, date: Date = Date()) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let ext = detectTextExtension(trimmed)

        let firstLine = trimmed
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? trimmed
        let slug = slugifyFirstWords(firstLine, maxWords: 5, maxLength: 36)
        if !slug.isEmpty {
            return "\(slug).\(ext)"
        }
        return "snippet-\(timeStamp(date)).\(ext)"
    }

    /// Returns true if a web image filename is empty, generic (e.g. `image.png`), or an opaque CDN/hash ID.
    public static func shouldReplaceWebImageName(_ rawName: String?) -> Bool {
        guard let raw = rawName?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return true
        }
        let fileNameOnly = (raw as NSString).lastPathComponent
        let stem = (fileNameOnly as NSString).deletingPathExtension
        let cleanedStem = sanitizeComponent(stem)
        if cleanedStem.isEmpty { return true }
        if genericImageStems.contains(cleanedStem.lowercased()) { return true }
        return looksLikeOpaqueHash(cleanedStem)
    }

    /// Preserves clean web-image filenames while replacing generic placeholders or opaque hash IDs.
    public static func webImageFileName(
        preferredName: String?,
        fallbackExtension: String = "png",
        date: Date = Date()
    ) -> String {
        let cleanExt = sanitizeExtension(fallbackExtension, fallback: "png")

        if let raw = preferredName?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            let fileNameOnly = (raw as NSString).lastPathComponent
            let stem = (fileNameOnly as NSString).deletingPathExtension
            let ext = (fileNameOnly as NSString).pathExtension
            let cleanedStem = sanitizeComponent(stem)
            let finalExt = ext.isEmpty ? cleanExt : sanitizeExtension(ext, fallback: cleanExt)

            if !shouldReplaceWebImageName(raw) && !cleanedStem.isEmpty {
                return "\(cleanedStem).\(finalExt)"
            }
            return "image-\(timeStamp(date)).\(finalExt)"
        }

        return "image-\(timeStamp(date)).\(cleanExt)"
    }

    /// Identifies item IDs that share a filename (case-insensitive) with at least one other item.
    public static func duplicateFilenameIDs(in items: [TrayItem]) -> Set<UUID> {
        var counts: [String: Int] = [:]
        for item in items {
            counts[item.displayName.lowercased(), default: 0] += 1
        }
        return Set(items.filter { (counts[$0.displayName.lowercased()] ?? 0) > 1 }.map(\.id))
    }

    /// Returns export filenames disambiguated with parent folder names when collisions exist.
    public static func disambiguatedNames(for items: [TrayItem]) -> [UUID: String] {
        let duplicateIDs = duplicateFilenameIDs(in: items)
        var usedNames: Set<String> = []
        var result: [UUID: String] = [:]

        for item in items {
            let baseName = sanitizeFileName(item.displayName, fallback: item.url.lastPathComponent)
            var candidate = baseName

            if duplicateIDs.contains(item.id) {
                let parent = sanitizeComponent(item.parentFolderName)
                if !parent.isEmpty && !isIgnoredParent(parent) {
                    candidate = appendSuffix(to: baseName, suffix: " (\(parent))")
                }
            }

            if usedNames.contains(candidate.lowercased()) {
                var counter = 2
                let stemBase = candidate
                while true {
                    let numbered = appendSuffix(to: stemBase, suffix: " (\(counter))")
                    if !usedNames.contains(numbered.lowercased()) {
                        candidate = numbered
                        break
                    }
                    counter += 1
                }
            }

            usedNames.insert(candidate.lowercased())
            result[item.id] = candidate
        }

        return result
    }

    public static func sanitizeFileName(_ raw: String, fallback: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != ".", trimmed != ".." else { return fallback }

        let replaced = trimmed
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: "\\", with: "-")

        let hasLeadingDot = replaced.hasPrefix(".")
        let body = hasLeadingDot ? String(replaced.dropFirst()) : replaced
        let cleanedBody = body.trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        guard !cleanedBody.isEmpty else { return fallback }

        let combined = hasLeadingDot ? ".\(cleanedBody)" : cleanedBody
        guard combined != ".", combined != ".." else { return fallback }
        return clampUTF8Length(combined, maxBytes: 240)
    }

    public static func sanitizeComponent(_ raw: String) -> String {
        let collapsed = raw
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: "\\", with: "-")
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " .-_"))
        return String(collapsed.prefix(48))
    }

    // MARK: - Private Helpers

    private static func looksLikeOpaqueHash(_ stem: String) -> Bool {
        let compact = stem.filter { $0 != "-" && $0 != "_" }
        if compact.count >= 16 && compact.allSatisfy({ $0.isHexDigit }) {
            return true
        }
        if compact.count >= 10 && compact.allSatisfy({ $0.isASCII && $0.isNumber }) {
            return true
        }
        return false
    }

    private static func isIgnoredParent(_ name: String) -> Bool {
        if ignoredParentNames.contains(name) { return true }
        if name.hasPrefix("clip-") || name.hasPrefix("staging-") || name.hasPrefix("zip-") {
            return true
        }
        return false
    }

    private static func detectTextExtension(_ trimmed: String) -> String {
        if (trimmed.hasPrefix("{") && trimmed.hasSuffix("}")) ||
           (trimmed.hasPrefix("[") && trimmed.hasSuffix("]")),
           let data = trimmed.data(using: .utf8),
           (try? JSONSerialization.jsonObject(with: data)) != nil {
            return "json"
        }

        let lines = trimmed.components(separatedBy: .newlines)
        if let first = lines.first, first.hasPrefix("# ") {
            return "md"
        }
        if trimmed.contains("```") {
            return "md"
        }
        let bulletCount = lines.filter {
            let t = $0.trimmingCharacters(in: .whitespaces)
            return t.hasPrefix("- ") || t.hasPrefix("* ")
        }.count
        if bulletCount >= 2 {
            return "md"
        }

        return "txt"
    }

    private static func slugifyFirstWords(_ text: String, maxWords: Int, maxLength: Int) -> String {
        let stripped = text
            .replacingOccurrences(of: #"^[#>*\-\s]+"#, with: "", options: .regularExpression)
        let allowed = CharacterSet.alphanumerics
        var words: [String] = []
        var current = ""

        for scalar in stripped.unicodeScalars {
            if allowed.contains(scalar) {
                current.append(Character(scalar))
            } else if !current.isEmpty {
                words.append(current.lowercased())
                current = ""
                if words.count >= maxWords { break }
            }
        }
        if !current.isEmpty && words.count < maxWords {
            words.append(current.lowercased())
        }

        guard !words.isEmpty else { return "" }

        var result = ""
        for word in words {
            let next = result.isEmpty ? word : "\(result)-\(word)"
            if next.count > maxLength && !result.isEmpty { break }
            result = next
        }
        return result.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }

    private static func commonMeaningfulPrefix(in strings: [String]) -> String? {
        guard var prefix = strings.first, !prefix.isEmpty else { return nil }
        for s in strings.dropFirst() {
            prefix = prefix.commonPrefix(with: s, options: .caseInsensitive)
            if prefix.count < 4 { return nil }
        }
        let trimmed = prefix.trimmingCharacters(in: CharacterSet(charactersIn: " -_.,"))
        let alnumCount = trimmed.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.count
        return alnumCount >= 4 ? trimmed : nil
    }

    private static func appendSuffix(to fileName: String, suffix: String) -> String {
        let ext = (fileName as NSString).pathExtension
        let stem = (fileName as NSString).deletingPathExtension
        let combined = ext.isEmpty ? "\(stem)\(suffix)" : "\(stem)\(suffix).\(ext)"
        return clampUTF8Length(combined, maxBytes: 240)
    }

    /// Clamps a filename to fit safely inside macOS's 255-byte `NAME_MAX` limit while preserving its extension.
    private static func clampUTF8Length(_ name: String, maxBytes: Int) -> String {
        if name.utf8.count <= maxBytes { return name }

        let ext = (name as NSString).pathExtension
        let stem = ext.isEmpty ? name : (name as NSString).deletingPathExtension
        let suffix = ext.isEmpty ? "" : ".\(ext)"
        let stemBudget = max(1, maxBytes - suffix.utf8.count)

        var truncatedStem = ""
        var usedBytes = 0
        for ch in stem {
            let chBytes = String(ch).utf8.count
            if usedBytes + chBytes > stemBudget { break }
            truncatedStem.append(ch)
            usedBytes += chBytes
        }
        let cleanedStem = truncatedStem.trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        if cleanedStem.isEmpty {
            return String(name.prefix(32))
        }
        return "\(cleanedStem)\(suffix)"
    }

    private static func sanitizeExtension(_ ext: String, fallback: String) -> String {
        let cleaned = ext
            .lowercased()
            .filter { $0.isLetter || $0.isNumber }
        return cleaned.isEmpty ? fallback : cleaned
    }

    private static func shortDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "MMM d"
        return formatter.string(from: date)
    }

    private static func dateStamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        return formatter.string(from: date)
    }

    private static func timeStamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HHmmss"
        return formatter.string(from: date)
    }
}
