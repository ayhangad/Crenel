#!/bin/sh
# Son film: prototipi hazırlar, sesi üretir, dört sessiz parçayı 2400 px çizer, 1200 px'e küçültüp birleştirir.
# Çıktı: out/crenel-onboarding.mp4 (X kare videoda kenar başına en çok 1200 px alır).
# Ses bilerek kısık bırakılır (yaklaşık -25 LUFS), seviye yükseltilmez.
set -e
cd "$(dirname "$0")/.."; mkdir -p out public/music
node scripts/prepare-prototype.mjs
~/.local/share/uv/tools/earshot/bin/python sound/make-ambience.py 64.9
P="0-999 1000-1999 2000-2999 3000-3888"
sh scripts/parts.sh 2 5 part $P
: > out/parts.txt; for r in $P; do echo "file 'part-$r.mp4'" >> out/parts.txt; done
ffmpeg -y -v error -f concat -safe 0 -i out/parts.txt -i public/music/ambience.wav -map 0:v -map 1:a \
  -vf "scale=1200:1200:flags=lanczos+accurate_rnd+full_chroma_int,format=yuv420p" -c:v libx264 -preset slow -crf 9 -x264-params aq-mode=3 -maxrate 24M -bufsize 48M \
  -color_primaries bt709 -color_trc bt709 -colorspace bt709 -color_range tv -c:a aac -b:a 256k -shortest -movflags +faststart out/crenel-onboarding.mp4
rm out/part-*.mp4 out/parts.txt
