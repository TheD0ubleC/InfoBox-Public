from pathlib import Path
import re
import zipfile
import xml.etree.ElementTree as ET

root = Path(__file__).resolve().parent.parent
codes = re.findall(r"PhoneRegion\(\s*'([A-Z]{2})'", (root / 'lib/core/contacts/regions.dart').read_text(encoding='utf-8'))
target = root / 'assets/flags'
target.mkdir(parents=True, exist_ok=True)
with zipfile.ZipFile(root / 'build/flag-icons.zip') as archive:
    prefix = archive.namelist()[0].split('/')[0]
    aliases = {'AC': 'sh-ac', 'TA': 'sh-ta'}
    missing = [code for code in codes if f'{prefix}/flags/4x3/{aliases.get(code, code.lower())}.svg' not in archive.namelist()]
    if missing:
        print('Missing:', missing)
        print([name for name in archive.namelist() if '/4x3/sh' in name])
        raise SystemExit(1)
    for code in codes:
        asset = f'{prefix}/flags/4x3/{aliases.get(code, code.lower())}.svg'
        # Extract only verified filenames into the intended asset directory.
        (target / f'{code.lower()}.svg').write_bytes(archive.read(asset))
    (root / 'assets/licenses/flag-icons.txt').write_bytes(archive.read(f'{prefix}/LICENSE'))
# flutter_svg does not support SVG markers. Expand the US asset's marker
# instances using the original star path and its exact original vertex positions.
svg = 'http://www.w3.org/2000/svg'
ET.register_namespace('', svg)
us = ET.fromstring((target / 'us.svg').read_bytes())
marker = us.find(f'{{{svg}}}marker')
if marker is not None:
    star = marker.find(f'{{{svg}}}path')
    star.set('id', marker.attrib['id'])
    defs = ET.Element(f'{{{svg}}}defs')
    defs.append(star)
    us.remove(marker)
    us.insert(0, defs)
    for node in list(us):
        if 'marker-mid' in node.attrib:
            us.remove(node)
    for row, y in enumerate([11, 37, 63, 89, 115, 141, 166, 192, 218]):
        for x in ([16, 77, 138, 199, 260, 320] if row % 2 == 0 else [47, 108, 169, 229, 290]):
            ET.SubElement(us, f'{{{svg}}}use', {'href': '#us-a', 'x': str(x), 'y': str(y)})
    (target / 'us.svg').write_bytes(ET.tostring(us, encoding='utf-8'))
print(f'Imported {len(codes)} SVG flags ({sum(p.stat().st_size for p in target.glob("*.svg"))} bytes)')
