import 'dart:convert';

enum CardField { number, bank, network, holder, expiry }

enum CardTypeface { sans, serif, mono }

enum CardLogoStyle { transparent, original, rounded, outlined }

extension CardLogoStyleInfo on CardLogoStyle {
  String get label => switch (this) {
    CardLogoStyle.transparent => '透明',
    CardLogoStyle.original => '原标',
    CardLogoStyle.rounded => '圆角',
    CardLogoStyle.outlined => '描边',
  };
}

extension CardTypefaceInfo on CardTypeface {
  String get label => switch (this) {
    CardTypeface.sans => '无衬线',
    CardTypeface.serif => '宋体',
    CardTypeface.mono => '等宽',
  };
  String get family => switch (this) {
    CardTypeface.sans => 'InfoBox Sans',
    CardTypeface.serif => 'InfoBox Serif',
    CardTypeface.mono => 'InfoBox Mono',
  };
}

CardTypeface _typeface(String name) => switch (name) {
  'sans' => CardTypeface.sans,
  'serif' => CardTypeface.serif,
  'mono' => CardTypeface.mono,
  _ => throw const FormatException('不支持的卡面字体'),
};

String cardFieldLabel(CardField field) => switch (field) {
  CardField.number => '卡号',
  CardField.bank => '发卡机构',
  CardField.network => '卡组织',
  CardField.holder => '持卡人',
  CardField.expiry => '有效期',
};
String maskedCardNumber(String input) {
  final digits = input.replaceAll(RegExp(r'\D'), '');
  if (digits.isEmpty) return '•••• •••• •••• ••••';
  final hidden = digits.length < 8 ? digits.length : 8;
  final start = (digits.length - hidden) ~/ 2;
  return groupCardDigits(
    '${digits.substring(0, start)}${'•' * hidden}${digits.substring(start + hidden)}',
  );
}

String groupCardDigits(String text) => [
  for (var i = 0; i < text.length; i += 4)
    text.substring(i, (i + 4).clamp(0, text.length)),
].join(' ');

class CardElement {
  const CardElement(
    this.field, {
    this.visible = true,
    this.x = 0,
    this.y = 0,
    this.width = .7,
    this.fontSize = 14,
    this.font,
    this.weight,
    this.italic,
  });
  final CardField field;
  final bool visible;
  final double x, y, width, fontSize;
  final CardTypeface? font;
  final int? weight;
  final bool? italic;
  int get resolvedWeight => weight ?? (field == CardField.network ? 600 : 400);
  CardElement copy({
    bool? visible,
    double? x,
    double? y,
    double? width,
    double? fontSize,
    CardTypeface? font,
    bool inheritFont = false,
    int? weight,
    bool inheritWeight = false,
    bool? italic,
    bool inheritItalic = false,
  }) => CardElement(
    field,
    visible: visible ?? this.visible,
    x: x ?? this.x,
    y: y ?? this.y,
    width: width ?? this.width,
    fontSize: fontSize ?? this.fontSize,
    font: inheritFont ? null : font ?? this.font,
    weight: inheritWeight ? null : weight ?? this.weight,
    italic: inheritItalic ? null : italic ?? this.italic,
  );
  Map<String, dynamic> toJson() => {
    'field': field.name,
    'visible': visible,
    'x': x,
    'y': y,
    'width': width,
    'fontSize': fontSize,
    'font': font?.name,
    'weight': weight,
    'italic': italic,
  };
  factory CardElement.fromJson(Map<String, dynamic> j) {
    final e = CardElement(
      CardField.values.byName(j['field']),
      visible: j['visible'] as bool,
      x: (j['x'] as num).toDouble(),
      y: (j['y'] as num).toDouble(),
      width: (j['width'] as num).toDouble(),
      fontSize: (j['fontSize'] as num).toDouble(),
      font: j['font'] == null ? null : _typeface(j['font'] as String),
      weight: j['weight'] as int?,
      italic: j['italic'] as bool?,
    );
    if (![e.x, e.y, e.width, e.fontSize].every((n) => n.isFinite) ||
        e.x < 0 ||
        e.x > 1 ||
        e.y < 0 ||
        e.y > 1 ||
        e.width < .2 ||
        e.width > 1 ||
        e.fontSize < 10 ||
        e.fontSize > 30 ||
        ![400, 500, 600, 700].contains(e.resolvedWeight)) {
      throw const FormatException('无效卡面布局');
    }
    return e;
  }
}

enum CardFinish { original, gloss, matte, metal }

