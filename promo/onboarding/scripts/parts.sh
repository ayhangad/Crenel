#!/bin/sh
# Filmi sessiz parçalar halinde çizer: sh scripts/parts.sh <ölçek> <crf> <önek> <ilk-son> [...]
S=$1; C=$2; P=$3; shift 3
npx remotion bundle src/index.ts --out-dir=out/bundle --log=error >/dev/null || exit 1
for r in "$@"; do npx remotion render out/bundle main "out/$P-$r.mp4" --frames="$r" --muted --scale="$S" --crf="$C" --gl=angle --concurrency=5 --timeout=120000 --image-format=png --log=error || exit 1; done
