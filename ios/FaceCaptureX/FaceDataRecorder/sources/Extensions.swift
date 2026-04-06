//
//  Extensions.swift
//  FaceDataRecorder
//
//  Data models and serialization for ARKit face capture data.
//  Output format is compatible with faceData_readLog.m in MATLAB.
//

import SceneKit
import ARKit

// MARK: - ARKit Face Capture Data

/// Holds one frame of captured face data from ARKit.
/// Serializes to a tilde/colon-delimited string matching the MATLAB parser.
struct CaptureData {
    let vertices: [SIMD3<Float>]
    let camTransform: simd_float4x4
    let faceTransform: simd_float4x4
    let projTransform: simd_float4x4
    let imageWidth: Double
    let imageHeight: Double
    let blendShapes: [ARFaceAnchor.BlendShapeLocation: NSNumber]

    /// Serialize to the format expected by faceData_readLog.m:
    ///   camTransform ~ faceTransform ~ projTransform ~ width ~ height ~ v1~v2~...~vN ~ bs1~bs2~...~bs52
    /// Matrices: col0:col1:col2:col3  (each col is x:y:z:w)
    /// Vertices: x:y:z separated by ~
    /// Blendshapes: name:value separated by ~
    var serialized: String {
        let cam = serializeMatrix(camTransform)
        let face = serializeMatrix(faceTransform)
        let proj = serializeMatrix(projTransform)
        let verts = vertices.map { "\($0.x):\($0.y):\($0.z)" }.joined(separator: "~")
        let bs = blendShapes.map { "\($0.key.rawValue):\($0.value)" }.joined(separator: "~")
        return "\(cam)~\(face)~\(proj)~\(imageWidth)~\(imageHeight)~\(verts)~\(bs)"
    }

    private func serializeMatrix(_ m: simd_float4x4) -> String {
        return "\(m.columns.0.serialized):\(m.columns.1.serialized):\(m.columns.2.serialized):\(m.columns.3.serialized)"
    }

    /// Sum of all blendshape values — higher = more facial activation.
    var totalBlendshapeActivation: Float {
        blendShapes.values.reduce(0) { $0 + $1.floatValue }
    }
}

// MARK: - SIMD Serialization

extension SIMD4 where Scalar == Float {
    var serialized: String {
        return "\(x):\(y):\(z):\(w)"
    }
}

extension SIMD3 where Scalar == Float {
    var serialized: String {
        return "\(x):\(y):\(z)"
    }
}

// MARK: - UIImage from CVPixelBuffer

extension UIImage {
    convenience init(pixelBuffer: CVPixelBuffer) {
        let ciImage = CIImage(cvImageBuffer: pixelBuffer)
        let context = CIContext(options: nil)
        let cgImage = context.createCGImage(ciImage, from: ciImage.extent)!
        self.init(cgImage: cgImage)
    }
}

// MARK: - Capture Context

/// Environmental context for the recording session.
enum CaptureContext: String, CaseIterable, Codable {
    case indoor           = "indoor"
    case outdoor          = "outdoor"
    case naturalLighting  = "natural_lighting"
    case artificialLight  = "artificial_lighting"
    case mixedLighting    = "mixed_lighting"
    case other            = "other"

    var displayName: String {
        switch self {
        case .indoor:           return "Indoor"
        case .outdoor:          return "Outdoor"
        case .naturalLighting:  return "Natural Lighting"
        case .artificialLight:  return "Artificial Lighting"
        case .mixedLighting:    return "Mixed Lighting"
        case .other:            return "Other"
        }
    }
}

// MARK: - Capture Mode

/// Session capture mode.
enum CaptureMode: String, CaseIterable, Codable {
    case guidedSession = "guided_session"
    case freeform      = "freeform"
    case dualSync      = "dual_sync"

    var displayName: String {
        switch self {
        case .guidedSession: return "Guided Session"
        case .freeform:      return "Freeform"
        case .dualSync:      return "Dual Capture (Sync)"
        }
    }
}

