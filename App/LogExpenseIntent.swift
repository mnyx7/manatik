import AppIntents
import Foundation

struct LogExpenseIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Expense"
    static let description = IntentDescription("Save an expense to Muna.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

    @Parameter(title: "Amount")
    var amount: Double

    @Parameter(title: "Merchant")
    var merchant: String?

    @Parameter(title: "Currency Code")
    var currencyCode: String

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$amount) \(\.$currencyCode) in Muna") {
            \.$merchant
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard amount.isFinite, amount > 0,
              let value = Decimal(string: String(amount), locale: Locale(identifier: "en_US_POSIX")),
              value > 0 else {
            throw $amount.needsValueError("Enter an amount greater than zero.")
        }
        guard let currency = Currency(rawValue: currencyCode),
              Locale.commonISOCurrencyCodes.contains(currency.rawValue) else {
            throw $currencyCode.needsValueError("Enter a currency code such as AZN.")
        }

        do {
            try AppStore.shared.logShortcutExpense(
                amount: value,
                merchant: merchant?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
                currency: currency
            )
        } catch {
            throw ExpenseSaveError()
        }
        return .result()
    }
}

private struct ExpenseSaveError: LocalizedError {
    var errorDescription: String? {
        AppLocalization.string("Muna couldn’t save the expense.", comment: "Shortcuts error")
    }
}
