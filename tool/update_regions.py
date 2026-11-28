"""Refresh offline calling codes and translated names from upstream metadata."""
import json
from pathlib import Path
from urllib.request import urlopen
import xml.etree.ElementTree as ET
import time
import argparse

root = Path(__file__).resolve().parent.parent
phone = 'https://raw.githubusercontent.com/google/libphonenumber/master/resources/PhoneNumberMetadata.xml'
cldr = 'https://raw.githubusercontent.com/unicode-org/cldr-json/main/cldr-json/cldr-localenames-full/main/{}/territories.json'
parser = argparse.ArgumentParser()
parser.add_argument('--cache-dir', type=Path)
cache = parser.parse_args().cache_dir
def download(url):
    if cache:
        file = cache / ('phone-metadata.xml' if url == phone else 'zh-territories.json' if '/zh/' in url else 'en-territories.json')
        return file.read_bytes()
    for attempt in range(3):
        try:
            return urlopen(url, timeout=20).read()
        except OSError:
            if attempt == 2:
                raise
            time.sleep(1)
def names(locale):
    return json.loads(download(cldr.format(locale)))['main'][locale]['localeDisplayNames']['territories']
zh, en = names('zh'), names('en')
tree = ET.fromstring(download(phone))
rows = []
for t in tree.findall('.//territory'):
    code = t.attrib['id']
    if code == '001':
        continue
    rows.append((code, '+' + t.attrib['countryCode'], zh.get(code, code), en.get(code, code), t.attrib.get('nationalPrefix', '')))
rows.sort(key=lambda r: r[3])
def literal(s):
    return "'" + s.replace('\\', '\\\\').replace("'", "\\'").replace('$', '\\$') + "'"
out = '// Generated from Google libphonenumber and Unicode CLDR; see THIRD_PARTY.md.\n'
out += "import 'phone_number.dart';\n\nconst phoneRegions = <PhoneRegion>[\n"
for row in rows:
    out += '  PhoneRegion(' + ', '.join(map(literal, row)) + '),\n'
out += '];\n'
(root / 'lib/core/contacts/regions.dart').parent.mkdir(parents=True, exist_ok=True)
(root / 'lib/core/contacts/regions.dart').write_text(out, encoding='utf-8')
print(f'{len(rows)} regions generated')
