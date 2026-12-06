import DeviceActivity
import FamilyControls
import Foundation
import ManagedSettings

struct BlockingBreak: Codable, Equatable {
    let start: Int
    let end: Int

    static let defaultHours = Self(start: 18 * 60, end: 19 * 60)
    var duration: Int { (end - start + 1440) % 1440 }
    var isValid: Bool { (0..<1440).contains(start) && (0..<1440).contains(end) && duration >= 15 }

    static func minute(of date: Date) -> Int {
        let time = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (time.hour ?? 0) * 60 + (time.minute ?? 0)
    }

    static func time(for minute: Int) -> Date {
        Calendar.current.date(from: components(for: minute)) ?? .now
    }

    private static func components(for minute: Int) -> DateComponents {
        DateComponents(hour: minute / 60, minute: minute % 60)
    }

    func contains(_ date: Date) -> Bool {
        (Self.minute(of: date) - start + 1440) % 1440 < duration
    }

    var schedule: DeviceActivitySchedule {
        DeviceActivitySchedule(intervalStart: Self.components(for: start),
                               intervalEnd: Self.components(for: end), repeats: true)
    }
}

enum BlockingSchedule {
    static let activity = DeviceActivityName("yoopa-daily-break")
    private static let groupID = "group.com.bitsatomtechnologiesllc.yoopa"
    private static let windowKey = "dailyBlockingBreak"
    private static let lockExpiryKey = "blockingValidUntil"

    private static var defaults: UserDefaults? {
#if targetEnvironment(simulator)
        .standard
#else
        UserDefaults(suiteName: groupID)
#endif
    }

    static var window: BlockingBreak? {
        get {
            guard let data = defaults?.data(forKey: windowKey) else { return nil }
            guard let window = try? JSONDecoder().decode(BlockingBreak.self, from: data), window.isValid else { return nil }
            return window
        }
        set {
            defaults?.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: windowKey)
        }
    }

    static var lockExpiry: Date {
        get { defaults?.object(forKey: lockExpiryKey) as? Date ?? .distantPast }
        set { defaults?.set(newValue, forKey: lockExpiryKey) }
    }

    static func applyShield(_ enabled: Bool) {
        let store = ManagedSettingsStore(named: .init("yoopa-proximity"))
        if enabled {
            store.shield.applications = nil
            store.shield.applicationCategories = .all()
            store.shield.webDomainCategories = .all()
        } else {
            store.clearAllSettings()
        }
    }
}
