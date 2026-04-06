//
//  ViewController.swift
//  FaceDataRecorder
//
//  Batch emotion recording using iPhone TrueDepth camera + ARKit.
//
//  Flow:
//    1. Tap "Start Emotion Session"
//    2. Configure settings in SettingsViewController (subject ID, context,
//       capture mode, timing, emotion list)
//    3. Guided mode: cycles through selected emotions automatically
//       - Gold countdown = get ready, read the emotion name
//       - Green countdown = recording (make the facial expression)
//    4. Freeform mode: user taps to start/stop each emotion manually
//    5. Dual Sync mode: like guided, but folder includes sync ID for
//       matching two phones' recordings by timestamp
//    6. Output folder structure:
//         Documents/{subjectID}_{MMDD_HHmmss}/
//           amusement/faceData.txt + *.jpg
//           anger/faceData.txt + *.jpg
//           ...
//           metadata.json
//
//  Original single-capture mode is preserved via the existing
//  storyboard Capture button for ad-hoc recordings.
//

import UIKit
import ARKit
import SceneKit

class ViewController: UIViewController, ARSessionDelegate, SettingsDelegate {

    // MARK: - IBOutlets (connected in Main.storyboard)

    @IBOutlet weak var sceneView: ARSCNView!
    @IBOutlet weak var captureButton: UIButton!
    @IBOutlet weak var switchButton: UISwitch!     // kept for storyboard compat; hidden
    @IBOutlet weak var settingButton: UIButton!     // kept for storyboard compat; hidden
    @IBOutlet weak var infoText: UILabel!

    // MARK: - Session Configuration

    private var sessionConfig: SessionConfig = .load()

    /// JPEG compression quality (0.0 – 1.0).
    private let jpegQuality: CGFloat = 0.85

    // MARK: - Capture State

    private var isCapturing = false
    private var captureData: [CaptureData] = []
    private var currentFrame = 0
    private var folderPath: URL!
    private var fpsTimer: Timer?

    private let saveQueue = DispatchQueue(label: "com.facestim.saveQueue")
    private let dispatchGroup = DispatchGroup()

    // MARK: - Emotion Session State

    private var isEmotionSession = false
    private var currentEmotionIndex = 0
    private var sessionRootPath: URL!

    // MARK: - Freeform Mode State

    private var isFreeformRecording = false

    // MARK: - Programmatic UI

    private var emotionLabel: UILabel!
    private var countdownLabel: UILabel!
    private var progressLabel: UILabel!
    private var sessionButton: UIButton!
    private var settingsGearButton: UIButton!
    private var recordingDot: UIView!
    private var freeformControlButton: UIButton!
    private var freeformNextButton: UIButton!
    private var modeLabel: UILabel!

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()

        sceneView.session.delegate = self
        sceneView.automaticallyUpdatesLighting = false

        // Hide the legacy stream/settings controls
        switchButton.isHidden = true
        settingButton.isHidden = true

