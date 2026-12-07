function table_ = check_spot_free_frames(config)
%CHECK_SPOT_FREE_FRAMES Where do the tuned detectors fire in the frames assumed to be spot-free?
%   table_ = check_spot_free_frames(config)     (run at the end of the "benchmark" stage)
%
%   Uses cache/tuned_parameters.json. For each detection in the assumed spot-free frames,
%   records its score, its distance to the cell boundary and to the nearest cell end. Saves
%   overlays of the images with the most detections so a person can judge: noise, cell ends,
%   or real faint puncta. Output: reports/03_benchmark/spot_free_detections.{csv,png}.

arguments
    config struct
end
context = analysis_context(config);
characterization = load(fullfile(context.cacheFolder, "characterization.mat"));
tuned = jsondecode(fileread(fullfile(context.cacheFolder, "tuned_parameters.json")));
docFolder = fullfile(context.reportFolder, "03_benchmark");
um = context.um;
rows = {};
for method = ["matched", "log"]
    p = tuned.(method);
    settings = detection_settings(context, characterization, method, p.sigma_um, p.min_separation_um, p.threshold);
    for s = context.stacks
        for k = context.config.puncta.synthetic.spot_free_frames(:)'
            image = double(s.image(:, :, k));
            valid = s.lumenMask & ~isnan(image);
            spots = detect_puncta(image, s.lumenMask, settings);
            filled = image; filled(~valid) = median(image(valid));
            smooth = imgaussfilt(filled, 3);
            values = smooth(s.lumenMask);
            cellMask = s.lumenMask & smooth > min(values) + graythresh(rescale(values)) * range(values);
            inside = bwdist(~cellMask); outside = bwdist(cellMask);
            for j = 1:height(spots)
                r = spots.row(j); c = spots.col(j);
                signedDistance = inside(r, c) - outside(r, c);          % >0 inside the cell
                % distance along the trench to the nearest cell end (top/bottom of a cell region)
                column = cellMask(:, round(median(find(any(cellMask, 1)))));
                ends = find(diff([0; column; 0]) ~= 0);
                endDistance = min(abs(ends - r));
                rows(end+1, :) = {method, s.trench_id, k, r, c, spots.score(j), signedDistance * um, endDistance * um}; %#ok<AGROW>
            end
        end
    end
end
table_ = cell2table(rows, 'VariableNames', ["method", "trench", "frame", "row", "col", "score", ...
                                           "distance_inside_cell_um", "distance_to_cell_end_um"]);
table_.method = string(table_.method);
writetable(table_, fullfile(docFolder, "spot_free_detections.csv"));

for method = ["matched", "log"]
    t = table_(table_.method == method, :);
    fprintf("%s: %d detections in %d frames; inside cell %.0f%%, within 0.5 um of a cell end %.0f%%, outside cell %.0f%%; score median %.2f, max %.2f\n", ...
        method, height(t), numel(context.stacks) * numel(context.config.puncta.synthetic.spot_free_frames), ...
        100 * mean(t.distance_inside_cell_um > 0), 100 * mean(t.distance_to_cell_end_um < 0.5), ...
        100 * mean(t.distance_inside_cell_um <= 0), median(t.score), max(t.score));
    perTrench = groupsummary(t, "trench");
    fprintf("  per trench: %s\n", strjoin(compose("T%d=%d", perTrench.trench, perTrench.GroupCount), ", "));
end

% overlays: the 6 trench-frames with most matched-filter detections
t = table_(table_.method == "matched", :);
g = groupsummary(t, ["trench", "frame"]);
g = sortrows(g, "GroupCount", "descend");
f = figure("Visible", "off", "Position", [0 0 1400 1000]); theme(f, "light");
tiledlayout(f, 1, 6, "TileSpacing", "tight");
for i = 1:min(6, height(g))
    s = context.stacks([context.stacks.trench_id] == g.trench(i));
    image = double(s.image(:, :, g.frame(i)));
    nexttile; imshow(image, prctile(image(:), [1 99.8])); hold on
    d = t(t.trench == g.trench(i) & t.frame == g.frame(i), :);
    weak = d.score < 4;
    plot(d.col(weak), d.row(weak), "o", "MarkerSize", 9, "Color", [0.2 0.6 1], "LineWidth", 1.2);
    plot(d.col(~weak), d.row(~weak), "o", "MarkerSize", 9, "Color", [1 0.3 0.2], "LineWidth", 1.5);
    title(sprintf("T%d f%d (%d)", g.trench(i), g.frame(i), g.GroupCount(i)));
end
sgtitle("Detections in assumed spot-free frames: blue = score < 4, red = score >= 4");
exportgraphics(f, fullfile(docFolder, "spot_free_detections.png"), "Resolution", 110);
close(f);
end
