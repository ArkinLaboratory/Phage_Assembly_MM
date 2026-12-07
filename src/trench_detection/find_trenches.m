function [trenches, details] = find_trenches(movie, registration, config)
%FIND_TRENCHES Module C: locate every trench and give it a persistent ID.
%   [trenches, details] = find_trenches(movie, registration, config)
%
%   Works in REGISTERED coordinates (the reference frame's pixels), so a trench keeps the same
%   ID and box in every frame. Use to_raw_coordinates to get its raw-image position in a given frame.
%
%   Steps
%     1. Structure template: pixel-wise median of the drift-corrected structure (phase) channel
%        over evenly spaced frames. The median removes moving cells; the device remains.
%     2. Trench centres: in this phase contrast the medium-filled trench (lumen) is a BRIGHT
%        vertical line and the PDMS wall between trenches is dark (checked against the
%        reporter channel: cells lie on the bright lines). Centres = peaks of the template's
%        column profile inside the trench band.
%        Check: the pattern in the top and bottom thirds of the band must line up (vertical
%        trenches); the measured tilt is reported.
%     3. Each trench's box reaches halfway to its neighbours (the dark wall centres); its lumen
%        is the bright line (half width at half maximum). IDs 1..N from left to right.
%     4. Each trench's own mouth and closed end.
%        Mouth = where the PDMS walls begin: steepest drop, going into the trench, of the wall
%        columns on both sides (from the bright main-channel border to the dark wall).
%        The lumen itself is not used for the mouth: it has two edges there (end of the border
%        line, start of the bright lumen ~1.5 µm lower) and picking between them is unstable.
%        Closed end = steepest drop of the lumen's row profile near the bottom of the band.
%     5. Flags (trenches are never dropped): near the image edge in any frame; reporter signal
%        present in any frame (mean reporter in the trench above the band background by
%        config.reporter_signal.min_signal_above_background).
%
%   trenches (table, one row per trench), lengths in px unless named _um:
%     trench_id, x_center, x_left_boundary, x_right_boundary (box: halfway to the neighbours),
%     lumen_half_width (bright line, HWHM), y_mouth, y_closed_end, length_um, pitch_um
%     (centre-to-centre distance to the neighbours), near_edge, has_reporter_signal,
%     max_reporter_signal, source ("auto")
%   details: template image, trench centres, tilt, reporter max projection (for overlays)

arguments
    movie struct
    registration struct
    config struct
end
settings = config.trenches;
position = movie.positions(registration.position);
um = registration.pixelSizeUm;
band = registration.band;
margin = round(3 / um);                                     % 3 µm above/below the band
rows = max(1, band(1) - margin):min(position.sizeY, band(2) + margin);
columns = 1:position.sizeX;
localBand = band - rows(1) + 1;

% 1. structure template ------------------------------------------------------------------
templateFrames = unique(round(linspace(1, position.nFrames, min(position.nFrames, 11))));
stack = zeros(numel(rows), numel(columns), numel(templateFrames), "single");
for k = 1:numel(templateFrames)
    stack(:, :, k) = read_registered(movie, registration, templateFrames(k), ...
                                            config.channels.structure, rows, columns);
end
template = median(stack, 3, "omitnan");
clear stack

% 2. trench centres (bright lumen lines) --------------------------------------------------
inBand = template(localBand(1):localBand(2), :);
profile = detrendedColumnProfile(inBand);
minPitch = round(settings.min_pitch_um / um);
[~, peaks] = findpeaks(profile, "MinPeakDistance", minPitch, ...
                       "MinPeakProminence", settings.lumen_prominence_sd * std(profile, "omitnan"));
center = (peaks + arrayfun(@(k) subpixel(profile, k), peaks))';

third = round(size(inBand, 1) / 3);
topShift = profileShift(detrendedColumnProfile(inBand(1:third, :)), ...
                        detrendedColumnProfile(inBand(end-third+1:end, :)), round(minPitch / 3));
tiltDegrees = atand(topShift / (2 * third));

% 3. boxes and lumens ----------------------------------------------------------------------
n = numel(center);
spacing = diff(center);
medianPitch = median(spacing);
gapLeft  = [medianPitch; spacing];                     % edge trenches: assume the median pitch
gapRight = [spacing; medianPitch];
left  = center - gapLeft / 2;
right = center + gapRight / 2;
pitch = (gapLeft + gapRight) / 2;
lumenHalfWidth = repmat(halfWidthAtHalfMax(profile, peaks), n, 1);

% 4. per-trench ends -----------------------------------------------------------------------
window = round(config.registration.end_window_um / um);
yMouth = zeros(n, 1); yClosed = zeros(n, 1);
for i = 1:n
    wallCols = [round(left(i)) + (-3:3), round(right(i)) + (-3:3)];
    wallCols = wallCols(wallCols >= 1 & wallCols <= numel(columns));
    wallProfile = gradient(mean(template(:, wallCols), 2, "omitnan")');
    yMouth(i) = steepestDrop(wallProfile, localBand(1), window) + rows(1) - 1;

    lumenCols = round(center(i) - lumenHalfWidth(i)):round(center(i) + lumenHalfWidth(i));
    lumenCols = lumenCols(lumenCols >= 1 & lumenCols <= numel(columns));
    lumenProfile = gradient(mean(template(:, lumenCols), 2, "omitnan")');
    yClosed(i) = steepestDrop(lumenProfile, localBand(2), window) + rows(1) - 1;
end

% 5. flags ---------------------------------------------------------------------------------
edgeMargin = settings.edge_margin_um / um;
maxDrift = max(abs(registration.drift.dx));
nearEdge = left - maxDrift < edgeMargin | right + maxDrift > position.sizeX - edgeMargin;
[maxSignal, reporterMax] = reporterSignal(movie, registration, config, rows, localBand, center, lumenHalfWidth);
hasSignal = maxSignal > config.reporter_signal.min_signal_above_background;

trenches = table((1:n)', center, left, right, lumenHalfWidth, yMouth, yClosed, ...
    (yClosed - yMouth) * um, pitch * um, nearEdge, hasSignal, maxSignal, repmat("auto", n, 1), ...
    'VariableNames', ["trench_id", "x_center", "x_left_boundary", "x_right_boundary", "lumen_half_width", ...
                      "y_mouth", "y_closed_end", "length_um", "pitch_um", "near_edge", ...
                      "has_reporter_signal", "max_reporter_signal", "source"]);

details = struct("template", template, "templateRows", rows, "templateFrames", templateFrames, ...
                 "centers", center, "tiltDegrees", tiltDegrees, ...
                 "reporterMax", reporterMax);
end


%% ===================================================================== helpers
function profile = detrendedColumnProfile(image)
profile = mean(image, 1, "omitnan");
profile = profile - movmedian(profile, 301, "omitnan");
profile(isnan(profile)) = 0;
end


function shift = profileShift(a, b, maxShift)
shifts = -maxShift:maxShift;
inner = (maxShift + 1):(numel(a) - maxShift);
score = arrayfun(@(s) corr(a(inner)', b(inner + s)'), shifts);
[~, k] = max(score);
shift = shifts(k) + subpixel(score, k);
end


function halfWidth = halfWidthAtHalfMax(profile, peaks)
% Median half width at half maximum of the bright lumen peaks.
halfWidths = zeros(size(peaks));
for k = 1:numel(peaks)
    p = peaks(k);
    above = profile > profile(p) / 2;
    l = p; while l > 1 && above(l - 1), l = l - 1; end
    r = p; while r < numel(profile) && above(r + 1), r = r + 1; end
    halfWidths(k) = (r - l + 1) / 2;
end
halfWidth = median(halfWidths);
end


function row = steepestDrop(gradientProfile, expectedRow, window)
% Row (sub-pixel) of the most negative gradient (bright -> dark going down) near expectedRow.
search = max(2, expectedRow - window):min(numel(gradientProfile) - 1, expectedRow + window);
[~, k] = min(gradientProfile(search));
row = search(k) + subpixel(-gradientProfile, search(k));
end


function offset = subpixel(values, k)
if k <= 1 || k >= numel(values), offset = 0; return, end
d = values(k-1) - 2 * values(k) + values(k+1);
if d == 0, offset = 0; else, offset = 0.5 * (values(k-1) - values(k+1)) / d; end
end


function [maxSignal, reporterMax] = reporterSignal(movie, registration, config, rows, band, center, halfWidth)
% Per trench: highest (over frames) mean reporter value inside the trench, minus that frame's
% band background (median of the band, mostly empty trenches and walls).
% Also returns the registered maximum projection of the reporter channel for overlays.
n = numel(center);
nFrames = movie.positions(registration.position).nFrames;
maxSignal = -inf(n, 1);
reporterMax = [];
inner = round(0.15 * diff(band));                    % skip glare at the mouth and closed end
bandRows = (band(1) + inner):(band(2) - inner);
for t = 1:nFrames
    image = read_registered(movie, registration, t, config.channels.reporter, rows, ...
                                   1:movie.positions(registration.position).sizeX);
    if isempty(reporterMax), reporterMax = image; else, reporterMax = max(reporterMax, image, "includenan"); end
    background = median(image(band(1):band(2), :), "all", "omitnan");
    for i = 1:n
        cols = round(center(i) - halfWidth(i)):round(center(i) + halfWidth(i));
        cols = cols(cols >= 1 & cols <= size(image, 2));
        signal = mean(image(bandRows, cols), "all", "omitnan") - background;
        maxSignal(i) = max(maxSignal(i), signal);
    end
end
end
