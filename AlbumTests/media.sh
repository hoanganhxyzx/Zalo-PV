#!/bin/bash
set -euo pipefail
root="$PWD"
mkdir -p build
cd build
ffhash=bfc1195a2bc9b3d88cd4d1fddfb23193a6ef08ee
if [[ ! -e ff/configure ]]; then
  curl -fsSL --retry 3 "https://codeload.github.com/FFmpeg/FFmpeg/tar.gz/$ffhash" -o ff.tar.gz
  mkdir -p ff
  tar -xzf ff.tar.gz --strip-components=1 -C ff
fi
for platform in "$@"; do
  mkdir -p "$platform"
  cd "$platform"
  sdk=$(xcrun --sdk "$platform" --show-sdk-path)
  if [[ $platform == macosx ]]; then
    flags="-arch $(uname -m) -isysroot $sdk"
    extra=(--target-os=darwin)
  else
    flags="-target arm64-apple-ios15.1 -isysroot $sdk"
    extra=(--enable-cross-compile --target-os=darwin --arch=aarch64)
  fi
  if [[ ! -f lib/libavformat.a ]]; then
    ../ff/configure --prefix="$PWD" --cc=clang --extra-cflags="$flags -fvisibility=hidden" --extra-ldflags="$flags" "${extra[@]}" \
      --disable-everything --disable-autodetect --disable-network --disable-programs --disable-doc --disable-debug --disable-asm \
      --disable-avdevice --disable-avfilter --disable-swresample --disable-swscale --disable-postproc \
      --enable-protocol=file --enable-demuxer=mpegts --enable-muxer=mp4 \
      --enable-parser=h264,hevc,aac --enable-bsf=aac_adtstoasc,extract_extradata \
      --enable-decoder=h264,hevc,aac > configure.log || { tail -40 ffbuild/config.log; exit 1; }
    make -j"$(sysctl -n hw.ncpu)" install-libs install-headers > make.log 2>&1 || { tail -35 make.log; exit 1; }
  fi
  cd ..
done
cd "$root"
if [[ "$*" == *macosx* ]]; then
  python3 -m venv build/venv
  build/venv/bin/pip -q install imageio-ffmpeg==0.6.0
  ffmpeg="$(build/venv/bin/python -c 'import imageio_ffmpeg;print(imageio_ffmpeg.get_ffmpeg_exe())')"
  "$ffmpeg" -loglevel error -f lavfi -i testsrc2=size=320x240:rate=25 -f lavfi -i sine=frequency=440 -t 2 -c:v libx264 -c:a aac -y build/short.mp4
  "$ffmpeg" -loglevel error -i build/short.mp4 -map 0 -c copy -f mpegts -y build/short.ts
  touch build/empty.mp4
  echo 'invalid video' >build/bad.ts
  src=ZaloTweak/src
  clang -Wno-deprecated-declarations -fobjc-arc -DPV_LOCAL_TS -I"$src" -Ibuild/macosx/include AlbumTests/check.m "$src/PVAlbum.m" "$src/PVRemux.c" \
    -o build/check -Lbuild/macosx/lib -lavformat -lavcodec -lavutil -framework Foundation -framework AVFoundation -framework Photos -framework CoreMedia -framework CoreFoundation
  build/check "$PWD/build"
  for file in short.ts converted.mp4; do
    "$ffmpeg" -v error -i "build/$file" -map 0:v:0 -f hash -hash sha256 - >"build/$file.video"
    "$ffmpeg" -v error -i "build/$file" -map 0:a:0 -f hash -hash sha256 - >"build/$file.audio"
  done
  diff build/short.ts.video build/converted.mp4.video
  diff build/short.ts.audio build/converted.mp4.audio
  echo "PASS exact decoded audio and video"
fi
