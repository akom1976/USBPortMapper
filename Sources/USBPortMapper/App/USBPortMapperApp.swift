import SwiftUI
import AppKit
import USBMapCore

@main
struct USBPortMapperApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()

    init() {
        // Le traduzioni devono essere pronte prima che venga costruita qualsiasi vista o menu.
        AppModel.configureLocalization()
    }

    var body: some Scene {
        WindowGroup("USB Port Mapper") {
            ContentView()
                .onAppear { appDelegate.model = model }
                .id(model.language)                       // ricostruisce l'interfaccia quando cambia lingua
                .environment(\.locale, Loc.locale)
                .environmentObject(model)
                .frame(minWidth: 1050, minHeight: 680)
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button(L("Nuovo progetto")) { model.newProject() }.keyboardShortcut("n")
                Button(L("Apri progetto…")) { model.openProject() }.keyboardShortcut("o")
            }
            CommandGroup(replacing: .saveItem) {
                Button(L("Salva progetto")) { model.saveProject() }.keyboardShortcut("s")
                Button(L("Salva progetto come…")) { model.saveProject(saveAs: true) }.keyboardShortcut("s", modifiers: [.command, .shift])
            }
            CommandMenu(L("Mappatura")) {
                Button(L("Riscansiona porte")) { model.rescan() }.keyboardShortcut("r")
                Toggle(L("Monitoraggio live"), isOn: $model.liveMonitoring)
                Divider()
                Button(L("Esporta kext…")) { model.exportKext() }.keyboardShortcut("e")
                Divider()
                Button(model.isDemo ? L("Esci dalla modalità demo") : L("Modalità demo")) {
                    model.isDemo ? model.exitDemo() : model.enterDemo()
                }
                Divider()
                Picker(L("Lingua"), selection: $model.language) {
                    Text(L("Lingua di sistema")).tag("")
                    ForEach(Loc.supportedLanguages) { lang in
                        Text(lang.name).tag(lang.code)
                    }
                }
            }
        }
    }
}

/// Configures the Dock icon, menu, and foreground window when launching
/// the Swift package executable without an application bundle.
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var model: AppModel?

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        model?.confirmDiscard() == false ? .terminateCancel : .terminateNow
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        applyDevelopmentIcon()
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Packaged builds use AppIcon.icns through CFBundleIconFile.
    /// When running from Xcode or SwiftPM, load the icon from the resource bundle
    /// beside the executable. Resolve the URL explicitly because accessing
    /// Bundle.module can terminate the app when the bundle is missing.
    private func applyDevelopmentIcon() {
        guard Bundle.main.bundleURL.pathExtension != "app",
              let exeDir = Bundle.main.executableURL?.deletingLastPathComponent() else { return }
        let resourceBundle = exeDir.appendingPathComponent("USBPortMapper_USBPortMapper.bundle")
        guard let bundle = Bundle(url: resourceBundle),
              let url = bundle.url(forResource: "AppIcon", withExtension: "png"),
              let image = NSImage(contentsOf: url) else { return }
        NSApp.applicationIconImage = image
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
