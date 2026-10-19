import Foundation

/// Which app was in front, and since when.
///
/// A screenshot reaches the folder seconds after it was taken: 2, 5 and 6 seconds for three
/// captures on 2026-10-19, the time the floating thumbnail stays up. By then the user has
/// often switched app, and asking "what is in front now" names the app they switched to.
/// Two of those three were named after Ghostty, the terminal they were pasted into, although
/// one was taken in Jorvik Daily News and one in Microsoft Teams. Recording each switch as it
/// happens lets Nomen ask what was in front at the moment of capture instead.
public struct ActivationHistory {

    public struct Entry: Equatable {
        public let appName: String
        public let since: Date
    }

    /// How long an entry is worth keeping. A screenshot is named within seconds of arriving,
    /// and arrives within seconds of being taken; a queue of captures can hold one back for
    /// longer, so this is generous rather than tight.
    public static let retention: TimeInterval = 15 * 60

    public private(set) var entries: [Entry] = []

    public init() {}

    /// Records that `appName` came to the front at `date`. Apps that are never what a
    /// screenshot is of are skipped, as `WindowPicker` skips their windows: the capture UI
    /// comes to the front while an area is being selected, and recording it would make every
    /// selection look like a screenshot of the screenshot tool.
    public mutating func record(_ appName: String, at date: Date) {
        guard !WindowPicker.ignoredOwners.contains(appName) else { return }
        if entries.last?.appName == appName { return }
        entries.append(Entry(appName: appName, since: date))
        // An entry is spent once the NEXT one began more than `retention` ago. Measuring
        // from its own start would drop an app that was in front for twenty minutes until
        // five seconds ago, which is exactly the answer a late screenshot needs.
        while entries.count > 1, date.timeIntervalSince(entries[1].since) > Self.retention {
            entries.removeFirst()
        }
    }

    /// The app in front at `date`, or nil when the history does not reach back that far.
    public func frontmost(at date: Date) -> String? {
        entries.last { $0.since <= date }?.appName
    }
}
