import '../models.dart';

class EmailPreset {
  const EmailPreset(this.name, this.domains, this.site);
  final String name, site;
  final List<String> domains;
  String get id => domains.isEmpty ? '' : domains.first;
  String? get logoAsset => emailLogoAsset(id);
  bool matches(String query) => '$name ${domains.join(' ')}'
      .toLowerCase()
      .contains(query.trim().toLowerCase());
  String address(String input, [String? domain]) {
    final local = input.trim().split('@').first;
    return '$local@${domain ?? domains.first}';
  }
}

const emailPresets = [
  EmailPreset('Gmail', ['gmail.com'], 'https://mail.google.com'),
  EmailPreset('Outlook', [
    'outlook.com',
    'hotmail.com',
    'live.com',
    'outlook.jp',
  ], 'https://outlook.live.com'),
  EmailPreset('iCloud', [
    'icloud.com',
    'me.com',
    'mac.com',
  ], 'https://www.icloud.com'),
  EmailPreset('QQ 邮箱', [
    'qq.com',
    'foxmail.com',
    'vip.qq.com',
  ], 'https://mail.qq.com'),
  EmailPreset('网易邮箱', [
    '163.com',
    '126.com',
    'yeah.net',
    'vip.163.com',
  ], 'https://mail.163.com'),
  EmailPreset('Yahoo', [
    'yahoo.com',
    'yahoo.co.jp',
    'ymail.com',
  ], 'https://mail.yahoo.com'),
  EmailPreset('Proton Mail', [
    'proton.me',
    'protonmail.com',
    'pm.me',
  ], 'https://proton.me'),
  EmailPreset('Tuta', [
    'tuta.com',
    'tutanota.com',
    'tutanota.de',
  ], 'https://tuta.com'),
  EmailPreset('Fastmail', [
    'fastmail.com',
    'fastmail.fm',
  ], 'https://www.fastmail.com'),
  EmailPreset('Zoho Mail', [
    'zoho.com',
    'zohomail.com',
  ], 'https://www.zoho.com'),
  EmailPreset('GMX', ['gmx.com', 'gmx.de'], 'https://www.gmx.com'),
  EmailPreset('Yandex', [
    'yandex.com',
    'yandex.ru',
    'ya.ru',
  ], 'https://mail.yandex.com'),
  EmailPreset('Mail.ru', [
    'mail.ru',
    'inbox.ru',
    'bk.ru',
    'list.ru',
  ], 'https://mail.ru'),
  EmailPreset('AOL', ['aol.com'], 'https://mail.aol.com'),
  EmailPreset('Mail.com', ['mail.com', 'email.com'], 'https://www.mail.com'),
  EmailPreset('HEY', ['hey.com'], 'https://www.hey.com'),
  EmailPreset('NAVER', ['naver.com'], 'https://mail.naver.com'),
  EmailPreset('Daum', ['daum.net', 'hanmail.net'], 'https://mail.daum.net'),
  EmailPreset('搜狐邮箱', ['sohu.com'], 'https://mail.sohu.com'),
  EmailPreset('新浪邮箱', ['sina.com', 'sina.cn'], 'https://mail.sina.com.cn'),
  EmailPreset('139 邮箱', ['139.com'], 'https://mail.139.com'),
  EmailPreset('189 邮箱', ['189.cn'], 'https://webmail.189.cn'),
  EmailPreset('21CN', ['21cn.com'], 'https://mail.21cn.com'),
  EmailPreset('阿里邮箱', ['aliyun.com'], 'https://mail.aliyun.com'),
  EmailPreset('教育 / 工作邮箱', ['example.edu', 'example.com'], ''),
];

String? emailLogoAsset(String id) {
  final filename = const {
    'gmail.com': 'gmail.svg',
    'outlook.com': 'outlook.svg',
    'icloud.com': 'icloud.png',
    'qq.com': 'qq.png',
    '163.com': 'netease.png',
    'yahoo.com': 'yahoo.png',
    'proton.me': 'proton.svg',
    'tuta.com': 'tuta.svg',
    'fastmail.com': 'fastmail.svg',
    'zoho.com': 'zoho.svg',
    'gmx.com': 'gmx.png',
    'yandex.com': 'yandex.png',
    'mail.ru': 'mailru.png',
    'aol.com': 'aol.png',
    'mail.com': 'mailcom.png',
    'hey.com': 'hey.png',
    'naver.com': 'naver.png',
    'daum.net': 'daum.png',
    'sohu.com': 'sohu.png',
    'sina.com': 'sina.png',
    '139.com': '139.png',
    '189.cn': '189.png',
    '21cn.com': '21cn.png',
    'aliyun.com': 'ali.png',
  }[id];
  return filename == null ? null : 'assets/email_providers/$filename';
}

String emailLogoId(VaultEntry? entry) {
  if (entry == null || entry.kind != EntryKind.email) return '';
  final saved = entry.fields['presetLogo'];
  if (saved != null) return saved;
  // Presets saved by older builds had a name and address but no explicit ID.
  final preset = presetForAddress(entry.value('address'));
  return preset != null && preset.name == entry.value('provider')
      ? preset.id
      : '';
}

EmailPreset? presetForAddress(String address) {
  final domain = address.trim().toLowerCase().split('@').last;
  for (final p in emailPresets) {
    if (p.domains.contains(domain)) return p;
  }
  return null;
}
