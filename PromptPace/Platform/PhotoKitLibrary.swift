import Foundation
import Photos

/// PhotoKit adapter. Uses add-only authorization, so the app never reads the
/// user's existing photos. `.limited` still allows adding assets.
struct PhotoKitLibrary: PhotoLibrarySaving {
    func saveVideo(at url: URL) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw PhotoLibraryError.accessDenied }
        try Task.checkCancellation()
        guard FileManager.default.fileExists(atPath: url.path) else { throw PhotoLibraryError.saveFailed }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                // Returns nil when the file is not a supported video; the change then fails below.
                _ = PHAssetCreationRequest.creationRequestForAssetFromVideo(atFileURL: url)
            }
        } catch {
            throw PhotoLibraryError.saveFailed
        }
    }
}
