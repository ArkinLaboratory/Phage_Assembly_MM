function fig = review_puncta(reviewer, options)
%REVIEW_PUNCTA Keyboard-driven review of detected puncta (accept / reject / add missed / unsure).
%   In the MATLAB desktop (after the pipeline has run up to the "review_queue" stage):
%       run("<path to Phage_Assembly_MM>/setup_project.m")
%       review_puncta("your_name")
%       review_puncta("your_name", Config="config/my_experiment.json")
%
%   Shows one case at a time (queue from stage_build_review_queue): a window of one trench in
%   frames t-1, t, t+1 (raw reporter, same contrast), the detector response at t, and frame t with
%   the cell outline and the detections (numbered). The current detection is yellow.
%   The reviewer is NOT shown the case category, scores or detector agreement.
%
%   Keys
%     a  accept the current detection (real punctum)      r  reject it (not a punctum)
%     u  unsure about the current detection                 tab / j  next detection, k  previous
%     m  add a missed punctum: press m, then click it in the right-hand image
%     x  remove the last missed punctum added in this case
%     n  or ->  case finished, go to the next case          p  or <-  previous case
%     c  mark the whole case as unsure (e.g. blurry, can't tell)
%     h  help on/off                                         q  save and close
%   Every key press is saved at once to <output_folder>/<movie>/review/labels_<reviewer>.csv,
%   so closing the window loses nothing; reopening continues at the first unfinished case.
%
%   Options: Config (config file or struct; default config/default_config.json),
%            Visible ("on"/"off"; "off" for automated tests).

arguments
    reviewer (1,1) string
    options.Config = "config/default_config.json"
    options.Visible (1,1) string = "on"
end
config = options.Config;
if ~isstruct(config), config = load_config(string(config)); end
context = analysis_context(config);
saved = load(fullfile(context.cacheFolder, "run.mat"), "spots", "run");
primary = saved.run.primary;
settings = saved.run.settings.(primary);
spots = saved.spots(saved.spots.method == primary, :);
folder = context.reviewFolder;
queue = readtable(fullfile(folder, "queue.csv"), "TextType", "string");
labelsFile = fullfile(folder, "labels_" + matlab.lang.makeValidName(reviewer) + ".csv");
labels = loadLabels(labelsFile);

caseIndex = firstUnfinished();
detectionIndex = 1;
addMode = false;
showHelp = true;
current = struct();            % filled by showCase: window, detections, stack, frame index

fig = figure("Name", "Puncta review - " + reviewer, "NumberTitle", "off", "Color", "w", ...
             "Position", [50 50 1500 850], "Visible", options.Visible, ...
             "KeyPressFcn", @(~, event) handleKey(string(event.Key)));
if exist("theme", "file"), theme(fig, "light"); end
layout = tiledlayout(fig, 1, 5, "TileSpacing", "compact", "Padding", "compact");
axesList = gobjects(1, 5);
for t = 1:5, axesList(t) = nexttile(layout); end
statusText = annotation(fig, "textbox", [0 0 1 0.08], "EdgeColor", "none", "FontSize", 11, ...
                        "Interpreter", "none", "VerticalAlignment", "bottom");
fig.UserData = struct("press", @handleKey, "click", @addMissing, "labelsFile", labelsFile, ...
                      "caseIndex", @currentCaseIndex, "queue", queue);
showCase();


%% ------------------------------------------------------------------ display
    function index = currentCaseIndex()
        index = caseIndex;          % nested function: always the live value (for tests)
    end

    function showCase()
        q = queue(caseIndex, :);
        s = context.stacks([context.stacks.trench_id] == q.trench_id);
        k = find(s.frames == q.frame);
        rows = max(1, q.center_row - q.half_height):min(size(s.image, 1), q.center_row + q.half_height);
        windowImages = cell(1, 3);
        for offset = -1:1
            kk = min(max(k + offset, 1), numel(s.frames));
            windowImages{offset + 2} = double(s.image(rows, :, kk));
        end
        image = double(s.image(:, :, k));
        [~, response] = detect_puncta(image, s.lumenMask, settings);
        d = spots(spots.trench_id == q.trench_id & spots.frame == q.frame & ...
                  spots.row >= rows(1) & spots.row <= rows(end), :);
        d = sortrows(d, "row");
        current = struct("stack", s, "k", k, "rows", rows, "detections", d, ...
                         "cellMask", find_cell_region(image, s.lumenMask, context.config.puncta.cell_min_above_wall_counts));
        range_ = prctile(windowImages{2}(:), [1 99.8]);
        titles = ["frame " + (q.frame - 1), "frame " + q.frame, "frame " + (q.frame + 1)];
        for t = 1:3
            imshow(windowImages{t}, range_, "Parent", axesList(t), "InitialMagnification", "fit");
            title(axesList(t), titles(t));
        end
        imshow(response(rows, :), prctile(response(rows, :), [1 99.9], "all"), "Parent", axesList(4));
        title(axesList(4), "detector response");
        overlay = imshow(windowImages{2}, range_, "Parent", axesList(5));
        overlay.ButtonDownFcn = @(~, event) clickedOverlay(event);
        title(axesList(5), "frame " + q.frame + ": detections");
        hold(axesList(5), "on");
        contour(axesList(5), current.cellMask(rows, :), [0.5 0.5], "c", "LineWidth", 0.5, "HitTest", "off");
        drawMarkers();
        updateStatus();
    end

    function drawMarkers()
        ax = axesList(5);
        delete(findobj(ax, "Tag", "marker"));
        d = current.detections; rows = current.rows;
        for i = 1:height(d)
            label = labelOf("detection", i);
            color = [1 0.3 0.3];                                  % unreviewed
            if label == "accept", color = [0.2 0.9 0.2]; elseif label == "reject", color = [0.5 0.5 0.5];
            elseif label == "unsure", color = [0.3 0.6 1]; end
            width = 1; if i == detectionIndex, width = 2.5; color = [1 1 0] * (label == "") + color * (label ~= ""); end
            plot(ax, d.col(i), d.row(i) - rows(1) + 1, "o", "MarkerSize", 14, "Color", color, ...
                 "LineWidth", width, "Tag", "marker", "HitTest", "off");
            text(ax, d.col(i) + 9, d.row(i) - rows(1) + 1, string(i), "Color", color, "FontSize", 9, ...
                 "Tag", "marker", "HitTest", "off");
        end
        missing = caseLabels("missing");
        for i = 1:height(missing)
            plot(ax, missing.col(i), missing.row(i) - rows(1) + 1, "+", "MarkerSize", 14, ...
                 "Color", [1 0 1], "LineWidth", 2, "Tag", "marker", "HitTest", "off");
        end
    end

    function updateStatus()
        q = queue(caseIndex, :);
        d = current.detections;
        done = height(labels(labels.case_id == q.case_id & labels.item == "case" & labels.label == "finished", :)) > 0;
        status = sprintf("Case %d of %d   (trench %d, frame %d)   %s   detections: %d, reviewed %d   missed added: %d   %s", ...
            caseIndex, height(queue), q.trench_id, q.frame, ternary(done, "[finished]", ""), height(d), ...
            nnz(arrayfun(@(i) labelOf("detection", i) ~= "", 1:height(d))), height(caseLabels("missing")), ...
            ternary(addMode, ">>> CLICK the missed punctum in the right-hand image <<<", ""));
        if showHelp
            status = status + newline + "a accept   r reject   u unsure   tab/j next   k previous   m add missed (then click)   x undo missed   n/-> next case   p/<- previous case   c whole case unsure   h help   q quit";
        end
        statusText.String = status;
        drawnow limitrate
    end


%% ------------------------------------------------------------------ actions
    function handleKey(key)
        d = current.detections;
        switch key
            case "a", labelDetection("accept");
            case "r", labelDetection("reject");
            case "u", labelDetection("unsure");
            case {"tab", "j"}, detectionIndex = min(detectionIndex + 1, max(height(d), 1));
            case "k", detectionIndex = max(detectionIndex - 1, 1);
            case "m", addMode = true;
            case "x", removeLastMissing();
            case "c", record("case", NaN, NaN, NaN, "unsure");
            case {"n", "rightarrow"}
                record("case", NaN, NaN, NaN, "finished");
                if caseIndex < height(queue), caseIndex = caseIndex + 1; detectionIndex = 1; showCase(); return, end
            case {"p", "leftarrow"}
                if caseIndex > 1, caseIndex = caseIndex - 1; detectionIndex = 1; showCase(); return, end
            case "h", showHelp = ~showHelp;
            case "q", close(fig); return
        end
        drawMarkers(); updateStatus();
    end

    function labelDetection(label)
        d = current.detections;
        if isempty(d), return, end
        record("detection", detectionIndex, d.row(detectionIndex), d.col(detectionIndex), label);
        detectionIndex = min(detectionIndex + 1, height(d));
    end

    function clickedOverlay(event)
        if ~addMode, return, end
        point = event.IntersectionPoint;
        addMissing(point(2) + current.rows(1) - 1, point(1));
    end

    function addMissing(row, col)
        % row, col in crop coordinates of the trench stack
        record("missing", NaN, row, col, "missing");
        addMode = false;
        drawMarkers(); updateStatus();
    end

    function removeLastMissing()
        q = queue(caseIndex, :);
        index = find(labels.case_id == q.case_id & labels.item == "missing", 1, "last");
        if isempty(index), return, end
        labels(index, :) = [];
        writetable(labels, labelsFile);
    end


%% ------------------------------------------------------------------ labels
    function record(item, index, row, col, label)
        % One row per decision; a newer decision on the same detection replaces the older one.
        q = queue(caseIndex, :);
        if item == "detection"
            labels(labels.case_id == q.case_id & labels.item == "detection" & labels.detection == index, :) = [];
        elseif item == "case" && label == "finished"
            labels(labels.case_id == q.case_id & labels.item == "case" & labels.label == "finished", :) = [];
        end
        [xReg, yReg] = deal(NaN);
        if ~isnan(row)
            s = current.stack; k = current.k;
            [xReg, yReg] = to_registered_coordinates(context.registration, s.rawCol0(k) + col - 1, ...
                                                s.rawRow0(k) + row - 1, s.frames(k));
        end
        labels = [labels; table(reviewer, string(datetime("now", "Format", "yyyy-MM-dd HH:mm:ss")), ...
            q.case_id, q.split, q.trench_id, q.frame, string(item), index, row, col, xReg, yReg, string(label), ...
            'VariableNames', labels.Properties.VariableNames)];
        writetable(labels, labelsFile);
    end

    function label = labelOf(item, index)
        q = queue(caseIndex, :);
        hit = labels(labels.case_id == q.case_id & labels.item == item & labels.detection == index, :);
        if isempty(hit), label = ""; else, label = hit.label(end); end
    end

    function rows = caseLabels(item)
        q = queue(caseIndex, :);
        rows = labels(labels.case_id == q.case_id & labels.item == item, :);
    end

    function index = firstUnfinished()
        finished = labels.case_id(labels.item == "case" & labels.label == "finished");
        index = find(~ismember(queue.case_id, finished), 1);
        if isempty(index), index = 1; end
    end
end


%% ====================================================================== helpers
function labels = loadLabels(file)
names = ["reviewer", "time", "case_id", "split", "trench_id", "frame", "item", "detection", ...
         "row", "col", "x_registered", "y_registered", "label"];
types = ["string", "string", "double", "string", "double", "double", "string", "double", ...
         "double", "double", "double", "double", "string"];
if isfile(file)
    labels = readtable(file, "TextType", "string", "Delimiter", ",");
    for i = find(types == "string")
        labels.(names(i)) = string(labels.(names(i)));
        labels.(names(i))(ismissing(labels.(names(i)))) = "";
    end
else
    labels = table('Size', [0 numel(names)], 'VariableTypes', types, 'VariableNames', names);
end
end


function out = ternary(condition, a, b)
if condition, out = a; else, out = b; end
end
