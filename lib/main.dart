import 'dart:io';
import 'dart:async';
import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:path_provider/path_provider.dart';

import 'app/controller.dart';
import 'app/ui.dart';
import 'app/theme.dart';
import 'app/session_navigation.dart';
import 'app/resume_routes.dart';
import 'core/device_preview/iphone_preview.dart';
import 'core/notifications/reminders.dart';
import 'core/security/platform_security.dart';
import 'core/security/access_settings.dart';
import 'core/storage/vault_store.dart';
import 'core/storage/session_draft.dart';
import 'core/models.dart';
import 'features/entries/home.dart';
import 'dev/demo_vault.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterError.onError = (_) =>
      debugPrint('InfoBox: UI error (details redacted)');
  PlatformDispatcher.instance.onError = (_, _) {
    debugPrint('InfoBox: operation error (details redacted)');
    return true;
  };
  ErrorWidget.builder = (_) => const Center(child: Text('请重新打开应用'));
  try {
    final root = await getApplicationSupportDirectory();
    final directory = Directory(
      '${root.path}/${Platform.isWindows ? 'development-vault' : 'vault'}',
    );
    final protectedWrite = Platform.isIOS
        ? (String path, Uint8List bytes) => native.invokeMethod<void>(
            'writeProtected',
            {'path': path, 'bytes': bytes},
          )
        : null;
    final controller = VaultController(
      VaultStore(DiskVaultFiles(directory, protectedWrite: protectedWrite)),
      PlatformSecurity(),
      PlatformReminders(),
      access: AccessSettings(SecureAccessPreferences()),
      drafts: SessionDraftStore(
        DiskSessionDraftFile(
          File('${directory.path}/editor.enc'),
          protectedWrite: protectedWrite,
        ),
      ),
    );
    if (kDebugMode &&
        Platform.isWindows &&
        const bool.fromEnvironment('RESET_DEMO_DATA')) {
      await controller.unlock();
      if (!controller.unlocked) throw StateError('Cannot open vault');
      final examples = await demoVaultWithIcons();
      await controller.commit(
        controller.vault!.copy(
          entries: examples.entries,
          assets: examples.assets,
        ),
      );
      await controller.commit(
        controller.vault!,
      ); // Replace both encrypted snapshot slots.
      controller.lock();
      await controller.unlock();
      if (!controller.unlocked ||
          EntryKind.values.any(
            (kind) =>
                controller.vault!.active.where((e) => e.kind == kind).length !=
                3,
          )) {
        throw StateError('Fixture persistence verification failed');
      }
      debugPrint('InfoBox fixtures installed: cards=3, phones=3, emails=3');
    }
    runApp(InfoBoxApp(controller: controller));
  } catch (_) {
    runApp(
      const CupertinoApp(
        home: CupertinoPageScaffold(child: Center(child: Text('无法打开保险库'))),
      ),
    );
  }
}

class InfoBoxApp extends StatefulWidget {
  const InfoBoxApp({
    required this.controller,
    this.preview = const bool.fromEnvironment(
      'DEVICE_PREVIEW',
      defaultValue: true,
    ),
    this.now,
    super.key,
  });
  final VaultController controller;
  final bool preview;
  final DateTime Function()? now;
  @override
  State<InfoBoxApp> createState() => _InfoBoxAppState();
}

