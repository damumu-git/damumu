"""Encode two 18s photo-montage promos. No video-generation model or music used."""
import json
from pathlib import Path
import subprocess
import sys

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(ROOT / '.agent-work/campaign-runtime/python'))
import imageio_ffmpeg

DATA = json.loads((HERE / 'campaign.json').read_text(encoding='utf-8'))
ORDER = ['06', '01', '03', '04', '05', '02']
DEST = HERE / 'video'
DEST.mkdir(exist_ok=True)
ffmpeg = imageio_ffmpeg.get_ffmpeg_exe()

for variant in ('A', 'B'):
    command = [ffmpeg, '-hide_banner', '-loglevel', 'warning', '-y', '-filter_complex_threads', '2']
    for number in ORDER:
        theme = next(x for x in DATA['themes'] if x['id'] == number)
        image = HERE / 'douyin' / variant / f"{number}-{theme['slug']}-{variant}.jpg"
        command += ['-loop', '1', '-framerate', '30', '-t', '3.5', '-i', str(image)]
    command += ['-f', 'lavfi', '-i', 'anullsrc=channel_layout=stereo:sample_rate=48000']
    filters = [f'[{i}:v]scale=1080:1920,format=yuv420p,setsar=1,settb=AVTB,setpts=PTS-STARTPTS[v{i}]' for i in range(6)]
    previous = 'v0'
    for i in range(1, 6):
        output = f'x{i}'
        filters.append(f'[{previous}][v{i}]xfade=transition=fade:duration=0.6:offset={i*2.9:.1f}[{output}]')
        previous = output
    command += ['-filter_complex', ';'.join(filters), '-map', f'[{previous}]', '-map', '6:a',
                '-t', '18', '-r', '30', '-c:v', 'libx264', '-preset', 'fast', '-crf', '20',
                '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-b:a', '128k', '-movflags', '+faststart',
                str(DEST / f'douyin-{variant}-18s.mp4')]
    subprocess.run(command, check=True)
    # Decode the entire result, not just its container header.
    subprocess.run([ffmpeg, '-v', 'error', '-i', str(DEST / f'douyin-{variant}-18s.mp4'),
                    '-f', 'null', '-'], check=True)
    print(f'Encoded and decoded {variant}: 1080x1920 / 30fps / 18s / H.264 + silent AAC')

(DEST / '配音与字幕.txt').write_text(
    '搭木木｜18 秒宣传短片\n\n这是写真图片转场剪辑，不是真人动作生成。无音乐、无配音，包含静音音轨。\n'
    '发布时可在平台内选择授权音乐。A/B 两版同为 18 秒，文案分别为完整入图与简约入图。\n\n'
    '建议口播（可自行录制）\n在韩国，想有几个一起出门的人。\n咖啡、运动、看展，先从共同喜欢的事开始。\n搭木木，让兴趣成为认识的理由。\n\n'
    '发布配文\n城市很大，朋友可以慢慢认识。先找一件想做的事，再认识同样喜欢它的人。\n'
    '#韩国生活 #兴趣交友 #周末计划 #搭木木\n\n'
    '剪辑顺序：街区散步 → 咖啡桌游 → 羽毛球 → 看展 → 手作 → 汉江骑行。\n', encoding='utf-8')
