% processEmotionFrames.m
% =====================================================================
% ONE-SCRIPT PIPELINE: Batch face-mesh animation for all emotions
% =====================================================================
%
% What this script does:
%   1. Reads metadata.json (if present) for session config and emotion list
%   2. Auto-discovers emotion folders with faceData.txt
%   3. Parses with faceData_readLog (vertices + blendshapes)
%   4. Computes best-frame metrics (blendshape activation + vertex
%      displacement) via bestFrameMetric
%   5. Renders the 3D face mesh via animateFace_batch
%   6. Writes one MP4 per emotion
%   7. Builds a montage video: NxM grid of all emotions
%   8. Generates comparison plots for the 6 base emotions
%      via plotEmotionComparison
%
% Folder layout expected (from FaceCaptureX app v2+):
%   subjectFolder/
%     metadata.json              ← session config (optional but recommended)
%     amusement/faceData.txt
%     anger/faceData.txt
%     my_custom_emotion/faceData.txt   ← custom emotions supported
%     ...
%
% Output:
%   outputDir/
%     amusement_mesh.mp4         ← individual videos
%     anger_mesh.mp4
%     ...
%     montage_all_emotions.mp4   ← grid video
%     emotion_montage.jpg        ← static montage (middle frame)
%     best_frames.mat            ← best-frame metric results
%     base_emotions_*.png        ← comparison plots for 6 base emotions
%
% Usage:
%   >> processEmotionFrames     (edit the config below, then run)
%
% Dependencies (all in this repo):
%   faceData_readLog.m, animateFace_batch.m, bestFrameMetric.m,
%   plotEmotionComparison.m, TriangleIndices.mat

%% ========================================================================
%  CONFIGURATION
%  ========================================================================

subjectFolder = '/Users/marinekaufmann/Desktop/apple_facestim_generation/subject_0323_114340';
fps           = 10;                          % output video frame rate
montageCols   = 6;                           % columns in montage grid

%% ========================================================================
%  STEP 0 — Read metadata.json (if present)
%  ========================================================================

fprintf('\n====== STEP 0: Reading session metadata ======\n');

metadataPath = fullfile(subjectFolder, 'metadata.json');
metaEmotions = {};   % will be populated from metadata if available
sessionMeta  = struct();

if exist(metadataPath, 'file')
    try
        rawJSON = fileread(metadataPath);
        sessionMeta = jsondecode(rawJSON);
        fprintf('  Session folder : %s\n', subjectFolder);

        % Extract config fields if present
        if isfield(sessionMeta, 'subject_id')
            fprintf('  Subject ID     : %s\n', sessionMeta.subject_id);
        end
        if isfield(sessionMeta, 'capture_mode')
            fprintf('  Capture mode   : %s\n', sessionMeta.capture_mode);
        end
        if isfield(sessionMeta, 'context')
            fprintf('  Context        : %s\n', sessionMeta.context);
        end
        if isfield(sessionMeta, 'fps')
            fps = sessionMeta.fps;
            fprintf('  FPS (from meta): %g\n', fps);
        end

        % Get emotion list from metadata
        if isfield(sessionMeta, 'emotions')
            emoList = sessionMeta.emotions;
            if isstruct(emoList)
                % Array of emotion objects with 'name' field
                for k = 1:length(emoList)
                    metaEmotions{end+1} = emoList(k).name;   %#ok<SAGROW>
                end
            elseif iscell(emoList)
                metaEmotions = emoList;
            end
            fprintf('  Emotions in metadata: %d\n', length(metaEmotions));
        end
    catch ME
        fprintf('  Warning: could not parse metadata.json — %s\n', ME.message);
    end
else
    fprintf('  No metadata.json found — will auto-discover emotion folders.\n');
end

%% ========================================================================
%  STEP 1 — Discover emotion folders with faceData.txt
%  ========================================================================

fprintf('\n====== STEP 1: Scanning for faceData.txt in emotion folders ======\n');

% Strategy: if metadata lists emotions, use that order; otherwise scan
% all subdirectories that contain faceData.txt
if ~isempty(metaEmotions)
    candidateEmotions = metaEmotions;
    fprintf('  Using emotion list from metadata.json\n');
else
    % Auto-discover: list all subdirectories
    dirEntries = dir(subjectFolder);
    dirEntries = dirEntries([dirEntries.isdir]);
    candidateEmotions = {};
    for i = 1:length(dirEntries)
        dname = dirEntries(i).name;
        if startsWith(dname, '.') || strcmpi(dname, 'mesh_output')
            continue;
        end
        candidateEmotions{end+1} = dname;   %#ok<SAGROW>
    end
    candidateEmotions = sort(candidateEmotions);
    fprintf('  Auto-discovered %d subdirectories\n', length(candidateEmotions));
end

emotionsFound  = {};
faceDataPaths  = {};

