function image = inject_synthetic_puncta(background, truth, noiseModel, stream)
%INJECT_SYNTHETIC_PUNCTA Add synthetic Gaussian puncta, with photon noise, to a real background image.
%   image = inject_synthetic_puncta(background, truth, noiseModel, stream)
%
%   background  raw counts (a real image that is assumed spot-free)
%   truth       table: row, col (sub-pixel centre, crop pixels), amplitude (peak counts above
%               background), sigma (px)
%   noiseModel  from estimate_noise_model: gain = counts per photo-electron
%   stream      RandStream (fixed seed => identical output every run)
%
%   The background already carries real camera + photon noise. Each spot adds an expected
%   signal s (counts); the photo-electrons it brings are Poisson, so the added counts are
%   gain * Poisson(s / gain). Read noise is not added twice.

arguments
    background (:,:) double
    truth table
    noiseModel struct
    stream (1,1) RandStream
end
[x, y] = meshgrid(1:size(background, 2), 1:size(background, 1));
signal = zeros(size(background));
for i = 1:height(truth)
    r = ceil(4 * truth.sigma(i));
    rows = max(1, floor(truth.row(i)) - r):min(size(background, 1), ceil(truth.row(i)) + r);
    cols = max(1, floor(truth.col(i)) - r):min(size(background, 2), ceil(truth.col(i)) + r);
    signal(rows, cols) = signal(rows, cols) + truth.amplitude(i) * ...
        exp(-((x(rows, cols) - truth.col(i)).^2 + (y(rows, cols) - truth.row(i)).^2) / (2 * truth.sigma(i)^2));
end
previous = RandStream.setGlobalStream(stream);          % poissrnd draws from the global stream
restore = onCleanup(@() RandStream.setGlobalStream(previous));
electrons = poissrnd(signal / noiseModel.gain);
image = background + noiseModel.gain * electrons;
end
