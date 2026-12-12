import SwiftUI

/// The menu distinguishes the saved preference from the language currently resolved by macOS.
struct AppLanguageSetting: View {
    @Bindable var localizer: Localizer

    var displayedLanguage: String {
        if localizer.choice == .system {
            let language = Localizer.Choice(rawValue: localizer.resolvedLanguage) ?? .english
            return tr("System (%@)", language.title)
        }
        return localizer.choice.title
    }

    var body: some View {
        SettingsMenuRow(title: tr("App language"), value: displayedLanguage,
                        identifier: "app-language", options: Localizer.Choice.allCases,
                        label: \.title, selection: $localizer.choice)
    }
}

extension Localizer.Choice {
    var title: String {
        switch self {
        case .system: tr("Follow System")
        case .english: "English"
        case .spanish: "Español"
        case .turkish: "Türkçe"
        }
    }
}