for i = 1:length(candidateEmotions)
    txtPath = fullfile(subjectFolder, candidateEmotions{i}, 'faceData.txt');
    if exist(txtPath, 'file')
        emotionsFound{end+1}  = candidateEmotions{i};   %#ok<SAGROW>
        faceDataPaths{end+1}  = txtPath;                 %#ok<SAGROW>
        fprintf('  + %-25s  %s\n', candidateEmotions{i}, txtPath);
    else
        fprintf('    %-25s  (no faceData.txt — skipped)\n', candidateEmotions{i});
    end
end

nEmotions = length(emotionsFound);
if nEmotions == 0
    error(['No faceData.txt files found under: %s\n' ...
           'Each emotion subfolder must contain faceData.txt from the FaceCaptureX app.'], ...
           subjectFolder);
end
fprintf('\nFound %d emotions with face data.\n', nEmotions);

%% ========================================================================
%  STEP 2 — Parse all faceData.txt files
%  ========================================================================

fprintf('\n====== STEP 2: Parsing face data (faceData_readLog) ======\n');

allFaceData = cell(1, nEmotions);
frameCounts = zeros(1, nEmotions);

for i = 1:nEmotions
    fprintf('  Parsing %-25s ...', emotionsFound{i});
    allFaceData{i} = faceData_readLog(faceDataPaths{i});
    frameCounts(i) = length(allFaceData{i}.vertices);
    fprintf(' %d frames\n', frameCounts(i));
end

fprintf('Total frames across all emotions: %d\n', sum(frameCounts));

%% ========================================================================
%  STEP 3 — Compute best-frame metrics
%  ========================================================================

fprintf('\n====== STEP 3: Computing best-frame metrics ======\n');

outputDir = fullfile(subjectFolder, 'mesh_output');
if ~exist(outputDir, 'dir')
    mkdir(outputDir);
end

allMetrics = cell(1, nEmotions);

for i = 1:nEmotions
    emotionDisplay = strrep(emotionsFound{i}, '_', ' ');
    allMetrics{i} = bestFrameMetric(allFaceData{i}, emotionsFound{i});
end

% Save metrics to .mat for later analysis
save(fullfile(outputDir, 'best_frames.mat'), 'allMetrics', 'emotionsFound');
fprintf('\n  Saved best_frames.mat\n');

% Print summary table
fprintf('\n  %-25s  %6s  %8s  %8s  %8s\n', 'Emotion', 'Frames', 'Best(BS)', 'Best(VD)', 'Best(C)');
fprintf('  %s\n', repmat('-', 1, 65));
for i = 1:nEmotions
    fprintf('  %-25s  %6d  %8d  %8d  %8d\n', ...
        emotionsFound{i}, allMetrics{i}.nFrames, ...
        allMetrics{i}.bestFrameBS, allMetrics{i}.bestFrameVD, ...
        allMetrics{i}.bestFrameCombined);
end

%% ========================================================================
%  STEP 4 — Generate comparison plots for 6 base emotions
%  ========================================================================

fprintf('\n====== STEP 4: Generating base emotion comparison plots ======\n');

plotEmotionComparison(allMetrics, outputDir);

%% ========================================================================
%  STEP 5 — Render individual emotion videos
%  ========================================================================

fprintf('\n====== STEP 5: Rendering individual emotion videos ======\n');

% Store captured RGB frames for the montage
allRenderedFrames = cell(1, nEmotions);   % each entry is a cell array of RGB images

for i = 1:nEmotions
    emotionName = emotionsFound{i};
    emotionDisplay = strrep(emotionName, '_', ' ');
    emotionDisplay(1) = upper(emotionDisplay(1));

    videoPath = fullfile(outputDir, [emotionName '_mesh.mp4']);
    fprintf('\n  [%d/%d] %s -> %s\n', i, nEmotions, emotionName, videoPath);

    renderedFrames = animateFace_batch( ...
        allFaceData{i}, videoPath, emotionDisplay, fps);

    allRenderedFrames{i} = renderedFrames;
end

fprintf('\nAll %d individual videos saved to: %s\n', nEmotions, outputDir);

%% ========================================================================
%  STEP 6 — Build montage video
%  ========================================================================

fprintf('\n====== STEP 6: Creating montage video ======\n');

% Determine cell size — scale down so montage stays within codec limits
sampleImg   = allRenderedFrames{1}{1};
[origCellH, origCellW, ~] = size(sampleImg);

montageRows = ceil(nEmotions / montageCols);

% Target max montage width of ~1920px for reliable MPEG-4 encoding
maxMontageW = 1920;
scaleFactor = min(1, maxMontageW / (montageCols * origCellW));
cellW = 2 * floor((origCellW * scaleFactor) / 2);  % even
cellH = 2 * floor((origCellH * scaleFactor) / 2);  % even

