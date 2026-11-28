import 'package:flutter/cupertino.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../core/card_design.dart';
import '../../core/card_network.dart';

class NetworkLogo extends StatelessWidget {
  const NetworkLogo({
    required this.network,
    this.style = CardLogoStyle.transparent,
    this.height = 32,
    super.key,
  });
  final CardNetwork network;
  final CardLogoStyle style;
  final double height;

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: network.label,
    child: Container(
      width: style == CardLogoStyle.transparent
          ? height * network.transparentAspectRatio
          : network == CardNetwork.amex
          ? height
          : height * 40 / 26,
      height: height,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: style == CardLogoStyle.transparent
            ? null
            : const Color(0xffffffff),
        borderRadius: BorderRadius.circular(
          style == CardLogoStyle.original || style == CardLogoStyle.transparent
              ? 0
              : 4,
        ),
      ),
      foregroundDecoration: style == CardLogoStyle.outlined
          ? BoxDecoration(
              border: Border.all(color: const Color(0xffb7bbc2)),
              borderRadius: BorderRadius.circular(4),
            )
          : null,
      child: SvgPicture.asset(
        style == CardLogoStyle.transparent
            ? network.transparentAsset
            : network.asset,
        excludeFromSemantics: true,
      ),
    ),
  );
}
