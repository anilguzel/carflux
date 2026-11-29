import UIKit
import WebKit

/// Uzun izlemelerde belleği kontrol altında tutar.
/// - Sistem bellek uyarısında ve kullanım eşiği aşılınca kendiliğinden "yumuşak yenileme" yapar.
/// - Araç ekranındaki ♻︎ düğmesi aynı işi elle yapar (acil durum).
/// Yenileme: sayfa boşaltılır, önbellekler temizlenir, aynı video/kanal kaldığı yerden yeniden açılır.
/// Oturum (Google girişi, çerezler) korunur.
final class MemoryGuard {
    static let shared = MemoryGuard()

    /// Bu kadar MB'ı geçince kendiliğinden yenile (uygulamanın kendi ayak izi; sayfa ayrı süreçte).
    private let limitMB: Double = 700
    private var timer: Timer?
    private var lastRecycle = Date.distantPast

    func start() {
        NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            self?.recycle(reason: "uyarı")
        }
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            guard let self else { return }
            if Self.footprintMB() > self.limitMB { self.recycle(reason: "eşik") }
        }
    }

    /// Acil durum / otomatik yenileme.
    func recycle(reason: String = "elle") {
        // Art arda tetiklenmesin.
        guard Date().timeIntervalSince(lastRecycle) > 20 || reason == "elle" else { return }
        lastRecycle = Date()
        ThumbCache.clear()
        URLCache.shared.removeAllCachedResponses()
        let types: Set<String> = [WKWebsiteDataTypeMemoryCache, WKWebsiteDataTypeDiskCache]
        WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: .distantPast) {}
        CarSession.shared.browser.recycle()
        TVPlayer.shared.restart()
        CarSession.shared.interfaceControllerPopToRoot()
        #if DEBUG
        print("MemoryGuard: yenilendi (\(reason)), \(Int(Self.footprintMB())) MB")
        #endif
    }

    static func footprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return kr == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
    }
}
