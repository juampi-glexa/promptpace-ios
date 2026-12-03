import Foundation

enum PhotoLibraryError: Error, Equatable, Sendable {
    /// The user denied or restricted add-only access to the photo library.
    case accessDenied
    /// Access was granted but the video could not be stored.
    case saveFailed
}

/// Copies a video file into the user's photo library. Implementations request
/// the add-only permission themselves, at the moment the user asks to save.
protocol PhotoLibrarySaving: Sendable {
    func saveVideo(at url: URL) async throws
}
