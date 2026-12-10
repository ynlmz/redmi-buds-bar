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
        let title = tr("App language")
        HStack(spacing: 10) {
            Text(title)
                .font(.callout)
                .accessibilityHidden(true)
            Spacer(minLength: 4)
            Menu {
                Picker(title, selection: $localizer.choice) {
                    ForEach(Localizer.Choice.allCases, id: \.self) { choice in
                        Text(verbatim: choice.title).tag(choice)
                    }
                }
                .labelsHidden()
                .pickerStyle(.inline)
            } label: {
                Text(verbatim: displayedLanguage)
                    .lineLimit(1)
            }
            .menuStyle(.borderedButton)
            .controlSize(.small)
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityLabel(Text(title))
            .accessibilityValue(Text(verbatim: displayedLanguage))
            .accessibilityIdentifier("app-language")
        }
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
