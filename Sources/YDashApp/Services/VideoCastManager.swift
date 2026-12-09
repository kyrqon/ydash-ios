import Foundation
import AVFoundation
import CoreVideo

/// Loops a local video file and extracts CVPixelBuffers at target FPS for YDL dashboard casting.
@MainActor
final class VideoCastManager: ObservableObject {
    @Published var isPlaying: Bool = false

    var onPixelBuffer: ((CVPixelBuffer) -> Void)?

    private var player: AVPlayer?
    private var videoOutput: AVPlayerItemVideoOutput?
    private var loopObserver: NSObjectProtocol?
    private var frameTimer: Timer?

    deinit {
        if let loopObserver {
            NotificationCenter.default.removeObserver(loopObserver)
        }
        frameTimer?.invalidate()
    }

    func start(url: URL, targetFPS: Int = 15) {
        stop()
        let item = AVPlayerItem(url: url)
        let attrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ]
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: attrs)
        item.add(output)

        let player = AVPlayer(playerItem: item)
        player.isMuted = true
        self.player = player
        self.videoOutput = output

        loopObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak player] _ in
            player?.seek(to: .zero)
            player?.play()
        }

        player.play()
        isPlaying = true

        let interval = 1.0 / Double(max(1, min(25, targetFPS)))
        frameTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.pullFrame()
            }
        }
    }

    func stop() {
        frameTimer?.invalidate()
        frameTimer = nil
        if let loopObserver {
            NotificationCenter.default.removeObserver(loopObserver)
            self.loopObserver = nil
        }
        player?.pause()
        player = nil
        videoOutput = nil
        isPlaying = false
    }

    private func pullFrame() {
        guard let output = videoOutput, let item = player?.currentItem else { return }
        let time = item.currentTime()
        if output.hasNewPixelBuffer(forItemTime: time),
           let pb = output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) {
            onPixelBuffer?(pb)
        }
    }
}
