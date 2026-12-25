import AppKit
import SwiftUI

/// Signals a palette dismissal to the presented surface so it can run its exit
/// animation before the host tears it down.
final class WorkspaceCommandOverlayDismissCoordinator: ObservableObject {
    @Published var isDismissing = false
}

private struct WorkspaceCommandOverlayDismissCoordinatorKey: EnvironmentKey {
    static let defaultValue: WorkspaceCommandOverlayDismissCoordinator? = nil
}

extension EnvironmentValues {
    var workspaceCommandOverlayDismissCoordinator: WorkspaceCommandOverlayDismissCoordinator? {
        get { self[WorkspaceCommandOverlayDismissCoordinatorKey.self] }
        set { self[WorkspaceCommandOverlayDismissCoordinatorKey.self] = newValue }
    }
}

/// Geometry for the palette surface: centred, hanging from a fixed line near the
/// top so the input stays put while the list under it grows and shrinks. The
/// origin is top-left, as in SwiftUI. Kept separate from the view so it
/// stays unit-testable (`WorkspaceChromeLayoutTests`).
enum WorkspaceCommandOverlayLayout {
    static let preferredWidth: CGFloat = 640
    static let edgeInset: CGFloat = 24
    static let topFraction: CGFloat = 0.12

    static func targetFrame(in bounds: NSRect, preferredHeight: CGFloat) -> NSRect? {
        let availableWidth = bounds.width - edgeInset * 2
        let availableHeight = bounds.height - edgeInset * 2
        guard availableWidth > 0,
              availableHeight > 0,
              preferredHeight > 0 else {
            return nil
        }

        let width = min(preferredWidth, availableWidth)
        let height = min(preferredHeight, availableHeight)
        // The fraction gives way before the palette has to shrink.
        let lowestTop = bounds.height - edgeInset - height
        let top = min(max(bounds.height * topFraction, edgeInset), lowestTop)
        return NSRect(
            x: bounds.midX - width / 2,
            y: bounds.minY + top,
            width: width,
            height: height
        )
    }
}
