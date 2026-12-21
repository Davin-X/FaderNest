#!/bin/bash
# Builds the 1080x1920 social reel from .build/social/scene{1..4}.png, Resources/FaderNest.png and music.wav.
set -euo pipefail
R="$(cd "$(dirname "$0")/.." && pwd)"; cd "$R/.build/social"
D=5; T=0.6; I=2.4; F=30                # scene s, transition s, intro s, fps
TOTAL=$(echo "$I+4*$D-4*$T" | bc)
txt() { swift "$R/scripts/text-png.swift" "$1" "$2" "$3" "$4"; }
txt FaderNest 85 ffffff bigname.png
lay() { swift "$R/scripts/layer-png.swift" "layer$1.png" "FaderNest" "$1 / 04" "$2" "$3"; }
lay 01 $'Display control,\nmade simple.' $'Adjust brightness and monitor audio\nfrom one tidy Mac app.'
lay 02 $'Set the light\njust right.' $'Built-in and external display controls\nare right there in the panel.'
lay 03 $'Monitor audio.\nYour volume keys.' $'Add the optional driver for fixed-volume\nHDMI and DisplayPort displays.'
lay 04 $'FaderNest 0.1.0' $'macOS 14+ · Apple silicon + Intel\nDownload from the link in bio.'
txt "Brightness + monitor audio, nested in your menu bar" 19 8fb4c4 tag.png
z() { # push-in on the panel (alternating direction); crisp text layer goes on top after the zoom
  local n=$1 e="min(zoom+0.0005,1.06)"; [ $((n%2)) -eq 0 ] && e="if(eq(on,1),1.06,max(zoom-0.0005,1.0))"
  echo "[$n:v][g$n]overlay=0:30,scale=2160:-1,zoompan=z='$e':x='iw/2-(iw/zoom/2)':y='ih/2-(ih/zoom/2)':d=$((D*F)):s=1080x1920:fps=$F,setsar=1[z$n];
[z$n][i$n]overlay=70:60[u$n];[u$n][l$n]overlay=0:0[v$n]"
}
ffmpeg -v error -y -f lavfi -i "color=0x08121f:s=1080x1920:r=$F:d=$I" \
  $(for i in 1 2 3 4; do echo -loop 1 -t $D -i scene$i.png; done) -loop 1 -t $D -i "$R/Resources/FaderNest.png" -stream_loop -1 -i music.mp3 -i layer01.png -i layer02.png -i layer03.png -i layer04.png -loop 1 -t $I -i bigname.png -loop 1 -t $I -i tag.png -f lavfi -i color=0x17d4d4:s=1080x8:r=$F -i voiceover.mp3 -filter_complex "
[5:v]scale=130:130,format=rgba,split=4[i1][i2][i3][i4];
gradients=s=1080x600:c0=0x08121f:c1=0x0c1927:x0=0:y0=0:x1=0:y1=600:r=$F:d=$D,split=4[g1][g2][g3][g4];
[7:v]null[l1];[8:v]null[l2];[9:v]null[l3];[10:v]null[l4];
[5:v]scale=560:-1,format=rgba[bigsrc];
[11:v]fade=t=in:st=0.3:d=0.6:alpha=1[bn];[12:v]fade=t=in:st=0.7:d=0.6:alpha=1[tg];
[0:v][bigsrc]overlay=x=(W-w)/2:y=620[b0];[b0][bn]overlay=x=(W-w)/2:y=1240[b1];[b1][tg]overlay=x=(W-w)/2:y=1450[v0];
$(z 1);$(z 2);$(z 3);$(z 4);
[v0][v1]xfade=transition=fadeblack:duration=$T:offset=$(echo "$I-$T"|bc)[a];
[a][v2]xfade=transition=slideleft:duration=$T:offset=$(echo "$I+$D-2*$T"|bc)[b];
[b][v3]xfade=transition=circleopen:duration=$T:offset=$(echo "$I+2*$D-3*$T"|bc)[c];
[c][v4]xfade=transition=slideup:duration=$T:offset=$(echo "$I+3*$D-4*$T"|bc)[d];
[d][13:v]overlay=x='-w+w*t/$TOTAL':y=1912,
 fade=t=in:d=0.4,fade=t=out:st=$(echo "$TOTAL-0.6"|bc):d=0.6,format=yuv420p[vout];
[6:a]atrim=0:$TOTAL,volume=0.45[m];[14:a]atempo=1.12,adelay=300|300,volume=1.6[vo];
[m][vo]amix=inputs=2:duration=first:normalize=0,afade=t=in:d=0.5,afade=t=out:st=$(echo "$TOTAL-1.5"|bc):d=1.5[aout]" \
 -map "[vout]" -map "[aout]" -t $TOTAL -c:v libx264 -crf 18 -preset medium -c:a aac -b:a 192k -movflags +faststart FaderNest-0.1.0-Reel-v2.mp4
