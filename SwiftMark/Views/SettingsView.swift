import SwiftUI

struct SettingsView: View {
    @AppStorage("AppearanceMode") private var appearanceRaw = AppearanceMode.system.rawValue
    @AppStorage("AppLanguage") private var languageRaw = AppLanguage.system.rawValue

    @Environment(\.loc) private var loc

    var body: some View {
        Form {
            Section {
                Picker(loc("Appearance"), selection: $appearanceRaw) {
                    ForEach(AppearanceMode.allCases) { mode in
                        Text(mode.title(loc)).tag(mode.rawValue)
                    }
                }
                .pickerStyle(.segmented)
            } header: {
                Text(loc("Appearance"))
            }

            Section {
                Picker(loc("Language"), selection: $languageRaw) {
                    ForEach(AppLanguage.allCases) { lang in
                        Text(lang.title(loc)).tag(lang.rawValue)
                    }
                }
                .pickerStyle(.segmented)
            } header: {
                Text(loc("Language"))
            }
        }
        .formStyle(.grouped)
        .frame(width: 440, height: 220)
    }
}
