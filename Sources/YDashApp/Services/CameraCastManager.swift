import Foundation
import AVFoundation
import CoreVideo

/// Captures live camera frames (front/back switchable) and delivers CVPixelBuffers for YDL casting.
final class CameraCastManager: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    @Published var isRunning: Bool = false
    @Published var useFrontCamera: Bool = false

    var onPixelBuffer: ((CVPixelBuffer) -> Void)?

    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.ydash.camera.session")
    private let outputQueue = DispatchQueue(label: "com.ydash.camera.output")
    private var lastFrameTime: CFAbsoluteTime = 0
    var targetFPS: Int = 15

    func start(front: Bool = false) {
        useFrontCamera = front
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.configureSession(front: front)
            if !self.session.isRunning {
                self.session.startRunning()
            }
            DispatchQueue.main.async { self.isRunning = true }
        }
    }

    func switchCamera() {
        let nextFront = !useFrontCamera
        DispatchQueue.main.async { self.useFrontCamera = nextFront }
        sessionQueue.async { [weak self] in
            self?.configureSession(front: nextFront)
        }
    }

    func stop() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if self.session.isRunning {
                self.session.stopRunning()
            }
            DispatchQueue.main.async { self.isRunning = false }
        }
    }

    private func configureSession(front: Bool) {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .vga640x480

        for input in session.inputs {
            session.removeInput(input)
        }
        let position: AVCaptureDevice.Position = front ? .front : .back
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            return
        }
        session.addInput(input)

        if session.outputs.isEmpty {
            let output = AVCaptureVideoDataOutput()
            output.alwaysDiscardsLateVideoFrames = true
            output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            output.setSampleBufferDelegate(self, queue: outputQueue)
            if session.canAddOutput(output) {
                session.addOutput(output)
            }
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let now = CFAbsoluteTimeGetCurrent()
        let interval = 1.0 / Double(max(1, min(30, targetFPS)))
        guard now - lastFrameTime >= interval else { return }
        guard let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastFrameTime = now
        onPixelBuffer?(pb)
    }
}
