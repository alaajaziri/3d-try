"""Builds the detailed moon and renders it to ../../textures/moon.png.
Run: blender --background --python make_moon.py
"""
import os

HERE = os.path.dirname(os.path.abspath(__file__))
SCRIPT = os.path.join(HERE, "detailed", "make_moon.py")

with open(SCRIPT, "r", encoding="utf-8") as source:
    exec(compile(source.read(), SCRIPT, "exec"), {"__file__": SCRIPT, "__name__": "__main__"})
