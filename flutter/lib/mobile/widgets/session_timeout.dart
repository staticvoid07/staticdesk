import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:get/get.dart';

/// StaticDesk: end a remote-control session on its own after a chosen length
/// of time, picked on the connection page before connecting.
///
/// The countdown is wall-clock time since the session opened, not idle time.
/// It is checked against a deadline every few seconds rather than held in one
/// long Timer, so time spent with the app in the background still counts, and
/// it is re-checked as soon as the app returns to the foreground.
class SessionTimeout {
  SessionTimeout._();
  static final SessionTimeout instance = SessionTimeout._();

  /// Selectable lengths in minutes; 0 means off.
  static const List<int> choices = [0, 15, 30, 60, 120, 240];
  static const Duration _warnBefore = Duration(minutes: 1);
  static const Duration _checkEvery = Duration(seconds: 5);

  Timer? _timer;
  DateTime? _deadline;
  bool _warned = false;

  /// The chosen length in minutes, or 0 when off. Anything not in [choices]
  /// reads as off, so a stale or hand-edited value cannot end sessions early.
  static int get minutes {
    final v = int.tryParse(bind.mainGetLocalOption(key: kOptionSessionTimeout));
    return (v != null && choices.contains(v)) ? v : 0;
  }

  static Future<void> setMinutes(int m) => bind.mainSetLocalOption(
      key: kOptionSessionTimeout, value: m == 0 ? '' : '$m');

  static String label(int m) {
    if (m == 0) return translate('Off');
    if (m < 60) return '$m min';
    return '${m ~/ 60} h';
  }

  void attach() {
    detach();
    final m = minutes;
    if (m == 0) return;
    _deadline = DateTime.now().add(Duration(minutes: m));
    _warned = false;
    _timer = Timer.periodic(_checkEvery, (_) => _check());
    // The choice persists between sessions, so say it is on - a forgotten
    // timeout would otherwise look like a dropped connection.
    WidgetsBinding.instance.addPostFrameCallback(
        (_) => showToast('${translate('Session timeout')}: ${label(m)}'));
  }

  void detach() {
    _timer?.cancel();
    _timer = null;
    _deadline = null;
  }

  void onAppForeground() => _check();

  void _check() {
    final deadline = _deadline;
    if (deadline == null) return;
    final left = deadline.difference(DateTime.now());
    if (left <= Duration.zero) {
      detach();
      showToast(translate('Session timed out'),
          timeout: const Duration(seconds: 5));
      // Not clientClose: that asks for confirmation, and nobody may be there
      // to answer it.
      closeConnection();
      return;
    }
    if (!_warned && left <= _warnBefore) {
      _warned = true;
      showToast(translate('Session ends in 1 minute'),
          timeout: const Duration(seconds: 5));
    }
  }
}

/// StaticDesk: leave a session whose connection dropped and did not come back.
///
/// The session page holds a wakelock, so an error dialog left on screen would
/// keep the phone awake indefinitely. Upstream's own retries keep running in
/// the meantime; reconnecting within [_giveUpAfter] cancels the exit.
class LostConnectionExit {
  LostConnectionExit._();
  static final LostConnectionExit instance = LostConnectionExit._();

  static const Duration _giveUpAfter = Duration(seconds: 30);

  Worker? _worker;
  Timer? _timer;

  void attach(FFI ffi) {
    detach();
    // gFFI outlives sessions; a flag left set by the last one must not count.
    ffi.ffiModel.connectionLost.value = false;
    _worker = ever<bool>(ffi.ffiModel.connectionLost, (lost) {
      _timer?.cancel();
      _timer = lost ? Timer(_giveUpAfter, closeConnection) : null;
    });
  }

  void detach() {
    _worker?.dispose();
    _worker = null;
    _timer?.cancel();
    _timer = null;
  }
}

/// Session-timeout picker shown under the ID field on the connection page.
class SessionTimeoutPicker extends StatefulWidget {
  const SessionTimeoutPicker({Key? key}) : super(key: key);

  @override
  State<SessionTimeoutPicker> createState() => _SessionTimeoutPickerState();
}

class _SessionTimeoutPickerState extends State<SessionTimeoutPicker> {
  int _minutes = SessionTimeout.minutes;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(Icons.timer_outlined, size: 20, color: MyTheme.darkGray),
        const SizedBox(width: 8),
        Expanded(
          child: Text(translate('Session timeout'),
              style: TextStyle(color: MyTheme.darkGray)),
        ),
        DropdownButton<int>(
          value: _minutes,
          underline: const SizedBox.shrink(),
          items: [
            for (final m in SessionTimeout.choices)
              DropdownMenuItem(value: m, child: Text(SessionTimeout.label(m))),
          ],
          onChanged: (m) async {
            if (m == null) return;
            await SessionTimeout.setMinutes(m);
            setState(() => _minutes = m);
          },
        ),
      ],
    ).paddingSymmetric(horizontal: 16);
  }
}
