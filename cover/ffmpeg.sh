# SPDX-License-Identifier: BSD-2-Clause
# cover/ffmpeg.sh -- FFmpeg 6.1 (cloud media pipelines: transcoding, thumbnails, packaging): ffmpeg and ffprobe with
# the codec libraries of Ubuntu's build (x264, x265, libvpx VP9, libaom and dav1d AV1, Opus, LAME, Vorbis, FLAC,
# FFV1, ProRes, WebP), the filter graph (scale, overlay, drawtext with FreeType, xfade, loudnorm, palettegen), and
# the muxers (MP4, Matroska, WebM, MPEG-TS, HLS, image sequences, GIF). Much hand-written SIMD assembly and
# function-pointer dispatch. Deterministic: one thread, bit-exact flags; encoded files go to $TMPDIR (not compared)
# and the scenarios print what decoding them gives (framemd5) and what ffprobe reads, so an encoder's own
# nondeterminism cannot show as a difference.
CV_PROGS=(/usr/bin/ffmpeg /usr/bin/ffprobe)
CV_TIMEOUT=600

cv_setup() {   # a lossless source: 2 s of 320x240 testsrc2 at 25 fps with a 440 Hz tone, FFV1 + FLAC in Matroska
  ffmpeg -hide_banner -loglevel error -f lavfi -i testsrc2=size=320x240:rate=25:duration=2 -f lavfi -i sine=frequency=440:sample_rate=48000:duration=2 \
    -c:v ffv1 -c:a flac -fflags +bitexact -flags:v +bitexact -flags:a +bitexact src.mkv
  ffmpeg -hide_banner -loglevel error -f lavfi -i "color=c=red@0.6:size=80x60:rate=25:duration=2,format=yuva420p" -c:v png -fflags +bitexact logo.mov
}
F=(-hide_banner -nostdin -nostats -loglevel error -threads 1 -fflags +bitexact -flags:v +bitexact -flags:a +bitexact)
enc() { x ffmpeg "${F[@]}" "$@"; echo "[enc rc=$?]"; }
md5() { step "decode $(basename "$1")"; x ffmpeg -hide_banner -nostdin -loglevel error -threads 1 -i "$1" "${@:2}" -f framemd5 - | grep -v '^#'; }   # FILE [output options]
md5d() { step "decode $(basename "$2") with $1"; x ffmpeg -hide_banner -nostdin -loglevel error -threads 1 -c:v "$1" -i "$2" -f framemd5 - | grep -v '^#'; }   # DECODER FILE
probe() { x ffprobe -hide_banner -loglevel error -show_entries stream=codec_name,codec_type,width,height,pix_fmt,sample_rate,channels,nb_read_frames:format=format_name,nb_streams \
            -count_frames -of compact "$1"; }

sc_h264_aac_mp4() {
  enc -i src.mkv -c:v libx264 -preset fast -crf 23 -pix_fmt yuv420p -c:a aac -b:a 96k -movflags +faststart "$TMPDIR/a.mp4"
  probe "$TMPDIR/a.mp4"; md5 "$TMPDIR/a.mp4" -an; }
sc_hevc_opus_mkv() {
  enc -i src.mkv -c:v libx265 -preset ultrafast -x265-params log-level=error:pools=none:frame-threads=1 -c:a libopus -b:a 64k "$TMPDIR/h.mkv"
  probe "$TMPDIR/h.mkv"; md5 "$TMPDIR/h.mkv" -an; }
sc_vp9_vorbis_webm() {
  enc -i src.mkv -c:v libvpx-vp9 -deadline realtime -cpu-used 8 -b:v 300k -row-mt 0 -c:a libvorbis -q:a 3 "$TMPDIR/v.webm"
  probe "$TMPDIR/v.webm"; md5 "$TMPDIR/v.webm" -an; }
sc_av1_aom_dav1d() {
  enc -i src.mkv -t 1 -c:v libaom-av1 -cpu-used 8 -crf 40 -row-mt 0 -tiles 1x1 -an "$TMPDIR/a1.mp4"
  probe "$TMPDIR/a1.mp4"; md5d libdav1d "$TMPDIR/a1.mp4"; md5d libaom-av1 "$TMPDIR/a1.mp4"; }   # the native av1 decoder needs hardware here
sc_filters() {
  step "scale, hflip, eq, overlay, drawtext, fade"
  enc -i src.mkv -i logo.mov -filter_complex "[0:v]scale=160:120:flags=lanczos,hflip,eq=contrast=1.3:saturation=0.7[b];[b][1:v]overlay=10:10,drawtext=fontfile=/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf:text='binCFI %{n}':x=5:y=100:fontsize=14:fontcolor=white,fade=t=in:st=0:d=0.5[v]" \
    -map "[v]" -c:v ffv1 "$TMPDIR/f.mkv"; md5 "$TMPDIR/f.mkv"
  step "split, crop, rotate, xfade, concat"
  enc -i src.mkv -filter_complex "[0:v]split[a][b];[a]crop=160:120:0:0,scale=320:240[c];[b]rotate=PI/6:fillcolor=black[d];[c][d]xfade=transition=wipeleft:duration=0.5:offset=0.5[e];[e][0:v]concat=n=2:v=1:a=0[v]" \
    -map "[v]" -c:v ffv1 "$TMPDIR/x.mkv"; md5 "$TMPDIR/x.mkv"
  step "thumbnails: select every 10th frame, tile, PNG"
  enc -i src.mkv -vf "select=not(mod(n\,10)),scale=80:-1,tile=5x1" -frames:v 1 -c:v png thumbs.png; md5 thumbs.png; }
