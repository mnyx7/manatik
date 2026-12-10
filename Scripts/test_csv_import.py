"""Exercise the production CSV import service, models, and backup codec on macOS."""
from pathlib import Path
import subprocess
import tempfile
root = Path(__file__).resolve().parents[1]
files = ["Utilities/AppLocalization.swift", "Utilities/AppVersionProvider.swift", "Utilities/DateFormatting.swift", "Utilities/DateRangeCalculator.swift", "Utilities/DecimalAmountValidator.swift", "Models/HomeStyle.swift", "Models/MoneyGoals.swift", "Models/PaymentReminder.swift", "Models/TransactionModels.swift", "Models/SettingsModels.swift", "Models/DefaultCategories.swift", "Persistence/AppStatePersistence.swift", "Services/CSVImporter.swift", "Services/CSVImportService.swift", "Services/BackupImportService.swift", "Services/DataRemovalService.swift"]
source = "import Foundation\nenum CurrencyFormatting { static func symbol(for currency: Currency) -> String { currency.rawValue }; static func format(amount: Decimal, currency: Currency) -> String { String(describing: amount) } }\n"
source += "\n".join((root / path).read_text() for path in files)
source += (root / "Tests/CSVImportChecks.swift").read_text()
source += (root / "Tests/BackupImportChecks.swift").read_text()
source += (root / "Tests/DataRemovalChecks.swift").read_text()
with tempfile.TemporaryDirectory(prefix="muna-csv-checks-") as directory:
    main = Path(directory) / "main.swift"
    main.write_text(source)
    subprocess.run(["swift", "-module-cache-path", str(Path(directory) / "cache"), str(main)], check=True)
