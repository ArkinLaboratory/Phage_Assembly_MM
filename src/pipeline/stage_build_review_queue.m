function queue = stage_build_review_queue(config)
%STAGE_BUILD_REVIEW_QUEUE Choose what a person should review, instead of annotating whole movies.
%   queue = stage_build_review_queue(config)     Pipeline stage "review_queue" (needs "detect")
%
%   A review case = one trench, one frame, a window of +/- window_half_height_um along the
%   trench. The reviewer accepts/rejects each detection in the window and adds missed puncta
%   (review_puncta). Cases come from two strictly separate sets:
%
%   split = "tuning" (may be used to adjust parameters), up to cases_per_category from each:
%     high_confidence   primary spots: strong, seen in adjacent frames, >= 3 other detectors agree
%     low_confidence    primary spots scoring within 1 noise SD of the threshold
%     weak              primary spots with SNR < weak_snr
%     crowded           primary spots with another primary spot within 3 spot sigmas
%     primary_only      primary spots that no other detector finds
%     possible_miss     spots found by >= 2 other detectors in a cell but not by the primary
%     no_detections     in-cell windows where no detector finds anything
%   split = "validation": validation_cases windows drawn uniformly at random from all in-cell
%     trench-frames (another seed). Used ONLY to measure accuracy, never for tuning.
%   Cases come from one movie; sampling across recordings would need a queue over several movies.
%
%   Output: review/queue.csv; reports/review_tool.png (screenshot of review_puncta on case 1).
%   Reviewing: review_puncta("<your name>") in the MATLAB desktop.

arguments
    config struct
end
context = analysis_context(config);
R = context.config.puncta.review; um = context.um;
saved = load(fullfile(context.cacheFolder, "run.mat"), "spots", "frames", "run");
spots = saved.spots; frames = saved.frames; primary = saved.run.primary;
settings = saved.run.settings.(primary);
halfHeight = round(R.window_half_height_um / um);
folder = context.reviewFolder;

p = spots(spots.method == primary & spots.in_cell, :);
others = spots(spots.method ~= primary & spots.in_cell, :);
sigmaPx = mean(settings.sigmaPx);

% crowded: nearest other primary spot in the same trench-frame
nearest = inf(height(p), 1);
for i = 1:height(p)
    same = p.trench_id == p.trench_id(i) & p.frame == p.frame(i);
    d = hypot(p.x_registered(same) - p.x_registered(i), p.y_registered(same) - p.y_registered(i));
    d(d == 0) = []; if ~isempty(d), nearest(i) = min(d); end
end

% possible misses: other-detector spots with >= 2 methods agreeing, no primary spot nearby
matchPx = context.config.puncta.synthetic.match_distance_um / um;
missRows = [];
groups = unique(others(:, ["trench_id", "frame"]), "rows");
for g = 1:height(groups)
    o = others(others.trench_id == groups.trench_id(g) & others.frame == groups.frame(g), :);
    q = p(p.trench_id == groups.trench_id(g) & p.frame == groups.frame(g), :);
    for i = 1:height(o)
        close_ = hypot(o.x_registered - o.x_registered(i), o.y_registered - o.y_registered(i)) <= matchPx;
        hasPrimary = ~isempty(q) && any(hypot(q.x_registered - o.x_registered(i), q.y_registered - o.y_registered(i)) <= matchPx);
        if numel(unique(o.method(close_))) >= 2 && ~hasPrimary
            missRows(end+1) = find(others.trench_id == o.trench_id(i) & others.frame == o.frame(i) & ...
                                   others.row == o.row(i) & others.col == o.col(i) & others.method == o.method(i), 1); %#ok<AGROW>
        end
    end
end
misses = others(unique(missRows), :);

