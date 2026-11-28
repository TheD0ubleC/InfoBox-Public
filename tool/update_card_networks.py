"""Download genuine payment-network artwork; runtime never requests these URLs."""
from pathlib import Path
from urllib.request import urlopen
import hashlib
import io
import re
import zipfile
import xml.etree.ElementTree as ET

ET.register_namespace('', 'http://www.w3.org/2000/svg')
ET.register_namespace('xlink', 'http://www.w3.org/1999/xlink')

ROOT = Path(__file__).resolve().parents[1]
DEST = ROOT / 'assets' / 'card_networks'
BASE = 'https://checkoutshopper-live.adyen.com/checkoutshopper/images/logos/'
AMEX = ('https://www.aexp-static.com/cdaas/one/statics/axp-static-assets/'
        '1.8.0/package/dist/img/logos/dls-logo-bluebox-solid.svg')
TRANSPARENT_SOURCES = {
    'jcb': 'https://www.global.jcb/en/common/images/svg/jcb_emblem.svg',
    'amex': AMEX.replace('dls-logo-bluebox-solid', 'dls-logo-stack'),
    'discover': 'https://www.discover.com/content/dam/discover/en_us/global/logos/discover-logo.svg',
}
UNIONPAY = ('https://www.unionpayintl.com/en/mediaCenter/brandCenter/'
            'artworkDownloadCenter/zip/RGB-en.zip')


def flutter_svg(data):
    """Inline simple SVG CSS declarations, retaining geometry and colors."""
    ET.register_namespace('', 'http://www.w3.org/2000/svg')
    root = ET.fromstring(data)
    styles = list(root.iter('{http://www.w3.org/2000/svg}style'))
    declarations = {}
    for style in styles:
        for cls, body in re.findall(r'\.([\w-]+)\s*\{([^}]+)\}', style.text or ''):
            declarations[cls] = dict(
                (key.strip(), value.strip()) for key, value in
                (entry.split(':', 1) for entry in body.split(';') if ':' in entry))
    for parent in root.iter():
        for child in list(parent):
            if child in styles:
                parent.remove(child)
    for element in root.iter():
        classes = element.attrib.get('class', '').split()
        for cls in classes:
            for key, value in declarations.get(cls, {}).items():
                element.set(key, value)
        if classes:
            del element.attrib['class']
    root.attrib.pop('preserveAspectRatio', None)
    return ET.tostring(root, encoding='utf-8') if styles else data


def bare_mark(data):
    """Remove only the verified full white canvas, never white logo details."""
    root = ET.fromstring(data)
    canvas = list(root)[0]
    assert canvas.attrib == {'fill': '#fff', 'd': 'M0 0h40v26H0z'}
    root.remove(canvas)
    return ET.tostring(root, encoding='utf-8')


def unionpay_mark(ai):
    # The official Illustrator file has a PDF-compatible vector layer. Crop to
    # its first three colored brand paths; the separate color-key legend stays
    # outside the clip. PyMuPDF is a development tool, never an app dependency.
    import pymupdf
    doc = pymupdf.open(stream=ai, filetype='pdf')
    page = doc[0]
    drawings = page.get_drawings()
    assert len(drawings) == 7
    crop = pymupdf.Rect(drawings[0]['rect'])
    for item in drawings[1:3]:
        crop |= item['rect']
    crop += (-1, -1, 1, 1)
    page.set_cropbox(crop)
    return page.get_svg_image().encode('utf-8')


def transparent_assets():
    for name in ('visa', 'mc'):
        (DEST / f'{name}-transparent.svg').write_bytes(
            bare_mark((DEST / f'{name}.svg').read_bytes()))
    for name, url in TRANSPARENT_SOURCES.items():
        data = urlopen(url, timeout=20).read().decode('utf-8', 'replace').encode('utf-8')
        (DEST / f'{name}-transparent.svg').write_bytes(flutter_svg(data))
    archive = zipfile.ZipFile(io.BytesIO(urlopen(UNIONPAY, timeout=20).read()))
    ai = archive.read(next(name for name in archive.namelist() if name.endswith('.ai')))
    (DEST / 'cup-transparent.svg').write_bytes(unionpay_mark(ai))


def main():
    DEST.mkdir(exist_ok=True)
    for name in ('visa', 'mc', 'jcb', 'amex', 'cup', 'discover'):
        data = urlopen(AMEX if name == 'amex' else BASE + name + '.svg', timeout=20).read()
        data = flutter_svg(data)
        root = ET.fromstring(data)
        assert root.tag == '{http://www.w3.org/2000/svg}svg'
        assert not any(e.tag.rsplit('}', 1)[-1] in
                       ('text', 'script', 'image', 'foreignObject')
                       for e in root.iter())
        (DEST / (name + '.svg')).write_bytes(data)
        print(name, hashlib.sha256(data).hexdigest())
    transparent_assets()


if __name__ == '__main__':
    main()
