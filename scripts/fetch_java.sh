#!/bin/sh
# Download Amazon Corretto 11 (OpenJDK, arm64 macOS) into third_party/java (git-ignored).
# MATLAB on Apple silicon has no built-in Java; Bio-Formats needs one. GPL-2.0 with Classpath Exception.
#   sh scripts/fetch_java.sh   (only needed for MATLAB on Apple-silicon Macs)
set -e
PROJECT="$(cd "$(dirname "$0")/.." && pwd)"
NAME=amazon-corretto-11-aarch64-macos-jdk.tar.gz
mkdir -p "$PROJECT/third_party/java_download" "$PROJECT/third_party/java"
cd "$PROJECT/third_party/java_download"
curl -sSL -o "$NAME" "https://corretto.aws/downloads/latest/$NAME"
echo "$(curl -sSL "https://corretto.aws/downloads/latest_sha256/$NAME")  $NAME" | shasum -a 256 -c -
tar -xzf "$NAME" -C "$PROJECT/third_party/java"
"$PROJECT/third_party/java/amazon-corretto-11.jdk/Contents/Home/bin/java" -version
