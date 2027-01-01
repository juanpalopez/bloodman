#!/bin/sh
# Builds the documentation site into `site/` with blud, which has to be in your PATH.
set -eu
cd "$(dirname "$0")/.."
# blud reads the whole package, and so wants its dependencies here.
blood pkg fetch
blud build
# The fonts of assets/style.css, which blud doesn't copy.
mkdir -p site/fonts
cp assets/fonts/* site/fonts/
