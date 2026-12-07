function file = generate_annotated_video(config, trenchIds)
%GENERATE_ANNOTATED_VIDEO Enlarged video of a few trenches: raw reporter next to the detections.
%   file = generate_annotated_video(config)              trenches from config.video.focus_trenches
%   file = generate_annotated_video(config, [3 9 53])    chosen trench IDs (tables/trenches.csv)
%   (used by the "videos" stage; needs the "detect" stage)
%
%   For each trench two panels: raw reporter (left) and the same with detections (right).
%     green circle  = in-cell spot, also seen in an adjacent frame
%     orange circle = in-cell spot, this frame only (less certain)
%     grey circle   = spot outside the cell region (e.g. debris after lysis; not counted)
%   The header shows the in-cell spot count, the provisional onset once reached and
%   "CELL SIGNAL LOST" when the cell signal drops by more than half.
%   Same contrast in every frame, so brightness changes are real. All annotations are made by
%   the algorithm (not human-verified).
%   Output: videos/focus_trenches.mp4 (frame rate config.video.focus_frame_rate,
%   enlargement config.video.focus_scale)

arguments
    config struct
    trenchIds double = []
end
context = analysis_context(config);
saved = load(fullfile(context.cacheFolder, "run.mat"), "spots", "frames", "onset", "run");
p = saved.spots(saved.spots.method == saved.run.primary, :);
scale = config.video.focus_scale;
if isempty(trenchIds), trenchIds = config.video.focus_trenches(:)'; end
if isempty(trenchIds)                     % default: the trenches with the most in-cell puncta
    totals = groupsummary(saved.frames, "trench_id", "sum", "n_spots");
    totals = sortrows(totals, "sum_n_spots", "descend");
    trenchIds = totals.trench_id(1:min(4, height(totals)))';
end
missing = setdiff(trenchIds, [context.stacks.trench_id]);
if ~isempty(missing)
    error("generate_annotated_video:trench", "Trench(es) %s are not reporter-positive trenches of this movie.", mat2str(missing));
end
stacks = context.stacks(ismember([context.stacks.trench_id], trenchIds));
[~, order] = ismember(trenchIds, [stacks.trench_id]); stacks = stacks(order);
rows = min(arrayfun(@(s) size(s.image, 1), stacks));
nFrames = numel(stacks(1).frames);
file = fullfile(context.videoFolder, "focus_trenches.mp4");
video = VideoWriter(file, "MPEG-4");
video.FrameRate = config.video.focus_frame_rate; open(video);
for k = 1:nFrames
    f = stacks(1).frames(k);
    panels = {};
    for s = stacks
        image = double(s.image(1:rows, :, :));
        range_ = prctile(image(:), [1 99.9]);
        tile = repmat(mat2gray(image(:, :, k), range_), 1, 1, 3); tile(isnan(tile)) = 0;
        tile = imresize(tile, scale, "nearest");
        marked = tile;
        d = p(p.trench_id == s.trench_id & p.frame == f, :);
        for i = 1:height(d)
            if ~d.in_cell(i), color = [150 150 150]; elseif d.persistent(i), color = [0 255 0]; else, color = [255 150 0]; end
            marked = insertShape(marked, "circle", [d.col(i) d.row(i) 6] * scale, "Color", color, "LineWidth", 2);
        end
        fr = saved.frames(saved.frames.trench_id == s.trench_id & saved.frames.frame == f, :);
        o = saved.onset(saved.onset.trench_id == s.trench_id, :);
        header = zeros(70, 2 * size(tile, 2) + 4, 3);
        line1 = sprintf("Trench %d   spots in cell: %d", s.trench_id, fr.n_spots);
        line2 = "";
        if ~isnan(o.onset_frame) && f >= o.onset_frame, line2 = sprintf("onset (provisional): frame %d", o.onset_frame); end
        if fr.flag_cell_signal_lost, line2 = line2 + "  CELL SIGNAL LOST"; end
        header = insertText(header, [4 4], line1, "FontSize", 14, "BoxOpacity", 0, "TextColor", "white");
        header = insertText(header, [4 36], line2, "FontSize", 13, "BoxOpacity", 0, "TextColor", "yellow");
        body = [tile, ones(size(tile, 1), 4, 3), marked];
        panels{end+1} = padarray([header; body], [0 12], 0.15, "post");        %#ok<AGROW>
    end
    frameImage = cat(2, panels{:});
    footer = zeros(40, size(frameImage, 2), 3);
    footer = insertText(footer, [6 6], sprintf("frame %d   t = %.0f min   (left: raw reporter, right: detections — green persistent, orange this frame only, grey outside cell)", ...
                        f, saved.frames.time_min(find(saved.frames.frame == f, 1))), "FontSize", 14, "BoxOpacity", 0, "TextColor", "white");
    frameImage = [frameImage; footer];
    frameImage = frameImage(1:2*floor(end/2), 1:2*floor(end/2), :);
    writeVideo(video, im2uint8(frameImage));
end
close(video);
fprintf("Video: %s\n", file);
end
