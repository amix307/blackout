import AppKit
import BlackoutCore
import BlackoutPresentation
import Combine
import SwiftUI

final class DiagnosticsTextModel: ObservableObject {
    @Published var text = ""
}

struct DiagnosticsView: View {
    @ObservedObject var controller: AppController
    @StateObject private var model = DiagnosticsTextModel()
    private let timer = Timer.publish(every: 2.0, on: .main, in: .common).autoconnect()

    var body: some View {
        let loc = controller.localization
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(loc.diagnosticsViewTitle).font(.headline)
                Spacer()
                Button(loc.refresh) {
                    model.text = controller.diagnosticsText()
                }
                Button(loc.copy) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(model.text, forType: .string)
                }
            }
            ScrollView {
                Text(model.text)
                    .font(.system(size: 11.5, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            }
            .background(Color(nsColor: .textBackgroundColor))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(nsColor: .separatorColor).opacity(0.5)))
        }
        .padding(14)
        .frame(minWidth: 760, idealWidth: 980, minHeight: 480, idealHeight: 760)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            model.text = controller.diagnosticsText()
        }
        .onReceive(timer) { _ in
            model.text = controller.diagnosticsText()
        }
        .onReceive(controller.$settings) { _ in
            // Re-render immediately when the interface language (or any other setting) changes.
            model.text = controller.diagnosticsText()
        }
    }
}

@MainActor
final class DiagnosticsWindowController: NSWindowController, NSWindowDelegate {
    private let controller: AppController

    init(controller: AppController) {
        self.controller = controller
        let hostingView = NSHostingView(rootView: DiagnosticsView(controller: controller))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 980, height: 760),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = controller.localization.diagnosticsWindowTitle
        window.contentView = hostingView
        window.minSize = NSSize(width: 760, height: 480)
        window.isReleasedWhenClosed = false
        window.center()
        super.init(window: window)
        window.delegate = self
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show() {
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Called after the interface language changes: SwiftUI re-renders itself, the window title does not.
    func languageDidChange(_ localization: Localization) {
        window?.title = localization.diagnosticsWindowTitle
    }
}
