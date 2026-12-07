function results = run_validation(configPath)
%RUN_VALIDATION Run the automated tests, and the registration-method comparison if data exist.
%   run_validation()                                 default config
%   sh scripts/run_matlab.sh "run_validation"
%
%   1. Every test in tests/ (synthetic known-answer tests always run; tests that need the
%      example movie or its results are reported as skipped when those are absent).
%   2. If the configured movie exists: evaluate_registration_methods (known-shift accuracy of
%      the three drift estimators) -> <output_folder>/<movie>/reports/validation_registration/.
%   Test results are written to <output_folder>/test_results.csv.
arguments
    configPath (1,1) string = "config/default_config.json"
end
config = load_config(configPath);
results = runtests(project_path("tests"));
summary = table(string({results.Name})', [results.Passed]', [results.Failed]', [results.Incomplete]', ...
                round([results.Duration]', 2), 'VariableNames', ["test", "passed", "failed", "skipped", "seconds"]);
outputs = project_path(config.paths.output_folder);
if ~isfolder(outputs), mkdir(outputs); end
writetable(summary, fullfile(outputs, "test_results.csv"));
disp(summary);
fprintf("%d passed, %d failed, %d skipped (missing data)\n", nnz(summary.passed), nnz(summary.failed), nnz(summary.skipped));

if isfile(project_path(config.paths.input_movie))
    evaluate_registration_methods(config);
else
    fprintf("Registration comparison skipped: %s not found.\n", config.paths.input_movie);
end
end
