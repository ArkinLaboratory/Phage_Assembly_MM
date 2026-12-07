function file = generate_overview_video(context, primarySpots)
%GENERATE_OVERVIEW_VIDEO All reporter trenches side by side, every frame, detections circled.
%   file = generate_overview_video(context, primarySpots)     (used by the "videos" stage)
%
%   context       from analysis_context; primarySpots: rows of tables/spots.csv for the primary
%                 detector. Same display range in every frame, so brightness changes are real.
%   Circles: green = spot also seen in an adjacent frame, orange = this frame only.
%   Output: videos/overview_all_reporter_trenches.mp4 (frame rate: config.video.overview_frame_rate)
stacks = context.stacks;
nFrames = numel(stacks(1).frames);
rows = min(arrayfun(@(s) size(s.image, 1), stacks));
allValues = cell2mat(arrayfun(@(s) reshape(s.image(1:rows, :, 1:4:end), [], 1), stacks, "UniformOutput", false)');
range_ = double(prctile(allValues, [1 99.9]));
file = fullfile(context.videoFolder, "overview_all_reporter_trenches.mp4");
video = VideoWriter(file, "MPEG-4");
video.FrameRate = context.config.video.overview_frame_rate; open(video);
for k = 1:nFrames
    tiles = {};
    for s = stacks
        tile = repmat(mat2gray(double(s.image(1:rows, :, k)), range_), 1, 1, 3);
        tile(isnan(tile)) = 0;
        d = primarySpots(primarySpots.trench_id == s.trench_id & primarySpots.frame == s.frames(k), :);
        if ~isempty(d)
            colors = repmat([0 255 0], height(d), 1);
            colors(~d.persistent, :) = repmat([255 150 0], nnz(~d.persistent), 1);
            tile = insertShape(tile, "circle", [d.col d.row repmat(7, height(d), 1)], "Color", colors, "LineWidth", 1);
        end
        tile = insertText(tile, [2 2], sprintf("T%d", s.trench_id), "FontSize", 10, "BoxOpacity", 0, "TextColor", "yellow");
        tiles{end+1} = padarray(tile, [0 2], 1, "post");          %#ok<AGROW>
    end
    frameImage = cat(2, tiles{:});
    frameImage = insertText(frameImage, [5 size(frameImage, 1) - 22], sprintf("frame %d", stacks(1).frames(k)), ...
                            "FontSize", 12, "BoxColor", "black", "TextColor", "white");
    frameImage = frameImage(1:2*floor(end/2), 1:2*floor(end/2), :);
    writeVideo(video, im2uint8(frameImage));
end
close(video);
end
