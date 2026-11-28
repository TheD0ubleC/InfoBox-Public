import 'package:flutter/cupertino.dart';

import '../../app/motion.dart';
import '../../app/ui.dart';
import '../../core/card_design.dart';

enum _ColorTarget { background, text }

String _hex(int argb) =>
    '#${(argb & 0xffffff).toRadixString(16).padLeft(6, '0').toUpperCase()}';

final _hexPattern = RegExp(
  r'^#?([\da-f]{3}|[\da-f]{6})$',
  caseSensitive: false,
);

Color? _parseHex(String input) {
  final match = _hexPattern.firstMatch(input.trim());
  if (match == null) return null;
  var digits = match.group(1)!;
  if (digits.length == 3) {
    digits = digits.split('').map((digit) => digit * 2).join();
  }
  return Color(0xff000000 | int.parse(digits, radix: 16));
}

class CardColorControls extends StatefulWidget {
  const CardColorControls({
    required this.design,
    required this.onChanged,
    super.key,
  });
  final CardDesign design;
  final ValueChanged<CardDesign> onChanged;

  @override
  State<CardColorControls> createState() => _CardColorControlsState();
}

class _CardColorControlsState extends State<CardColorControls> {
  _ColorTarget? _target;
  int _color(_ColorTarget target) => switch (target) {
    _ColorTarget.background => widget.design.background,
    _ColorTarget.text => widget.design.resolvedTextColor,
  };

  void _change(_ColorTarget target, Color color) {
    final argb = color.toARGB32();
    final design = widget.design;
    widget.onChanged(switch (target) {
      _ColorTarget.background => design.copy(background: argb),
      _ColorTarget.text => switch (argb) {
        CardDesign.lightInk => design.copy(lightText: true),
        CardDesign.darkInk => design.copy(lightText: false),
        _ => design.copy(textColor: argb),
      },
    });
  }

