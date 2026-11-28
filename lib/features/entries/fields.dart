import '../../core/models.dart';

class FieldSpec {
  const FieldSpec(
    this.key,
    this.label, {
    this.required = false,
    this.hint = '',
    this.secret = false,
    this.multiline = false,
    this.choices,
  });
  final String key, label, hint;
  final bool required, secret, multiline;
  final List<String>? choices;
}

const commonNotes = FieldSpec('notes', '备注', multiline: true);
List<FieldSpec> fieldsFor(EntryKind kind) => switch (kind) {
  EntryKind.card => const [
    FieldSpec('name', '名称', required: true),
    FieldSpec('bank', '发卡机构', required: true),
    FieldSpec(
      'network',
      '卡组织',
      choices: ['Visa', 'Mastercard', 'JCB', 'Amex', '银联', 'Discover', '其他'],
    ),
    FieldSpec('number', '卡号', required: true, secret: true),
    FieldSpec('holder', '持卡人'),
    FieldSpec('expiry', '有效期', hint: 'MM/YY'),
    FieldSpec('cvv', 'CVV / CVC', secret: true),
    FieldSpec('country', '国家或地区'),
    FieldSpec('cardType', '卡类型', choices: ['信用卡', '借记卡', '预付卡', '其他']),
    commonNotes,
  ],
  EntryKind.email => const [
    FieldSpec('website', '站点链接', hint: 'https://'),
    FieldSpec('address', '邮箱地址', required: true),
    FieldSpec('provider', '服务商', required: true),
    FieldSpec('name', '名称'),
    FieldSpec('recovery', '恢复邮箱'),
    FieldSpec('linkedPhone', '关联手机号'),
    commonNotes,
  ],
  EntryKind.phone => const [
    FieldSpec('website', '站点链接', hint: 'https://'),
    FieldSpec('number', '手机号码', required: true),
    FieldSpec('country', '国家或地区', required: true),
    FieldSpec('carrier', '运营商品牌', required: true),
    FieldSpec('underlyingNetwork', '底层网络'),
    FieldSpec('name', '名称'),
    FieldSpec('sim', 'SIM 类型', choices: ['SIM', 'eSIM']),
    FieldSpec('plan', '套餐名称'),
    FieldSpec('planExpiry', '到期日期', hint: 'YYYY-MM-DD'),
    FieldSpec('lastAction', '上次保号', hint: 'YYYY-MM-DD'),
    FieldSpec('cycle', '周期（天）', hint: '90'),
    FieldSpec('deadline', '截止日期', hint: 'YYYY-MM-DD'),
    commonNotes,
  ],
};
String kindLabel(EntryKind kind) => switch (kind) {
  EntryKind.card => '银行卡',
  EntryKind.email => '邮箱',
  EntryKind.phone => '手机号',
};
String? validateFields(EntryKind kind, Map<String, String> values) {
  for (final f in fieldsFor(kind)) {
    final v = values[f.key] ?? '';
    if (f.required && v.isEmpty) return '请填写${f.label}';
    if (v.length > 20000) return '${f.label}过长';
    if (['lastAction', 'deadline', 'planExpiry'].contains(f.key) &&
        v.isNotEmpty &&
        parseDate(v) == null) {
      return '${f.label}需为有效的 YYYY-MM-DD 日期';
    }
  }
  if (kind == EntryKind.card) {
    final number = (values['number'] ?? '').replaceAll(RegExp(r'[\s-]'), '');
    if (!RegExp(r'^\d{12,19}$').hasMatch(number)) return '卡号需为 12–19 位数字';
    final cvv = values['cvv'] ?? '';
    if (cvv.isNotEmpty && !RegExp(r'^\d{3,4}$').hasMatch(cvv)) {
      return 'CVV / CVC 需为 3–4 位数字';
    }
    final expiry = values['expiry'] ?? '';
    if (expiry.isNotEmpty &&
        !RegExp(r'^(0[1-9]|1[0-2])/\d{2}$').hasMatch(expiry)) {
      return '有效期格式为 MM/YY';
    }
  }
  if (kind == EntryKind.email) {
    for (final k in ['address', 'recovery']) {
      final v = values[k] ?? '';
      if (v.isNotEmpty && !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(v)) {
        return '请输入有效的邮箱地址';
      }
    }
  }
  if (kind == EntryKind.phone) {
    if (!RegExp(r'^\+?[0-9 ()-]{5,24}$').hasMatch(values['number'] ?? '')) {
      return '请输入有效的手机号码';
    }
    final cycle = values['cycle'] ?? '';
    if (cycle.isNotEmpty &&
        ((int.tryParse(cycle) ?? 0) < 1 || (int.tryParse(cycle) ?? 0) > 3650)) {
      return '保号周期需为 1–3650 天';
    }
    if (values['deadlineMode'] == 'auto' &&
        (parseDate(values['lastAction']) == null || cycle.isEmpty)) {
      return '自动计算需要最后操作日期和保号周期';
    }
  }
  return null;
}
