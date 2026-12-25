import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:montotem/core/localization/app_localizations.dart';
import 'package:montotem/core/offline/outbox_service.dart';

class OutboxNotificationHost extends StatefulWidget {
  const OutboxNotificationHost({super.key, required this.child});

  final Widget child;

  @override
  State<OutboxNotificationHost> createState() => _OutboxNotificationHostState();
}

class _OutboxNotificationHostState extends State<OutboxNotificationHost> {
  final GlobalKey<ScaffoldMessengerState> _messengerKey =
      GlobalKey<ScaffoldMessengerState>();
  final Set<String> _affichees = <String>{};
  StreamSubscription<OutboxNotification>? _souscription;
  final OutboxService _outbox = OutboxService.instance;

  @override
  void initState() {
    super.initState();
    _souscription = _outbox.notificationStream.listen(_afficher);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final notification in _outbox.notificationsNonLues()) {
        _afficher(notification);
      }
    });
  }

  @override
  void dispose() {
    unawaited(_souscription?.cancel());
    super.dispose();
  }

  void _afficher(OutboxNotification notification) {
    if (!mounted || !_affichees.add(notification.id)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final messenger = _messengerKey.currentState;
      if (messenger == null) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            notification.messageKey == null
                ? notification.message
                : context.tr(notification.messageKey!),
          ),
          duration: const Duration(seconds: 8),
          action: notification.retryable
              ? SnackBarAction(
                  label: context.tr('retry'),
                  onPressed: () => unawaited(_reessayer(notification)),
                )
              : null,
        ),
      );
      _outbox.acquitterNotification(notification.id);
    });
  }

  Future<void> _reessayer(OutboxNotification notification) async {
    try {
      await _outbox.reessayerManuellement(notification.requestId);
    } on OutboxException catch (e) {
      _messengerKey.currentState?.showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    }
  }

  @override
  Widget build(BuildContext context) =>
      ScaffoldMessenger(key: _messengerKey, child: widget.child);
}
