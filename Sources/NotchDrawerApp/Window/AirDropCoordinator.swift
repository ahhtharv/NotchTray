import AppKit
import Foundation
import NotchDrawerCore

@MainActor
final class AirDropCoordinator: NSObject, NSSharingServiceDelegate {
    var onCompleted: (([UUID], Bool) -> Void)?

    private var pendingItemIDs: [UUID] = []
    private var activeService: NSSharingService?

    var isSending: Bool {
        activeService != nil
    }

    @discardableResult
    func send(items: [TrayItem]) -> Int {
        guard !isSending else { return 0 }

        let healthy = items.filter {
            $0.health != .missing &&
            (ProtectedFolderGuard.isProtectedUserFolder($0.url) || FileManager.default.fileExists(atPath: $0.url.path))
        }
        guard !healthy.isEmpty else { return 0 }

        let urls = healthy.map { $0.url as NSURL }
        guard let service = NSSharingService(named: .sendViaAirDrop),
              service.canPerform(withItems: urls) else {
            return 0
        }

        pendingItemIDs = healthy.map(\.id)
        activeService = service
        service.delegate = self
        service.perform(withItems: urls)
        return healthy.count
    }

    // MARK: - NSSharingServiceDelegate

    nonisolated func sharingService(_ sharingService: NSSharingService, didShareItems items: [Any]) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            let ids = self.pendingItemIDs
            self.pendingItemIDs = []
            self.activeService = nil
            self.onCompleted?(ids, true)
        }
    }

    nonisolated func sharingService(_ sharingService: NSSharingService, didFailToShareItems items: [Any], error: any Error) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            let ids = self.pendingItemIDs
            self.pendingItemIDs = []
            self.activeService = nil
            self.onCompleted?(ids, false)
        }
    }
}
