import AVFoundation
import AppKit
import Vision

final class EyeDetector: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
  struct State {
    let message: Phrase
    let running: Bool
    let failed: Bool
  }
  var onState: ((State) -> Void)?
  var onClosed: (() -> Void)?
  var onPalm: ((Int, CGPoint, Double) -> Void)?
  var onGesture: ((Int, String, Double) -> Void)?
  private var palmSession: Int?
  private var palmGate = PalmGate()
  private let handRequest = VNDetectHumanHandPoseRequest()
  private let queue = DispatchQueue(label: "qiiwu.eye-detection", qos: .utility)
  private let session = AVCaptureSession()
  private let output = AVCaptureVideoDataOutput()
  // A detector owns one capture session. Only the capture queue changes its phase.
  private enum Phase { case idle, active, finished }
  private var phase = Phase.idle
  private var suppressed = false
  private var gate = EyeClosureGate()
  private var samples: [(Double, Double)] = []
  private var baseline: (Double, Double)?
  private var lastFrame: Double = 0, lastState: Phrase?
  private func state(_ text: Phrase, _ running: Bool) {
    guard lastState != text else { return }
    lastState = text
    DispatchQueue.main.async { [weak self] in
      self?.onState?(State(message: text, running: running, failed: !running))
    }
  }
  func start() {
    queue.async {
      guard self.phase == .idle else { return }
      self.phase = .active
      switch AVCaptureDevice.authorizationStatus(for: .video) {
      case .authorized: self.startAuthorized()
      case .denied: self.finish(.settings)
      case .restricted: self.finish(.cameraRestricted)
      default: self.finish(.cameraFailed)
      }
    }
  }
  func stop() {
    // The host installs and removes callbacks on the main thread.
    onState = nil
    onClosed = nil
    onPalm = nil
    onGesture = nil
    queue.async { self.finish() }
  }
  private func finish(_ error: Phrase? = nil) {
    guard phase != .finished else { return }
    phase = .finished
    NotificationCenter.default.removeObserver(self)
    output.setSampleBufferDelegate(nil, queue: nil)
    // An interrupted session can resume automatically even when isRunning is false.
    if !session.outputs.isEmpty { session.stopRunning() }
    palmSession = nil
    palmGate = PalmGate()
    samples.removeAll()
    baseline = nil
    gate = EyeClosureGate()
    if let error { state(error, false) }
  }
  @objc private func captureFailed(_ notification: Notification) {
    queue.async { [weak self] in self?.finish(.cameraFailed) }
  }
  private func observeCapture(_ device: AVCaptureDevice) {
    let center = NotificationCenter.default
    for name in [AVCaptureSession.runtimeErrorNotification, AVCaptureSession.wasInterruptedNotification,
                 AVCaptureSession.didStopRunningNotification] {
      center.addObserver(self, selector: #selector(captureFailed(_:)), name: name, object: session)
    }
    center.addObserver(self, selector: #selector(captureFailed(_:)),
                       name: AVCaptureDevice.wasDisconnectedNotification, object: device)
  }
  func recalibrate() {
    queue.async {
      guard self.phase == .active else { return }
      guard self.session.isRunning else { return self.finish(.cameraFailed) }
      self.samples = []
      self.baseline = nil
      self.gate = EyeClosureGate()
      self.state(.calibrating, true)
    }
  }
  func setSuppressed(_ value: Bool, palm: Int? = nil) {
    queue.async {
      guard self.phase != .finished else { return }
      self.palmSession = palm
      self.palmGate = PalmGate()
      self.suppressed = value
      if value { _ = self.gate.update(closed: nil, at: ProcessInfo.processInfo.systemUptime) }
    }
  }
  private func startAuthorized() {
    do {
      let builtIn = AVCaptureDevice.DiscoverySession(
        deviceTypes: [.builtInWideAngleCamera], mediaType: .video, position: .unspecified
      ).devices.first
      guard let device = builtIn ?? AVCaptureDevice.default(for: .video) else {
        return finish(.noCamera)
      }
      observeCapture(device)
      let input = try AVCaptureDeviceInput(device: device)
      session.beginConfiguration()
      if session.canSetSessionPreset(.vga640x480) { session.sessionPreset = .vga640x480 }
      guard session.canAddInput(input), session.canAddOutput(output) else {
        session.commitConfiguration()
        return finish(.cameraBusy)
      }
      session.addInput(input)
      output.alwaysDiscardsLateVideoFrames = true
      output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
      output.setSampleBufferDelegate(self, queue: queue)
      session.addOutput(output)
      session.commitConfiguration()
      session.startRunning()
      guard session.isRunning else { return finish(.cameraFailed) }
      // A running session might not deliver images. Report readiness only
      // from captureOutput and stop if the camera supplies no usable frames.
      checkFrames()
    } catch {
      finish(.cameraFailed)
    }
  }
  private func checkFrames() {
    queue.asyncAfter(deadline: .now() + 5) { [weak self] in
      guard let self, self.phase == .active else { return }
      guard self.lastFrame > 0, ProcessInfo.processInfo.systemUptime - self.lastFrame < 5 else {
        return self.finish(.cameraFailed)
      }
      self.checkFrames()
    }
  }
  // Use eye-aligned coordinates so head roll does not look like closed eyes.
  private func openness(
    _ eye: VNFaceLandmarkRegion2D, face: VNFaceObservation, width: Double, height: Double
  ) -> Double? {
    let pts = eye.normalizedPoints.map {
      CGPoint(
        x: Double($0.x) * Double(face.boundingBox.width) * width,
        y: Double($0.y) * Double(face.boundingBox.height) * height)
    }
    guard pts.count >= 5 else { return nil }
    var a = pts[0]
    var b = pts[1]
    var maxDistance = 0.0
    for p in pts {
      for q in pts {
        let d = hypot(p.x - q.x, p.y - q.y)
        if d > maxDistance {
          maxDistance = d
          a = p
          b = q
        }
      }
    }
    guard maxDistance > 5 else { return nil }
    let dx = (b.x - a.x) / maxDistance
    let dy = (b.y - a.y) / maxDistance
    let heights = pts.map { ($0.x - a.x) * (-dy) + ($0.y - a.y) * dx }
    return ((heights.max() ?? 0) - (heights.min() ?? 0)) / maxDistance
  }
  private func palmSample(_ hand: VNHumanHandPoseObservation, size: CGSize, mirrored: Bool) -> PalmGate.Sample? {
    guard let joints = try? hand.recognizedPoints(.all) else { return nil }
    typealias Joint = VNHumanHandPoseObservation.JointName
    func point(_ name: Joint) -> CGPoint? {
      guard let p = joints[name], p.confidence >= 0.35 else { return nil }
      return CGPoint(x: p.location.x * size.width, y: p.location.y * size.height)
    }
    guard let wrist = point(.wrist) else { return nil }
    let names: [(Joint, Joint, Joint)] = [
      (.indexMCP, .indexPIP, .indexTip), (.middleMCP, .middlePIP, .middleTip),
      (.ringMCP, .ringPIP, .ringTip), (.littleMCP, .littlePIP, .littleTip)
    ]
    let fingers = names.compactMap { base, mid, tip -> PalmGate.Finger? in
      guard let a = point(base), let b = point(mid), let c = point(tip) else { return nil }
      return .init(base: a, middle: b, tip: c)
    }
    return PalmGate.sample(wrist: wrist, fingers: fingers, size: size, mirrored: mirrored)
  }

  private func detectPalm(_ pixel: CVPixelBuffer, mirrored: Bool, token: Int, now: Double) {
    let size = CGSize(width: CVPixelBufferGetWidth(pixel), height: CVPixelBufferGetHeight(pixel))
    handRequest.maximumHandCount = 2
    do {
      try VNImageRequestHandler(cvPixelBuffer: pixel, orientation: .up, options: [:]).perform([handRequest])
      let sample = handRequest.results?.lazy.compactMap {
        self.palmSample($0, size: size, mirrored: mirrored)
      }.first
      state(.palmReady, true)
      if let (center, gesture) = palmGate.track(sample, at: now) {
        DispatchQueue.main.async { [weak self] in
          guard let self else { return }
          let fresh = ProcessInfo.processInfo.systemUptime - now <= 0.18
          self.onGesture?(token, fresh ? gesture.rawValue : "center", now)
          self.onPalm?(token, center, now)
        }
      }
    } catch {
      palmGate = PalmGate()
      state(.palmError, true)
    }
  }

  func captureOutput(
    _ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
    from connection: AVCaptureConnection
  ) {
    let now = ProcessInfo.processInfo.systemUptime
    guard phase == .active, now - lastFrame >= (palmSession == nil ? 0.10 : 0.045),
          let pixel = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
    lastFrame = now
    if let token = palmSession {
      detectPalm(pixel, mirrored: connection.isVideoMirrored, token: token, now: now)
      return
    }
    if suppressed {
      _ = gate.update(closed: nil, at: now)
      state(.suspended, true)
      return
    }
    let request = VNDetectFaceLandmarksRequest()
    do {
      try VNImageRequestHandler(cvPixelBuffer: pixel, orientation: .up, options: [:]).perform([
        request
      ])
      guard
        let face = request.results?.max(by: {
          $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width
            * $1.boundingBox.height
        }), face.confidence > 0.65, face.boundingBox.width > 0.12,
        abs(face.yaw?.doubleValue ?? 0) < 0.5, abs(face.pitch?.doubleValue ?? 0) < 0.5,
        let left = face.landmarks?.leftEye, let right = face.landmarks?.rightEye,
        let l = openness(
          left, face: face, width: Double(CVPixelBufferGetWidth(pixel)),
          height: Double(CVPixelBufferGetHeight(pixel))),
        let r = openness(
          right, face: face, width: Double(CVPixelBufferGetWidth(pixel)),
          height: Double(CVPixelBufferGetHeight(pixel)))
      else {
        _ = gate.update(closed: nil, at: now)
        state(.faceCamera, true)
        return
      }
      guard let base = baseline else {
        samples.append((l, r))
        if samples.count >= 20 {
          let ls = samples.map { $0.0 }.sorted()
          let rs = samples.map { $0.1 }.sorted()
          let i = Int(Double(samples.count - 1) * 0.8)
          if ls[i] > 0.16 && rs[i] > 0.16 {
            baseline = (ls[i], rs[i])
            state(.armed, true)
          } else {
            samples = []
            state(.retryCalibration, true)
          }
        } else {
          state(.calibrating, true)
        }
        return
      }
      let closed = l < max(0.09, base.0 * 0.55) && r < max(0.09, base.1 * 0.55)
      if gate.update(closed: closed, at: now) {
        state(.summoned, true)
        DispatchQueue.main.async { [weak self] in self?.onClosed?() }
      } else if now - gate.lastTrigger < gate.cooldown {
        state(.cooling, true)
      } else {
        state(closed ? .closed : .open, true)
      }
    } catch {
      _ = gate.update(closed: nil, at: now)
      state(.eyesMissing, true)
    }
  }
}
