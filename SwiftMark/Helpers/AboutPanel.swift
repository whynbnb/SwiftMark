import AppKit

enum AboutPanel {
    static var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.1"
    }

    @MainActor
    static func show() {
        let raw = UserDefaults.standard.string(forKey: "AppLanguage") ?? AppLanguage.system.rawValue
        let language = AppLanguage(rawValue: raw) ?? .system
        let isChinese = language.code == "zh"
        let url = "https://github.com/whynbnb/SwiftMark"

        let body: String
        if isChinese {
            body = """
            原生 macOS 磁盘与内存性能测试工具。

            以 MIT 许可证开源：
            \(url)
            """
        } else {
            body = """
            A native macOS disk & memory benchmark.

            Open source under the MIT License:
            \(url)
            """
        }

        let attributed = NSMutableAttributedString(string: body)
        let fullRange = NSRange(location: 0, length: attributed.length)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        attributed.addAttribute(.paragraphStyle, value: paragraph, range: fullRange)
        if let range = body.range(of: url) {
            attributed.addAttribute(.link, value: url, range: NSRange(range, in: body))
        }

        var options: [NSApplication.AboutPanelOptionKey: Any] = [
            .applicationName: "SwiftMark",
            .applicationVersion: version,
            .credits: attributed,
        ]
        if let icon = NSApp.applicationIconImage {
            options[.applicationIcon] = icon
        }

        NSApp.orderFrontStandardAboutPanel(options: options)
        NSApp.activate(ignoringOtherApps: true)
    }
}
