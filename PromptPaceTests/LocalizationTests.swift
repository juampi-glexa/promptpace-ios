import Foundation
import Testing
@testable import PromptPace

struct LocalizationTests {
    private let locales = ["de", "fr", "hi", "id", "ja", "ko", "pt-BR"]
    private let functionalKeys = [
        "action_close", "action_done", "mode_text", "rec_auto_mode", "rec_mode_picker",
        "rec_stop", "rec_voice_indicator", "media_preview", "scripts_empty_message",
        "scripts_empty_title", "error_camera_permission", "error_microphone_permission",
        "error_capture_unavailable", "error_delete_media", "error_delete_script",
        "error_load_media", "error_load_scripts", "error_persistence", "error_recording_failed",
        "error_rename_media", "error_save_script", "error_title",
        "media_loading", "media_playback_failed", "media_validating", "media_finishing_camera",
        "error_recording_interrupted", "error_invalid_recording", "take_finish_close_title",
        "take_finish_close_confirm", "take_finish_close_message", "media_recovered",
        "video_save_to_photos", "photos_saved_title", "photos_saved_message", "photos_access_title",
        "photos_access_message", "photos_restricted_title", "photos_restricted_message", "error_save_to_photos", "action_open_settings"
    ]

    @Test func controlsErrorsAndPermissionDescriptionsAreTranslated() throws {
        let english = try resources(locale: "en", name: "Localizable")
        let englishPermissions = try resources(locale: "en", name: "InfoPlist")
        for locale in locales {
            let localized = try resources(locale: locale, name: "Localizable")
            for key in functionalKeys {
                let value = try #require(localized[key], "Missing \(locale):\(key)")
                #expect(!value.isEmpty)
                #expect(value != english[key], "Untranslated \(locale):\(key)")
            }
            let permissions = try resources(locale: locale, name: "InfoPlist")
            for key in ["NSCameraUsageDescription", "NSMicrophoneUsageDescription", "NSPhotoLibraryAddUsageDescription"] {
                let value = try #require(permissions[key])
                #expect(!value.isEmpty)
                #expect(value != englishPermissions[key], "Untranslated \(locale):\(key)")
            }
        }
    }

    @Test func frenchContentDoesNotExposeEscapingCharacters() throws {
        let french = try resources(locale: "fr", name: "Localizable")
        for (key, value) in french {
            #expect(!value.contains("\\"), "Literal escape in \(key)")
        }
    }

    private func resources(locale: String, name: String) throws -> [String: String] {
        let appBundle = Bundle(for: CaptureController.self)
        let url = try #require(appBundle.url(forResource: name, withExtension: "strings", subdirectory: "\(locale).lproj"))
        let data = try Data(contentsOf: url)
        return try #require(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String])
    }
}

