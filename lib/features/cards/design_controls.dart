import 'package:flutter/cupertino.dart';

import '../../app/ui.dart';
import '../../app/route.dart';
import '../../core/card_design.dart';
import '../../core/card_network.dart';
import 'color_controls.dart';
import 'network_logo.dart';

class CardDesignControls extends StatelessWidget {
  const CardDesignControls({
    required this.design,
    required this.selected,
    required this.onChanged,
    required this.onSelect,
    this.networkName = '',
    super.key,
  });
  final CardDesign design;
  final CardField selected;
  final ValueChanged<CardDesign> onChanged;
  final ValueChanged<CardField> onSelect;
  final String networkName;
  @override
  Widget build(BuildContext context) {
    final e = design.element(selected);
    final network = cardNetwork(networkName);
    final isLogo = selected == CardField.network && network != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CardColorControls(design: design, onChanged: onChanged),
        const SectionLabel('字体'),
        Group(
          children: [
            ActionRow(
              '卡面字体',
              key: const ValueKey('card_font_picker'),
              value: design.font.label,
              onTap: () => chooseFont(context, null),
            ),
            ActionRow(
              '卡面字重',
              key: const ValueKey('card_weight_picker'),
              value: weightLabel(design.weight ?? 400),
              onTap: () => chooseWeight(context),
            ),
            ActionRow(
              '卡面斜体',
              trailing: CupertinoSwitch(
                key: const ValueKey('card_italic'),
                value: design.italic,
                onChanged: (v) => onChanged(design.copy(italic: v)),
              ),
            ),
          ],
        ),
        const SectionLabel('显示字段'),
        Group(
          children: [
            for (final item in design.elements)
              ActionRow(
                cardFieldLabel(item.field),
                dense: true,
                color: selected == item.field ? accent : null,
                onTap: () => onSelect(item.field),
                trailing: CupertinoSwitch(
                  key: ValueKey('show_${item.field.name}'),
                  value: item.visible,
                  onChanged: (v) {
                    if (v) {
                      onSelect(item.field);
                    } else {
                      final other = design.elements.where(
                        (e) => e.visible && e.field != item.field,
                      );
                      if (other.isNotEmpty) onSelect(other.first.field);
                    }
                    onChanged(design.update(item.copy(visible: v)));
                  },
                ),
              ),
          ],
        ),
        SectionLabel(cardFieldLabel(selected)),
        Group(
          children: [
            if (isLogo) ...[
              Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    for (final style in CardLogoStyle.values)
                      Expanded(
                        child: Semantics(
                          button: true,
                          selected: design.logoStyle == style,
                          label: style.label,
                          child: CupertinoButton(
                            key: ValueKey('logo_style_${style.name}'),
                            padding: EdgeInsets.zero,
                            onPressed: () =>
                                onChanged(design.copy(logoStyle: style)),
                            child: Container(
                              margin: const EdgeInsets.symmetric(horizontal: 3),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              decoration: BoxDecoration(
                                color: CupertinoDynamicColor.resolve(
                                  CupertinoColors.tertiarySystemFill,
                                  context,
                                ),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: design.logoStyle == style
                                      ? accent
                                      : const Color(0x00000000),
                                  width: 1.5,
                                ),
                              ),
                              child: Column(
                                children: [
                                  NetworkLogo(network: network, style: style),
                                  const SizedBox(height: 8),
                                  Text(
                                    style.label,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: ink(context),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              _slider(
                context,
                '大小',
                design.logoSize,
                20,
                60,
                (v) => onChanged(design.copy(logoSize: v)),
              ),
            ] else ...[
              ActionRow(
                '字段字体',
                key: const ValueKey('field_font_picker'),
                value: e.font?.label ?? '跟随卡面',
                onTap: () => chooseFont(context, e),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: ChoiceBar<int>(
                  key: const ValueKey('field_weight'),
                  value: e.weight ?? 0,
                  options: const {
                    0: '跟随',
                    400: '常规',
                    500: '中等',
                    600: '半粗',
                    700: '粗体',
                  },
                  onChanged: (v) => onChanged(
                    design.update(
                      e.copy(weight: v == 0 ? null : v, inheritWeight: v == 0),
                    ),
                  ),
                ),
              ),
              ActionRow(
                '字段样式',
                key: const ValueKey('field_style_picker'),
                value: e.italic == null
                    ? '跟随卡面'
                    : e.italic!
                    ? '斜体'
                    : '常规',
                onTap: () => chooseItalic(context, e),
              ),
              _slider(
                context,
                '字号',
                e.fontSize,
                10,
                30,
                (v) => onChanged(design.update(e.copy(fontSize: v))),
              ),
            ],
            _slider(
              context,
              '水平',
              e.x,
              0,
              1,
              (v) => onChanged(design.update(e.copy(x: v))),
            ),
            _slider(
              context,
              '垂直',
              e.y,
              0,
              1,
              (v) => onChanged(design.update(e.copy(y: v))),
            ),
            _slider(
              context,
              '宽度',
              e.width,
              .2,
              1,
              (v) => onChanged(design.update(e.copy(width: v))),
            ),
          ],
        ),
        const SectionLabel('布局预设'),
        Group(
          children: [
            for (var i = 0; i < 3; i++)
              ActionRow(
                ['经典', '居中', '纵向'][i],
                onTap: () {
                  final preset = CardDesign.preset(i);
                  onChanged(
                    design.copy(
                      elements: [
                        for (final item in preset.elements)
                          item.copy(
                            visible: design.element(item.field).visible,
                            font: design.element(item.field).font,
                            weight: design.element(item.field).weight,
                            italic: design.element(item.field).italic,
                            fontSize: design.element(item.field).fontSize,
                          ),
                      ],
                    ),
                  );
                },
              ),
          ],
        ),
      ],
    );
  }

  static String weightLabel(int weight) =>
      const {400: '常规', 500: '中等', 600: '半粗', 700: '粗体'}[weight]!;

  Future<void> chooseWeight(BuildContext context) async {
    final value = await showInfoActions<int>(
      context: context,
      builder: (c) => CupertinoActionSheet(
        actions: [
          for (final weight in [400, 500, 600, 700])
            CupertinoActionSheetAction(
              onPressed: () => Navigator.pop(c, weight),
              child: Text(
                '${weightLabel(weight)} 1234',
                style: TextStyle(
                  fontFamily: design.font.family,
                  fontFamilyFallback: const ['InfoBox Sans'],
                  fontWeight: FontWeight.values[weight ~/ 100 - 1],
                  fontVariations: [FontVariation('wght', weight.toDouble())],
                ),
              ),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(c),
          child: const Text('取消', style: TextStyle(fontFamily: 'InfoBox Sans')),
        ),
      ),
    );
    if (value != null) onChanged(design.copy(weight: value));
  }

  Future<void> chooseItalic(BuildContext context, CardElement element) async {
    final value = await showInfoActions<int>(
      context: context,
      builder: (c) => CupertinoActionSheet(
        actions: [
          for (final (id, label) in [(0, '跟随卡面'), (1, '常规'), (2, '斜体')])
            CupertinoActionSheetAction(
              onPressed: () => Navigator.pop(c, id),
              child: Text(
                label,
                style: TextStyle(
                  fontFamily: 'InfoBox Sans',
                  fontStyle: id == 2 ? FontStyle.italic : FontStyle.normal,
                ),
              ),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(c),
          child: const Text('取消', style: TextStyle(fontFamily: 'InfoBox Sans')),
        ),
      ),
    );
    if (value != null) {
      onChanged(
        design.update(
          element.copy(italic: value == 2, inheritItalic: value == 0),
        ),
      );
    }
  }

  Future<void> chooseFont(BuildContext context, CardElement? element) async {
    final value = await showInfoActions<String>(
      context: context,
      builder: (c) => CupertinoActionSheet(
        actions: [
          if (element != null)
            CupertinoActionSheetAction(
              onPressed: () => Navigator.pop(c, 'inherit'),
              child: const Text(
                '跟随卡面',
                style: TextStyle(fontFamily: 'InfoBox Sans'),
              ),
            ),
          for (final font in CardTypeface.values)
            CupertinoActionSheetAction(
              onPressed: () => Navigator.pop(c, font.name),
              child: Text(
                '${font.label} 1234',
                style: TextStyle(
                  fontFamily: font.family,
                  fontFamilyFallback: const ['InfoBox Sans'],
                ),
              ),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(c),
          child: const Text('取消', style: TextStyle(fontFamily: 'InfoBox Sans')),
        ),
      ),
    );
    if (value == null) return;
    if (element == null) {
      onChanged(design.copy(font: CardTypeface.values.byName(value)));
    } else {
      onChanged(
        design.update(
          element.copy(
            font: value == 'inherit' ? null : CardTypeface.values.byName(value),
            inheritFont: value == 'inherit',
          ),
        ),
      );
    }
  }

  Widget _slider(
    BuildContext c,
    String label,
    double value,
    double min,
    double max,
    ValueChanged<double> changed,
  ) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
    child: Row(
      children: [
        SizedBox(
          width: 42,
          child: Text(label, style: const TextStyle(fontSize: 14)),
        ),
        Expanded(
          child: CupertinoSlider(
            value: value,
            min: min,
            max: max,
            onChanged: changed,
          ),
        ),
        SizedBox(
          width: 38,
          child: Text(
            max > 1 ? value.round().toString() : '${(value * 100).round()}%',
            textAlign: TextAlign.right,
            style: TextStyle(fontSize: 12, color: secondary(c)),
          ),
        ),
      ],
    ),
  );
}
