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
# The interactive demo, at bloodman.dev/demo/.
mkdir -p site/demo
cp demo/index.html demo/scenarios.js demo/recording.js site/demo/
# The homepage. The README, which blud makes the start page, becomes the start of the docs.
sed 's#\(rel="canonical" href\|property="og:url" content\)="https://bloodman.dev/"#\1="https://bloodman.dev/docs.html"#g' site/index.html > site/docs.html
mkdir -p site/home
cp home/index.html site/index.html
cp home/video.jpg site/home/
sed -i.bak 's#^<url><loc>https://bloodman.dev/</loc>.*#&\n<url><loc>https://bloodman.dev/docs.html</loc></url>#' site/sitemap.xml
rm site/sitemap.xml.bak