  @override
  Widget build(BuildContext context) {
    final target = _target;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionLabel('颜色'),
        Group(
          children: [
            for (final item in _ColorTarget.values)
              ActionRow(
                item == _ColorTarget.background ? '卡面底色' : '文字颜色',
                key: ValueKey('card_color_${item.name}'),
                value: _hex(_color(item)),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _Swatch(color: Color(_color(item)), size: 20),
                    const SizedBox(width: 8),
                    Icon(
                      target == item
                          ? CupertinoIcons.chevron_up
                          : CupertinoIcons.chevron_down,
                      size: 12,
                      color: secondary(context),
                    ),
                  ],
                ),
                onTap: () {
                  FocusScope.of(context).unfocus();
                  setState(() => _target = target == item ? null : item);
                },
              ),
            AnimatedSize(
              duration: motionTime(context),
              curve: motionCurve,
              alignment: Alignment.topCenter,
              child: target == null
                  ? const SizedBox.shrink()
                  : _ColorPicker(
                      key: ValueKey(target),
                      color: Color(_color(target)),
                      presets: target == _ColorTarget.background
                          ? const [
                              0xff25272d,
                              0xff233a52,
                              0xff32483f,
                              0xff514360,
                              0xffe9e2d2,
                              0xffe5e9ef,
                            ]
                          : const [CardDesign.lightInk, CardDesign.darkInk],
                      onChanged: (color) => _change(target, color),
                    ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ColorPicker extends StatefulWidget {
  const _ColorPicker({
    required this.color,
    required this.presets,
    required this.onChanged,
    super.key,
  });
  final Color color;
  final List<int> presets;
  final ValueChanged<Color> onChanged;

  @override
  State<_ColorPicker> createState() => _ColorPickerState();
}

class _ColorPickerState extends State<_ColorPicker> {
  late HSVColor _hsv = HSVColor.fromColor(widget.color).withAlpha(1);
  late final _input = TextEditingController(
    text: _hex(widget.color.toARGB32()),
  );
  bool _invalid = false;

  @override
  void didUpdateWidget(_ColorPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.color != oldWidget.color &&
        widget.color.toARGB32() != _hsv.toColor().toARGB32()) {
      _hsv = HSVColor.fromColor(widget.color).withAlpha(1);
      _input.text = _hex(widget.color.toARGB32());
      _invalid = false;
    }
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _pick(HSVColor value) {
    final color = value.toColor();
    final hex = _hex(color.toARGB32());
    _input.value = TextEditingValue(
      text: hex,
      selection: TextSelection.collapsed(offset: hex.length),
    );
    setState(() {
      _hsv = value;
      _invalid = false;
    });
    widget.onChanged(color);
  }

  void _type(String value) {
    final color = _parseHex(value);
    setState(() {
      _invalid = color == null;
      if (color != null) {
        final hsv = HSVColor.fromColor(color);
        _hsv = hsv.saturation == 0 ? hsv.withHue(_hsv.hue) : hsv;
      }
    });
    if (color != null) widget.onChanged(color);
  }

  @override
  Widget build(BuildContext context) {
    final hue = HSVColor.fromAHSV(1, _hsv.hue, 1, 1).toColor();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 118,
            child: LayoutBuilder(
              builder: (context, space) {
                final width = space.maxWidth, height = space.maxHeight;
                void sample(Offset position) => _pick(
                  _hsv
                      .withSaturation((position.dx / width).clamp(0, 1))
                      .withValue((1 - position.dy / height).clamp(0, 1)),
                );
                return GestureDetector(
                  key: const ValueKey('card_color_plane'),
                  onTapDown: (details) => sample(details.localPosition),
                  onPanStart: (details) => sample(details.localPosition),
                  onPanUpdate: (details) => sample(details.localPosition),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [CupertinoColors.white, hue],
                            ),
                          ),
                        ),
                        const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Color(0x00000000),
                                CupertinoColors.black,
                              ],
                            ),
                          ),
                        ),
                        Positioned(
                          left: _hsv.saturation * (width - 18),
                          top: (1 - _hsv.value) * (height - 18),
                          child: Container(
                            width: 18,
                            height: 18,
                            decoration: BoxDecoration(
                              color: _hsv.toColor(),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: CupertinoColors.white,
                                width: 2,
                              ),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x66000000),
                                  blurRadius: 3,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          Row(
            children: [
              Text(
                '色相',
                style: TextStyle(fontSize: 13, color: secondary(context)),
              ),
              Expanded(
                child: CupertinoSlider(
                  key: const ValueKey('card_color_hue'),
                  value: _hsv.hue,
                  max: 360,
                  activeColor: hue,
                  thumbColor: hue,
                  onChanged: (value) => _pick(_hsv.withHue(value)),
                ),
              ),
            ],
          ),
          CupertinoTextField(
            key: const ValueKey('card_color_hex'),
            controller: _input,
            prefix: const Padding(
              padding: EdgeInsets.only(left: 10),
              child: Text('HEX', style: TextStyle(fontSize: 12)),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            placeholder: '#RRGGBB',
            autocorrect: false,
            enableSuggestions: false,
            textCapitalization: TextCapitalization.characters,
            onChanged: _type,
          ),
          if (_invalid)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                '输入 3 或 6 位十六进制色值',
                style: TextStyle(
                  fontSize: 12,
                  color: CupertinoColors.systemRed,
                ),
              ),
            ),
          const SizedBox(height: 8),
          Wrap(
            children: [
              for (final argb in widget.presets)
                Semantics(
                  label: _hex(argb),
                  selected: widget.color.toARGB32() == argb,
                  child: CupertinoButton(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size.square(44),
                    onPressed: () => _pick(HSVColor.fromColor(Color(argb))),
                    child: _Swatch(color: Color(argb), size: 26),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({required this.color, required this.size});
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: color,
      shape: BoxShape.circle,
      border: Border.all(color: secondary(context).withValues(alpha: .42)),
    ),
  );
}
