import Foundation
import os
import Photos

/// PhotoKit adapter. Uses add-only authorization, so the app never reads the
/// user's existing photos.
struct PhotoKitLibrary: PhotoLibrarySaving {
    func saveVideo(at url: URL) async throws {
        switch await PHPhotoLibrary.requestAuthorization(for: .addOnly) {
        case .authorized, .limited:
            // `.limited` is not reported for add-only access; it would still allow adding.
            break
        case .restricted:
            throw PhotoLibraryError.accessRestricted
        case .denied, .notDetermined:
            throw PhotoLibraryError.accessDenied
        @unknown default:
            throw PhotoLibraryError.accessDenied
        }
        try Task.checkCancellation()
        guard FileManager.default.fileExists(atPath: url.path) else { throw PhotoLibraryError.saveFailed }

        // The change block cannot throw, and the factory returns nil for unsupported
        // files while `performChanges` may still finish without error.
        let requestWasCreated = OSAllocatedUnfairLock(initialState: false)
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let created = PHAssetCreationRequest.creationRequestForAssetFromVideo(atFileURL: url) != nil
                requestWasCreated.withLock { $0 = created }
            }
        } catch {
            throw PhotoLibraryError.saveFailed
        }
        guard requestWasCreated.withLock({ $0 }) else { throw PhotoLibraryError.saveFailed }
    }
}
