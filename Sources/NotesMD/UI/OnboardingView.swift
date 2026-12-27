import AppKit
import NotesMDCore
import SwiftUI

struct OnboardingView: View {
    @ObservedObject var state: AppState

    private let pane = AXBridge.permissionPane
    private let labels = AXBridge.permissionLabels

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "note.text")
                    .font(.system(size: 36))
                    .foregroundStyle(Color(red: 0.95, green: 0.78, blue: 0.18))
                VStack(alignment: .leading, spacing: 4) {
                    Text("NotesMD")
                        .font(.largeTitle.bold())
                    Text("A Markdown companion for Apple Notes")
                        .foregroundStyle(.secondary)
                }
            }

            Text("Keyboard shortcuts and the selection toolbar need permission to work with Apple Notes.")
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 10) {
                permissionRow(
                    ok: state.accessibilityTrusted,
                    title: permissionTitle,
                    detail: permissionDetail
                )
                permissionRow(
                    ok: state.notesRunning,
                    title: "Notes is open  备忘录已打开",
                    detail: "The first time NotesMD talks to Notes, macOS will ask for Automation. Allow Notes."
                )
            }

            if !state.accessibilityTrusted {
                Text(rebuildHint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Button(permissionButtonTitle) {
                    state.requestAccessibility()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(state.controlAccess == .allApps)

                Button("Open Notes") {
                    NotesBridge.launch()
                }
                Spacer()
                Button(state.accessibilityTrusted ? "Done" : "Continue anyway") {
                    state.refreshPermissions()
                    state.onboardingVisible = false
                }
            }
        }
        .padding(28)
        .frame(width: 580)
        .onAppear {
            state.refreshPermissions()
            if !state.accessibilityTrusted {
                if pane.supportsPerAppAccess {
                    state.registerAccessibilityRequest()
                } else {
                    state.requestAccessibility()
                }
            }
        }
        .onChange(of: state.accessibilityTrusted) { _, trusted in
            // Keep the window open for Notes-only access so the Always setting can be checked.
            if trusted && state.controlAccess == .allApps {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    state.onboardingVisible = false
                }
            }
        }
    }

    private var permissionTitle: String {
        labels.pane == pane.name ? pane.name : "\(pane.name)  \(labels.pane)"
    }

    private var permissionButtonTitle: String {
        if state.controlAccess == .allApps { return "Permission On" }
        return pane.supportsPerAppAccess ? "Open System Settings…" : "Grant Permission…"
    }

    private var permissionDetail: String {
        switch state.controlAccess {
        case .notesOnly:
            return "Granted for Notes. Set Notes to “\(labels.always)” so shortcuts and formatting keep working."
        case .allApps:
            return "Granted. Slash commands and the follow bar can run."
        case .none:
            if pane.supportsPerAppAccess {
                return """
                1. System Settings → Privacy & Security → \(labels.pane)
                2. Click + and choose NotesMD.
                3. Click “\(labels.chooseApps)”, then click + and add Notes.
                4. Change Notes from “\(labels.askFirst)” to “\(labels.always)” and click Done.
                """
            }
            return "System Settings → Privacy & Security → \(labels.pane) → turn on NotesMD."
        }
    }

    private var rebuildHint: String {
        if pane.supportsPerAppAccess {
            return "If NotesMD is already in the list, click ⓘ beside it to change its apps. After a rebuild, remove NotesMD with − and add it again."
        }
        return "If NotesMD is already in the list but still off, remove it, click the button below, then enable the new row. Rebuilding the app creates a new identity."
    }

    private func permissionRow(ok: Bool, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: ok ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(ok ? .green : .secondary)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
