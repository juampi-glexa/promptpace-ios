import Foundation
import SwiftUI

@MainActor
protocol MediaPlayback: AnyObject {
    var videoSurface: AnyView { get }
    var state: MediaPlaybackState { get }
    var isPlaying: Bool { get }
    var positionSeconds: Double { get }
    var durationSeconds: Double { get }
    func prepare() async
    func togglePlayback()
    func seek(to seconds: Double)
    func stop()
}
