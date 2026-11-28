import 'package:flutter/cupertino.dart';

/// In-memory page state; the controller encrypts the complete snapshot on lock.
class SessionLocation {
  const SessionLocation(this.page, [this.arguments = const {}]);
  final String page;
  final Map<String, dynamic> arguments;
  Map<String, dynamic> toJson() => {'page': page, 'arguments': arguments};
  factory SessionLocation.fromJson(Map<String, dynamic> value) =>
      SessionLocation(
        value['page'] as String,
        Map<String, dynamic>.from(value['arguments'] as Map),
      );
}

class SessionPageNode {
  SessionPageNode(this.location, {this.initialState});
  final SessionLocation location;
  Map<String, dynamic>? initialState;
  Map<String, dynamic> Function()? capture;
  VoidCallback? onChanged;
  Map<String, dynamic> snapshot() => {
    'location': location.toJson(),
    'state': capture?.call() ?? initialState ?? {},
  };
  void clear() {
    capture = null;
    initialState = null;
    onChanged = null;
  }
}

class SessionPageScope extends InheritedWidget {
  const SessionPageScope({required this.node, required super.child, super.key});
  final SessionPageNode node;
  @override
  bool updateShouldNotify(SessionPageScope oldWidget) => node != oldWidget.node;
}

mixin SessionPageState<T extends StatefulWidget> on State<T> {
  SessionPageNode? _sessionNode;
  Map<String, dynamic> captureSession();
  void restoreSession(Map<String, dynamic> value);
  void sessionChanged() => _sessionNode?.onChanged?.call();
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final node = context
        .dependOnInheritedWidgetOfExactType<SessionPageScope>()
        ?.node;
    if (node == null || identical(node, _sessionNode)) return;
    _sessionNode?.capture = null;
    _sessionNode = node;
    final state = node.initialState;
    node.initialState = null;
    if (state != null) restoreSession(state);
    node.capture = captureSession;
  }

  @override
  void dispose() {
    _sessionNode?.capture = null;
    super.dispose();
  }
}

abstract interface class SessionRoute {
  SessionPageNode? get sessionNode;
}

class SessionNavigation extends NavigatorObserver {
  SessionNavigation({
    Map<String, dynamic>? homeState,
    this.onEditorChanged,
    this.onEditorClosed,
  }) : home = SessionPageNode(
         const SessionLocation('home'),
         initialState: homeState,
       );
  final SessionPageNode home;
  final VoidCallback? onEditorChanged, onEditorClosed;
  final _routes = <Route<dynamic>>[];

  SessionPageNode? _node(Route<dynamic>? route) =>
      route is SessionRoute ? (route as SessionRoute).sessionNode : null;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.add(route);
    final node = _node(route);
    if (node?.location.page == 'editor') {
      node!.onChanged = onEditorChanged;
      onEditorChanged?.call();
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _remove(route);
  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _remove(route);

  void _remove(Route<dynamic> route) {
    if (!_routes.remove(route)) return;
    final node = _node(route);
    if (node?.location.page == 'editor') {
      node!.onChanged = null;
      onEditorClosed?.call();
    }
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (oldRoute == null) return;
    final i = _routes.indexOf(oldRoute);
    if (i >= 0) {
      if (newRoute == null) {
        _remove(oldRoute);
      } else {
        if (_node(oldRoute)?.location.page == 'editor') onEditorClosed?.call();
        _routes[i] = newRoute;
        final node = _node(newRoute);
        if (node?.location.page == 'editor') {
          node!.onChanged = onEditorChanged;
          onEditorChanged?.call();
        }
      }
    }
  }

  Map<String, dynamic>? editorCheckpoint() {
    final pages = <Map<String, dynamic>>[];
    for (final route in _routes) {
      final node = _node(route);
      switch (node?.location.page) {
        case 'detail':
          pages.add(node!.snapshot());
        case 'editor':
          final state = node!.capture?.call() ?? node.initialState;
          if (state == null) return null;
          pages.add({'location': node.location.toJson(), 'state': state});
          return {
            'version': 1,
            'home': home.capture?.call() ?? home.initialState ?? {},
            'pages': pages,
          };
      }
    }
    return null;
  }

  Map<String, dynamic> snapshot() => {
    'version': 1,
    'home': home.capture?.call() ?? home.initialState ?? {},
    'pages': [
      for (final route in _routes)
        if (route is SessionRoute &&
            (route as SessionRoute).sessionNode != null)
          (route as SessionRoute).sessionNode!.snapshot(),
    ],
  };
  void clear() {
    home.clear();
    for (final route in _routes) {
      if (route is SessionRoute) (route as SessionRoute).sessionNode?.clear();
    }
    _routes.clear();
  }
}
