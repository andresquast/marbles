import AVFoundation
import AppKit
import ImageIO

/// Takes whiteboard photos in person. An iPhone shows up here via Continuity Camera.
final class Camera: NSObject, AVCapturePhotoCaptureDelegate {
    let session = AVCaptureSession()
    private let output = AVCapturePhotoOutput()
    private let queue = DispatchQueue(label: "meetscribe.camera")
    private var pending: CheckedContinuation<Data, Error>?

    static func devices() -> [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .continuityCamera, .external],
            mediaType: .video, position: .unspecified).devices
    }

    func start(deviceID: String) async throws {
        guard await AVCaptureDevice.requestAccess(for: .video) else { throw AppError("Camera access is off.") }
        guard let device = AVCaptureDevice(uniqueID: deviceID) else { throw AppError("No camera found.") }
        let input = try AVCaptureDeviceInput(device: device)
        session.beginConfiguration()
        session.sessionPreset = .photo
        session.inputs.forEach { session.removeInput($0) }
        if session.canAddInput(input) { session.addInput(input) }
        if !session.outputs.contains(output), session.canAddOutput(output) { session.addOutput(output) }
        session.commitConfiguration()
        queue.async { if !self.session.isRunning { self.session.startRunning() } }
    }

    func stop() {
        queue.async { if self.session.isRunning { self.session.stopRunning() } }
    }

    func photo(to url: URL) async throws {
        guard session.isRunning, output.connection(with: .video) != nil else { throw AppError("The camera isn't ready.") }
        guard pending == nil else { return }
        let data: Data = try await withCheckedThrowingContinuation { continuation in
            pending = continuation
            output.capturePhoto(with: AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg]),
                                delegate: self)
        }
        try Self.shrink(data).write(to: url, options: .atomic)
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let continuation = pending
        pending = nil
        if let data = photo.fileDataRepresentation(), error == nil {
            continuation?.resume(returning: data)
        } else {
            continuation?.resume(throwing: error ?? AppError("The photo failed."))
        }
    }

    /// Upright, at most 2560 px wide, small on disk.
    private static func shrink(_ data: Data) throws -> Data {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 2560,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let jpeg = NSBitmapImageRep(cgImage: image)
                .representation(using: .jpeg, properties: [.compressionFactor: 0.8]) else {
            throw AppError("Could not save the photo.")
        }
        return jpeg
    }
}
