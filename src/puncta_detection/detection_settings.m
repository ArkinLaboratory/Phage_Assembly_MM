function settings = detection_settings(context, characterization, method, sigmaUm, minSeparationUm, threshold)
%DETECTION_SETTINGS Detection settings for detect_puncta, in pixels, from settings in µm.
%   settings = detection_settings(context, characterization, "matched", 0.17, 0.15, 6)
%
%   log_multiscale searches 0.6x, 1x and 1.6x sigmaUm (spot size uncertain).
%   Variance stabilization uses the measured noise model unless config.puncta.variance_stabilize
%   is false.

um = context.um;
sigmaPx = sigmaUm / um;
if method == "log_multiscale"
    sigmaPx = sigmaPx * [0.6 1 1.6];
end
noiseModel = [];
if context.config.puncta.variance_stabilize
    noiseModel = characterization.noiseModel;
end
settings = struct("method", string(method), "sigmaPx", sigmaPx, ...
                  "backgroundSigmaPx", context.config.puncta.background_sigma_um / um, ...
                  "threshold", threshold, "minSeparationPx", minSeparationUm / um, ...
                  "noiseModel", noiseModel, "sigmaUm", sigmaUm, "minSeparationUm", minSeparationUm);
end
