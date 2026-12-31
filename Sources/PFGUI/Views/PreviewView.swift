import AppKit
import PFKit
import SwiftUI

/// Shows the exact pf rules that will be loaded, and what pfctl thinks of them.
/// Only for the curious: nothing here ever has to be edited by hand.
struct PreviewView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let text = model.generated.trimmingCharacters(in: .newlines)
        let lines = text.components(separatedBy: "\n")
        ScrollView {
            HStack(alignment: .top, spacing: 12) {
                Text((1...lines.count).map(String.init).joined(separator: "\n"))
                    .multilineTextAlignment(.trailing)
                    .foregroundStyle(.tertiary)
                Text(text)
                    .textSelection(.enabled)
            }
            .font(.callout.monospaced())
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .safeAreaInset(edge: .bottom) {
            verdict
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .glassEffect()
                .padding(.bottom, 16)
        }
        .toolbar {
            ToolbarItem {
                Button("Copy", systemImage: "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                }
                .help("Copy the rules")
            }
        }
    }

    @ViewBuilder private var verdict: some View {
        if let error = model.syntaxError {
            Label(error, systemImage: "xmark.octagon.fill").symbolRenderingMode(.multicolor)
        } else if !model.config.isValid {
            Label("Some rules or address lists are incomplete.", systemImage: "exclamationmark.triangle.fill")
                .symbolRenderingMode(.multicolor)
        } else {
            Label {
                Text("The firewall accepts these rules.")
            } icon: {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            }
        }
    }
}
