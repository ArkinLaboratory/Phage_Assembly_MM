function result = run_stage(name, outFolder, inputs, compute)
%RUN_STAGE Run one pipeline stage, or reuse its saved result if nothing it depends on changed.
%   result = run_stage("registration", outFolder, inputs, @() computeSomething())
%
%   name       stage name; the result is saved as <outFolder>/<name>.mat
%   inputs     struct of everything the result depends on (input checksums, the stage's
%              settings, results of earlier stages). Saved with the result.
%   compute    function handle that returns the result struct
%
%   If <name>.mat exists and was made from identical inputs AND identical pipeline code
%   (fingerprint of every .m file in src/), it is loaded instead of recomputed.
%   This is what lets an analysis restart from intermediate results.
%   Every run (computed or reused) is appended to <outFolder>/history.csv.

arguments
    name (1,1) string
    outFolder (1,1) string
    inputs struct
    compute function_handle
end
if ~isfolder(outFolder), mkdir(outFolder); end
saved = fullfile(outFolder, name + ".mat");
inputs.codeFingerprint = codeFingerprint();
inputsKey = string(jsonencode(inputs));

if isfile(saved)
    previous = load(saved, "inputsKey", "result");
    if previous.inputsKey == inputsKey
        result = previous.result;
        logHistory(outFolder, name, "reused", 0);
        fprintf("[%s] reused saved result (inputs unchanged)\n", name);
        return
    end
end

fprintf("[%s] computing...\n", name);
timer = tic;
result = compute();
seconds = toc(timer);
software = struct("matlab", string(version), ...
                  "bioformats", string(char(loci.formats.FormatTools.VERSION)), ...
                  "gitCommit", gitCommit());
created = string(datetime("now", "Format", "yyyy-MM-dd HH:mm:ss"));
save(saved, "result", "inputs", "inputsKey", "software", "created", "-v7.3");
logHistory(outFolder, name, "computed", seconds);
fprintf("[%s] done in %.0f s -> %s\n", name, seconds, saved);
end


function logHistory(outFolder, name, action, seconds)
file = fullfile(outFolder, "history.csv");
isNew = ~isfile(file);
fid = fopen(file, "a");
if isNew, fprintf(fid, "time,stage,action,seconds,git_commit\n"); end
fprintf(fid, "%s,%s,%s,%.1f,%s\n", string(datetime("now", "Format", "yyyy-MM-dd HH:mm:ss")), ...
        name, action, seconds, gitCommit());
fclose(fid);
end


function commit = gitCommit()
[status, out] = system("git -C """ + project_path() + """ rev-parse --short HEAD");
if status == 0, commit = strtrim(string(out)); else, commit = "unknown"; end
[status, out] = system("git -C """ + project_path() + """ status --porcelain src config");
if status == 0 && strtrim(out) ~= "", commit = commit + "+uncommitted"; end
end


function fingerprint = codeFingerprint()
% SHA-256 over the contents of every pipeline function, so a code change invalidates results.
files = dir(fullfile(project_path("src"), "**", "*.m"));
names = strcat({files.folder}, "/", {files.name});
[~, order] = sort(names);
digest = java.security.MessageDigest.getInstance("SHA-256");
for f = files(order)'
    digest.update(unicode2native([f.name, fileread(fullfile(f.folder, f.name))], "UTF-8"));
end
bytes = typecast(digest.digest(), "uint8");
fingerprint = string(lower(reshape(dec2hex(bytes, 2)', 1, [])));
end
