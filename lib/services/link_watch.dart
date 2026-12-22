import 'dart:async';
import 'package:flutter/material.dart';
import '../core/theme/app_theme.dart';
import '../screens/dashboard/connecting_screen.dart';
import 'rtc_service.dart';

/// True while a connection that was working has dropped, for example because
/// the laptop was switched off or DeskView was closed there.
///
/// It stays false until the connection has been up once, so the first
/// connection attempt is left to the connecting screen. A short "unstable"
/// moment is given 4 seconds to recover before it counts as lost.
class LinkWatch extends ValueNotifier<bool> {
  final _rtc = RtcService.instance;
  bool _everUp = false;
  Timer? _grace;

  LinkWatch() : super(false) {
    _rtc.status.addListener(_check);
    _check();
  }

  void _check() {
    final s = _rtc.status.value;
    if (s == "Connected") {
      _everUp = true;
      _grace?.cancel();
      value = false;
      return;
    }
    if (!_everUp) return;
    if (s.contains("unstable")) {
      _grace?.cancel();
      _grace = Timer(const Duration(seconds: 4), () {
        if (_rtc.status.value.contains("unstable")) value = true;
      });
    } else {
      _grace?.cancel();
      value = true;
    }
  }

  @override
  void dispose() {
    _rtc.status.removeListener(_check);
    _grace?.cancel();
    super.dispose();
  }
}

/// Puts the connection-lost screen over [child] while [watch] says the link
/// is down. The child stays underneath, so its state (tabs, scroll position,
/// the open folder) is still there when the connection comes back.
class LinkGuard extends StatelessWidget {
  final LinkWatch watch;
  final Widget child;
  final String deviceName;

  const LinkGuard({
    super.key,
    required this.watch,
    required this.child,
    this.deviceName = "your laptop",
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final rtc = RtcService.instance;
    return Stack(
      fit: StackFit.expand,
      children: [
        child,
        ValueListenableBuilder<bool>(
          valueListenable: watch,
          builder: (context, lost, _) => AnimatedSwitcher(
            duration: const Duration(milliseconds: 350),
            child: lost
                ? GestureDetector(
                    key: const ValueKey('lost'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () {}, // keeps touches from reaching the screen underneath
                    child: ColoredBox(
                      color: p.background.withValues(alpha: 0.95),
                      child: ListenableBuilder(
                        listenable: rtc.status,
                        builder: (context, _) => ConnectingView(
                          deviceName: deviceName,
                          status: rtc.status.value,
                          lost: true,
                          onRetry: () => rtc.reconnect(),
                          onBack: () => Navigator.of(context).maybePop(),
                        ),
                      ),
                    ),
                  )
                : const SizedBox.shrink(key: ValueKey('ok')),
          ),
        ),
      ],
    );
  }
}
