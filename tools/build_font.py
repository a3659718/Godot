"""Rebuild assets/fonts/NotoSansTC-Game.ttf: a small subset of Noto Sans TC (SIL OFL) that contains
ASCII plus every Chinese character used in scripts/data/I18n.gd.

Run after adding Chinese text:
    pip install fonttools
    python tools/build_font.py path/to/NotoSansTC[wght].ttf

The full font: https://github.com/google/fonts/tree/main/ofl/notosanstc
"""
import os
import sys

from fontTools import subset
from fontTools.ttLib import TTFont
from fontTools.varLib import instancer

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
src = open(os.path.join(root, "scripts", "data", "I18n.gd"), encoding="utf-8").read()
chars = {c for c in src if ord(c) > 127} | {chr(c) for c in range(32, 127)}
chars |= set("，。、：；？！「」『』（）《》—…・％／＋－×★☆→←↑↓")

font = TTFont(sys.argv[1])
font = instancer.instantiateVariableFont(font, {"wght": 600})
opts = subset.Options()
opts.layout_features = ["*"]
opts.name_IDs = ["*"]
opts.notdef_outline = True
sub = subset.Subsetter(opts)
sub.populate(text="".join(sorted(chars)))
sub.subset(font)
out = os.path.join(root, "assets", "fonts", "NotoSansTC-Game.ttf")
font.save(out)
print(f"{len(chars)} characters -> {out} ({os.path.getsize(out)} bytes)")
