function [xRaw, yRaw] = to_raw_coordinates(registration, x, y, frame)
%TO_RAW_COORDINATES Registered (common-frame) coordinates -> raw image coordinates of one frame.
%   [xRaw, yRaw] = to_raw_coordinates(registration, x, y, frame)
%   Inverse of to_registered_coordinates. x, y may be arrays.
d = registration.drift(registration.drift.frame == frame, :);
xRaw = x + d.dx;
yRaw = y + d.dy;
end
