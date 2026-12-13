import SwiftUI
import SwiftData

@main
struct PassForgeApp: App {
    @StateObject private var lock = AppLock()
    @AppStorage("tintHex") private var tintHex = "#0A84FF"
    @Environment(\.scenePhase) private var phase

    init() { Self.keepDataOnThisDevice() }

    /// Las fotos de documentos y la base de datos se quedan sólo en este iPhone:
    /// se excluyen de la copia de seguridad de iCloud.
    private static func keepDataOnThisDevice() {
        for dir in [URL.applicationSupportDirectory, URL.documentsDirectory] {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            var url = dir
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? url.setResourceValues(values)
        }
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                LibraryView()
                if !lock.isUnlocked { LockScreen() }
            }
            .environmentObject(lock)
            .tint(Color(hex: tintHex))
            .task { await lock.unlockApp() }
            .onChange(of: phase) { _, p in
                if p == .background { lock.lock() }
                if p == .active && !lock.isUnlocked { Task { await lock.unlockApp() } }
            }
        }
        .modelContainer(for: PassCard.self)
    }
}

private struct LockScreen: View {
    @EnvironmentObject private var lock: AppLock
    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThickMaterial).ignoresSafeArea()
            VStack(spacing: 18) {
                Image(systemName: "lock.shield.fill").font(.system(size: 56)).foregroundStyle(.tint)
                Text("PassForge está bloqueado").font(.title3.bold())
                Button("Desbloquear") { Task { await lock.unlockApp() } }.buttonStyle(.borderedProminent)
            }
        }
    }
}
