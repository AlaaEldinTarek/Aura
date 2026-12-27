import 'dart:async';
import 'dart:collection';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

enum AuraAlertKind { info, success, warning, error }

/// Centered in-app alerts, one at a time (docs/designs/centered-app-alerts.md).
///
/// A message is an overlay entry, not a route, so a caller's `Navigator.pop` or
/// screen change right after showing it never removes it.
class AuraAlert {
  AuraAlert._();

  static const autoCloseAfter = Duration(seconds: 2);

  static final Queue<_Pending> _waiting = Queue<_Pending>();
  static _Pending? _active;
  static _BackObserver? _backObserver;

  /// Lets Android back close a visible message. Call once before `runApp`, so
  /// this observer is asked before the app's navigator.
  static void attachBackHandler() {
    if (_backObserver != null) return;
    _backObserver = _BackObserver();
    WidgetsBinding.instance.addObserver(_backObserver!);
  }

  /// Where messages are drawn. Capture it before an await when [context] may be
  /// gone by the time there is something to say.
  static OverlayState hostOf(BuildContext context) =>
      Overlay.of(context, rootOverlay: true);

  /// Style for an alert's main button: the first theme pair that is readable.
  /// The brand dark theme's own container pair is not.
  static ButtonStyle actionStyle(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    double contrast(Color a, Color b) {
      final x = a.computeLuminance(), y = b.computeLuminance();
      return x > y ? (x + 0.05) / (y + 0.05) : (y + 0.05) / (x + 0.05);
    }

    var background = scheme.primaryContainer;
    var foreground = scheme.onPrimaryContainer;
    if (contrast(background, foreground) < 4.5) {
      background = scheme.primary;
      foreground = scheme.onPrimary;
      if (contrast(background, foreground) < 4.5) {
        foreground = contrast(background, Colors.black) >
                contrast(background, Colors.white)
            ? Colors.black
            : Colors.white;
      }
    }
    return FilledButton.styleFrom(
        backgroundColor: background, foregroundColor: foreground);
  }

  /// Shows a message. Completes true only if the action button was chosen.
  ///
  /// Without [actionLabel] there is one button (OK, or Close for errors); with
  /// it, [dismissLabel] (Close) and the action. [isValid] is checked before and
  /// while showing; once false the alert is dropped. A new alert with the same
  /// [tag] replaces the older one. With [autoClose] it goes away by itself after
  /// [autoCloseAfter]; success messages without an action do so by default.
  static Future<bool> show(
    BuildContext context, {
    required String message,
    AuraAlertKind kind = AuraAlertKind.info,
    String? title,
    String? dismissLabel,
    String? actionLabel,
    VoidCallback? onAction,
    VoidCallback? onBack,
    bool Function()? isValid,
    String? tag,
    bool? autoClose,
  }) =>
      showOn(
        hostOf(context),
        message: message,
        kind: kind,
        title: title,
        dismissLabel: dismissLabel,
        actionLabel: actionLabel,
        onAction: onAction,
        onBack: onBack,
        isValid: isValid,
        tag: tag,
        autoClose: autoClose,
      );

  static Future<bool> showOn(
    OverlayState host, {
    required String message,
    AuraAlertKind kind = AuraAlertKind.info,
    String? title,
    String? dismissLabel,
    String? actionLabel,
    VoidCallback? onAction,
    VoidCallback? onBack,
    bool Function()? isValid,
    String? tag,
    bool? autoClose,
  }) {
    // Repeated taps must not stack up identical messages.
    if (actionLabel == null && tag == null) {
      for (final p in [if (_active != null) _active!, ..._waiting]) {
        if (p is _Message &&
            p.host == host &&
            host.mounted &&
            p.message == message &&
            p.title == title &&
            p.actionLabel == null) {
          return Future.value(false);
        }
      }
    }
    final request = _Message(
      host: host,
      message: message,
      kind: kind,
      title: title,
      dismissLabel: dismissLabel,
      actionLabel: actionLabel,
      onAction: onAction,
      onBack: onBack,
      isValid: isValid,
      tag: tag,
      // Never take an action button away on a timer.
      autoClose:
          actionLabel == null && (autoClose ?? kind == AuraAlertKind.success),
    );
    _enqueue(request);
    return request.result.future;
  }

