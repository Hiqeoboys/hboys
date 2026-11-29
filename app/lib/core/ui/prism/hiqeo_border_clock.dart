import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Shared 60 fps animation clock for all animated [HiqeoUserAvatar] borders.
///
/// Uses a single [Ticker] driven by [ValueListenable<double>] so mounted
/// animated avatars in Community Chat or Leaderboard repaint their [CustomPaint]
/// layer inside [RepaintBoundary] without per-avatar [AnimationController]s or
/// widget rebuilds. Automatically pauses when zero listeners remain or when the
/// application moves out of [AppLifecycleState.resumed].
class HiqeoBorderClock extends ChangeNotifier
    with WidgetsBindingObserver
    implements ValueListenable<double> {
  HiqeoBorderClock._();

  static final HiqeoBorderClock instance = HiqeoBorderClock._();

  Ticker? _ticker;
  Duration _accumulated = Duration.zero;
  Duration _currentTickElapsed = Duration.zero;
  double _elapsedSeconds = 0.0;
  bool _observerAttached = false;
  bool _appResumed = true;

  @override
  double get value => _elapsedSeconds;

  void _attachLifecycleObserverIfReady() {
    if (_observerAttached) return;
    try {
      final binding = WidgetsBinding.instance;
      _appResumed = binding.lifecycleState == null ||
          binding.lifecycleState == AppLifecycleState.resumed;
      binding.addObserver(this);
      _observerAttached = true;
    } catch (_) {
      // Safe fallback when called before binding initialization.
    }
  }

  void _syncTickerState() {
    if (hasListeners && _appResumed) {
      if (_ticker == null) {
        _currentTickElapsed = Duration.zero;
        _ticker = Ticker(_onTick)..start();
      }
    } else {
      _stopTicker();
    }
  }

  void _stopTicker() {
    final ticker = _ticker;
    if (ticker == null) return;
    _accumulated += _currentTickElapsed;
    _currentTickElapsed = Duration.zero;
    _ticker = null;
    ticker.stop();
    ticker.dispose();
  }

  void _onTick(Duration elapsed) {
    _currentTickElapsed = elapsed;
    _elapsedSeconds = (_accumulated + elapsed).inMicroseconds / 1000000.0;
    notifyListeners();
  }

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    _attachLifecycleObserverIfReady();
    _syncTickerState();
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) {
      _stopTicker();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (_appResumed == resumed) return;
    _appResumed = resumed;
    _syncTickerState();
  }

  @override
  void dispose() {
    _stopTicker();
    if (_observerAttached) {
      try {
        WidgetsBinding.instance.removeObserver(this);
      } catch (_) {}
      _observerAttached = false;
    }
    super.dispose();
  }
}
