import Foundation
import IOKit

/// Riceve da IOKit le notifiche di collegamento/scollegamento dei dispositivi USB
/// (IOUSBHostDevice) e chiama `onChange` sul main thread, con un piccolo ritardo per
/// lasciare a macOS il tempo di aggiornare l'IORegistry (velocità, nome prodotto…).
final class USBHotplugMonitor {

    var onChange: (() -> Void)?

    private var notifyPort: IONotificationPortRef?
    private var addedIterator: io_iterator_t = 0
    private var removedIterator: io_iterator_t = 0
    private var pending: DispatchWorkItem?

    deinit { stop() }

    func start() -> Bool {
        guard notifyPort == nil else { return true }
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return false }
        IONotificationPortSetDispatchQueue(port, DispatchQueue.main)
        notifyPort = port

        let refcon = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOServiceMatchingCallback = { refcon, iterator in
            guard let refcon else { return }
            let monitor = Unmanaged<USBHotplugMonitor>.fromOpaque(refcon).takeUnretainedValue()
            USBHotplugMonitor.drain(iterator)   // necessario per "riarmare" la notifica
            monitor.scheduleChange()
        }

        // Ogni chiamata consuma un riferimento al dizionario di matching: ne servono due distinti.
        let added = IOServiceAddMatchingNotification(port, kIOFirstMatchNotification,
                                         IOServiceMatching("IOUSBHostDevice"), callback, refcon, &addedIterator)
        let removed = IOServiceAddMatchingNotification(port, kIOTerminatedNotification,
                                         IOServiceMatching("IOUSBHostDevice"), callback, refcon, &removedIterator)
        guard added == KERN_SUCCESS, removed == KERN_SUCCESS else {
            stop()
            return false
        }
        // I dispositivi già presenti vanno consumati subito, altrimenti non arrivano altre notifiche.
        Self.drain(addedIterator)
        Self.drain(removedIterator)
        return true
    }

    func stop() {
        pending?.cancel()
        if addedIterator != 0 { IOObjectRelease(addedIterator); addedIterator = 0 }
        if removedIterator != 0 { IOObjectRelease(removedIterator); removedIterator = 0 }
        if let port = notifyPort { IONotificationPortDestroy(port); notifyPort = nil }
    }

    var isRunning: Bool { notifyPort != nil }

    private func scheduleChange() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.onChange?() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    private static func drain(_ iterator: io_iterator_t) {
        while case let object = IOIteratorNext(iterator), object != 0 {
            IOObjectRelease(object)
        }
    }
}
