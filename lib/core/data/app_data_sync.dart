import 'dart:async';
import 'package:flutter/widgets.dart';

/// Signals successful local writes. Visible screens also poll so changes made
/// on another tablet appear without requiring Supabase Realtime publication.
enum AppDataArea { orders, menu, accounts, suppliers, shifts, assets }

class AppDataSync {
  AppDataSync._();

  static final StreamController<Set<AppDataArea>> _changes =
      StreamController<Set<AppDataArea>>.broadcast(sync: true);

  static Stream<Set<AppDataArea>> get changes => _changes.stream;

  static void changed(Set<AppDataArea> areas) => _changes.add(areas);

  static const pollInterval = Duration(seconds: 30);
}

/// Reloads after a local write and periodically while the screen is open.
/// The timer provides eventual updates from other devices without database
/// Realtime configuration. Call [dispose] from the owning State.
class AppAutoRefresh with WidgetsBindingObserver {
  AppAutoRefresh({
    required Set<AppDataArea> areas,
    required void Function() refresh,
    required bool Function() canRefresh,
    bool Function()? canPoll,
  }) {
    _run = () {
      if (canRefresh()) refresh();
    };

    _subscription = AppDataSync.changes.listen((changed) {
      if (changed.intersection(areas).isNotEmpty) _run();
    });
    _timer = Timer.periodic(AppDataSync.pollInterval, (_) {
      if (_active && (canPoll?.call() ?? canRefresh())) refresh();
    });
    WidgetsBinding.instance.addObserver(this);
  }

  late final void Function() _run;
  late final StreamSubscription<Set<AppDataArea>> _subscription;
  late final Timer _timer;
  bool _active = true;

  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer.cancel();
    _subscription.cancel();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _active = state == AppLifecycleState.resumed;
    if (_active) _run();
  }
}
