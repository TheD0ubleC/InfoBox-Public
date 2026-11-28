import 'package:flutter/cupertino.dart';

const motionCurve = Cubic(.65, 0, .35, 1);
const motion = Duration(milliseconds: 280);
Duration motionTime(BuildContext c) =>
    MediaQuery.disableAnimationsOf(c) ? Duration.zero : motion;

class MotionSwitch extends StatelessWidget {
  const MotionSwitch({required this.child, super.key});
  final Widget child;
  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: motionTime(context),
    switchInCurve: motionCurve,
    switchOutCurve: motionCurve,
    transitionBuilder: (child, animation) => FadeTransition(
      opacity: animation,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0, .018),
          end: Offset.zero,
        ).animate(animation),
        child: child,
      ),
    ),
    child: child,
  );
}

class MotionExpand extends StatelessWidget {
  const MotionExpand({required this.open, required this.child, super.key});
  final bool open;
  final Widget child;
  @override
  Widget build(BuildContext context) => ClipRect(
    child: AnimatedAlign(
      duration: motionTime(context),
      curve: motionCurve,
      alignment: Alignment.topCenter,
      heightFactor: open ? 1 : 0,
      child: ExcludeFocus(
        excluding: !open,
        child: ExcludeSemantics(
          excluding: !open,
          child: IgnorePointer(ignoring: !open, child: child),
        ),
      ),
    ),
  );
}
