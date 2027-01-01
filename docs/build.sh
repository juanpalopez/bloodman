#!/bin/sh
# Builds the documentation site into `site/` with blud, which has to be in your PATH.
set -eu
cd "$(dirname "$0")/.."
blud build
# The fonts of assets/style.css, which blud doesn't copy.
mkdir -p site/fonts
cp assets/fonts/* site/fonts/
# The interactive demo, at bloodman.dev/demo/.
mkdir -p site/demo
cp demo/index.html demo/scenarios.js demo/recording.js site/demo/
