# Turns the frames from script/morph_capture.rb into a GIF that plays at the
# morph's real speed, plus a sheet of stills for each of the two movements.
#
#   python script/assemble_capture.py tmp/morph-frames/bar docs/screenshots morph
#   python script/assemble_capture.py tmp/morph-frames/hero docs/screenshots hero-handoff
#
# The third argument names the output: <name>-full-speed.gif and <name>-stills-*.png.
#
# Frame names carry the real time each was taken (ms) and how fast the page's
# animation clock was running (%). A frame taken at a quarter speed stands
# for a quarter of the real time that passed before the next one.
import glob
import os
import sys

from PIL import Image

src, out, title = sys.argv[1], sys.argv[2], sys.argv[3] if len(sys.argv) > 3 else "morph"
files = sorted(glob.glob(os.path.join(src, "frame-*.png")))
meta = []
for name in files:
    parts = os.path.basename(name)[:-4].split("-")
    meta.append((name, int(parts[2]), int(parts[3]) / 100))

frames, durations = [], []
for index, (name, taken, rate) in enumerate(meta):
    following = meta[index + 1][1] if index + 1 < len(meta) else taken + 100
    durations.append(max(20, round((following - taken) * rate)))
    image = Image.open(name).convert("RGB")
    frames.append(image.resize((800, round(800 * image.height / image.width)), Image.LANCZOS))

palette = [frame.quantize(colors=64, dither=Image.NONE) for frame in frames]
palette[0].save(os.path.join(out, "%s-full-speed.gif" % title), save_all=True, append_images=palette[1:],
                duration=durations, loop=0, optimize=True)
print("frames", len(frames), "plays for", round(sum(durations) / 1000, 2), "seconds")

# The slowed runs are the two movements: the morph, then the return.
runs, current = [], []
for frame, (_, _, rate) in zip(frames, meta):
    if rate < 1:
        current.append(frame)
    elif current:
        runs.append(current)
        current = []
if current:
    runs.append(current)
for label, run in zip(("morph", "return"), runs):
    width, height = run[0].size
    sheet = Image.new("RGB", (width * 3, height * 3), "white")
    for index, frame in enumerate(run[:9]):
        sheet.paste(frame, ((index % 3) * width, (index // 3) * height))
    sheet.save(os.path.join(out, "%s-stills-%s.png" % (title, label)))
