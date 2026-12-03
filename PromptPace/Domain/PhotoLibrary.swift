import Foundation

enum PhotoLibraryError: Error, Equatable, Sendable {
    /// The user denied add-only access; they can change it in Settings.
    case accessDenied
    /// Access is restricted by the system (Screen Time, MDM); the user cannot change it.
    case accessRestricted
    /// Access was granted but the video could not be stored.
    case saveFailed
}

/// Copies a video file into the user's photo library. Implementations request
/// the add-only permission themselves, at the moment the user asks to save.
protocol PhotoLibrarySaving: Sendable {
    func saveVideo(at url: URL) async throws
}
