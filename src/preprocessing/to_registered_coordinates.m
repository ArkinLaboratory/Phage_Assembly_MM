function [xReg, yReg] = to_registered_coordinates(registration, x, y, frame)
%TO_REGISTERED_COORDINATES Raw image coordinates of one frame -> registered (common-frame) coordinates.
%   [xReg, yReg] = to_registered_coordinates(registration, xRaw, yRaw, frame)
%   The registered frame is the raw image of registration.referenceFrame.
d = registration.drift(registration.drift.frame == frame, :);
xReg = x - d.dx;
yReg = y - d.dy;
end
