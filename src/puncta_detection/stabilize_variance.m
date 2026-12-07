function z = stabilize_variance(image, noiseModel)
%STABILIZE_VARIANCE Generalized Anscombe transform: makes photon + camera noise SD ~1 everywhere.
%   z = stabilize_variance(image, noiseModel)
%
%   With var(I) = gain*I + offset (estimate_noise_model), the transform
%       z = (2/gain) * sqrt(gain*I + 3/8*gain^2 + offset)
%   has variance ~1 regardless of brightness (Murtagh, Starck & Bijaoui 1995). Detection
%   thresholds in "noise units" then mean the same in a dim gap and inside a bright cell.
%   Used only for DETECTION; all reported intensities are measured on the raw image.
%   noiseModel = [] returns the image unchanged.

if isempty(noiseModel)
    z = image;
    return
end
g = noiseModel.gain;
z = (2 / g) * sqrt(max(g * image + 3/8 * g^2 + noiseModel.offset, 0));
end
