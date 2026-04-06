function frames = animateFace_batch(faceData, videoPath, emotionTitle, fps)
% ANIMATEFACE_BATCH  Batch-mode face animation with video export.
%
%   frames = animateFace_batch(faceData, videoPath, emotionTitle, fps)
%
%   Renders the 3D face mesh for every frame in faceData.vertices using the
%   same camera, lighting, and material settings as animateFace_with_pause,
%   but runs headless (no pause button) and writes directly to an MP4 file.
%
%   Inputs:
%     faceData     - struct from faceData_readLog  (.vertices, .ID, ...)
%     videoPath    - output MP4 path  (e.g., 'output/joy_mesh.mp4')
%     emotionTitle - string shown in the figure title (e.g., 'Joy')
%     fps          - frame rate for the output video (default 10)
%
%   Output:
%     frames - cell array of RGB images (one per frame), useful for
%              building the montage video later.
%
%   Example:
%     fd = faceData_readLog('joy/faceData.txt');
%     animateFace_batch(fd, 'output/joy_mesh.mp4', 'Joy', 10);

if nargin < 4, fps = 10; end

load('TriangleIndices.mat');   % provides TriangleIndices

nFrames = length(faceData.vertices);
frames = cell(1, nFrames);

% Camera settings (same as animateFace_with_pause)
cameraViewAngle = 10;
cameraTarget    = [32 10.785 14.3812];
cameraPos       = [0 0 0];

% Target frame size (even dimensions for MPEG-4)
targetW = 640;
targetH = 480;

% Create figure — set Units to pixels for reliable sizing
fig = figure('Visible', 'on', 'Color', 'w', 'MenuBar', 'none', ...
    'Units', 'pixels', 'Position', [100 100 targetW targetH]);
ax = axes(fig);

% Render first frame to lock the video dimensions
cla(ax);
vertices = faceData.vertices{1};
trimesh(TriangleIndices', vertices(:,1), vertices(:,2), vertices(:,3), ...
    'FaceColor', [0.65, 0.65, 0.65], 'EdgeColor', 'none', 'Parent', ax);
set(ax, 'CameraViewAngle', cameraViewAngle, 'CameraTarget', cameraTarget, ...
    'CameraPosition', cameraPos);
axis(ax, 'equal'); view(ax, 0, 90);
h1 = camlight(ax, 45, 25); lighting(ax, 'gouraud'); set(h1, 'color', [.7 .7 .7]);
h3 = camlight(ax, 'headlight'); lighting(ax, 'gouraud'); set(h3, 'color', [.2 .2 .2]);
h2 = camlight(ax, -45, 25); lighting(ax, 'gouraud'); set(h2, 'color', [.7 .7 .7]);
material([.3 .8 .1 10 1]); axis(ax, 'off');
title(ax, sprintf('%s  (frame %d/%d)', emotionTitle, 1, nFrames), ...
    'FontSize', 14, 'FontWeight', 'bold');
drawnow;
fr0 = getframe(fig);
[frameH, frameW, ~] = size(fr0.cdata);
% Make even
frameH = 2*floor(frameH/2);
frameW = 2*floor(frameW/2);

% Now open video writer with known dimensions
v = VideoWriter(videoPath, 'MPEG-4');
v.FrameRate = fps;
v.Quality   = 95;
open(v);

% Write first frame
img = imresize(fr0.cdata, [frameH, frameW]);
writeVideo(v, img);
frames{1} = img;

for ns = 2:nFrames
    cla(ax);   % clear previous mesh to avoid stacking artifacts

    vertices = faceData.vertices{ns};

    trimesh(TriangleIndices', ...
        vertices(:,1), vertices(:,2), vertices(:,3), ...
        'FaceColor', [0.65, 0.65, 0.65], 'EdgeColor', 'none', ...
        'Parent', ax);

    % Camera
    set(ax, 'CameraViewAngle', cameraViewAngle, ...
            'CameraTarget',    cameraTarget, ...
            'CameraPosition',  cameraPos);
    axis(ax, 'equal')
    view(ax, 0, 90)

    % Lighting (same as animateFace_with_pause)
    h1 = camlight(ax, 45, 25);   lighting(ax, 'gouraud'); set(h1, 'color', [.7 .7 .7]);
    h3 = camlight(ax, 'headlight'); lighting(ax, 'gouraud'); set(h3, 'color', [.2 .2 .2]);
    h2 = camlight(ax, -45, 25);  lighting(ax, 'gouraud'); set(h2, 'color', [.7 .7 .7]);
    material([.3 .8 .1 10 1]);
    axis(ax, 'off')

    title(ax, sprintf('%s  (frame %d/%d)', emotionTitle, ns, nFrames), ...
        'FontSize', 14, 'FontWeight', 'bold');
    drawnow

    % Capture and resize to exact locked dimensions
    fr = getframe(fig);
    img = imresize(fr.cdata, [frameH, frameW]);

    writeVideo(v, img);
    frames{ns} = img;
end

close(v);
close(fig);

fprintf('  Saved %d frames → %s\n', nFrames, videoPath);
end
