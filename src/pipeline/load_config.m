function config = load_config(path)
%LOAD_CONFIG Read analysis settings from a JSON file (default: config/default_config.json).
%   config = load_config()
%   config = load_config("config/my_experiment.json")   (relative to the repository folder)
%
%   Keys starting with "_" (e.g. "_about") are explanations for people and are removed.
%   config.source records the file and its contents, so every result can say which
%   settings produced it.

arguments
    path (1,1) string = project_path("config", "default_config.json")
end
if ~isfile(path), path = project_path(path); end
if ~isfile(path), error("load_config:missing", "Config file not found: %s", path); end
text = fileread(path);
config = removeNotes(jsondecode(text));
config.source = struct("path", string(path), "sha256", textSha256(text));
end


function s = removeNotes(s)
if ~isstruct(s), return, end
names = string(fieldnames(s));
s = rmfield(s, cellstr(names(startsWith(names, "x_"))));   % jsondecode renames "_about" to "x_about"
for name = string(fieldnames(s))'
    s.(name) = removeNotes(s.(name));
end
end


function hash = textSha256(text)
digest = java.security.MessageDigest.getInstance("SHA-256");
bytes = typecast(digest.digest(unicode2native(text, "UTF-8")), "uint8");
hash = string(lower(reshape(dec2hex(bytes, 2)', 1, [])));
end
