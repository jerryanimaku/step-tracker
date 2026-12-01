import Foundation

@MainActor
enum StudyConfiguration {
    private static let endKey = "researchStudyEndV2"
    private static let zoneKey = "researchStudyTimeZoneV2"
    static var end: Date {
        if let stored = UserDefaults.standard.object(forKey: endKey) as? Date { return stored }
        let value = Calendar.current.startOfDay(for: Date())
        UserDefaults.standard.set(value, forKey: endKey)
        UserDefaults.standard.set(TimeZone.current.identifier, forKey: zoneKey)
        return value
    }
    static var timeZone: String {
        _ = end
        return UserDefaults.standard.string(forKey: zoneKey) ?? TimeZone.current.identifier
    }
    static func verifyTimeZone() throws {
        guard timeZone == TimeZone.current.identifier else { throw StudyConfigurationError.changedTimeZone }
    }
}

enum StudyConfigurationError: LocalizedError {
    case changedTimeZone
    var errorDescription: String? {
        "The study timezone changed. Restore the original timezone or use a fresh dedicated simulator."
    }
}
