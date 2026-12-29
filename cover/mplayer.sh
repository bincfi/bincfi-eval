# SPDX-License-Identifier: BSD-2-Clause
# cover/mplayer.sh -- MPlayer 1.5 (FFmpeg's libavcodec/libavformat, its own mp3lib and audio filters, X11 video
# output). Bin-CFI's paper (Figure 7) ran mplayer: "play an mp3 file". These play an MP3 (encoded by the original
# lame from a generated tone) in real time to the null audio device, decode it to WAV files (byte-exact) plain,
# seeking, with an audio filter chain, at another speed, from a playlist; read its tags (-identify); and play a
# slideshow of PNG frames as video: through filters to PNG files (byte-exact) and to the X11 output on a private
# display.
CV_PROGS=(/usr/bin/mplayer)
CV_TIMEOUT=240
CV_FILTER='s/\(([a-z-]+):[0-9]+\)/(\1:PID)/g'

cv_setup() {
  python3 -I -c '
import math, struct, wave
r = 44100; n = r * 8
w = wave.open("tone.wav", "wb"); w.setnchannels(2); w.setsampwidth(2); w.setframerate(r)
fr = bytearray()
for i in range(n):
    t = i / r; f = 220 + 220 * t / 8
    a = 0.4 * math.sin(2 * math.pi * f * t) + 0.2 * math.sin(2 * math.pi * 660 * t) * (1 if int(t * 2) % 2 else 0)
    b = 0.3 * math.sin(2 * math.pi * f * 1.5 * t)
    fr += struct.pack("<hh", int(a * 32767), int(b * 32767))
w.writeframes(bytes(fr)); w.close()'
  lame --quiet -b 192 --tt "bce tone" --ta "bce cover" --tl "binCFI" --ty 2026 tone.wav song.mp3
  lame --quiet -V 4 -m m --resample 22.05 tone.wav song-vbr.mp3
  rm -f tone.wav; printf '%s\n' song.mp3 song-vbr.mp3 > list.m3u
  mkdir -p frames; local i; for i in $(seq 1 24); do
    convert -size 320x240 xc:navy -fill yellow -draw "circle $((i * 12)),120 $((i * 12 + 30)),120" \
            -fill white -pointsize 28 -annotate +20+40 "frame $(printf %02d $i)" "frames/f$(printf %02d $i).png"; done
}
MP() { x mplayer -really-quiet -noconsolecontrols -nolirc -nojoystick -nomouseinput "$@" < /dev/null; }

sc_play_mp3() {   # play in real time (8 s) to the null audio device, as a player does
  MP -vo null -ao null song.mp3; echo "rc $?"
}
sc_decode_wav() {   # decode to WAV: plain, CBR and VBR, a seek and an end position, the playlist
  MP -vo null -ao pcm:fast:file=plain.wav song.mp3
  MP -vo null -ao pcm:fast:file=vbr.wav song-vbr.mp3
  MP -vo null -ao pcm:fast:file=seek.wav -ss 2.5 -endpos 3 song.mp3
  MP -vo null -ao pcm:fast:file=list.wav -playlist list.m3u
  ls -l *.wav | awk '{print $5, $NF}'
}
sc_audio_filters() {   # a filter chain (volume, equalizer, extra stereo, resampling to 48 kHz, mono) and a tempo change
  MP -vo null -ao pcm:fast:file=filt.wav -af volume=-6,equalizer=0:2:4:2:0:-2:-4:-2:0:0,extrastereo=1.5,resample=48000 song.mp3
  MP -vo null -ao pcm:fast:file=mono.wav -af pan=1:0.5:0.5 -channels 1 song.mp3
  MP -vo null -ao pcm:fast:file=speed.wav -speed 1.5 -af scaletempo song.mp3
  ls -l *.wav | awk '{print $5, $NF}'
}
sc_identify() {   # the stream's tags and parameters
  x mplayer -identify -frames 0 -vo null -ao null -nolirc song.mp3 < /dev/null 2> /dev/null | grep -E '^ID_'
  x mplayer -identify -frames 0 -vo null -ao null -nolirc song-vbr.mp3 < /dev/null 2> /dev/null | grep -E '^ID_(AUDIO|LENGTH|DEMUXER)'
}
sc_video_frames() {   # PNG frames as a video, through scale, rotate, flip and mirror, to PNG files (eq2 makes mplayer 1.5 write none)
  mkdir -p vo; MP -nosound "mf://frames/*.png" -mf fps=12:type=png -vf scale=160:120,rotate=1,flip,mirror -vo png:outdir=vo
  ls vo | wc -l
}
sc_video_x11() {   # the same slideshow to the X11 video output on a private display, twice through
  cv_gui || return
  MP -nosound "mf://frames/*.png" -mf fps=24:type=png -vo x11 -loop 2 2>&1 | grep -v 'XFree86-VidModeExtension'
  echo "rc ${PIPESTATUS[0]}"
}