  /// Queues a dialog the app raises on its own, so it never stacks with another
  /// alert. Completes with null if it was dismissed or dropped. Do not call it
  /// from inside another queued dialog: it would wait for that one to close.
  static Future<T?> dialog<T>(
    BuildContext context, {
    required WidgetBuilder builder,
    bool barrierDismissible = true,
    bool Function()? isValid,
  }) {
    final request = _Modal<T>(
      context: context,
      host: hostOf(context),
      builder: builder,
      barrierDismissible: barrierDismissible,
      isValid: isValid,
    );
    _enqueue(request);
    return request.result.future;
  }

  /// Drops every alert, e.g. after signing out.
  static void clear() {
    final all = [..._waiting, if (_active != null) _active!];
    _waiting.clear();
    for (final p in all) {
      p.cancel();
    }
  }

  static void _enqueue(_Pending request) {
    // The tree that showed the active alert is gone.
    if (_active != null && !_active!.host.mounted) _active!.cancel();
    if (request.tag != null) {
      for (final p in [..._waiting, if (_active != null) _active!]) {
        if (p.tag == request.tag) p.cancel();
      }
    }
    _waiting.add(request);
    _pump();
  }

  static void _pump() {
    if (_active != null) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => _pump());
      return;
    }
    while (_waiting.isNotEmpty) {
      final next = _waiting.removeFirst();
      if (!next.host.mounted || !next.valid) {
        next.cancel();
        continue;
      }
      _active = next;
      next.present();
      return;
    }
  }

  static void _finished(_Pending request) {
    if (identical(_active, request)) {
      _active = null;
      scheduleMicrotask(_pump);
    } else {
      _waiting.remove(request);
    }
  }
}

abstract class _Pending {
  _Pending({required this.host, this.isValid, this.tag});

  final OverlayState host;
  final bool Function()? isValid;
  final String? tag;

  bool get valid => isValid?.call() ?? true;

  void present();
  void cancel();
}

class _Message extends _Pending {
  _Message({
    required super.host,
    required this.message,
    required this.kind,
    this.title,
    this.dismissLabel,
    this.actionLabel,
    this.onAction,
    this.onBack,
    super.isValid,
    super.tag,
    this.autoClose = false,
  });

  final bool autoClose;
  final String message;
  final AuraAlertKind kind;
  final String? title;
  final String? dismissLabel;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback? onBack;
  final result = Completer<bool>();
  OverlayEntry? _entry;

  @override
  void present() {
    _entry = OverlayEntry(builder: (_) => _MessageView(this));
    host.insert(_entry!);
  }

  void close({bool accepted = false}) {
    if (result.isCompleted) return;
    final act = accepted && valid;
    final entry = _entry;
    _entry = null;
    if (entry != null && host.mounted) {
      entry
        ..remove()
        ..dispose();
    }
    result.complete(act);
    AuraAlert._finished(this);
    if (act) onAction?.call();
  }

  @override
  void cancel() => close();
}

class _Modal<T> extends _Pending {
  _Modal({
    required this.context,
    required super.host,
    required this.builder,
    required this.barrierDismissible,
    super.isValid,
  });

  final BuildContext context;
  final WidgetBuilder builder;
  final bool barrierDismissible;
  final result = Completer<T?>();
  NavigatorState? _navigator;
  DialogRoute<T>? _route;

  @override
  bool get valid => context.mounted && super.valid;

  @override
  void present() {
    final navigator = Navigator.of(context, rootNavigator: true);
    final route = DialogRoute<T>(
      context: context,
      barrierDismissible: barrierDismissible,
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      builder: (dialogContext) => _Guard(
        isValid: isValid,
        onInvalid: cancel,
        onDispose: () => _done(null),
        child: Builder(builder: builder),
      ),
    );
    _navigator = navigator;
    _route = route;
    navigator.push(route).then(_done);
  }

  void _done(T? value) {
    if (result.isCompleted) return;
    result.complete(value);
    AuraAlert._finished(this);
  }

