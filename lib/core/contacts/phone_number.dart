import '../models.dart';
import 'regions.dart';

class PhoneRegion {
  const PhoneRegion(
    this.iso,
    this.dialCode,
    this.name,
    this.englishName, [
    this.nationalPrefix = '',
  ]);
  final String iso, dialCode, name, englishName, nationalPrefix;
  bool matches(String query) {
    final q = query.trim().toLowerCase();
    return '$iso $dialCode $name $englishName'.toLowerCase().contains(q);
  }
}

String phoneDigits(String text) => text.replaceAll(RegExp(r'\D'), '');

class PhoneParts {
  const PhoneParts(this.region, this.national);
  final PhoneRegion region;
  final String national;
  String get dialingNational =>
      region.nationalPrefix == '0' && national.startsWith('0')
      ? national.substring(1)
      : national;
  String get international => '${region.dialCode}$dialingNational';
  String get display => '${region.dialCode} $dialingNational';
  static PhoneRegion byIso(String code) => phoneRegions.firstWhere(
    (r) => r.iso == code.trim().toUpperCase(),
    orElse: () => phoneRegions.firstWhere((r) => r.iso == 'CN'),
  );
  static PhoneRegion? knownRegion(VaultEntry entry) {
    final iso = entry.value('countryCode');
    if (iso.isNotEmpty) {
      for (final region in phoneRegions) {
        if (region.iso == iso.toUpperCase()) return region;
      }
      return null;
    }
    final name = entry.value('country');
    for (final region in phoneRegions) {
      if (name == region.name || name == region.englishName) return region;
    }
    final raw = entry.value('number').trim();
    if (!raw.startsWith('+') && !raw.startsWith('00')) return null;
    final full = raw.startsWith('00')
        ? phoneDigits(raw).substring(2)
        : phoneDigits(raw);
    final matches =
        phoneRegions
            .where((r) => full.startsWith(r.dialCode.substring(1)))
            .toList()
          ..sort((a, b) => b.dialCode.length.compareTo(a.dialCode.length));
    if (matches.isEmpty) return null;
    final longest = matches.first.dialCode;
    final candidates = matches.where((r) => r.dialCode == longest).toList();
    return candidates.length == 1 ? candidates.single : null;
  }

  factory PhoneParts.parse(String input, {PhoneRegion? preferred}) {
    final fallback = preferred ?? byIso('CN');
    final raw = input.trim();
    final digits = phoneDigits(raw);
    if (!raw.startsWith('+') && !raw.startsWith('00')) {
      return PhoneParts(fallback, digits);
    }
    final full = raw.startsWith('00') ? digits.substring(2) : digits;
    final matches =
        phoneRegions
            .where((r) => full.startsWith(r.dialCode.substring(1)))
            .toList()
          ..sort((a, b) => b.dialCode.length.compareTo(a.dialCode.length));
    if (matches.isEmpty) return PhoneParts(fallback, digits);
    final longest = matches.first.dialCode;
    final candidates = matches.where((r) => r.dialCode == longest);
    final region = candidates.firstWhere(
      (r) => r.iso == fallback.iso,
      orElse: () => candidates.firstWhere(
        (r) => r.iso == 'US',
        orElse: () => candidates.first,
      ),
    );
    return PhoneParts(region, full.substring(region.dialCode.length - 1));
  }
  factory PhoneParts.fromEntry(VaultEntry entry) {
    final iso = entry.value('countryCode');
    final named = phoneRegions.where(
      (r) =>
          r.name == entry.value('country') ||
          r.englishName == entry.value('country'),
    );
    final preferred = iso.isNotEmpty
        ? byIso(iso)
        : named.isNotEmpty
        ? named.first
        : null;
    if (entry.value('nationalNumber').isNotEmpty) {
      return PhoneParts(
        preferred ?? byIso('CN'),
        phoneDigits(entry.value('nationalNumber')),
      );
    }
    return PhoneParts.parse(entry.value('number'), preferred: preferred);
  }
}

String displayPhoneNumber(VaultEntry entry) {
  if (PhoneParts.knownRegion(entry) != null) {
    return PhoneParts.fromEntry(entry).display;
  }
  final raw = entry.value('number').trim();
  if (raw.startsWith('+') &&
      phoneRegions.any(
        (r) => phoneDigits(raw).startsWith(r.dialCode.substring(1)),
      )) {
    return PhoneParts.parse(raw).display;
  }
  return raw;
}

String displayPhoneTitle(VaultEntry entry) =>
    entry.value('name').isEmpty ? displayPhoneNumber(entry) : entry.title;