class _InfoBoxAppState extends State<InfoBoxApp> with WidgetsBindingObserver {
  bool covered = false;
  bool _foreground = true,
      _backgrounded = false,
      _automaticPending = true,
      _scheduled = false,
      _waitingForUnlock = false;
  SessionNavigation? _navigation;
  String? _navigationKey;
  List<Route<dynamic>> _restoredRoutes = [];
  Timer? _lockTimer;
  Timer? _draftTimer;
  DateTime? _lockDeadline;
  DateTime get _now => widget.now?.call() ?? DateTime.now();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.controller.addListener(_accessChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await widget.controller.initializeAccess();
      if (mounted) _attemptAutomatic();
    });
  }

  void _accessChanged() {
    final c = widget.controller;
    if (c.unlocked ||
        ((c.busy || c.authenticating) &&
            !_backgrounded &&
            !_waitingForUnlock)) {
      _automaticPending = false;
    }
    if (!_automaticPending || _scheduled || !mounted) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (mounted) _attemptAutomatic();
    });
  }

  void _attemptAutomatic() {
    final c = widget.controller;
    if (!_automaticPending || !_foreground) return;
    if (c.busy || c.authenticating) {
      _waitingForUnlock = true;
      return;
    }
    _waitingForUnlock = false;
    _automaticPending = false;
    if (!c.unlocked &&
        c.accessReady &&
        !c.security.isSimulation &&
        c.authInfo.available &&
        c.automaticUnlock) {
      c.unlock();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.controller.removeListener(_accessChanged);
    _navigation?.clear();
    _lockTimer?.cancel();
    _draftTimer?.cancel();
    super.dispose();
  }

  void _lockSession() {
    _lockTimer?.cancel();
    try {
      widget.controller.lockForBackground(_navigation?.snapshot() ?? {});
    } catch (_) {
      widget.controller.lock();
    }
    _navigation?.clear();
    _restoredRoutes = [];
  }

  void _editorChanged() {
    if (!_foreground || widget.controller.drafts == null) return;
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 350), _checkpointEditor);
  }

  void _editorClosed() {
    _draftTimer?.cancel();
    widget.controller.clearEditorCheckpoint();
  }

  void _checkpointEditor() {
    _draftTimer?.cancel();
    final c = widget.controller;
    if (!c.unlocked || c.drafts == null) return;
    final snapshot = _navigation?.editorCheckpoint();
    if (snapshot != null) c.checkpointEditor(snapshot);
  }

  @override
  Future<bool> didPushRouteInformation(
    RouteInformation routeInformation,
  ) async => true; // InfoBox's screens are opened exclusively through local navigation.

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final wasForeground = _foreground;
    _foreground = state == AppLifecycleState.resumed;
    if (wasForeground && !_foreground) _checkpointEditor();
    setState(() => covered = state != AppLifecycleState.resumed);
    if ([
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.detached,
    ].contains(state)) {
      if (!_backgrounded) {
        _backgrounded = true;
        _automaticPending = false;
        _waitingForUnlock = false;
        final seconds = widget.controller.lockAfterSeconds;
        _lockDeadline = seconds < 0
            ? null
            : _now.add(Duration(seconds: seconds));
        if (seconds == 0 || !widget.controller.unlocked) {
          _lockSession();
        } else if (seconds > 0) {
          _lockTimer = Timer(Duration(seconds: seconds), () {
            if (mounted && _backgrounded) _lockSession();
          });
        }
      }
    }
    if (state == AppLifecycleState.resumed) {
      if (_backgrounded) {
        _lockTimer?.cancel();
        if (_lockDeadline != null &&
            !_now.isBefore(_lockDeadline!) &&
            widget.controller.unlocked) {
          _lockSession();
        }
        _lockDeadline = null;
        _backgrounded = false;
        _automaticPending = true;
        _attemptAutomatic();
      }
      if (widget.controller.unlocked) widget.controller.reschedule();
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) {
      final c = widget.controller;
      final navigationKey = '${c.epoch}:${c.unlocked}';
      if (_navigationKey != navigationKey) {
        _navigation?.clear();
        _navigationKey = navigationKey;
        _restoredRoutes = [];
        final resume = c.unlocked ? c.takeResumedState() : null;
        _navigation = c.unlocked
            ? SessionNavigation(
                homeState: resume?['home'] == null
                    ? null
                    : Map<String, dynamic>.from(resume!['home']),
                onEditorChanged: _editorChanged,
                onEditorClosed: _editorClosed,
              )
            : null;
        if (resume != null) {
          for (final state in resume['pages'] as List) {
            try {
              final route = resumeRoute(c, Map<String, dynamic>.from(state));
              if (route != null) _restoredRoutes.add(route);
            } catch (_) {
              break;
            }
          }
        }
      }
      final home = c.unlocked
          ? SessionPageScope(
              node: _navigation!.home,
              child: VaultHome(controller: c, now: widget.now),
            )
          : _Locked(controller: c);
      return CupertinoApp(
        key: ValueKey(navigationKey),
        navigatorObservers: _navigation == null ? const [] : [_navigation!],
        onGenerateRoute: (settings) =>
            CupertinoPageRoute<void>(builder: (_) => home, settings: settings),
        onGenerateInitialRoutes: c.unlocked
            ? (_) {
                final routes = <Route<dynamic>>[
                  CupertinoPageRoute<void>(
                    builder: (_) => home,
                    settings: const RouteSettings(name: '/'),
                  ),
                  ..._restoredRoutes,
                ];
                _restoredRoutes = [];
                return routes;
              }
            : null,
        title: 'InfoBox',
        debugShowCheckedModeBanner: false,
        theme: infoBoxTheme(c.vault?.theme ?? 'system'),
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [Locale('zh', 'CN'), Locale('en')],
        localizationsDelegates: const [
          GlobalCupertinoLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
        ],
        scrollBehavior: const CupertinoScrollBehavior(),
        builder: (context, child) => IPhonePreview(
          enabled: widget.preview,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ExcludeSemantics(excluding: covered, child: child!),
              if (covered)
                ColoredBox(
                  color: background(context),
                  child: Center(
                    child: Icon(
                      CupertinoIcons.lock,
                      size: 32,
                      color: secondary(context),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}

class _Locked extends StatelessWidget {
  const _Locked({required this.controller});
  final VaultController controller;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) => CupertinoPageScaffold(
      backgroundColor: background(context),
      child: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 40),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(CupertinoIcons.lock, size: 38, color: secondary(context)),
                const SizedBox(height: 20),
                const Text(
                  'InfoBox',
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -.5,
                  ),
                ),
                const SizedBox(height: 32),
                if (controller.error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 20),
                    child: Text(
                      controller.error!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: CupertinoColors.systemRed,
                        fontSize: 13,
                      ),
                    ),
                  ),
                SizedBox(
                  width: 180,
                  child: CupertinoButton.filled(
                    borderRadius: BorderRadius.circular(12),
                    onPressed: controller.busy ? null : controller.unlock,
                    child: controller.busy
                        ? const CupertinoActivityIndicator(
                            color: CupertinoColors.white,
                          )
                        : Text(
                            controller.security.isSimulation
                                ? '解锁'
                                : controller.authInfo.label,
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