categories = {
    "high_confidence", p(p.persistent & p.n_other_methods_agree >= 3 & p.score >= prctile(p.score, 50), :)
    "low_confidence",  p(p.score < settings.threshold + 1, :)
    "weak",            p(p.snr < R.weak_snr, :)
    "crowded",         p(nearest <= 3 * sigmaPx, :)
    "primary_only",    p(p.n_other_methods_agree == 0, :)
    "possible_miss",   misses
};
stream = RandStream("mt19937ar", "Seed", R.seed);
queue = table();
for c = 1:size(categories, 1)
    pool = categories{c, 2};
    pick = randperm(stream, height(pool), min(R.cases_per_category, height(pool)));
    for i = pick
        queue = addCase(queue, "tuning", categories{c, 1}, pool.trench_id(i), pool.frame(i), pool.row(i), halfHeight);
    end
end

% no detections: in-cell trench-frames with no spot from any detector; window centre in the cell
withCell = frames(frames.cell_area_um2 > 0, :);
methodColumns = startsWith(withCell.Properties.VariableNames, "n_") & ~strcmp(withCell.Properties.VariableNames, "n_spots");
empty = withCell(sum(withCell{:, methodColumns}, 2) == 0, :);
for i = randperm(stream, height(empty), min(R.cases_per_category, height(empty)))
    row = randomCellRow(context, empty.trench_id(i), empty.frame(i), stream);
    queue = addCase(queue, "tuning", "no_detections", empty.trench_id(i), empty.frame(i), row, halfHeight);
end

% validation: uniform over in-cell trench-frames, separate seed
validationStream = RandStream("mt19937ar", "Seed", R.seed + 1000);
for i = randperm(validationStream, height(withCell), min(R.validation_cases, height(withCell)))
    row = randomCellRow(context, withCell.trench_id(i), withCell.frame(i), validationStream);
    queue = addCase(queue, "validation", "random", withCell.trench_id(i), withCell.frame(i), row, halfHeight);
end

% drop tuning cases whose window overlaps a validation window (keeps the sets independent)
validation = queue(queue.split == "validation", :);
overlap = false(height(queue), 1);
for i = find(queue.split == "tuning")'
    v = validation(validation.trench_id == queue.trench_id(i) & validation.frame == queue.frame(i), :);
    overlap(i) = any(abs(v.center_row - queue.center_row(i)) < 2 * halfHeight);
end
queue(overlap, :) = [];
queue = queue(randperm(stream, height(queue)), :);           % mixed order: reviewer can't infer category
queue.case_id = (1:height(queue))';
queue = movevars(queue, "case_id", "Before", 1);
writetable(queue, fullfile(folder, "queue.csv"));
summary = groupsummary(queue, ["split", "category"]);
disp(summary(:, ["split", "category", "GroupCount"]));
fprintf("%d cases (%d dropped for overlapping a validation window) -> %s\n", height(queue), nnz(overlap), fullfile(folder, "queue.csv"));

% screenshot of the review tool on the first case, for the docs (no labels are written)
fig = review_puncta("screenshot", Config=config, Visible="off");
exportgraphics(fig, fullfile(context.reportFolder, "review_tool.png"), "Resolution", 90);
close(fig);
end


function queue = addCase(queue, split, category, trenchId, frame, centerRow, halfHeight)
queue = [queue; table(string(split), string(category), trenchId, frame, centerRow, halfHeight, ...
         'VariableNames', ["split", "category", "trench_id", "frame", "center_row", "half_height"])];
end


function row = randomCellRow(context, trenchId, frame, stream)
% A random row inside the YFP-bright cell region of this trench-frame (crop coordinates).
s = context.stacks([context.stacks.trench_id] == trenchId);
image = double(s.image(:, :, s.frames == frame));
cellMask = find_cell_region(image, s.lumenMask, context.config.puncta.cell_min_above_wall_counts);
rows = find(any(cellMask, 2));
if isempty(rows), rows = find(any(s.lumenMask, 2)); end
row = rows(randi(stream, numel(rows)));
end
