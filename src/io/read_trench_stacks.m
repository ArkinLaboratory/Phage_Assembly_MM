function stacks = read_trench_stacks(movie, registration, trenches, channel, options)
%READ_TRENCH_STACKS Raw pixel crops of each trench over time, following the drift.
%   stacks = read_trench_stacks(movie, registration, trenches, "TaYFP")
%   stacks = read_trench_stacks(..., Frames=1:10, MarginPx=4, MaskHalfWidthPx=14)
%
%   Pixels are NOT interpolated: each frame's crop is the raw window shifted by the drift
%   rounded to whole pixels, so intensities and noise are exactly as recorded (needed for spot
%   detection and photometry). The sub-pixel remainder of the drift is returned per frame, so
%   crop coordinates convert exactly (see Coordinates below).
%
%   trenches   rows of the Module C trench table (registered coordinates)
%   stacks(i)  struct per trench:
%     trench_id
%     image       rows x cols x frames, double, raw counts
%     frames      movie frame numbers (1-based)
%     rows, cols  registered pixel rows/columns of the crop (same for every frame)
%     rawRow0, rawCol0   per frame: raw row/column of crop pixel (1,1)
%     residualDx, residualDy  per frame: drift minus its rounded value (px)
%     lumenMask   rows x cols logical: columns within MaskHalfWidthPx of the trench centre
%                 (default: whole box), rows from mouth to closed end
%
%   Coordinates: a pixel at crop (r, c) in frame k is at
%     raw         (rawRow0(k) + r - 1, rawCol0(k) + c - 1)
%     registered  raw - drift(frame)   (see to_registered_coordinates)

arguments
    movie struct
    registration struct
    trenches table
    channel (1,1) string
    options.Frames double = []
    options.MarginPx (1,1) double = 4
    options.MaskHalfWidthPx (1,1) double = inf
end
position = movie.positions(registration.position);
frames = options.Frames;
if isempty(frames), frames = 1:position.nFrames; end
n = height(trenches);

% Registered crop window per trench: the trench box, from just above the mouth to just below
% the closed end.
for i = n:-1:1
    t = trenches(i, :);
    rows = floor(t.y_mouth) - options.MarginPx : ceil(t.y_closed_end) + options.MarginPx;
    cols = ceil(t.x_left_boundary) : floor(t.x_right_boundary);
    [rr, cc] = ndgrid(rows, cols);
    lumen = abs(cc - t.x_center) <= options.MaskHalfWidthPx ...
            & rr >= t.y_mouth & rr <= t.y_closed_end;
    stacks(i) = struct("trench_id", t.trench_id, "image", zeros(numel(rows), numel(cols), numel(frames)), ...
        "frames", frames, "rows", rows, "cols", cols, ...
        "rawRow0", zeros(1, numel(frames)), "rawCol0", zeros(1, numel(frames)), ...
        "residualDx", zeros(1, numel(frames)), "residualDy", zeros(1, numel(frames)), ...
        "lumenMask", lumen);
end

% Read one horizontal strip per frame covering every requested trench, then cut it up.
allRows = [stacks.rows];
for k = 1:numel(frames)
    f = frames(k);
    dx = registration.drift.dx(registration.drift.frame == f);
    dy = registration.drift.dy(registration.drift.frame == f);
    shiftX = round(dx); shiftY = round(dy);
    stripRows = (min(allRows):max(allRows)) + shiftY;
    stripRows = stripRows(stripRows >= 1 & stripRows <= position.sizeY);
    strip = double(read_plane(movie, f, channel, Position=registration.position, ...
                                     Rows=stripRows));
    for i = 1:n
        rawRows = stacks(i).rows + shiftY - stripRows(1) + 1;
        rawCols = stacks(i).cols + shiftX;
        crop = nan(numel(rawRows), numel(rawCols));
        okR = rawRows >= 1 & rawRows <= size(strip, 1);
        okC = rawCols >= 1 & rawCols <= size(strip, 2);
        crop(okR, okC) = strip(rawRows(okR), rawCols(okC));
        stacks(i).image(:, :, k) = crop;
        stacks(i).rawRow0(k) = stacks(i).rows(1) + shiftY;
        stacks(i).rawCol0(k) = stacks(i).cols(1) + shiftX;
        stacks(i).residualDx(k) = dx - shiftX;
        stacks(i).residualDy(k) = dy - shiftY;
    end
end
end
