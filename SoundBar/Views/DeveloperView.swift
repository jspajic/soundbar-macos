import SwiftUI

/// Raw traffic log (every byte sent/received, state diffs with meanings) and a
/// few manual buttons. Opened with the hammer button in the footer.
struct DeveloperView: View {
    let controller: EarbudsController

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button("Connect") { controller.connect() }
                    .disabled(controller.status == .connected || controller.status == .connecting)
                Button("Disconnect") { controller.disconnect() }
                    .disabled(controller.status != .connected)
                Button("Request state") { controller.refresh() }
                    .disabled(controller.status != .connected)
                Button("Self-test") { controller.runSelfTest() }
                    .disabled(controller.status != .connected || controller.isSelfTesting)
                    .help("Changes noise mode and touch tone, checks the earbuds report it, then restores both.")
                Spacer()
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(controller.log.joined(separator: "\n"), forType: .string)
                }
                Button("Clear") { controller.clearLog() }
            }
            .controlSize(.small)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(Array(controller.log.enumerated()), id: \.offset) { index, line in
                            Text(line)
                                .font(.system(size: 10, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(index)
                        }
                    }
                }
                .onChange(of: controller.log.count) { _, count in
                    proxy.scrollTo(count - 1, anchor: .bottom)
                }
            }
            .frame(height: 380)
            .padding(6)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
        }
    }
}