sc_audio() {
  local c; for c in "libmp3lame -b:a 128k mp3" "flac -compression_level 8 flac" "libopus -b:a 48k opus" "aac -b:a 96k m4a" "libvorbis -q:a 2 ogg" "pcm_s24le wav"; do
    set -- $c; local ext=${!#}; enc -i src.mkv -vn -c:a ${c% *} "$TMPDIR/s.$ext"; probe "$TMPDIR/s.$ext"; md5 "$TMPDIR/s.$ext"; done
  step "loudnorm, aresample, atempo, amix, volumedetect"
  enc -i src.mkv -f lavfi -i "anoisesrc=d=2:c=pink:r=48000:a=0.1:s=7" -filter_complex "[0:a]atempo=1.25,aresample=44100[a];[1:a]aresample=44100[b];[a][b]amix=inputs=2:duration=shortest,loudnorm=I=-20:TP=-2:LRA=7,aresample=44100[o]" \
    -map "[o]" -c:a pcm_s16le "$TMPDIR/mix.wav"; md5 "$TMPDIR/mix.wav"
  x ffmpeg -hide_banner -nostdin -nostats -i src.mkv -af volumedetect -vn -f null - 2>&1 | grep -oE '(mean|max)_volume: .*'; }
sc_containers() {
  enc -i src.mkv -c:v libx264 -preset ultrafast -g 25 -c:a aac "$TMPDIR/b.mp4"
  step "remux mp4 -> ts -> mkv, stream copy"; enc -i "$TMPDIR/b.mp4" -c copy -bsf:v h264_mp4toannexb "$TMPDIR/b.ts"; enc -i "$TMPDIR/b.ts" -c copy "$TMPDIR/b.mkv"
  probe "$TMPDIR/b.ts"; probe "$TMPDIR/b.mkv"; md5 "$TMPDIR/b.mkv" -an
  step "HLS packaging"; mkdir hls; enc -i "$TMPDIR/b.mp4" -c copy -f hls -hls_time 1 -hls_list_size 0 -hls_segment_filename 'hls/seg%03d.ts' hls/index.m3u8
  cat hls/index.m3u8; for s in hls/seg*.ts; do probe "$s"; done; rm -f hls/seg*.ts
  step "image sequences (PNG, JPEG, WebP) and back"; mkdir img
  enc -i src.mkv -t 0.4 -c:v png img/p%02d.png; enc -i src.mkv -t 0.4 -c:v mjpeg -q:v 3 "$TMPDIR/j%02d.jpg"; enc -i src.mkv -t 0.4 -c:v libwebp -lossless 1 "$TMPDIR/w%02d.webp"
  md5 img/p%02d.png; md5 "$TMPDIR/j%02d.jpg"; md5 "$TMPDIR/w%02d.webp"
  step "animated GIF with palettegen/paletteuse"
  enc -i src.mkv -t 1 -filter_complex "[0:v]fps=10,scale=160:-1,split[a][b];[a]palettegen=max_colors=64[p];[b][p]paletteuse=dither=bayer" anim.gif; md5 anim.gif; }
sc_lossless_pro() {
  enc -i src.mkv -c:v ffv1 -level 3 -slices 4 -slicecrc 1 -c:a flac "$TMPDIR/l.mkv"; md5 "$TMPDIR/l.mkv" -an
  enc -i src.mkv -c:v prores_ks -profile:v 3 -an "$TMPDIR/p.mov"; probe "$TMPDIR/p.mov"; md5 "$TMPDIR/p.mov"
  enc -i src.mkv -c:v libx264 -preset slow -qp 0 -an "$TMPDIR/q.mkv"; step "x264 lossless decodes to the source"
  x ffmpeg -hide_banner -nostdin -loglevel error -i "$TMPDIR/q.mkv" -i src.mkv -lavfi "[0:v][1:v]psnr" -f null - 2>&1 | grep -oE 'average:[^ ]+' || echo "psnr: lossless (no average printed)"; }
sc_ffprobe() {
  x ffprobe -hide_banner -loglevel error -show_format -show_streams -of json src.mkv | grep -vE '"(filename|size|bit_rate)"'
  x ffprobe -hide_banner -loglevel error -select_streams v -show_frames -read_intervals '%+#5' -show_entries frame=pts,pict_type,key_frame -of csv src.mkv
  x ffprobe -hide_banner -loglevel error -f lavfi -i "testsrc2=size=64x48:duration=0.2,signalstats" -show_entries frame_tags=lavfi.signalstats.YAVG -of csv
  x ffprobe -hide_banner -loglevel error nonexistent.mkv; echo "[missing file rc=$?]"; }