montageW = montageCols * cellW;
montageH = montageRows * cellH;
maxFrames = max(frameCounts);

fprintf('  Grid: %d x %d  |  Cell: %d x %d px  |  Canvas: %d x %d px  |  %d frames\n', ...
    montageRows, montageCols, cellW, cellH, montageW, montageH, maxFrames);

montageVideoPath = fullfile(outputDir, 'montage_all_emotions.mp4');
vMontage = VideoWriter(montageVideoPath, 'MPEG-4');
vMontage.FrameRate = fps;
vMontage.Quality   = 90;
open(vMontage);

try
    for f = 1:maxFrames
        canvas = uint8(zeros(montageH, montageW, 3));

        for emo = 1:nEmotions
            r = ceil(emo / montageCols);
            c = mod(emo - 1, montageCols) + 1;

            % Clamp to last available frame if this emotion has fewer frames
            idx = min(f, frameCounts(emo));
            img = allRenderedFrames{emo}{idx};

            % Resize every frame to exact cell size for consistency
            img = imresize(img, [cellH, cellW]);

            y1 = (r-1)*cellH + 1;  y2 = r*cellH;
            x1 = (c-1)*cellW + 1;  x2 = c*cellW;
            canvas(y1:y2, x1:x2, :) = img;
        end

        writeVideo(vMontage, canvas);

        if mod(f, 10) == 0 || f == maxFrames
            fprintf('    montage frame %d / %d\n', f, maxFrames);
        end
    end

    close(vMontage);
    fprintf('  Saved montage video: %s\n', montageVideoPath);
catch ME
    close(vMontage);
    fprintf('  ERROR writing montage: %s\n', ME.message);
    rethrow(ME);
end

%% ========================================================================
%  STEP 7 — Static montage image (middle frame of each emotion)
%  ========================================================================

fprintf('\n====== STEP 7: Static montage image ======\n');

staticCanvas = uint8(zeros(montageH, montageW, 3));

for emo = 1:nEmotions
    r = ceil(emo / montageCols);
    c = mod(emo - 1, montageCols) + 1;

    midIdx = round(frameCounts(emo) / 2);
    midIdx = max(1, midIdx);
    img = allRenderedFrames{emo}{midIdx};

    img = imresize(img, [cellH, cellW]);

    y1 = (r-1)*cellH + 1;  y2 = r*cellH;
    x1 = (c-1)*cellW + 1;  x2 = c*cellW;
    staticCanvas(y1:y2, x1:x2, :) = img;
end

montagePath = fullfile(outputDir, 'emotion_montage.jpg');
imwrite(staticCanvas, montagePath, 'Quality', 95);
fprintf('  Saved: %s\n', montagePath);

%% ========================================================================
%  STEP 8 — Best-frame static montage (peak combined frame per emotion)
%  ========================================================================

fprintf('\n====== STEP 8: Best-frame montage image ======\n');

bestCanvas = uint8(zeros(montageH, montageW, 3));

for emo = 1:nEmotions
    r = ceil(emo / montageCols);
    c = mod(emo - 1, montageCols) + 1;

    bestIdx = allMetrics{emo}.bestFrameCombined;
    bestIdx = min(bestIdx, frameCounts(emo));
    bestIdx = max(1, bestIdx);
    img = allRenderedFrames{emo}{bestIdx};

    img = imresize(img, [cellH, cellW]);

    y1 = (r-1)*cellH + 1;  y2 = r*cellH;
    x1 = (c-1)*cellW + 1;  x2 = c*cellW;
    bestCanvas(y1:y2, x1:x2, :) = img;
end

bestMontagePath = fullfile(outputDir, 'emotion_montage_best_frames.jpg');
imwrite(bestCanvas, bestMontagePath, 'Quality', 95);
fprintf('  Saved: %s\n', bestMontagePath);

%% ========================================================================
%  SUMMARY
%  ========================================================================

fprintf('\n');
fprintf('================================================================\n');
fprintf('  PIPELINE COMPLETE\n');
fprintf('================================================================\n');
fprintf('  Subject folder : %s\n', subjectFolder);
fprintf('  Emotions       : %d\n', nEmotions);
fprintf('  Total frames   : %d\n', sum(frameCounts));
fprintf('  FPS            : %d\n', fps);
fprintf('\n  Output:\n');
for i = 1:nEmotions
    fprintf('    %s_mesh.mp4  (%d frames, best=#%d)\n', ...
        emotionsFound{i}, frameCounts(i), allMetrics{i}.bestFrameCombined);
end
fprintf('\n    montage_all_emotions.mp4\n');
fprintf('    emotion_montage.jpg              (middle frame)\n');
fprintf('    emotion_montage_best_frames.jpg  (peak combined frame)\n');
fprintf('    best_frames.mat                  (metric data)\n');
fprintf('    base_emotions_*.png              (comparison plots)\n');
fprintf('================================================================\n');
