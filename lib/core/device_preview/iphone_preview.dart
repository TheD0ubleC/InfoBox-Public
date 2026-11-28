import 'dart:io';

import 'package:flutter/cupertino.dart';

class IPhonePreview extends StatelessWidget {
  const IPhonePreview({required this.child, this.enabled = true, super.key});
  final Widget child;
  final bool enabled;
  @override
  Widget build(BuildContext context) {
    if (!Platform.isWindows || !enabled) return child;
    final media = MediaQuery.of(context);
    final dark = CupertinoTheme.brightnessOf(context) == Brightness.dark;
    final ink = dark ? CupertinoColors.white : CupertinoColors.black;
    return ColoredBox(
      color: dark ? const Color(0xff171b20) : const Color(0xffe3e7ec),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Center(
          child: FittedBox(
            fit: BoxFit.contain,
            child: SizedBox(
              width: 446,
              height: 948,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xff202329),
                  borderRadius: BorderRadius.circular(60),
                  border: Border.all(color: const Color(0xff62666b), width: 2),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(52),
                    child: MediaQuery(
                      data: media.copyWith(
                        size: const Size(430, 932),
                        padding: const EdgeInsets.only(top: 59, bottom: 34),
                        viewPadding: const EdgeInsets.only(top: 59, bottom: 34),
                        viewInsets: EdgeInsets.zero,
                        systemGestureInsets: const EdgeInsets.only(bottom: 34),
                        displayFeatures: const [],
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          child,
                          Positioned(
                            top: 16,
                            left: 30,
                            right: 25,
                            height: 27,
                            child: IgnorePointer(
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    '9:41',
                                    style: TextStyle(
                                      color: ink,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Row(
                                    children: [
                                      Icon(
                                        CupertinoIcons.bars,
                                        size: 17,
                                        color: ink,
                                      ),
                                      const SizedBox(width: 5),
                                      Icon(
                                        CupertinoIcons.wifi,
                                        size: 17,
                                        color: ink,
                                      ),
                                      const SizedBox(width: 5),
                                      Icon(
                                        CupertinoIcons.battery_full,
                                        size: 25,
                                        color: ink,
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Positioned(
                            top: 11,
                            left: 152,
                            width: 126,
                            height: 37,
                            child: IgnorePointer(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: CupertinoColors.black,
                                  borderRadius: BorderRadius.circular(24),
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            bottom: 9,
                            left: 144,
                            width: 142,
                            height: 5,
                            child: IgnorePointer(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: ink,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
