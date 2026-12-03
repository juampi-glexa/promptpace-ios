import Foundation

actor UserDefaultsSettingsRepository: SettingsRepository {
    private enum Key {
        static let settings = "teleprompter_settings"
        static let earlyAdopter = "early_adopter"
        static let savedRecordings = "saved_recordings"
        static let lastPromptCount = "rate_prompt_last_count"
        static let ratePromptDisabled = "rate_prompt_disabled"
    }

    private let defaults: UserDefaults
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(suiteName: String? = nil) {
        defaults = suiteName.flatMap(UserDefaults.init(suiteName:)) ?? .standard
    }

    func load() -> TeleprompterSettings {
        guard
            let data = defaults.data(forKey: Key.settings),
            let settings = try? decoder.decode(TeleprompterSettings.self, from: data)
        else { return TeleprompterSettings() }
        return settings
    }

    func save(_ settings: TeleprompterSettings) {
        guard let data = try? encoder.encode(settings) else { return }
        defaults.set(data, forKey: Key.settings)
    }

    func markEarlyAdopterIfNeeded() {
        guard defaults.object(forKey: Key.earlyAdopter) == nil else { return }
        defaults.set(true, forKey: Key.earlyAdopter)
    }

    func recordSavedRecording() -> Bool {
        let count = defaults.integer(forKey: Key.savedRecordings) + 1
        defaults.set(count, forKey: Key.savedRecordings)
        return !defaults.bool(forKey: Key.ratePromptDisabled)
            && count >= 3
            && count > defaults.integer(forKey: Key.lastPromptCount)
    }

    func snoozeRatePrompt() {
        defaults.set(defaults.integer(forKey: Key.savedRecordings), forKey: Key.lastPromptCount)
    }

    func disableRatePrompt() {
        defaults.set(true, forKey: Key.ratePromptDisabled)
    }
}
