import 'package:flutter/cupertino.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../core/contacts/phone_number.dart';

class CountryFlag extends StatelessWidget {
  const CountryFlag({required this.region, this.width = 20, super.key});
  final PhoneRegion region;
  final double width;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(2),
    child: SvgPicture.asset(
      'assets/flags/${region.iso.toLowerCase()}.svg',
      width: width,
      height: width * .75,
      fit: BoxFit.cover,
      semanticsLabel: '${region.name}国旗',
    ),
  );
}
