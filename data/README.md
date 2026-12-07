# data/

Local microscopy data and reference files. **Nothing in this folder is put in git** (see `.gitignore`), and the pipeline never modifies these files.

Expected layout (paths are set in the config, `paths.*`):
```
data/
├── raw/                         movies, e.g. raw/Classification_test.czi
├── annotations/                 optional human annotation files (listed by the inspect stage)
└── reference/                   optional independent results for comparison only
    ├── python_v0/<movie>/       run_info.json, cells_events.csv from the earlier Python pipeline
    └── delta_exports/<run>/     DeLTA per-trench Trench*.mat exports
```
The example movie and reference data are unpublished and are shared only with permission.
