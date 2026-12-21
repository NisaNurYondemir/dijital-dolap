"""Elle etiketleme icin numarali temas sayfalari uretir.
python make_sheets.py <cikti_klasoru> <prefix> <gorsel1> <gorsel2> ...  (veya --list dosya.txt)"""
import sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

def main():
    out = Path(sys.argv[1]); prefix = sys.argv[2]
    args = sys.argv[3:]
    if args[0] == "--list":
        files = [l.strip() for l in open(args[1], encoding="utf-8") if l.strip()]
    else:
        files = args
    cols, rows, cell = 6, 5, 230
    per = cols * rows
    font = ImageFont.load_default(size=26)
    for s in range(0, len(files), per):
        sheet = Image.new("RGB", (cols * cell, rows * cell), "white")
        d = ImageDraw.Draw(sheet)
        for i, f in enumerate(files[s:s + per]):
            im = Image.open(f).convert("RGB"); im.thumbnail((cell - 6, cell - 6))
            x, y = (i % cols) * cell, (i // cols) * cell
            sheet.paste(im, (x + 3, y + 3))
            d.rectangle([x, y, x + 44, y + 30], fill="yellow")
            d.text((x + 3, y + 1), str(s + i), fill="black", font=font)
        sheet.save(out / f"{prefix}_{s // per:02d}.jpg", quality=85)

main()