        buildEmotionUI()
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }
    override var prefersStatusBarHidden: Bool { false }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        UIApplication.shared.isIdleTimerDisabled = true
        startARSession()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        stopCapture()
        sceneView.session.pause()
    }

    // MARK: - AR Session

    private func startARSession() {
        guard ARFaceTrackingConfiguration.isSupported else {
            infoText.text = "Face tracking not supported on this device."
            sessionButton.isEnabled = false
            captureButton.isEnabled = false
            return
        }
        let config = ARFaceTrackingConfiguration()
        config.isLightEstimationEnabled = false
        sceneView.session.run(config, options: [.resetTracking, .removeExistingAnchors])
    }

    func session(_ session: ARSession, didFailWithError error: Error) {
        stopCapture()
        DispatchQueue.main.async { self.startARSession() }
    }

    func sessionWasInterrupted(_ session: ARSession) {}

    func sessionInterruptionEnded(_ session: ARSession) {
        DispatchQueue.main.async { self.startARSession() }
    }

    // MARK: - Frame Capture (shared by ad-hoc and emotion session)

    /// Extract one frame of face data from the current AR session.
    private func getFrameData() -> CaptureData? {
        guard let arFrame = sceneView.session.currentFrame,
              let anchor = arFrame.anchors.first(where: { $0 is ARFaceAnchor }) as? ARFaceAnchor
        else { return nil }

        return CaptureData(
            vertices:      anchor.geometry.vertices.map { $0 },
            camTransform:  arFrame.camera.transform,
            faceTransform: anchor.transform,
            projTransform: arFrame.camera.projectionMatrix,
            imageWidth:    Double(arFrame.camera.imageResolution.width),
            imageHeight:   Double(arFrame.camera.imageResolution.height),
            blendShapes:   anchor.blendShapes
        )
    }

    /// Record one frame: append face data + save JPEG to disk.
    @objc private func recordFrame() {
        guard isCapturing, let data = getFrameData() else { return }
        captureData.append(data)

        guard let pixelBuffer = sceneView.session.currentFrame?.capturedImage else { return }
        let frameNumber = currentFrame

        dispatchGroup.enter()
        saveQueue.async { [weak self] in
            guard let self = self else { return }
            autoreleasepool {
                let filename = String(format: "%04d.jpg", frameNumber)
                let path = self.folderPath.appendingPathComponent(filename)
                let image = UIImage(pixelBuffer: pixelBuffer)
                try? image.jpegData(compressionQuality: self.jpegQuality)?.write(to: path)
                self.dispatchGroup.leave()
            }
        }

        currentFrame += 1
    }

    /// Write faceData.txt from accumulated capture data.
    private func saveFaceDataTxt() {
        let filePath = folderPath.appendingPathComponent("faceData.txt")
        let contents = captureData.map { $0.serialized }.joined(separator: "\n")
        try? contents.write(to: filePath, atomically: true, encoding: .utf8)
    }

    /// Start the FPS timer to record frames.
    private func beginRecording() {
        captureData = []
        currentFrame = 0
        isCapturing = true
        fpsTimer = Timer.scheduledTimer(
            timeInterval: 1.0 / sessionConfig.fps,
            target: self,
            selector: #selector(recordFrame),
            userInfo: nil,
            repeats: true
        )
    }

    /// Stop the FPS timer and flush pending saves.
    private func stopCapture() {
        isCapturing = false
        fpsTimer?.invalidate()
        fpsTimer = nil
        dispatchGroup.wait()
    }

    // MARK: - Ad-Hoc Capture (legacy Capture button)

    @IBAction func pressCaptureButton(_ sender: Any) {
        if isCapturing && !isEmotionSession {
            // Stop ad-hoc recording
            stopCapture()
            saveFaceDataTxt()
            captureButton.setTitle("CAPTURE", for: .normal)
            infoText.text = "Saved \(captureData.count) frames"
        } else if !isEmotionSession {
            // Start ad-hoc recording
            let docDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
            let folder = DateFormatter.sessionFormatter.string(from: Date())
            folderPath = docDir.appendingPathComponent(folder)
            try? FileManager.default.createDirectory(at: folderPath, withIntermediateDirectories: true)

            captureButton.setTitle("STOP", for: .normal)
            infoText.text = "Recording at \(Int(sessionConfig.fps)) FPS..."
            beginRecording()
        }
    }

    // Storyboard wiring stubs (unused but required for outlet connections)
    @IBAction func switchCaptureMode(_ sender: Any) {}
    @IBAction func settingPressed(_ sender: Any) {}

    // MARK: - Emotion Session UI

    private func buildEmotionUI() {
        // Emotion name label
        emotionLabel = UILabel()
        emotionLabel.textAlignment = .center
        emotionLabel.font = .systemFont(ofSize: 44, weight: .heavy)
        emotionLabel.textColor = .white
        emotionLabel.adjustsFontSizeToFitWidth = true
        emotionLabel.minimumScaleFactor = 0.4
        emotionLabel.applyShadow()
        emotionLabel.isHidden = true
        view.addSubview(emotionLabel)
        emotionLabel.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            emotionLabel.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 20),
            emotionLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            emotionLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            emotionLabel.heightAnchor.constraint(equalToConstant: 60)
        ])

        // Countdown label
        countdownLabel = UILabel()
        countdownLabel.textAlignment = .center
        countdownLabel.font = .monospacedDigitSystemFont(ofSize: 64, weight: .bold)
        countdownLabel.textColor = UIColor(red: 0.3, green: 0.9, blue: 0.6, alpha: 1)
        countdownLabel.applyShadow()
        countdownLabel.isHidden = true
        view.addSubview(countdownLabel)
        countdownLabel.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            countdownLabel.topAnchor.constraint(equalTo: emotionLabel.bottomAnchor, constant: 8),
            countdownLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            countdownLabel.heightAnchor.constraint(equalToConstant: 80)
        ])

        // Progress label (top right)
        progressLabel = UILabel()
        progressLabel.textAlignment = .right
        progressLabel.font = .systemFont(ofSize: 16, weight: .semibold)
        progressLabel.textColor = .white
        progressLabel.applyShadow()
        progressLabel.isHidden = true
        view.addSubview(progressLabel)
        progressLabel.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            progressLabel.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            progressLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            progressLabel.widthAnchor.constraint(equalToConstant: 140)
        ])

        // Mode label (under progress)
        modeLabel = UILabel()
        modeLabel.textAlignment = .right
        modeLabel.font = .systemFont(ofSize: 12, weight: .medium)
        modeLabel.textColor = UIColor.white.withAlphaComponent(0.7)
        modeLabel.applyShadow()
        modeLabel.isHidden = true
        view.addSubview(modeLabel)
        modeLabel.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            modeLabel.topAnchor.constraint(equalTo: progressLabel.bottomAnchor, constant: 2),
            modeLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            modeLabel.widthAnchor.constraint(equalToConstant: 140)
        ])

        // Recording indicator dot
        recordingDot = UIView()
        recordingDot.backgroundColor = .systemRed
        recordingDot.layer.cornerRadius = 8
        recordingDot.isHidden = true
        view.addSubview(recordingDot)
        recordingDot.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            recordingDot.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            recordingDot.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            recordingDot.widthAnchor.constraint(equalToConstant: 16),
            recordingDot.heightAnchor.constraint(equalToConstant: 16)
        ])

        // Session button (bottom center)
        sessionButton = UIButton(type: .system)
        sessionButton.setTitle("Start Emotion Session", for: .normal)
        sessionButton.titleLabel?.font = .systemFont(ofSize: 18, weight: .bold)
        sessionButton.backgroundColor = UIColor(red: 0.3, green: 0.8, blue: 0.65, alpha: 1)
        sessionButton.setTitleColor(.white, for: .normal)
        sessionButton.layer.cornerRadius = 14
        sessionButton.addTarget(self, action: #selector(sessionButtonTapped), for: .touchUpInside)
        view.addSubview(sessionButton)
        sessionButton.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            sessionButton.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -20),
            sessionButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            sessionButton.widthAnchor.constraint(equalToConstant: 260),
            sessionButton.heightAnchor.constraint(equalToConstant: 50)
        ])

        // Settings gear button (top left, next to recording dot area)
        settingsGearButton = UIButton(type: .system)
        settingsGearButton.setImage(UIImage(systemName: "gearshape.fill"), for: .normal)
        settingsGearButton.tintColor = .white
        settingsGearButton.addTarget(self, action: #selector(settingsGearTapped), for: .touchUpInside)
        view.addSubview(settingsGearButton)
        settingsGearButton.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            settingsGearButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 6),
            settingsGearButton.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            settingsGearButton.widthAnchor.constraint(equalToConstant: 36),
            settingsGearButton.heightAnchor.constraint(equalToConstant: 36)
        ])

        // Freeform control button (record/stop per emotion)
        freeformControlButton = UIButton(type: .system)
        freeformControlButton.setTitle("Start Recording", for: .normal)
        freeformControlButton.titleLabel?.font = .systemFont(ofSize: 17, weight: .bold)
        freeformControlButton.backgroundColor = UIColor(red: 0.3, green: 0.9, blue: 0.6, alpha: 1)
        freeformControlButton.setTitleColor(.white, for: .normal)
        freeformControlButton.layer.cornerRadius = 12
        freeformControlButton.isHidden = true
        freeformControlButton.addTarget(self, action: #selector(freeformControlTapped), for: .touchUpInside)
        view.addSubview(freeformControlButton)
        freeformControlButton.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            freeformControlButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            freeformControlButton.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: 60),
            freeformControlButton.widthAnchor.constraint(equalToConstant: 200),
            freeformControlButton.heightAnchor.constraint(equalToConstant: 48)
        ])

        // Freeform next/skip button
        freeformNextButton = UIButton(type: .system)
        freeformNextButton.setTitle("Next Emotion", for: .normal)
        freeformNextButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        freeformNextButton.setTitleColor(UIColor(red: 0.3, green: 0.8, blue: 0.65, alpha: 1), for: .normal)
        freeformNextButton.isHidden = true
        freeformNextButton.addTarget(self, action: #selector(freeformNextTapped), for: .touchUpInside)
        view.addSubview(freeformNextButton)
        freeformNextButton.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            freeformNextButton.topAnchor.constraint(equalTo: freeformControlButton.bottomAnchor, constant: 12),
            freeformNextButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            freeformNextButton.widthAnchor.constraint(equalToConstant: 160),
            freeformNextButton.heightAnchor.constraint(equalToConstant: 36)
        ])
    }

    // MARK: - Settings Integration

    @objc private func settingsGearTapped() {
        guard !isEmotionSession else { return }
        presentSettings()
    }

    private func presentSettings() {
        let settingsVC = SettingsViewController(style: .grouped)
        settingsVC.config = sessionConfig
        settingsVC.delegate = self
        let nav = UINavigationController(rootViewController: settingsVC)
        nav.modalPresentationStyle = .formSheet
        present(nav, animated: true)
    }

    // SettingsDelegate
    func settingsDidSave(_ config: SessionConfig) {
        sessionConfig = config
        startSession()
    }

    // MARK: - Emotion Session Logic

    @objc private func sessionButtonTapped() {
        if isEmotionSession {
            cancelSession()
            return
        }
        presentSettings()
    }

    private func startSession() {
        isEmotionSession = true
        currentEmotionIndex = 0
        isFreeformRecording = false

        // Create session root folder with subject ID
        let docDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let timestamp = DateFormatter.sessionFormatter.string(from: Date())
        var folderName: String
        let subID = sessionConfig.subjectID.isEmpty ? "subject" : sessionConfig.subjectID
        if sessionConfig.captureMode == .dualSync && !sessionConfig.dualSyncID.isEmpty {
            folderName = "\(subID)_\(timestamp)_sync_\(sessionConfig.dualSyncID)"
        } else {
            folderName = "\(subID)_\(timestamp)"
        }
        sessionRootPath = docDir.appendingPathComponent(folderName)
        try? FileManager.default.createDirectory(at: sessionRootPath, withIntermediateDirectories: true)

        // UI state
        sessionButton.setTitle("Cancel Session", for: .normal)
        sessionButton.backgroundColor = .systemRed
        captureButton.isEnabled = false
        settingsGearButton.isHidden = true
        emotionLabel.isHidden = false
        countdownLabel.isHidden = false
        progressLabel.isHidden = false
        modeLabel.isHidden = false
        modeLabel.text = sessionConfig.captureMode.displayName

        infoText.text = "Session: \(folderName)"

        switch sessionConfig.captureMode {
        case .guidedSession, .dualSync:
            freeformControlButton.isHidden = true
            freeformNextButton.isHidden = true
            advanceToNextEmotion()
        case .freeform:
            freeformControlButton.isHidden = false
            freeformNextButton.isHidden = false
            showFreeformEmotion()
        }
    }

    // MARK: - Guided / Dual Sync Session Flow

    private func advanceToNextEmotion() {
        guard isEmotionSession, currentEmotionIndex < sessionConfig.selectedEmotions.count else {
            finishSession()
            return
        }

        let emotionItem = sessionConfig.selectedEmotions[currentEmotionIndex]
        let total = sessionConfig.selectedEmotions.count

        progressLabel.text = "\(currentEmotionIndex + 1) / \(total)"
        emotionLabel.text = emotionItem.displayName
        countdownLabel.textColor = UIColor(red: 0.95, green: 0.75, blue: 0.25, alpha: 1) // gold = prep
        infoText.text = "Get ready: \(emotionItem.displayName)"
        recordingDot.isHidden = true

        // Prep countdown
        runCountdown(seconds: Int(sessionConfig.prepDuration)) { [weak self] in
            self?.startEmotionRecording()
        }
    }

    private func runCountdown(seconds: Int, completion: @escaping () -> Void) {
        var remaining = seconds
        countdownLabel.text = "\(remaining)"

        Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] timer in
            guard let self = self, self.isEmotionSession else { timer.invalidate(); return }
            remaining -= 1
            if remaining > 0 {
                self.countdownLabel.text = "\(remaining)"
            } else {
                timer.invalidate()
                self.countdownLabel.text = ""
                completion()
            }
        }
    }

    private func startEmotionRecording() {
        let emotionItem = sessionConfig.selectedEmotions[currentEmotionIndex]

        // Create per-emotion folder
        folderPath = sessionRootPath.appendingPathComponent(emotionItem.name)
        try? FileManager.default.createDirectory(at: folderPath, withIntermediateDirectories: true)

        // UI
        countdownLabel.textColor = UIColor(red: 0.3, green: 0.9, blue: 0.6, alpha: 1) // green = recording
        infoText.text = "RECORDING: \(emotionItem.displayName)"
        recordingDot.isHidden = false
        pulseRecordingDot()

        // Start capture
        beginRecording()

        // Per-emotion duration override, or session default
        let duration = emotionItem.duration ?? sessionConfig.defaultRecordDuration

        // Recording countdown
        var remaining = duration
        countdownLabel.text = String(format: "%.1f", remaining)

        Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] timer in
            guard let self = self, self.isEmotionSession else { timer.invalidate(); return }
            remaining -= 0.1
            if remaining > 0.05 {
                self.countdownLabel.text = String(format: "%.1f", remaining)
            } else {
                timer.invalidate()
                self.finishEmotionRecording()
            }
        }
    }

    private func finishEmotionRecording() {
        stopCapture()
        saveFaceDataTxt()
        recordingDot.isHidden = true

        let emotionItem = sessionConfig.selectedEmotions[currentEmotionIndex]
        let count = captureData.count
        print("[\(emotionItem.name)] \(count) frames saved")

        infoText.text = "Saved \(emotionItem.displayName): \(count) frames"
        currentEmotionIndex += 1

        // Brief pause, then next
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            self?.advanceToNextEmotion()
        }
    }

    // MARK: - Freeform Mode

    private func showFreeformEmotion() {
        guard isEmotionSession, currentEmotionIndex < sessionConfig.selectedEmotions.count else {
            finishSession()
            return
        }

        let emotionItem = sessionConfig.selectedEmotions[currentEmotionIndex]
        let total = sessionConfig.selectedEmotions.count

        progressLabel.text = "\(currentEmotionIndex + 1) / \(total)"
        emotionLabel.text = emotionItem.displayName
        countdownLabel.isHidden = true
        recordingDot.isHidden = true
        isFreeformRecording = false

        freeformControlButton.setTitle("Start Recording", for: .normal)
        freeformControlButton.backgroundColor = UIColor(red: 0.3, green: 0.9, blue: 0.6, alpha: 1)
        freeformNextButton.setTitle("Skip", for: .normal)

        infoText.text = "Freeform: \(emotionItem.displayName) — tap to record"
    }

    @objc private func freeformControlTapped() {
        guard isEmotionSession else { return }

        if isFreeformRecording {
            // Stop recording this emotion
            stopCapture()
            saveFaceDataTxt()
            recordingDot.isHidden = true
            isFreeformRecording = false

            let emotionItem = sessionConfig.selectedEmotions[currentEmotionIndex]
            let count = captureData.count
            print("[\(emotionItem.name)] freeform: \(count) frames saved")
            infoText.text = "Saved \(emotionItem.displayName): \(count) frames"

            freeformControlButton.setTitle("Re-record", for: .normal)
            freeformControlButton.backgroundColor = UIColor(red: 0.3, green: 0.9, blue: 0.6, alpha: 1)
            freeformNextButton.setTitle("Next Emotion", for: .normal)
        } else {
            // Start recording this emotion
            let emotionItem = sessionConfig.selectedEmotions[currentEmotionIndex]
            folderPath = sessionRootPath.appendingPathComponent(emotionItem.name)
            try? FileManager.default.createDirectory(at: folderPath, withIntermediateDirectories: true)

            isFreeformRecording = true
            beginRecording()

            recordingDot.isHidden = false
            pulseRecordingDot()
            countdownLabel.isHidden = false
            countdownLabel.textColor = UIColor(red: 0.3, green: 0.9, blue: 0.6, alpha: 1)
            infoText.text = "RECORDING: \(emotionItem.displayName)"

            freeformControlButton.setTitle("Stop Recording", for: .normal)
            freeformControlButton.backgroundColor = .systemRed
            freeformNextButton.setTitle("Stop & Next", for: .normal)

            // Live elapsed timer
            var elapsed: Double = 0
            countdownLabel.text = "0.0s"
            Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] timer in
                guard let self = self, self.isFreeformRecording, self.isEmotionSession else {
                    timer.invalidate(); return
                }
                elapsed += 0.1
                self.countdownLabel.text = String(format: "%.1fs", elapsed)
            }
        }
    }

    @objc private func freeformNextTapped() {
        guard isEmotionSession else { return }

        if isFreeformRecording {
            // Stop current recording first
            stopCapture()
            saveFaceDataTxt()
            recordingDot.isHidden = true
            isFreeformRecording = false

            let emotionItem = sessionConfig.selectedEmotions[currentEmotionIndex]
            print("[\(emotionItem.name)] freeform: \(captureData.count) frames saved")
        }

        currentEmotionIndex += 1
        showFreeformEmotion()
    }

    // MARK: - Session Finish / Cancel

    private func finishSession() {
        isEmotionSession = false
        isFreeformRecording = false

        // Write metadata.json using the full config
        var meta = sessionConfig.metadataDict
        meta["session_folder"] = sessionRootPath.lastPathComponent
        meta["date"] = ISO8601DateFormatter().string(from: Date())

        if let data = try? JSONSerialization.data(withJSONObject: meta, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: sessionRootPath.appendingPathComponent("metadata.json"))
        }

        // UI
        emotionLabel.text = "All done!"
        countdownLabel.isHidden = true
        recordingDot.isHidden = true
        freeformControlButton.isHidden = true
        freeformNextButton.isHidden = true
        modeLabel.isHidden = true
        progressLabel.text = "\(sessionConfig.selectedEmotions.count) / \(sessionConfig.selectedEmotions.count)"
        sessionButton.setTitle("Start Emotion Session", for: .normal)
        sessionButton.backgroundColor = UIColor(red: 0.3, green: 0.8, blue: 0.65, alpha: 1)
        captureButton.isEnabled = true
        settingsGearButton.isHidden = false

        let emotionCount = sessionConfig.selectedEmotions.count
        let msg = "Recorded \(emotionCount) emotions.\n\n"
            + "Folder: \(sessionRootPath.lastPathComponent)/\n\n"
            + "Transfer to your Mac via Files app or AirDrop, "
            + "then run processEmotionFrames.m in MATLAB."

        let alert = UIAlertController(title: "Session Complete", message: msg, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak self] _ in
            self?.emotionLabel.isHidden = true
            self?.progressLabel.isHidden = true
        })
        present(alert, animated: true)
    }

    private func cancelSession() {
        isEmotionSession = false
        isFreeformRecording = false
        stopCapture()

        emotionLabel.isHidden = true
        countdownLabel.isHidden = true
        progressLabel.isHidden = true
        recordingDot.isHidden = true
        freeformControlButton.isHidden = true
        freeformNextButton.isHidden = true
        modeLabel.isHidden = true
        sessionButton.setTitle("Start Emotion Session", for: .normal)
        sessionButton.backgroundColor = UIColor(red: 0.3, green: 0.8, blue: 0.65, alpha: 1)
        captureButton.isEnabled = true
        settingsGearButton.isHidden = false
        infoText.text = "Session cancelled"
    }

    // MARK: - Recording Dot Pulse Animation

    private func pulseRecordingDot() {
        recordingDot.alpha = 1.0
        UIView.animate(withDuration: 0.6,
                       delay: 0,
                       options: [.autoreverse, .repeat, .allowUserInteraction],
                       animations: { self.recordingDot.alpha = 0.2 },
                       completion: nil)
    }
}

// MARK: - Helpers

private extension UILabel {
    func applyShadow() {
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOffset = CGSize(width: 0, height: 2)
        layer.shadowRadius = 6
        layer.shadowOpacity = 0.85
    }
}

extension DateFormatter {
    /// "MMdd_HHmmss" format for session folder names.
    static let sessionFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MMdd_HHmmss"
        return f
    }()
}
