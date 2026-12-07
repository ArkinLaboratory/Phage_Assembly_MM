function response = apply_spot_filter(image, method, sigmaPx, backgroundSigmaPx)
%APPLY_SPOT_FILTER Filter an image so that spot-shaped bright features give a peak.
%   response = apply_spot_filter(image, method, sigmaPx, backgroundSigmaPx)
%
%   image              2-D, no NaN (fill gaps first); usually variance-stabilized
%   sigmaPx            expected spot sigma (a scalar, or a vector for "log_multiscale")
%   backgroundSigmaPx  scale of the background that is removed ("dog", "localbg")
%
%   Methods (all give ~0 on flat or slowly varying background, positive on a bright spot):
%     matched   Least-squares amplitude of a Gaussian spot on a locally constant background:
%               correlation with the zero-mean Gaussian template (G - mean(G)) divided by
%               sum((G - mean(G)).^2). The optimal linear detector for a known spot shape in
%               white noise. This is the "slide a Gaussian template over the image" idea, with the
%               background handled inside the template.
%     ncc       Normalized cross-correlation (normxcorr2) of the Gaussian template: shape
%               similarity in [-1, 1], independent of brightness.
%     log       Scale-normalized Laplacian of Gaussian, -sigma^2 * LoG (TrackMate's LoG detector).
%     log_multiscale  Maximum over several sigmas of the normalized LoG, each scale in its own
%               noise units first (spot size unknown).
%     dog       Difference of Gaussians, G(sigma) - G(backgroundSigma) (the Python v0 detector).
%     localbg   Light smoothing (sigma/2) minus a median-filtered local background
%               (window ~ 2*backgroundSigma): background subtraction + peak finding.

arguments
    image (:,:) double
    method (1,1) string
    sigmaPx (1,:) double
    backgroundSigmaPx (1,1) double = 4 * sigmaPx(1)
end
switch method
    case "matched"
        template = gaussianTemplate(sigmaPx);
        zeroMean = template - mean(template, "all");
        kernel = zeroMean / sum(zeroMean.^2, "all");
        response = imfilter(image, kernel, "symmetric", "same", "corr");
    case "ncc"
        template = gaussianTemplate(sigmaPx);
        r = (size(template, 1) - 1) / 2;
        padded = padarray(image, [r r], "symmetric");
        full = normxcorr2(template, padded);
        response = full(2*r + 1 : 2*r + size(image, 1), 2*r + 1 : 2*r + size(image, 2));
    case "log"
        response = normalizedLog(image, sigmaPx);
    case "log_multiscale"
        % Each scale is first put in its own noise units (robust SD over the image; spots are
        % sparse), THEN the maximum is taken. Without this the smallest scale, whose
        % scale-normalized LoG is the noisiest, dominates the maximum and noise peaks pass
        % the threshold (seen on pure noise and in empty trenches).
        response = -inf(size(image));
        for s = sigmaPx
            single_ = normalizedLog(image, s);
            centre = median(single_(:));
            response = max(response, (single_ - centre) / (1.4826 * median(abs(single_(:) - centre))));
        end
    case "dog"
        response = imgaussfilt(image, sigmaPx, "Padding", "symmetric") ...
                 - imgaussfilt(image, backgroundSigmaPx, "Padding", "symmetric");
    case "localbg"
        window = 2 * round(2 * backgroundSigmaPx) + 1;
        background = medfilt2(image, [window window], "symmetric");
        response = imgaussfilt(image, max(sigmaPx / 2, 0.5), "Padding", "symmetric") - background;
    otherwise
        error("apply_spot_filter:method", "Unknown method %s", method);
end
end


function template = gaussianTemplate(sigma)
r = ceil(3 * sigma);
[x, y] = meshgrid(-r:r);
template = exp(-(x.^2 + y.^2) / (2 * sigma^2));
end


function response = normalizedLog(image, sigma)
r = ceil(4 * sigma);
kernel = fspecial("log", 2 * r + 1, sigma);
response = -sigma^2 * imfilter(image, kernel, "symmetric", "same", "corr");
end