class CardDesign {
  const CardDesign({
    this.elements = defaults,
    this.background = 0xff25272d,
    this.lightText = true,
    this.textColor,
    this.font = CardTypeface.sans,
    this.weight,
    this.italic = false,
    this.logoStyle = CardLogoStyle.transparent,
    this.logoSize = 32,
    this.finish = CardFinish.original,
  });
  static const defaults = [
    CardElement(CardField.bank, width: .68),
    CardElement(CardField.network, x: 1, width: .28, fontSize: 16),
    CardElement(CardField.number, y: .65, width: 1, fontSize: 20),
    CardElement(CardField.holder, y: 1, width: .64, fontSize: 12),
    CardElement(CardField.expiry, x: 1, y: 1, width: .25, fontSize: 12),
  ];
  final List<CardElement> elements;
  final int background;
  final bool lightText;
  final int? textColor;
  static const lightInk = 0xfffafafa;
  static const darkInk = 0xff16191e;
  int get resolvedTextColor => textColor ?? (lightText ? lightInk : darkInk);
  final CardTypeface font;
  final int? weight;
  final bool italic;
  final CardLogoStyle logoStyle;
  final double logoSize;
  final CardFinish finish;
  int weightFor(CardElement element) =>
      element.weight ?? weight ?? element.resolvedWeight;
  bool italicFor(CardElement element) => element.italic ?? italic;
  CardElement element(CardField field) =>
      elements.firstWhere((e) => e.field == field);
  CardDesign update(CardElement value) => copy(
    elements: [for (final e in elements) e.field == value.field ? value : e],
  );
  CardDesign copy({
    List<CardElement>? elements,
    int? background,
    bool? lightText,
    int? textColor,
    CardTypeface? font,
    int? weight,
    bool? italic,
    CardLogoStyle? logoStyle,
    double? logoSize,
    CardFinish? finish,
  }) => CardDesign(
    elements: elements ?? this.elements,
    background: background ?? this.background,
    lightText: lightText ?? this.lightText,
    textColor: textColor ?? (lightText == null ? this.textColor : null),
    font: font ?? this.font,
    weight: weight ?? this.weight,
    italic: italic ?? this.italic,
    logoStyle: logoStyle ?? this.logoStyle,
    logoSize: logoSize ?? this.logoSize,
    finish: finish ?? this.finish,
  );
  String encode() => jsonEncode({
    'version': 1,
    'elements': elements.map((e) => e.toJson()).toList(),
    'background': background,
    'lightText': lightText,
    if (textColor != null) 'textColor': textColor,
    'font': font.name,
    'weight': weight,
    'italic': italic,
    'logoStyle': logoStyle.name,
    'logoSize': logoSize,
    if (finish != CardFinish.original) 'finish': finish.name,
  });
  factory CardDesign.decode(String value) {
    if (value.isEmpty) return const CardDesign();
    final j = jsonDecode(value) as Map<String, dynamic>;
    if (j['version'] != 1) throw const FormatException('不支持的卡面布局版本');
    final elements = (j['elements'] as List)
        .map((e) => CardElement.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final bg = j['background'] as int;
    final textColor = j['textColor'];
    final weight = j['weight'] as int?;
    final logoSize = (j['logoSize'] as num? ?? 32).toDouble();
    final logoStyle = CardLogoStyle.values.where(
      (v) => v.name == (j['logoStyle'] ?? 'transparent'),
    );
    if (elements.length != 5 ||
        elements.map((e) => e.field).toSet().length != 5 ||
        bg < 0 ||
        bg > 0xffffffff ||
        (textColor != null &&
            (textColor is! int ||
                textColor < 0xff000000 ||
                textColor > 0xffffffff)) ||
        (weight != null && ![400, 500, 600, 700].contains(weight)) ||
        !logoSize.isFinite ||
        logoSize < 20 ||
        logoSize > 60 ||
        logoStyle.isEmpty) {
      throw const FormatException('无效卡面布局');
    }
    return CardDesign(
      elements: List.unmodifiable(elements),
      background: bg,
      lightText: j['lightText'] as bool,
      textColor: textColor as int?,
      font: _typeface(j['font'] as String? ?? 'sans'),
      weight: weight,
      italic: j['italic'] as bool? ?? false,
      logoStyle: logoStyle.single,
      logoSize: logoSize,
      finish:
          CardFinish.values
              .where((value) => value.name == j['finish'])
              .firstOrNull ??
          CardFinish.original,
    );
  }
  factory CardDesign.preset(int index) {
    const base = CardDesign();
    if (index == 1) {
      return base.copy(
        elements: [
          for (final e in defaults)
            e.field == CardField.number
                ? e.copy(y: .43)
                : e.field == CardField.bank
                ? e.copy(y: .10)
                : e.field == CardField.network
                ? e.copy(y: .10)
                : e.copy(y: .85),
        ],
      );
    }
    if (index == 2) {
      return base.copy(
        elements: [
          for (final e in defaults)
            e.copy(
              x: 0,
              y: switch (e.field) {
                CardField.bank => 0,
                CardField.network => .22,
                CardField.number => .52,
                CardField.holder => .80,
                CardField.expiry => 1,
              },
              width: e.field == CardField.number ? 1 : .8,
            ),
        ],
      );
    }
    return base;
  }
}
