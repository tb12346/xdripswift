import Foundation
import UserNotifications

/// Warns before a free-account install expires, so the trial is not silently lost.
/// Reads the expiry from the app's own provisioning profile; does nothing in builds without one.
enum AttentionTrialRenewal {
    static let notificationPrefix = "com.diabetesattention.trial.renewal."
    /// Warn two days and one day before expiry.
    static let warnings: [TimeInterval] = [2 * 86400, 86400]

    static let expiry: Date? = {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url) else { return nil }
        return expiry(fromProfile: data)
    }()

    /// The profile is a signed container with a plain XML property list inside.
    static func expiry(fromProfile data: Data) -> Date? {
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex) else { return nil }
        let plist = data.subdata(in: start.lowerBound..<end.upperBound)
        let object = try? PropertyListSerialization.propertyList(from: plist, format: nil)
        return (object as? [String: Any])?["ExpirationDate"] as? Date
    }

    static func message(expiry: Date, now: Date) -> String {
        let when = expiry.formatted(.dateTime.weekday(.wide).day().month().hour().minute())
        if expiry <= now { return "This install expired \(when). Plug the phone into the Mac to reinstall; your trial data is kept." }
        return "This install expires \(when). Plug the phone into the Mac before then to reinstall; your trial data is kept."
    }

    /// Replaces any earlier warnings. Contains no health information.
    static func scheduleWarnings(center: UNUserNotificationCenter = .current(), now: Date = .now) {
        let ids = warnings.indices.map { notificationPrefix + "\($0)" }
        center.removePendingNotificationRequests(withIdentifiers: ids)
        guard let expiry else { return }
        for (index, lead) in warnings.enumerated() {
            let at = expiry.addingTimeInterval(-lead)
            guard at > now else { continue }
            let content = UNMutableNotificationContent()
            content.title = "Attention Trial expires soon"
            content.body = message(expiry: expiry, now: at)
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: at.timeIntervalSince(now), repeats: false)
            center.add(UNNotificationRequest(identifier: ids[index], content: content, trigger: trigger))
        }
    }
}
