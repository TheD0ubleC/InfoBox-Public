import 'package:flutter/cupertino.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../app/ui.dart';

class EmailLogo extends StatelessWidget {
  const EmailLogo(this.asset, {super.key});
  final String asset;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: background(context),
    child: Padding(
      padding: const EdgeInsets.all(4),
      child: asset.endsWith('.svg')
          ? SvgPicture.asset(asset, excludeFromSemantics: true)
          : Image.asset(asset, fit: BoxFit.contain, excludeFromSemantics: true),
    ),
  );
}
