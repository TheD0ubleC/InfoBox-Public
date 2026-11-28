import 'package:flutter/cupertino.dart';

import 'motion.dart';
import 'session_navigation.dart';
export 'session_navigation.dart' show SessionLocation;

class InfoRoute<T> extends CupertinoPageRoute<T> implements SessionRoute {
  InfoRoute({
    required super.builder,
    SessionLocation? location,
    Map<String, dynamic>? restoredState,
  }) : sessionNode = location == null
           ? null
           : SessionPageNode(location, initialState: restoredState);
  @override
  final SessionPageNode? sessionNode;
  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final page = super.buildPage(context, animation, secondaryAnimation);
    return sessionNode == null
        ? page
        : SessionPageScope(node: sessionNode!, child: page);
  }

  @override
  Duration get transitionDuration => motion;
  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    // One curve only: avoid composing the Cupertino default with a second curve.
    return CupertinoPageTransition(
      primaryRouteAnimation: animation.drive(CurveTween(curve: motionCurve)),
      secondaryRouteAnimation: secondaryAnimation.drive(
        CurveTween(curve: motionCurve),
      ),
      linearTransition: true,
      child: child,
    );
  }
}

Future<T?> showInfoActions<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) => Navigator.of(
  context,
  rootNavigator: true,
).push(_ActionRoute<T>(builder: builder));
Future<T?> showInfoDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) => Navigator.of(
  context,
  rootNavigator: true,
).push(_DialogRoute<T>(builder: builder, context: context));

class _ActionRoute<T> extends CupertinoModalPopupRoute<T> {
  _ActionRoute({required super.builder}) : super(barrierLabel: '关闭');
  @override
  Duration get transitionDuration => motion;
  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return SlideTransition(
      position: Tween(
        begin: const Offset(0, 1),
        end: Offset.zero,
      ).animate(animation.drive(CurveTween(curve: motionCurve))),
      child: child,
    );
  }
}

class _DialogRoute<T> extends CupertinoDialogRoute<T> {
  _DialogRoute({required super.builder, required super.context});
  @override
  Duration get transitionDuration => motion;
  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final curved = animation.drive(CurveTween(curve: motionCurve));
    return FadeTransition(
      opacity: curved,
      child: ScaleTransition(
        scale: Tween(begin: .98, end: 1.0).animate(curved),
        child: child,
      ),
    );
  }
}
