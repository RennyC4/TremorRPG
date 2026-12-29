#!/usr/bin/env python3
"""textures/tremor_shadow.png: the soft patch under everybody (scripts/tremor_shadow.shader): darkest under the feet, gone well before the edge"""
import os, numpy as np
from PIL import Image
y, x = np.mgrid[0:128, 0:128]; r = np.hypot(x - 63.5, y - 63.5) / 60; a = np.clip(1 - r, 0, 1); a = a * a * (3 - 2 * a); a = np.where(r < 1, .62 * a, 0)
Image.fromarray(np.dstack([np.zeros((128, 128, 3)), a * 255]).round().astype('u1'), 'RGBA').save(os.path.dirname(os.path.abspath(__file__)) + '/../../../textures/tremor_shadow.png', optimize=True)
