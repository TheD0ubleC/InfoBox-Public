import 'dart:typed_data';

import '../core/models.dart';
import '../core/card_design.dart';
import '../core/contacts/phone_number.dart';
import '../core/contacts/site_icon.dart';

Vault buildDemoVault({Map<String, Uint8List> icons = const {}}) {
  final entries = <VaultEntry>[], assets = <String, Uint8List>{};
  VaultEntry attach(VaultEntry e, String site) {
    final icon = icons[site];
    if (icon == null) return e;
    final id = uuid.v4();
    assets[id] = icon;
    return e.edit(imageId: id, fields: {...e.fields, 'iconSource': site});
  }

  final phoneSpecs = [
    ('日本 eSIM', 'JP', 'NTT docomo', 'https://www.docomo.ne.jp', 6),
    ('英国保号卡', 'GB', 'giffgaff', 'https://www.giffgaff.com', 25),
    ('备用号码', 'CN', '中国移动', 'https://www.10086.cn', -2),
  ];
  final phoneIds = <String>[];
  for (var i = 0; i < phoneSpecs.length; i++) {
    final (name, iso, carrier, site, days) = phoneSpecs[i];
    final region = PhoneParts.byIso(iso),
        national = List.filled(i == 2 ? 11 : 10, '0').join();
    final e = attach(
      VaultEntry.create(EntryKind.phone, {
        'name': name,
        'number': PhoneParts(region, national).international,
        'nationalNumber': national,
        'countryCode': iso,
        'country': region.name,
        'dialCode': region.dialCode,
        'carrier': carrier,
        'underlyingNetwork': i == 1 ? 'O2' : carrier,
        'sim': i == 0 ? 'eSIM' : 'SIM',
        'website': site,
        'deadlineMode': 'auto',
        'cycle': '90',
        'lastAction': dateText(addCalendarDays(DateTime.now(), days - 90)),
        'reminders': 'on',
        if (i == 0) 'plan': '旅行数据套餐',
      }),
      site,
    );
    entries.add(e);
    phoneIds.add(e.id);
  }
  final emailSpecs = [
    ('个人邮箱', 'Gmail', 'https://mail.google.com', 'personal'),
    ('旅行邮箱', 'Proton Mail', 'https://proton.me', 'travel'),
    ('工作邮箱', 'Fastmail', 'https://www.fastmail.com', 'work'),
  ];
  final emailIds = <String>[];
  for (var i = 0; i < emailSpecs.length; i++) {
    final (name, provider, site, local) = emailSpecs[i];
    final e = attach(
      VaultEntry.create(EntryKind.email, {
        'name': name,
        'provider': provider,
        'address': '$local@example.invalid',
        'website': site,
      }).edit(links: [phoneIds[i]]),
      site,
    );
    entries.add(e);
    emailIds.add(e.id);
  }
  for (var i = 0; i < 3; i++) {
    // Deliberately generated only at runtime; no sample card number in source.
    final number = List.generate(
      16,
      (j) => j == 0 ? '${[4, 5, 3][i]}' : '${(i * 3 + j) % 10}',
    ).join();
    var d = CardDesign.preset(i).copy(
      background: [0xff233a52, 0xffe9e2d2, 0xff514360][i],
      lightText: i != 1,
    );
    if (i == 1) d = d.update(d.element(CardField.holder).copy(visible: false));
    entries.add(
      VaultEntry.create(EntryKind.card, {
        'name': ['旅行信用卡', '日常借记卡', '备用预付卡'][i],
        'bank': ['旅行银行', '生活银行', '环球金融'][i],
        'network': ['Visa', 'Mastercard', 'JCB'][i],
        'number': number,
        'holder': 'ALEX EXAMPLE',
        'expiry': ['12/30', '06/29', '09/31'][i],
        'cvv': List.generate(3, (j) => '${(i + j) % 10}').join(),
        'country': ['日本', '中国', '英国'][i],
        'cardType': ['信用卡', '借记卡', '预付卡'][i],
        'cardDesign': d.encode(),
      }).edit(links: [emailIds[i], phoneIds[i]]),
    );
  }
  entries.sort((a, b) => a.kind.index.compareTo(b.kind.index));
  return Vault(entries: entries, assets: assets);
}

Future<Vault> demoVaultWithIcons() async {
  final sites = buildDemoVault().active
      .where((e) => e.kind != EntryKind.card)
      .map((e) => e.value('website'))
      .toSet();
  final results = await Future.wait(
    sites.map((site) async {
      try {
        return MapEntry(
          site,
          await SiteIconService()
              .fetch(site)
              .timeout(const Duration(seconds: 25)),
        );
      } catch (_) {
        return null;
      }
    }),
  );
  return buildDemoVault(
    icons: Map.fromEntries(results.whereType<MapEntry<String, Uint8List>>()),
  );
}
