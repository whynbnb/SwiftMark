import SwiftUI

class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.activate(ignoringOtherApps: true)
    }
}

@main
struct SwiftMarkApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    @AppStorage("AppearanceMode") private var appearanceRaw = AppearanceMode.system.rawValue
    @AppStorage("AppLanguage") private var languageRaw = AppLanguage.system.rawValue

    private var appearance: AppearanceMode {
        AppearanceMode(rawValue: appearanceRaw) ?? .system
    }

    private var language: AppLanguage {
        AppLanguage(rawValue: languageRaw) ?? .system
    }

    private var loc: Localizer {
        Localizer(code: language.code)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(appearance.colorScheme)
                .environment(\.loc, loc)
                .onAppear { L10n.languageCode = language.code }
                .onChange(of: languageRaw) { _, _ in
                    L10n.languageCode = language.code
                }
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified(showsTitle: false))
        .defaultSize(width: 720, height: 560)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button(loc("About SwiftMark")) { AboutPanel.show() }
            }

            CommandMenu(Text(loc("Appearance"))) {
                Picker(loc("Appearance"), selection: $appearanceRaw) {
                    ForEach(AppearanceMode.allCases) { mode in
                        Text(mode.title(loc)).tag(mode.rawValue)
                    }
                }
            }

            CommandMenu(Text(loc("Language"))) {
                Picker(loc("Language"), selection: $languageRaw) {
                    ForEach(AppLanguage.allCases) { lang in
                        Text(lang.title(loc)).tag(lang.rawValue)
                    }
                }
            }
        }

        Settings {
            SettingsView()
                .preferredColorScheme(appearance.colorScheme)
                .environment(\.loc, loc)
                .onAppear { L10n.languageCode = language.code }
        }
    }
}
