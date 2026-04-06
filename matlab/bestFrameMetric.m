function results = bestFrameMetric(faceData, emotionName)
% bestFrameMetric  Find the "best" frame for a given emotion recording.
%
%   results = bestFrameMetric(faceData, emotionName)
%
%   Computes two complementary metrics across all frames:
%     1. Peak blendshape activation — sum of all 52 blendshape values.
%        Higher = more overall facial muscle engagement.
%     2. Max vertex displacement from neutral — Euclidean distance of each
%        vertex from the first frame (assumed neutral/rest), summed across
%        all 1220 vertices. Higher = more geometric deformation.
%
%   The "best frame" is the one that maximises the combined (normalised)
%   score of both metrics.
%
%   Inputs:
%     faceData    — struct from faceData_readLog (fields: .vertices,
%                   .blendshape, .ct, .ft, .pt, .imageResolution)
%     emotionName — string label for titles/logging (e.g., 'anger')
%
%   Output:
%     results — struct with fields:
%       .emotionName           — label
%       .nFrames               — total frames analysed
%       .blendshapeActivation  — [1 x nFrames] total blendshape per frame
%       .vertexDisplacement    — [1 x nFrames] total vertex displacement
%       .combinedScore         — [1 x nFrames] normalised combined metric
%       .bestFrameBS           — frame index of peak blendshape activation
%       .bestFrameVD           — frame index of peak vertex displacement
%       .bestFrameCombined     — frame index of peak combined score
%       .peakBS                — peak blendshape activation value
%       .peakVD                — peak vertex displacement value
%
% See also: faceData_readLog, plotEmotionComparison

nFrames = length(faceData.vertices);
if nFrames == 0
    error('bestFrameMetric:noFrames', 'faceData has no frames.');
end

% ── Metric 1: Total blendshape activation per frame ─────────────────────
% faceData.blendshape is [52 x nFrames] (sorted)
bsActivation = sum(faceData.blendshape, 1);   % [1 x nFrames]

% ── Metric 2: Total vertex displacement from frame 1 ────────────────────
neutralVerts = faceData.vertices{1};           % [1220 x 3]
vertDisp = zeros(1, nFrames);

for f = 1:nFrames
    verts = faceData.vertices{f};              % [1220 x 3]
    diff  = verts - neutralVerts;
    dists = sqrt(sum(diff .^ 2, 2));           % [1220 x 1]
    vertDisp(f) = sum(dists);
end

% ── Combined score (normalise each metric 0–1, then average) ────────────
bsNorm = bsActivation;
vdNorm = vertDisp;

rangeBS = max(bsActivation) - min(bsActivation);
rangeVD = max(vertDisp) - min(vertDisp);

if rangeBS > 0
    bsNorm = (bsActivation - min(bsActivation)) / rangeBS;
end
if rangeVD > 0
    vdNorm = (vertDisp - min(vertDisp)) / rangeVD;
end

combinedScore = 0.5 * bsNorm + 0.5 * vdNorm;

% ── Best frame indices ──────────────────────────────────────────────────
[peakBS, bestBS] = max(bsActivation);
[peakVD, bestVD] = max(vertDisp);
[~, bestCombined] = max(combinedScore);

% ── Pack results ────────────────────────────────────────────────────────
results.emotionName          = emotionName;
results.nFrames              = nFrames;
results.blendshapeActivation = bsActivation;
results.vertexDisplacement   = vertDisp;
results.combinedScore        = combinedScore;
results.bestFrameBS          = bestBS;
results.bestFrameVD          = bestVD;
results.bestFrameCombined    = bestCombined;
results.peakBS               = peakBS;
results.peakVD               = peakVD;

fprintf('  [%s] %d frames  |  best(BS)=#%d (%.1f)  best(VD)=#%d (%.1f)  best(combined)=#%d\n', ...
    emotionName, nFrames, bestBS, peakBS, bestVD, peakVD, bestCombined);

end