  @override
  void cancel() {
    final route = _route;
    if (route != null && route.isActive && (_navigator?.mounted ?? false)) {
      _navigator!.removeRoute(route);
    }
    _done(null);
  }
}

/// Polls [isValid] while its alert is on screen, and ends a timed one.
class _Guard extends StatefulWidget {
  const _Guard({
    required this.child,
    required this.onInvalid,
    required this.onDispose,
    this.isValid,
    this.onTimeout,
  });

  final Widget child;
  final VoidCallback? onTimeout;
  final bool Function()? isValid;
  final VoidCallback onInvalid;
  final VoidCallback onDispose;

  @override
  State<_Guard> createState() => _GuardState();
}

class _GuardState extends State<_Guard> {
  Timer? _timer;
  Timer? _timeout;

  @override
  void initState() {
    super.initState();
    if (widget.onTimeout != null) {
      _timeout = Timer(AuraAlert.autoCloseAfter, widget.onTimeout!);
    }
    if (widget.isValid != null) {
      _timer = Timer.periodic(const Duration(milliseconds: 250), (timer) {
        if (widget.isValid!()) return;
        timer.cancel();
        widget.onInvalid();
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timeout?.cancel();
    widget.onDispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _MessageView extends StatelessWidget {
  const _MessageView(this.request);

  final _Message request;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final (icon, color) = switch (request.kind) {
      AuraAlertKind.info => (Icons.info_outline, scheme.onSurface),
      AuraAlertKind.success => (
          Icons.check_circle_outline,
          dark ? const Color(0xFF81C784) : const Color(0xFF2E7D32),
        ),
      AuraAlertKind.warning => (
          Icons.warning_amber_rounded,
          dark ? const Color(0xFFFFB74D) : const Color(0xFF8A4B00),
        ),
      AuraAlertKind.error => (
          Icons.error_outline,
          dark ? const Color(0xFFFF8A80) : const Color(0xFFC62828),
        ),
    };
    final hasAction = request.actionLabel != null;
    final dismiss = request.dismissLabel ??
        (hasAction || request.kind == AuraAlertKind.error
            ? 'close'.tr()
            : 'ok'.tr());
    final filled = AuraAlert.actionStyle(context);

    return _Guard(
      isValid: request.isValid,
      onInvalid: request.cancel,
      onTimeout: request.autoClose ? request.close : null,
      // Only reached with the alert still open if the whole tree is torn down.
      onDispose: request.cancel,
      child: BlockSemantics(
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): request.close,
          },
          child: FocusScope(
            autofocus: true,
            child: Stack(
              children: [
                ModalBarrier(color: Colors.black54, onDismiss: request.close),
                AlertDialog(
                  scrollable: true,
                  backgroundColor: scheme.surface,
                  surfaceTintColor: Colors.transparent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                    side: BorderSide(color: scheme.outline),
                  ),
                  icon: Icon(icon, color: color, size: 40),
                  title: request.title == null
                      ? null
                      : Text(
                          request.title!,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleLarge
                              ?.copyWith(color: scheme.onSurface),
                        ),
                  content: Text(
                    request.message,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyLarge
                        ?.copyWith(color: scheme.onSurface),
                  ),
                  actionsAlignment: MainAxisAlignment.center,
                  actions: [
                    if (hasAction) ...[
                      TextButton(
                        onPressed: request.close,
                        style: TextButton.styleFrom(
                            foregroundColor: scheme.onSurface),
                        child: Text(dismiss),
                      ),
                      FilledButton(
                        onPressed: () => request.close(accepted: true),
                        style: filled,
                        child: Text(request.actionLabel!),
                      ),
                    ] else
                      FilledButton(
                        onPressed: request.close,
                        style: filled,
                        child: Text(dismiss),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BackObserver with WidgetsBindingObserver {
  @override
  Future<bool> didPopRoute() async {
    final active = AuraAlert._active;
    // A queued dialog is a route: the navigator handles back for it.
    if (active is! _Message || !active.host.mounted) return false;
    active.close();
    active.onBack?.call();
    return true;
  }
}
