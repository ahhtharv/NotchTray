import AppKit
import NotchDrawerCore
import Quartz

@MainActor
final class QuickLookCoordinator: NSObject, QLPreviewPanelDataSource {
    var onVisibilityChanged: ((Bool) -> Void)?
    private var previewURLs: [URL] = []
    private var closeObserver: NSObjectProtocol?

    var isCurrentlyVisible: Bool {
        QLPreviewPanel.sharedPreviewPanelExists() && (QLPreviewPanel.shared()?.isVisible ?? false)
    }

    func togglePreview(for items: [TrayItem]) {
        guard let panel = QLPreviewPanel.shared() else { return }

        if panel.isVisible && QLPreviewPanel.sharedPreviewPanelExists() {
            panel.orderOut(nil)
            onVisibilityChanged?(false)
            return
        }

        let urls = items
            .filter {
                $0.health != .missing &&
                (ProtectedFolderGuard.isProtectedUserFolder($0.url) || FileManager.default.fileExists(atPath: $0.url.path))
            }
            .map(\.url)
        guard !urls.isEmpty else { return }

        installCloseObserver(for: panel)
        previewURLs = urls
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 2)
        panel.dataSource = self
        panel.currentPreviewItemIndex = 0
        panel.reloadData()
        panel.makeKeyAndOrderFront(nil)
        onVisibilityChanged?(true)
    }

    func updatePreview(for items: [TrayItem]) {
        guard isCurrentlyVisible,
              let panel = QLPreviewPanel.shared() else { return }
        let urls = items
            .filter {
                $0.health != .missing &&
                (ProtectedFolderGuard.isProtectedUserFolder($0.url) || FileManager.default.fileExists(atPath: $0.url.path))
            }
            .map(\.url)
        guard !urls.isEmpty else { return }
        previewURLs = urls
        panel.currentPreviewItemIndex = 0
        panel.reloadData()
    }

    func closeIfVisible() {
        guard QLPreviewPanel.sharedPreviewPanelExists(),
              let panel = QLPreviewPanel.shared(),
              panel.isVisible else {
            onVisibilityChanged?(false)
            return
        }
        panel.orderOut(nil)
        onVisibilityChanged?(false)
    }

    private func installCloseObserver(for panel: QLPreviewPanel) {
        if let closeObserver {
            NotificationCenter.default.removeObserver(closeObserver)
            self.closeObserver = nil
        }
        closeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: panel,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.onVisibilityChanged?(false)
            }
        }
    }

    // MARK: - QLPreviewPanelDataSource

    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        MainActor.assumeIsolated { previewURLs.count }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        let url: URL? = MainActor.assumeIsolated {
            guard previewURLs.indices.contains(index) else { return nil }
            return previewURLs[index]
        }
        return url.map { $0 as NSURL }
    }
}
