import 'dart:io';

import 'package:infobox/core/contacts/site_icon.dart';

Future<void> main() async {
  await Directory('build/icon-review').create(recursive: true);
  for (final site in [
    'https://proton.me',
    'https://www.docomo.ne.jp',
    'https://www.fastmail.com',
  ]) {
    try {
      final bytes = await SiteIconService()
          .fetch(site)
          .timeout(const Duration(seconds: 25));
      final host = Uri.parse(site).host;
      await File('build/icon-review/$host.png').writeAsBytes(bytes);
      stdout.writeln('$host: ${bytes.length} bytes');
    } catch (_) {
      stdout.writeln('${Uri.parse(site).host}: fetch failed');
    }
  }
}
