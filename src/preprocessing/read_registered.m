function crop = read_registered(movie, registration, frame, channel, rows, columns)
%READ_REGISTERED Drift-corrected crop: the same device region in every frame.
%   crop = read_registered(movie, registration, frame, "TaYFP", rows, columns)
%
%   rows, columns are in REGISTERED coordinates (the reference frame's pixels). The crop is
%   read from the raw file at the drift-shifted location and moved by the sub-pixel remainder
%   with linear interpolation. Pixels outside the raw image are NaN, never invented.
%   Output is double; raw values are only interpolated, never rescaled.

d = registration.drift(registration.drift.frame == frame, :);
whole = [floor(d.dx), floor(d.dy)];                 % integer part: read from a shifted window
fraction = [d.dx, d.dy] - whole;                   % sub-pixel remainder: interpolate
rawRows = (rows(1) + whole(2)):(rows(end) + whole(2) + 1);
rawCols = (columns(1) + whole(1)):(columns(end) + whole(1) + 1);

position = movie.positions(registration.position);
validRows = rawRows(rawRows >= 1 & rawRows <= position.sizeY);
validCols = rawCols(rawCols >= 1 & rawCols <= position.sizeX);
window = nan(numel(rawRows), numel(rawCols));
if ~isempty(validRows) && ~isempty(validCols)
    raw = read_plane(movie, frame, channel, Rows=validRows, Columns=validCols, Position=registration.position);
    window(ismember(rawRows, validRows), ismember(rawCols, validCols)) = double(raw);
end

% sample the window at (row + fraction): registered pixel (r, c) = raw (r + dy, c + dx)
[c, r] = meshgrid(1:numel(columns), 1:numel(rows));
crop = interp2(window, c + fraction(1), r + fraction(2), "linear");
end
