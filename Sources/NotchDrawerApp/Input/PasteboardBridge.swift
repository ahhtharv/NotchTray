import AppKit
import Foundation
import NotchDrawerCore

struct DroppedImagePayload: Sendable {
    let data: Data
    let fileExtension: String
    let preferredName: String?
}

@MainActor
enum PasteboardBridge {
    static let jpegPasteboardType = NSPasteboard.PasteboardType("public.jpeg")
    static let webpPasteboardType = NSPasteboard.PasteboardType("org.webmproject.webp")
    static let gifPasteboardType = NSPasteboard.PasteboardType("com.compuserve.gif")
    static let heicPasteboardType = NSPasteboard.PasteboardType("public.heic")
    static let svgPasteboardType = NSPasteboard.PasteboardType("public.svg-image")
    static let avifPasteboardType = NSPasteboard.PasteboardType("public.avif")

    private static let spreadsheetPasteboardTypes: [NSPasteboard.PasteboardType] = [
        NSPasteboard.PasteboardType("public.tab-separated-values-text"),
        NSPasteboard.PasteboardType("com.microsoft.excel.biff8"),
        NSPasteboard.PasteboardType("com.apple.iwork.TSNativeData")
    ]

    static func copyItems(_ items: [TrayItem]) -> Int {
        let validURLs = items
            .filter {
                $0.health != .missing &&
                (ProtectedFolderGuard.isProtectedUserFolder($0.url) || FileManager.default.fileExists(atPath: $0.url.path))
            }
            .map { $0.url as NSURL }
        guard !validURLs.isEmpty else { return 0 }

        let pb = NSPasteboard.general
        pb.clearContents()
        return pb.writeObjects(validURLs) ? validURLs.count : 0
    }

    static func copyFileURL(_ url: URL) -> Bool {
        let pb = NSPasteboard.general
        pb.clearContents()
        return pb.writeObjects([url as NSURL])
    }

    static func copyPlainText(_ text: String) -> Bool {
        let pb = NSPasteboard.general
        pb.clearContents()
        return pb.setString(text, forType: .string)
    }

    static func extractImage(from pb: NSPasteboard) -> DroppedImagePayload? {
        let preferredName: String?
        if let rawURL = pb.string(forType: .URL),
           let parsedURL = URL(string: rawURL) {
            let candidate = parsedURL.lastPathComponent
            preferredName = (!candidate.isEmpty && candidate != "/") ? candidate : nil
        } else {
            preferredName = nil
        }

        if let gif = pb.data(forType: gifPasteboardType), !gif.isEmpty {
            return DroppedImagePayload(data: gif, fileExtension: "gif", preferredName: preferredName)
        }
        if let heic = pb.data(forType: heicPasteboardType), !heic.isEmpty {
            return DroppedImagePayload(data: heic, fileExtension: "heic", preferredName: preferredName)
        }
        if let svg = pb.data(forType: svgPasteboardType), !svg.isEmpty {
            return DroppedImagePayload(data: svg, fileExtension: "svg", preferredName: preferredName)
        }
        if let avif = pb.data(forType: avifPasteboardType), !avif.isEmpty {
            return DroppedImagePayload(data: avif, fileExtension: "avif", preferredName: preferredName)
        }
        if let png = pb.data(forType: .png), !png.isEmpty {
            return DroppedImagePayload(data: png, fileExtension: "png", preferredName: preferredName)
        }
        if let jpeg = pb.data(forType: jpegPasteboardType), !jpeg.isEmpty {
            return DroppedImagePayload(data: jpeg, fileExtension: "jpg", preferredName: preferredName)
        }
        if let webp = pb.data(forType: webpPasteboardType), !webp.isEmpty {
            return DroppedImagePayload(data: webp, fileExtension: "webp", preferredName: preferredName)
        }
        if let tiff = pb.data(forType: .tiff),
           let png = pngBytes(fromTIFF: tiff), !png.isEmpty {
            return DroppedImagePayload(data: png, fileExtension: "png", preferredName: preferredName)
        }
        return nil
    }

    /// Imports file URLs, images, or text snippets from the general pasteboard into the tray.
    @discardableResult
    static func ingestFromClipboard(into store: TrayStore) -> Int {
        let pb = NSPasteboard.general
        var added = 0

        // 1. Prefer real file URLs when present.
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty {
            for url in urls {
                if store.addFileURL(url) {
                    added += 1
                }
            }
            return added
        }

        // 2. When copying spreadsheet/tabular cells (Excel, Numbers, Keynote), prefer text over raster snapshot.
        let types = pb.types ?? []
        let hasSpreadsheet = spreadsheetPasteboardTypes.contains { types.contains($0) }
        if hasSpreadsheet,
           let text = pb.string(forType: .string),
           !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if let saved = try? store.stagingManager.saveEphemeralText(text),
               store.addEphemeralFile(at: saved) {
                return 1
            }
        }

        // 3. Next, check raw GIF/HEIC/SVG/AVIF/PNG/JPEG/WebP/TIFF image data (screenshots, copied web images).
        if let image = extractImage(from: pb) {
            let name = SmartNamer.webImageFileName(preferredName: image.preferredName, fallbackExtension: image.fileExtension)
            if let saved = try? store.stagingManager.saveEphemeralData(image.data, fileName: name),
               store.addEphemeralFile(at: saved) {
                return 1
            }
        }

        // 4. Finally, capture plain text snippets with smart slug & extension detection.
        if let text = pb.string(forType: .string),
           !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if let saved = try? store.stagingManager.saveEphemeralText(text),
               store.addEphemeralFile(at: saved) {
                return 1
            }
        }

        return added
    }

    static func pngBytes(fromTIFF data: Data) -> Data? {
        guard let rep = NSBitmapImageRep(data: data) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }
}
