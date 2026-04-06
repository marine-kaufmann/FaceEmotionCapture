# FaceEmotionCapture

An end-to-end pipeline for recording 30 facial emotions using the iPhone TrueDepth camera (ARKit) and processing them into 3D face-mesh animations in MATLAB. Built for research on facial expression stimuli generation.

This repo extends the original [apple_facestim_generation](https://github.com/) project with a guided emotion-recording iOS app and a batch MATLAB processing pipeline.

---

## What's in this repo

```
FaceEmotionCapture/
  ios/FaceCaptureX/       Xcode project — iPhone emotion recorder app
  matlab/                 MATLAB scripts, functions, and data files
  docs/                   Slides and documentation
```

**iOS app** — Records face-mesh data (1220 vertices, 52 blendshapes, camera transforms) and JPG frames in a single session. Supports three capture modes: guided (auto-cycles through emotions), freeform (manual start/stop per emotion, ideal for babies and ethological contexts), and dual sync (two-phone capture for conversations). The emotion list is fully configurable with custom emotions and per-emotion timing. Output is a folder per emotion containing `faceData.txt` and numbered JPGs, plus `metadata.json` with full session config.

**MATLAB pipeline** — Parses each emotion's `faceData.txt`, computes best-frame metrics (peak blendshape activation + vertex displacement), renders 3D mesh-overlay videos, assembles a montage, and generates comparison plots for the 6 base emotions. Auto-discovers emotion folders including custom ones. The original mesh-surgery library (for stitching face parts onto blank head meshes) is also included.

---

## Requirements

### iOS App
- Mac with **Xcode 14+**
- iPhone with **TrueDepth camera** (iPhone X or later)
- **iOS 14+** deployment target
- Apple Developer account (free or paid) for signing

### MATLAB Pipeline
- **MATLAB R2020a** or later
- Image Processing Toolbox (for `imresize`)
- No additional toolboxes required for the core pipeline

---

## Quick Start

### Step 1 — Build and run the iOS app

1. Open `ios/FaceCaptureX/FaceDataRecorder.xcodeproj` in Xcode.
2. Under **Signing & Capabilities**, select your development team.
3. Connect your iPhone and build to device.
4. Launch the app. Tap **Start Emotion Session** (or the gear icon for settings).
5. Configure your session in the Settings screen:
   - **Subject ID**: Participant identifier (e.g., `P001`, `Baby_Emma`)
   - **Context**: Indoor, outdoor, lighting conditions
   - **Capture Mode**: Guided (auto-cycles), Freeform (manual), or Dual Sync (two phones)
   - **FPS**: 10 (frames per second for data + JPEG capture)
   - **Record duration**: 3 seconds per emotion (overridable per emotion)
   - **Prep countdown**: 3 seconds between emotions
   - **Emotions**: Select from built-in 30, add custom emotions, set per-emotion timing
6. Tap **Start** to begin. In guided mode:
   - Gold countdown = get ready, read the emotion name
   - Green countdown = recording (make the facial expression)
   In freeform mode: tap to start/stop recording each emotion manually.
7. When the session finishes, the data is saved to the app's Documents folder.

### Step 2 — Transfer data to your Mac

The app saves to:
```
Documents/{SubjectID}_MMDD_HHmmss/
  amusement/faceData.txt + 0000.jpg, 0001.jpg, ...
  anger/faceData.txt + 0000.jpg, ...
  my_custom_emotion/faceData.txt + ...    (if custom emotions added)
  ...
  metadata.json    (full session config: subject ID, context, mode, timing, emotion list)
```

For dual sync mode, the folder includes the sync ID: `{SubjectID}_MMDD_HHmmss_sync_{SyncID}/`

Transfer the `subject_*` folder to your Mac using either:
- **Files app** on iPhone → On My iPhone → Emotion Capture → drag to iCloud/AirDrop
- **Finder** (macOS) → connect iPhone via USB → Files tab → Emotion Capture

### Step 3 — Run the MATLAB pipeline

1. Open MATLAB and `cd` to the `matlab/` folder (or add it to your path).
2. Open `processEmotionFrames.m` and set the `subjectFolder` path to the transferred folder:
   ```matlab
   subjectFolder = '/path/to/subject_0323_114340';
   ```
3. Run the script:
   ```matlab
   >> processEmotionFrames
   ```

The script will:
1. Read `metadata.json` for session config (subject ID, context, emotion list)
2. Auto-discover emotion folders (including custom emotions) with `faceData.txt`
3. Parse face data using `faceData_readLog.m`
4. Compute best-frame metrics via `bestFrameMetric.m` (peak blendshape activation + vertex displacement)
5. Generate comparison plots for 6 base emotions via `plotEmotionComparison.m`
6. Render 3D face-mesh videos per emotion (`animateFace_batch.m`)
7. Build a montage video with all emotions in a grid
8. Save static montage images (middle frame + best frame)

Output goes to `{subject}_*/mesh_output/`:
```
mesh_output/
  amusement_mesh.mp4
  anger_mesh.mp4
  ...
  montage_all_emotions.mp4
  emotion_montage.jpg                    (middle frame per emotion)
  emotion_montage_best_frames.jpg        (peak combined frame per emotion)
  best_frames.mat                        (metric data for further analysis)
  base_emotions_blendshape_timeseries.png
  base_emotions_vertex_displacement_timeseries.png
  base_emotions_peak_comparison.png
  base_emotions_combined_score.png
```

---

## The 30 Emotions

amusement, anger, anxiety, awe, awkwardness, boredom, calmness, confusion, contempt, craving, disappointment, disgust, empathic pain, entrancement, envy, excitement, fear, guilt, horror, interest, joy, nostalgia, pride, relief, romance, sadness, satisfaction, surprise, sympathy, triumph

---

## Data Format

Each frame of `faceData.txt` is one line with tilde-separated fields:

```
camTransform ~ faceTransform ~ projTransform ~ width ~ height ~ v1~v2~...~v1220 ~ bs1~bs2~...~bs52
```

- **Transforms**: 4x4 matrices, columns separated by `:` (col0:col1:col2:col3)
- **Vertices**: 1220 points, each as `x:y:z`
- **Blendshapes**: 52 named values, each as `name:value`

Use `faceData_readLog.m` to parse this into a MATLAB struct with fields: `.vertices`, `.blendshape`, `.ct`, `.ft`, `.pt`, `.imageResolution`.

---

## MATLAB File Reference

### New pipeline (this project)
| File | Description |
|------|-------------|
| `processEmotionFrames.m` | Main batch pipeline — reads metadata, auto-discovers emotions, computes metrics, renders videos, builds montage, generates plots |
| `animateFace_batch.m` | Headless 3D face-mesh animation with MP4 export |
| `bestFrameMetric.m` | Compute peak blendshape activation and vertex displacement per emotion; returns best-frame indices |
| `plotEmotionComparison.m` | Generate comparison plots (time series, bar charts, combined score) for the 6 base emotions |

### Core functions
| File | Description |
|------|-------------|
| `faceData_readLog.m` | Parse `faceData.txt` into MATLAB struct |
| `animateFace_with_pause.m` | Interactive face-mesh animation with pause button |
| `animateFace.m` | Basic face-mesh animation |
| `changeMeshbyEmotion.m` | Map emotion names to blendshape coefficients |
| `Lighting.m` | Camera and lighting configuration helper |

### Mesh surgery (advanced)
| File | Description |
|------|-------------|
| `StimGenExample.m` | Full example: data loading → mesh surgery → animation |
| `MeshSurgery.m` | Stitch face parts onto blank head mesh |
| `loadMaterials.m` | Load face parts, base mesh, compute normals |
| `LinRegressBeta.m` | Ridge regression for blendshape → vertex mapping |
| `Texturemapping.m` | Project camera images onto 3D mesh |

### Data files (.mat)
| File | Description |
|------|-------------|
| `TriangleIndices.mat` | Mesh topology (2304 triangles for 1220 vertices) |
| `BETA.mat` | Pre-computed blendshape-to-vertex regression coefficients |
| `FacePartsInd.mat` | Vertex indices for eyes, nose, mouth |
| `FaceParts_example.mat` | Example face-part data with boundaries and reference points |
| `newPotatoHead.mat` | Blank head mesh for mesh surgery |
| `projT_iphoneX.mat` | iPhone X camera projection transform |

---

## iOS App Architecture

The app is a fork of [FaceCaptureX](https://github.com/elishahung/FaceCaptureX) by Elisha Hung, rewritten for modern Swift 5 and ARKit emotion capture.

Key changes from the original:
- **Three capture modes**: Guided (auto-cycle), Freeform (manual control, ideal for babies/ethological capture), Dual Sync (two-phone conversation capture with shared sync ID)
- **Full settings screen**: Subject ID, capture context, emotion list with custom emotions, per-emotion timing overrides
- **Best-frame metrics**: Combined blendshape activation + vertex displacement scoring
- **Modern Swift 5**: Updated from Swift 4, uses SIMD types, Auto Layout
- **iOS 14+ / A12+ target**: Requires ARKit face tracking hardware
- **Rich metadata**: `metadata.json` with full session config (subject, context, mode, timing, emotion list)
- **Removed**: Streaming mode, Houdini server integration, magic numbers

Source files:
- `ViewController.swift` — Main app logic, guided/freeform/dual-sync session flows, AR capture
- `SettingsViewController.swift` — Full settings screen (subject info, capture mode, timing, emotion list management)
- `Extensions.swift` — `CaptureData` struct, `Emotion` enum, `SessionConfig`, `EmotionItem`, SIMD serialization
- `AppDelegate.swift` — Standard app delegate
- `Info.plist` — App configuration (TrueDepth, ARKit requirements, portrait lock)

---

## Troubleshooting

**Xcode: "Bundle identifier is missing"**
Open the project build settings and verify `PRODUCT_BUNDLE_IDENTIFIER` is set in both Debug and Release configurations. It should be something like `com.yourname.FaceDataRecorder`.

**Xcode: Signing errors**
Under Signing & Capabilities, select your personal development team. You may need to change the bundle identifier to something unique.

**MATLAB: "TriangleIndices not found"**
Make sure you're running from the `matlab/` folder, or add it to your MATLAB path:
```matlab
addpath('/path/to/FaceEmotionCapture/matlab');
```

**Video artifacts or 0-byte montage**
The pipeline enforces even pixel dimensions for MPEG-4 compatibility. If you still see issues, try reducing `montageCols` in `processEmotionFrames.m` (e.g., from 6 to 5).

---

## Credits

- Original face stimuli generation pipeline by the [Affective Computing Group, MIT Media Lab](https://www.media.mit.edu/groups/affective-computing/)
- FaceCaptureX iOS app originally by [Elisha Hung](https://github.com/elishahung/FaceCaptureX)
- ARKit face tracking by Apple
