#!/usr/bin/env python3
"""gs2png.py [-z ZOOM] FILE.gs... -- 32K of Super Hi-Res screen memory
($E1/2000: 200 lines of 160 bytes, the SCBs, 16 palettes) as FILE.png, with
a television's shape (a pixel 1 x 1.2) when ZOOM is 3 or more."""
import sys

from PIL import Image


def picture(data):
    img = Image.new("RGB", (320, 200))
    pixels = img.load()
    for ypos in range(200):
        pal_at = 0x7E00 + (data[0x7D00 + ypos] & 15) * 32
        pal = [((data[pal_at + 2 * num + 1] & 15) * 17, (data[pal_at + 2 * num] >> 4) * 17, (data[pal_at + 2 * num] & 15) * 17) for num in range(16)]
        for xpos in range(160):
            byte = data[ypos * 160 + xpos]
            pixels[2 * xpos, ypos] = pal[byte >> 4]
            pixels[2 * xpos + 1, ypos] = pal[byte & 15]
    return img


def main():
    args, zoom = sys.argv[1:], 3
    if args[:1] == ["-z"]:
        zoom, args = int(args[1]), args[2:]
    for name in args:
        img = picture(open(name, "rb").read())
        img.resize((320 * zoom, int(200 * zoom * (1.2 if zoom >= 3 else 1))), Image.NEAREST).save(name[:-3] + ".png")


if __name__ == "__main__":
    main()
