#!/bin/sh
# Run a MATLAB command from the terminal with this project's setup (Java + Bio-Formats + code path).
#   sh scripts/run_matlab.sh "run_pipeline('config/default_config.json')"
#
# MATLAB on Apple silicon ships without Java, which Bio-Formats needs: if third_party/java holds
# Amazon Corretto 11 (sh scripts/fetch_java.sh) it is used. On other systems MATLAB's own Java
# is used. Set MATLAB=/path/to/matlab if MATLAB is not in /Applications.
set -e
PROJECT="$(cd "$(dirname "$0")/.." && pwd)"
if [ -z "$MATLAB" ]; then
    MATLAB="$(ls -d /Applications/MATLAB_R20*.app 2>/dev/null | sort | tail -1)/bin/matlab"
    [ -x "$MATLAB" ] || MATLAB="$(command -v matlab || true)"
fi
[ -x "$MATLAB" ] || { echo "MATLAB not found; set MATLAB=/path/to/bin/matlab" >&2; exit 1; }
CORRETTO="$PROJECT/third_party/java/amazon-corretto-11.jdk/Contents/Home"
[ -d "$CORRETTO" ] && export MATLAB_JAVA="$CORRETTO"
cd "$PROJECT"
"$MATLAB" -batch "run('setup_project.m'); $1"
