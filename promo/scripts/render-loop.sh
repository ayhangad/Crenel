#!/bin/sh
set -eu
mkdir -p out
frames=$(mktemp -d out/design-loop-XXXXXX)
trap 'rm -rf "$frames"' EXIT
# DesignLoopShutter groups four subframes per output frame. Mix each group
# before chroma subsampling, then timestamp the result at exactly 60 fps.
remotion render DesignLoopShutter "$frames" --sequence --image-format=png --muted
ffmpeg -v error -y -framerate 240 -i "$frames/element-%04d.png" \
  -vf "format=gbrp,tmix=frames=4:weights='1 1 1 1',select='eq(mod(n,4),3)',setpts=N/(60*TB),format=yuv420p" \
  -an -r 60 -c:v libx264 -crf 14 -movflags +faststart "$frames/final.mp4"
mv "$frames/final.mp4" out/crenel-redesign.mp4
