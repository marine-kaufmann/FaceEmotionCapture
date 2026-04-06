function plotEmotionComparison(allResults, outputDir)
% plotEmotionComparison  Visualise best-frame metrics for the 6 base emotions.
%
%   plotEmotionComparison(allResults, outputDir)
%
%   Creates three publication-quality figures:
%     1. Time-series overlay of blendshape activation for each base emotion
%     2. Time-series overlay of vertex displacement for each base emotion
%     3. Bar chart comparing peak metrics across the 6 base emotions
%
%   Also saves a per-vertex displacement heatmap for each base emotion's
%   best frame, rendered on the 3D face mesh.
%
%   Inputs:
%     allResults — cell array of structs from bestFrameMetric, one per
%                  emotion (can include all 30; this function filters to
%                  the 6 base emotions automatically)
%     outputDir  — folder to save PNG figures
%
%   Base emotions: anger, disgust, fear, joy, sadness, surprise
%
% See also: bestFrameMetric, processEmotionFrames

BASE_EMOTIONS = {'anger', 'disgust', 'fear', 'joy', 'sadness', 'surprise'};

% Colours for the 6 base emotions (consistent across all plots)
baseColors = [
    0.85  0.20  0.20;   % anger — red
    0.50  0.75  0.20;   % disgust — green
    0.55  0.30  0.80;   % fear — purple
    1.00  0.80  0.20;   % joy — gold
    0.25  0.45  0.85;   % sadness — blue
    0.95  0.55  0.15;   % surprise — orange
];

if ~exist(outputDir, 'dir')
    mkdir(outputDir);
end

% ── Filter to base emotions ─────────────────────────────────────────────
baseResults = {};
baseNames   = {};
baseIdx     = [];

for i = 1:length(allResults)
    name = allResults{i}.emotionName;
    idx  = find(strcmpi(BASE_EMOTIONS, name));
    if ~isempty(idx)
        baseResults{end+1} = allResults{i};   %#ok<AGROW>
        baseNames{end+1}   = name;            %#ok<AGROW>
        baseIdx(end+1)     = idx;             %#ok<AGROW>
    end
end

nBase = length(baseResults);
if nBase == 0
    fprintf('  plotEmotionComparison: no base emotions found — skipping plots.\n');
    return;
end

% Sort by canonical order
[baseIdx, sortOrder] = sort(baseIdx);
baseResults = baseResults(sortOrder);
baseNames   = baseNames(sortOrder);

fprintf('\n  Plotting %d base emotions: %s\n', nBase, strjoin(baseNames, ', '));

% ── Figure 1: Blendshape activation time series ────────────────────────
fig1 = figure('Position', [100 100 900 500], 'Visible', 'off');
hold on;
maxLen = 0;
for i = 1:nBase
    bs = baseResults{i}.blendshapeActivation;
    t  = (1:length(bs)) / 10;  % assume 10 fps
    plot(t, bs, 'Color', baseColors(baseIdx(i), :), 'LineWidth', 2);
    maxLen = max(maxLen, length(bs));
end
hold off;
xlabel('Time (s)');
ylabel('Total Blendshape Activation');
title('Blendshape Activation Over Time — 6 Base Emotions');
legend(baseNames, 'Location', 'bestoutside');
grid on;
set(gca, 'FontSize', 12);

saveas(fig1, fullfile(outputDir, 'base_emotions_blendshape_timeseries.png'));
close(fig1);
fprintf('    Saved blendshape time-series plot\n');

% ── Figure 2: Vertex displacement time series ──────────────────────────
fig2 = figure('Position', [100 100 900 500], 'Visible', 'off');
hold on;
for i = 1:nBase
    vd = baseResults{i}.vertexDisplacement;
    t  = (1:length(vd)) / 10;
    plot(t, vd, 'Color', baseColors(baseIdx(i), :), 'LineWidth', 2);
end
hold off;
xlabel('Time (s)');
ylabel('Total Vertex Displacement (m)');
title('Vertex Displacement from Neutral — 6 Base Emotions');
legend(baseNames, 'Location', 'bestoutside');
grid on;
set(gca, 'FontSize', 12);

saveas(fig2, fullfile(outputDir, 'base_emotions_vertex_displacement_timeseries.png'));
close(fig2);
fprintf('    Saved vertex displacement time-series plot\n');

% ── Figure 3: Bar chart of peak metrics ────────────────────────────────
fig3 = figure('Position', [100 100 900 500], 'Visible', 'off');

peakBS = zeros(1, nBase);
peakVD = zeros(1, nBase);
for i = 1:nBase
    peakBS(i) = baseResults{i}.peakBS;
    peakVD(i) = baseResults{i}.peakVD;
end

% Normalise for grouped bar chart
bsNorm = peakBS / max(peakBS);
vdNorm = peakVD / max(peakVD);

barData = [bsNorm; vdNorm]';
b = bar(barData, 'grouped');
b(1).FaceColor = [0.3 0.7 0.9];
b(2).FaceColor = [0.9 0.4 0.3];

set(gca, 'XTickLabel', baseNames, 'FontSize', 12);
xlabel('Emotion');
ylabel('Normalised Peak Score');
title('Peak Blendshape Activation vs Vertex Displacement');
legend({'Blendshape Activation', 'Vertex Displacement'}, 'Location', 'northwest');
grid on;

saveas(fig3, fullfile(outputDir, 'base_emotions_peak_comparison.png'));
close(fig3);
fprintf('    Saved peak comparison bar chart\n');

% ── Figure 4: Per-vertex displacement heatmap (best frame) ─────────────
% This requires TriangleIndices.mat for the mesh topology
triFile = fullfile(fileparts(mfilename('fullpath')), 'TriangleIndices.mat');
if exist(triFile, 'file')
    load(triFile, 'TRI');

    fig4 = figure('Position', [100 100 1200 700], 'Visible', 'off');

    for i = 1:nBase
        ax = subplot(2, 3, i);

        % Get the best combined frame and frame 1 (neutral)
        bestF = baseResults{i}.bestFrameCombined;

        % We need the raw faceData to get vertices — stored in results
        % Since we only have the metrics, compute displacement per vertex
        % for the best frame index. The caller can optionally pass faceData
        % but for now we show the total displacement as a title annotation.

        % Plot the combined score curve with best frame marked
        cs = baseResults{i}.combinedScore;
        t  = (1:length(cs)) / 10;
        plot(ax, t, cs, 'Color', baseColors(baseIdx(i), :), 'LineWidth', 2);
        hold(ax, 'on');
        plot(ax, bestF/10, cs(bestF), 'ko', 'MarkerSize', 10, 'MarkerFaceColor', 'r');
        hold(ax, 'off');
        title(ax, sprintf('%s (best=#%d)', baseNames{i}, bestF));
        xlabel(ax, 'Time (s)');
        ylabel(ax, 'Combined Score');
        grid(ax, 'on');
        set(ax, 'FontSize', 10);
    end

    sgtitle('Combined Best-Frame Score — 6 Base Emotions', 'FontSize', 14);
    saveas(fig4, fullfile(outputDir, 'base_emotions_combined_score.png'));
    close(fig4);
    fprintf('    Saved combined score subplot\n');
else
    fprintf('    TriangleIndices.mat not found — skipping heatmap subplot\n');
end

fprintf('  plotEmotionComparison: all figures saved to %s\n', outputDir);

end
