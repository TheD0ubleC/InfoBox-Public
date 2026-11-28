import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:infobox/core/card_design.dart';
import 'package:infobox/core/contacts/email_presets.dart';
import 'package:infobox/core/contacts/phone_number.dart';
import 'package:infobox/core/contacts/regions.dart';
import 'package:infobox/core/contacts/site_icon.dart';
import 'package:infobox/core/models.dart';

class FakeSite implements SiteTransport {
  final pages = <String, SiteResponse>{};
  final requests = <Uri>[];
  @override
  Future<SiteResponse> get(Uri uri, int limit) async {
    requests.add(uri);
    final page = pages[uri.toString()];
    if (page == null) throw const FormatException('missing fixture');
    if (page.bytes.length > limit) throw const FormatException('too large');
    return page;
  }
}

void main() {
  test(
    'calling code catalog supports shared codes, translations and searching',
    () {
      expect(phoneRegions.length, greaterThan(240));
      expect(
        phoneRegions.map((r) => r.iso).toSet().length,
        phoneRegions.length,
      );
      expect(PhoneParts.byIso('JP').dialCode, '+81');
      expect(PhoneParts.byIso('CN').matches('中国'), true);
      expect(phoneRegions.where((r) => r.matches('+44')), isNotEmpty);
      expect(
        PhoneParts.parse(
          '+1 (202) 555-0123',
          preferred: PhoneParts.byIso('CA'),
        ).region.iso,
        'CA',
      );
      expect(
        PhoneParts.parse('0044 7700 900123').international,
        '+447700900123',
      );
    },
  );
  test('national copy keeps user digits, strips calling code for old records and preserves trunk zeros', () {
    final legacy = VaultEntry.create(EntryKind.phone, {
      'number': '+81 90-0000-0000',
      'country': '日本',
    });
    expect(PhoneParts.fromEntry(legacy).national, '9000000000');
    final current = legacy.edit(
      fields: {
        'number': '+819000000000',
        'countryCode': 'JP',
        'nationalNumber': '09000000000',
      },
    );
    expect(PhoneParts.fromEntry(current).national, '09000000000');
    expect(PhoneParts.fromEntry(current).international, '+819000000000');
    expect(
      PhoneParts(PhoneParts.byIso('IT'), '012345').international,
      '+39012345',
    );
  });
  test('email presets preserve local part and offer aliases without automatic fetch', () {
    expect(emailPresets.length, greaterThanOrEqualTo(25));
    final outlook = emailPresets.firstWhere((p) => p.name == 'Outlook');
    expect(
      outlook.address('local@old.invalid', 'hotmail.com'),
      'local@hotmail.com',
    );
    expect(outlook.address('local'), 'local@outlook.com');
    expect(presetForAddress('local@pm.me')?.name, 'Proton Mail');
    expect(presetForAddress('local@private.invalid'), isNull);
  });
  test('middle eight digits are masked for all supported lengths', () {
    for (final n in [12, 15, 16, 19]) {
      final number = List.generate(n, (i) => '${i % 10}').join();
      final text = maskedCardNumber(number).replaceAll(' ', '');
      expect('•'.allMatches(text).length, 8);
      expect(text.length, n);
      expect(
        text.substring(0, (n - 8) ~/ 2),
        number.substring(0, (n - 8) ~/ 2),
      );
      expect(text, isNot(number));
    }
  });
  test(
    'card layout round trips all visibility, position, size and style settings',
    () {
      for (var i = 0; i < 3; i++) {
        final d = CardDesign.preset(i);
        expect(CardDesign.decode(d.encode()).encode(), d.encode());
      }
      final d = const CardDesign()
          .update(
            const CardElement(
              CardField.bank,
              visible: false,
              x: .3,
              y: .4,
              width: .5,
              fontSize: 22,
            ),
          )
          .copy(background: 0xffe5e9ef, lightText: false);
      final loaded = CardDesign.decode(d.encode());
      expect(loaded.element(CardField.bank).visible, false);
      expect(loaded.element(CardField.bank).x, .3);
      expect(loaded.lightText, false);
      expect(loaded.resolvedTextColor, CardDesign.darkInk);
      final custom = loaded.copy(background: 0xff124579, textColor: 0xffffbe77);
      final saved = CardDesign.decode(
        custom.update(custom.element(CardField.bank).copy(y: .5)).encode(),
      );
      expect(saved.background, 0xff124579);
      expect(saved.resolvedTextColor, 0xffffbe77);
      expect(
        saved.copy(lightText: true).resolvedTextColor,
        CardDesign.lightInk,
      );
      final badColor = jsonDecode(custom.encode()) as Map;
      badColor['textColor'] = 0x00123456;
      expect(
        () => CardDesign.decode(jsonEncode(badColor)),
        throwsFormatException,
      );
      final j = jsonDecode(d.encode()) as Map;
      j['elements'][0]['x'] = 2;
      expect(() => CardDesign.decode(jsonEncode(j)), throwsFormatException);
      final e = VaultEntry.create(EntryKind.card, {'cardDesign': d.encode()});
      expect(VaultEntry.fromJson(e.toJson()).value('cardDesign'), d.encode());
      expect(
        () => VaultEntry.fromJson(
          e.edit(fields: {'cardDesign': jsonEncode(j)}).toJson(),
        ),
        throwsFormatException,
      );
    },
  );
  test('favicon discovery uses relative URLs, document base, sizes and same-site fallback', () {
    final urls = iconCandidates(
      Uri.parse('https://example.com/path/page'),
      '<base href="/static/"><link REL="shortcut ICON" href="small.ico" sizes="16x16"><link rel="apple-touch-icon" href="logo.png"><link rel="icon" type="image/svg+xml" href="logo.svg"><link rel="icon" href="http://insecure.invalid/x.png">',
    );
    expect(urls.first.toString(), 'https://example.com/static/logo.png');
    expect(
      urls.map((u) => u.toString()),
      contains('https://example.com/static/small.ico'),
    );
    expect(urls.every((u) => u.scheme == 'https'), true);
    expect(urls.any((u) => u.path.endsWith('.svg')), false);
  });
  test('site icon fetch downloads and normalizes PNG and ICO without third-party aggregators', () async {
    final site = FakeSite(), uri = Uri.parse('https://example.com');
    final icon = img.Image(width: 16, height: 16);
    site.pages[uri.toString()] = SiteResponse(
      uri,
      Uint8List.fromList(utf8.encode('<link rel="icon" href="/brand.ico">')),
      'text/html',
    );
    site.pages['https://example.com/brand.ico'] = SiteResponse(
      uri.resolve('/brand.ico'),
      Uint8List.fromList(img.encodeIco(icon)),
      'image/x-icon',
    );
    final bytes = await SiteIconService(transport: site).fetch(uri.toString());
    expect(img.decodePng(bytes)?.width, 16);
    expect(site.requests.every((u) => u.host == 'example.com'), true);
    expect(normalizeIcon(Uint8List.fromList(img.encodePng(icon))), isNotEmpty);
  });
  test('failed fetch does not fabricate a logo and invalid URL schemes fail closed', () async {
    for (final url in [
      'http://example.com',
      'https://user:secret@example.com',
      'file:///private',
      'https://127.0.0.1',
      'https://localhost',
    ]) {
      expect(() => siteUri(url), throwsFormatException);
    }
    await expectLater(
      SiteIconService(transport: FakeSite()).fetch('https://example.com'),
      throwsFormatException,
    );
    expect(() => normalizeIcon(Uint8List(10)), throwsFormatException);
  });
}
