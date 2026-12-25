#!/usr/bin/env python3
"""scan.py <folder with name-1.png ...> <name> <degrees>: a PDF that is only pictures, turned and a little grey."""
import glob, json, random, sys
from PIL import Image, ImageChops, ImageFilter
d, name, deg = sys.argv[1], sys.argv[2], float(sys.argv[3]); out = []
random.seed(7)
for n in range(1, 1 + len(glob.glob('%s/%s-*.png' % (d, name)))):
    im = Image.open('%s/%s-%d.png' % (d, name, n)).convert('L'); w, h = im.size
    im = im.rotate(deg if n % 2 else -deg, Image.BICUBIC, fillcolor=255).filter(ImageFilter.GaussianBlur(.6))
    im = im.point(lambda v: int(38 + v * (232 - 38) / 255))
    noise = Image.frombytes('L', (w // 2, h // 2), bytes(max(0, min(255, int(random.gauss(128, 9)))) for _ in range((w // 2) * (h // 2)))).resize((w, h), Image.BILINEAR)
    im = ImageChops.add(im, noise, 1, -128)
    out.append(im)
out[0].save(name + '-scan.pdf', save_all=True, append_images=out[1:], resolution=200, quality=62, title='')
a = json.load(open(name + '.json')); a['paper'] = name + '-scan'; a['scan'] = 'picture of %s.pdf, turned by %s degrees' % (name, deg)
json.dump(a, open(name + '-scan.json', 'w'), ensure_ascii=False, indent=1); open(name + '-scan.json', 'a').write('\n')
