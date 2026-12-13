import SwiftUI
import UIKit

struct ApplePaySetupView: View {
    @Environment(\.openURL) private var openURL
    @State private var couldNotOpenShortcuts = false
    @State private var copiedPrompt = false

    private var templateURL: URL? {
        guard let link = Bundle.main.object(forInfoDictionaryKey: "ApplePayShortcutURL") as? String,
              let url = URL(string: link),
              url.scheme == "https", url.host == "www.icloud.com",
              url.path.hasPrefix("/shortcuts/"), url.path != "/shortcuts/" else { return nil }
        return url
    }

    var body: some View {
        Form {
            Section {
                Text("Log new Apple Pay taps on this iPhone with a one-time setup in Shortcuts.")
                if #available(iOS 27, *), let templateURL {
                    Link(destination: templateURL) {
                        Label("Add Apple Pay Shortcut", systemImage: "plus.circle")
                    }
                    Text("After adding the shortcut, select your Wallet cards and turn on Automation.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Button {
                    openShortcuts()
                } label: {
                    Label("Open Shortcuts", systemImage: "arrow.up.right.square")
                }
            }

            if #available(iOS 27, *) {
                Section("Set Up Manually") {
                    step(1, "Open Shortcuts → Automation → +. If Describe a Shortcut appears, tap Editor. In the editor, tap Automation and choose Wallet under Apps.") {
                        diagramRow("Editor", icon: "slider.horizontal.3")
                        diagramRow("Automation", icon: "clock")
                        diagramRow("Wallet / Transaction", icon: "creditcard", highlighted: true)
                    }
                    step(2, "Tap Any Card to choose your cards. Expand the Wallet trigger and turn on Automation.") {
                        shortcutScreenshot("ApplePaySetupTrigger", top: 895, height: 193)
                    }
                    step(3, "Delete Show Shortcut Input if it appears. Search for Log Expense and choose the Muna action.") {
                        shortcutScreenshot("ApplePaySetupAmount", top: 1140, height: 435)
                    }
                    step(4, "In Amount, tap Select Variable and choose Transaction under the Wallet trigger. Tap the blue token and choose Get → Amount. Expand Muna’s action and repeat for Merchant. Enter your currency code, such as AZN.") {
                        diagramRow("Amount", icon: "creditcard", value: "Amount", highlighted: true)
                        diagramRow("Merchant", icon: "creditcard", value: "Merchant", highlighted: true)
                    }
                }

                Section("Check Your Setup") {
                    shortcutScreenshot(
                        "ApplePaySetupComplete",
                        top: 374,
                        height: 1204,
                        highlights: [
                            CGRect(x: 1004, y: 845, width: 201, height: 94),
                            CGRect(x: 314, y: 1196, width: 324, height: 87),
                            CGRect(x: 925, y: 1454, width: 268, height: 71)
                        ]
                    )
                        .accessibilityHidden(true)
                    Label("Automation is green.", systemImage: "checkmark.circle")
                    Label("Amount and Merchant show blue Wallet icons.", systemImage: "checkmark.circle")
                    Text("Tap Back to save. After your next in-store Apple Pay purchase, look for the expense in Muna’s Activity.")
                }
            } else {
                Section("Set Up Manually") {
                    step(1, "In Shortcuts, open Automation, tap + (or New Automation), then look for Wallet or Transaction.") {
                        diagramRow("Automation", icon: "clock")
                        diagramRow("Wallet / Transaction", icon: "creditcard", highlighted: true)
                    }

                    step(2, "Select your Wallet cards and choose Run Immediately.") {
                        diagramRow("Wallet card", icon: "creditcard", detail: "checkmark.circle.fill")
                        diagramRow("Run Immediately", icon: "bolt", highlighted: true)
                    }

                    step(3, "Create a blank automation and add Muna’s Log Expense action.") {
                        diagramRow("Muna", icon: "magnifyingglass")
                        diagramRow("Log Expense", icon: "plus.circle", highlighted: true)
                    }

                    step(4, "Use the transaction’s Amount and Merchant for the matching fields. Enter the currency code, for example AZN, and save.") {
                        diagramRow("Amount", icon: "number", value: "Amount")
                        diagramRow("Merchant", icon: "storefront", value: "Merchant")
                        diagramRow("Currency Code", icon: "globe", value: "AZN")
                        diagramRow("Done", icon: "checkmark", highlighted: true)
                    }

                    step(5, "After your next Apple Pay tap, check Activity in Muna for the new expense.") {
                        diagramRow("Activity", icon: "list.bullet")
                        diagramRow("Apple Pay expense", icon: "creditcard", value: "8.50 AZN", highlighted: true)
                    }
                }
            }

            Section {
                Text("Use a separate automation for cards that need a different currency code.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if #available(iOS 27, *) {
                Section {
                    DisclosureGroup("More Setup Options") {
                        Text("If Describe a Shortcut is available, paste this prompt there. Then check the Wallet trigger and both fields against the example above.")
                            .font(.footnote)
                        Button {
                            UIPasteboard.general.string = AppLocalization.string(
                                "Create a Wallet automation that runs when I tap a card. Add Muna’s Log Expense action. Set Amount to the Wallet transaction’s Amount and Merchant to the transaction’s Merchant. Set Currency Code to AZN.",
                                comment: "Prompt for Apple Intelligence in Shortcuts"
                            )
                            copiedPrompt = true
                        } label: {
                            Label(copiedPrompt ? "Prompt Copied" : "Copy AI Prompt",
                                  systemImage: copiedPrompt ? "checkmark" : "doc.on.doc")
                        }
                    }
                }
            }
        }
        .contentMargins(.bottom, AppTheme.tabBarClearance, for: .scrollContent)
        .navigationTitle("Apple Pay Logging")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Couldn’t open Shortcuts", isPresented: $couldNotOpenShortcuts) {
            Button("OK", role: .cancel) {}
        }
    }

    private func openShortcuts() {
        guard let url = URL(string: "shortcuts://") else { return }
        openURL(url) { accepted in
            couldNotOpenShortcuts = !accepted
        }
    }

    private func shortcutScreenshot(
        _ asset: String, top: CGFloat, height: CGFloat, highlights: [CGRect] = []
    ) -> some View {
        GeometryReader { geometry in
            let scale = geometry.size.width / 1290
            ZStack(alignment: .topLeading) {
                Image(asset)
                    .resizable()
                    .frame(width: geometry.size.width, height: 2796 * scale)
                    .offset(y: -top * scale)

                ForEach(highlights.indices, id: \.self) { index in
                    let rect = highlights[index]
                    RoundedRectangle(cornerRadius: 7)
                        .strokeBorder(.yellow, lineWidth: 2)
                        .frame(width: rect.width * scale, height: rect.height * scale)
                        .offset(x: rect.minX * scale, y: (rect.minY - top) * scale)
                }
            }
        }
        .aspectRatio(1290 / height, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityHidden(true)
    }

    private func step(
        _ number: Int,
        _ instruction: LocalizedStringKey,
        @ViewBuilder illustration: () -> some View
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(number).")
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
                Text(instruction)
                    .font(.subheadline.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 4, content: illustration)
                .padding(8)
                .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 14))
                .accessibilityHidden(true)
        }
        .padding(.vertical, 8)
    }

    private func diagramRow(
        _ title: LocalizedStringKey,
        icon: String,
        value: LocalizedStringKey? = nil,
        detail: String? = nil,
        highlighted: Bool = false
    ) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                Label(title, systemImage: icon)
                Spacer(minLength: 4)
                if let value {
                    Text(value).foregroundStyle(.secondary)
                }
                if let detail {
                    Image(systemName: detail).foregroundStyle(Color.accentColor)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Label(title, systemImage: icon)
                if let value {
                    Text(value).foregroundStyle(.secondary)
                }
                if let detail {
                    Image(systemName: detail).foregroundStyle(Color.accentColor)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.footnote.weight(highlighted ? .semibold : .regular))
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background {
            if highlighted {
                RoundedRectangle(cornerRadius: 8).fill(Color.accentColor.opacity(0.16))
            }
        }
    }
}
