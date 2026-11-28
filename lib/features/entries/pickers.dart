import 'package:flutter/cupertino.dart';

import '../../app/ui.dart';
import '../../core/contacts/phone_number.dart';
import '../../core/contacts/regions.dart';
import '../../core/contacts/email_presets.dart';
import 'country_flag.dart';
import 'email_logo.dart';

class RegionPicker extends StatefulWidget {
  const RegionPicker({super.key});
  @override
  State<RegionPicker> createState() => _RegionPickerState();
}

class _RegionPickerState extends State<RegionPicker> {
  String query = '';
  @override
  Widget build(BuildContext context) {
    const common = [
      'CN',
      'JP',
      'US',
      'GB',
      'HK',
      'MO',
      'TW',
      'SG',
      'CA',
      'AU',
      'DE',
      'FR',
    ];
    final regions = [
      ...common.map(PhoneParts.byIso),
      ...phoneRegions.where((r) => !common.contains(r.iso)),
    ].where((r) => r.matches(query)).toList();
    return CupertinoPageScaffold(
      backgroundColor: background(context),
      navigationBar: const CupertinoNavigationBar(
        previousPageTitle: '返回',
        middle: Text('国家或地区'),
      ),
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(20),
              child: CupertinoSearchTextField(
                placeholder: '国家、地区或区号',
                onChanged: (s) => setState(() => query = s),
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: regions.length,
                itemBuilder: (c, i) {
                  final r = regions[i];
                  return CupertinoListTile(
                    leading: CountryFlag(region: r, width: 24),
                    leadingSize: 28,
                    title: Text(r.name),
                    subtitle: Text(
                      r.englishName,
                      style: TextStyle(color: secondary(c), fontSize: 12),
                    ),
                    additionalInfo: Text(
                      r.dialCode,
                      style: const TextStyle(color: accent),
                    ),
                    onTap: () => Navigator.pop(c, r),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class EmailPresetPicker extends StatefulWidget {
  const EmailPresetPicker({super.key});
  @override
  State<EmailPresetPicker> createState() => _EmailPresetPickerState();
}

class _EmailPresetPickerState extends State<EmailPresetPicker> {
  String query = '';
  @override
  Widget build(BuildContext context) {
    final entries = emailPresets.where((p) => p.matches(query)).toList();
    return CupertinoPageScaffold(
      backgroundColor: background(context),
      navigationBar: const CupertinoNavigationBar(
        previousPageTitle: '返回',
        middle: Text('邮箱服务商'),
      ),
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(20),
              child: CupertinoSearchTextField(
                placeholder: '服务商或邮箱后缀',
                onChanged: (s) => setState(() => query = s),
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: entries.length + 1,
                itemBuilder: (c, i) {
                  if (i == entries.length) {
                    return ActionRow(
                      '自定义',
                      onTap: () =>
                          Navigator.pop(c, const EmailPreset('', [], '')),
                    );
                  }
                  final p = entries[i];
                  final logo = p.logoAsset;
                  return CupertinoListTile(
                    leadingSize: 34,
                    leading: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: SizedBox.square(
                        dimension: 34,
                        child: logo == null
                            ? const Icon(CupertinoIcons.envelope, color: accent)
                            : EmailLogo(logo),
                      ),
                    ),
                    title: Text(p.name),
                    subtitle: Text(
                      p.domains.map((d) => '@$d').join('  '),
                      maxLines: 2,
                      style: TextStyle(fontSize: 12, color: secondary(c)),
                    ),
                    trailing: const CupertinoListTileChevron(),
                    onTap: () => Navigator.pop(c, p),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
