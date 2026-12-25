import Foundation

/// The language the interface is shown in. English is the development language; other
/// languages are added as String Catalog translations and picked up automatically.
/// Dates and numbers in the UI format with `AppLanguage.locale`, so they always match
/// the interface language rather than the system region.
enum AppLanguage {
    static var locale: Locale {
        Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
    }
}

/// A time of day as the Mac shows it: "14:30", or "2:30 PM" on a 12-hour Mac. Every screen,
/// notification and export writes the time through here.
enum ClockText {
    static func uses24Hours(_ locale: Locale = .current) -> Bool {
        DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: locale)?.contains("a") != true
    }

    static func string(_ date: Date, calendar: Calendar = .current, uses24Hours: Bool = uses24Hours()) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let hour = parts.hour ?? 0
        guard !uses24Hours else { return String(format: "%02d:%02d", hour, parts.minute ?? 0) }
        return digits(date, calendar: calendar, uses24Hours: false) + (hour < 12 ? " AM" : " PM")
    }

    /// Only the numbers, for segment digits: "14:30" or "2:30".
    static func digits(_ date: Date, calendar: Calendar = .current, uses24Hours: Bool = uses24Hours()) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let hour = parts.hour ?? 0
        guard !uses24Hours else { return String(format: "%02d:%02d", hour, parts.minute ?? 0) }
        return String(format: "%d:%02d", hour % 12 == 0 ? 12 : hour % 12, parts.minute ?? 0)
    }

    /// "24 Dec 2026, 14:30".
    static func dateAndTime(_ date: Date, style: Date.FormatStyle.DateStyle = .abbreviated) -> String {
        date.formatted(Date.FormatStyle(date: style, time: .omitted, locale: AppLanguage.locale)) + ", " + string(date)
    }
}
