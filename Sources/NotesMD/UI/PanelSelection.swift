import Combine
import Foundation

/// Query and highlighted row for a key panel.
/// Kept on an observable object so the panels build with the Command Line Tools
/// on SDKs where SwiftUI `@State` is an Xcode-only macro.
final class PanelSelection: ObservableObject {
    @Published var query = ""
    @Published var selected = 0

    func reset() {
        query = ""
        selected = 0
    }
}
