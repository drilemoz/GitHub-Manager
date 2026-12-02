import 'dart:async';

import 'package:flutter/widgets.dart';

import 'core_service.dart';

/// Best-effort foreground/background-isolate refresh. No headless wakeups.
class CoreRefreshWatcher with WidgetsBindingObserver {
  static final instance = CoreRefreshWatcher();
  Timer? _timer;
  void start() {
    if (_timer != null) return;
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(hours: 1), (_) => _check());
    _check();
  }
  void _check() {
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return;
    unawaited(AlSistemasCore.instance.refresh().catchError((Object _) {}));
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }
}
