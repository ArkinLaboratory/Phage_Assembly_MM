function registration = register_movie(movie, config, position)
%REGISTER_MOVIE Module B: measure the stage drift of every frame against a reference frame.
%   registration = register_movie(movie, config)
%   registration = register_movie(movie, config, position)
%
%   The movie itself is NOT resampled or saved again. Only the drift is stored; use
%   to_registered_coordinates / to_raw_coordinates to move coordinates between the raw image and the
%   common (registered) frame, and read_registered to get a drift-corrected crop.
%
%   Method and settings come from config.registration (see config/default.json and
%   docs/pipeline.md and reports/validation_registration/report.md for why "profile" is the default).
%
%   registration fields
%     drift         table: frame, dx, dy (px) — a reference feature at (x, y) is at
%                   (x + dx, y + dy) in that frame's raw image
%     checkDx/Dy    the same drift measured independently with normxcorr
%     disagreement  per-frame distance between the two measurements (px)
%     flaggedFrames frames where they disagree by more than 1 px (check by eye)
%     band          [mouthRow closedEndRow] of the trenches in the reference frame
%     referenceFrame, method, position, pixelSizeUm

arguments
    movie struct
    config struct
    position (1,1) double = 1
end
settings = config.registration;
um = movie.positions(position).pixelSizeUm(1);
maxShift = round(settings.max_shift_um / um);
window = round(settings.end_window_um / um);
structure = config.channels.structure;
nFrames = movie.positions(position).nFrames;

referenceFull = read_plane(movie, settings.reference_frame, structure, Position=position);
band = find_trench_band(referenceFull, config.trenches.band_threshold);
margin = maxShift + window + 5;
rows = max(1, band(1) - margin):min(size(referenceFull, 1), band(2) + margin);
localBand = band - rows(1) + 1;
reference = double(referenceFull(rows, :));

dx = zeros(nFrames, 1); dy = dx; checkDx = dx; checkDy = dx;
for t = 1:nFrames
    frame = double(read_plane(movie, t, structure, Rows=rows, Position=position));
    d = estimate_drift(reference, frame, localBand, settings.method, maxShift, window);
    c = estimate_drift(reference, frame, localBand, "normxcorr", maxShift, window);
    dx(t) = d(1); dy(t) = d(2); checkDx(t) = c(1); checkDy(t) = c(2);
end

registration = struct();
registration.drift = table((1:nFrames)', dx, dy, 'VariableNames', ["frame", "dx", "dy"]);
registration.checkDx = checkDx;
registration.checkDy = checkDy;
registration.disagreement = hypot(dx - checkDx, dy - checkDy);
registration.flaggedFrames = find(registration.disagreement > 1)';
registration.band = band;
registration.referenceFrame = settings.reference_frame;
registration.method = string(settings.method);
registration.position = position;
registration.pixelSizeUm = um;
end