// MARK: - Emotion Item (flexible, supports custom)

/// A single emotion to record. Can be a built-in or custom user-defined emotion.
struct EmotionItem: Codable, Equatable, Hashable {
    let name: String            // folder-safe lowercase name (e.g., "empathic_pain")
    let displayName: String     // human-readable (e.g., "Empathic Pain")
    var duration: Double?       // per-emotion override (nil = use session default)
    var isCustom: Bool          // true if user-added

    /// Create from a built-in Emotion enum case.
    init(emotion: Emotion) {
        self.name = emotion.rawValue
        self.displayName = emotion.displayName
        self.duration = nil
        self.isCustom = false
    }

    /// Create a custom emotion.
    init(customName: String, duration: Double? = nil) {
        let sanitized = customName.lowercased()
            .replacingOccurrences(of: " ", with: "_")
            .replacingOccurrences(of: "[^a-z0-9_]", with: "", options: .regularExpression)
        self.name = sanitized
        self.displayName = customName.capitalized
        self.duration = duration
        self.isCustom = true
    }
}

// MARK: - Session Configuration

/// Full configuration for a recording session, set via the Settings screen.
struct SessionConfig: Codable {
    var subjectID: String           // e.g., "P001" or "Baby_Emma"
    var context: CaptureContext
    var contextNote: String         // free-text for "other" context
    var captureMode: CaptureMode
    var fps: Double
    var defaultRecordDuration: Double
    var prepDuration: Double
    var selectedEmotions: [EmotionItem]
    var dualSyncID: String          // shared session ID for two-phone sync

    static var `default`: SessionConfig {
        return SessionConfig(
            subjectID: "",
            context: .indoor,
            contextNote: "",
            captureMode: .guidedSession,
            fps: 10.0,
            defaultRecordDuration: 3.0,
            prepDuration: 3.0,
            selectedEmotions: Emotion.allCases.map { EmotionItem(emotion: $0) },
            dualSyncID: ""
        )
    }

    /// Persist to UserDefaults.
    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: "SessionConfig")
        }
    }

    /// Load from UserDefaults, or return default.
    static func load() -> SessionConfig {
        guard let data = UserDefaults.standard.data(forKey: "SessionConfig"),
              let config = try? JSONDecoder().decode(SessionConfig.self, from: data)
        else { return .default }
        return config
    }

    /// Export as dictionary for metadata.json.
    var metadataDict: [String: Any] {
        return [
            "subject_id": subjectID,
            "context": context.rawValue,
            "context_note": contextNote,
            "capture_mode": captureMode.rawValue,
            "fps": fps,
            "default_record_duration_seconds": defaultRecordDuration,
            "prep_duration_seconds": prepDuration,
            "emotions": selectedEmotions.map { [
                "name": $0.name,
                "display_name": $0.displayName,
                "duration": $0.duration ?? defaultRecordDuration,
                "is_custom": $0.isCustom
            ] as [String: Any] },
            "total_emotions": selectedEmotions.count,
            "dual_sync_id": dualSyncID
        ]
    }
}

// MARK: - Built-in Emotion Definition

/// All 30 built-in emotions used in the recording session.
/// Folder names use these exact strings (underscores, lowercase).
enum Emotion: String, CaseIterable {
    case amusement, anger, anxiety, awe, awkwardness
    case boredom, calmness, confusion, contempt, craving
    case disappointment, disgust, empathic_pain, entrancement, envy
    case excitement, fear, guilt, horror, interest
    case joy, nostalgia, pride, relief, romance
    case sadness, satisfaction, surprise, sympathy, triumph

    /// Human-readable label shown on screen during recording.
    var displayName: String {
        return rawValue.replacingOccurrences(of: "_", with: " ").capitalized
    }

    /// The 6 base emotions (for comparison plots).
    static let baseEmotions: [Emotion] = [
        .anger, .disgust, .fear, .joy, .sadness, .surprise
    ]
}
