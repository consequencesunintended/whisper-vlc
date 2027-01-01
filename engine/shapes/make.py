#!/usr/bin/env python3
"""Writes the shape of a model: python engine/shapes/make.py <ggml model> <shape file>

A shape is a model file without its weights and vocabulary, which "whisper-engine time"
fills with zeros. It takes just as long to run as the real one, and needs no download.
Format: again and again <uint32 n> <n bytes of the model file> <uint64 zeros to add>.
"""
import math
import struct
import sys

BLOCKS = {0: (1, 4), 1: (1, 2), 6: (32, 22), 8: (32, 34)}  # f32, f16, q5_0, q8_0: numbers per block, its bytes

with open(sys.argv[1], "rb") as f, open(sys.argv[2], "wb") as out:
    def put(head, zeros):
        out.write(struct.pack("<I", len(head)) + head + struct.pack("<Q", zeros))

    head = f.read(4 + 11 * 4 + 8)
    mels, ffts = struct.unpack("<2i", head[-8:])
    put(head, 4 * mels * ffts)  # the sound filters
    f.seek(4 * mels * ffts, 1)
    count = f.read(4)
    words = struct.unpack("<i", count)[0]
    put(count, 4 * words)  # as if each word had no letters
    for _ in range(words):
        f.seek(struct.unpack("<I", f.read(4))[0], 1)
    while start := f.read(12):
        dims, name, kind = struct.unpack("<3i", start)
        shape = f.read(4 * dims)
        per, size = BLOCKS[kind]
        zeros = math.prod(struct.unpack(f"<{dims}i", shape)) // per * size
        put(start + shape + f.read(name), zeros)
        f.seek(zeros, 1)
