import 'package:flutter/material.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_enums.dart';
import '../../../models/system_notification_model.dart';
import '../../../models/user_notification_model.dart';
import '../services/notification_service.dart';

class NotificationBadgeIcon extends StatefulWidget {
  final String? uid;
  final UserRole role;

  const NotificationBadgeIcon({
    super.key,
    required this.uid,
    required this.role,
  });

  @override
  State<NotificationBadgeIcon> createState() => _NotificationBadgeIconState();
}

class _NotificationBadgeIconState extends State<NotificationBadgeIcon> {
  late Stream<List<SystemNotificationModel>> _broadcasts;
  late Stream<List<UserNotificationModel>> _orders;
  late Stream<Set<String>> _readKeys;

  @override
  void initState() {
    super.initState();
    _configureStreams();
  }

  @override
  void didUpdateWidget(covariant NotificationBadgeIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uid != widget.uid || oldWidget.role != widget.role) {
      _configureStreams();
    }
  }

  void _configureStreams() {
    final uid = widget.uid;
    if (uid == null || uid.isEmpty) return;

    _broadcasts = NotificationService.instance.watchBroadcasts(widget.role);
    _orders = NotificationService.instance.watchOrderNotifications(uid);
    _readKeys = NotificationService.instance.watchReadNotificationKeys(uid);
  }

  @override
  Widget build(BuildContext context) {
    final uid = widget.uid;
    if (uid == null || uid.isEmpty) {
      return const Icon(Icons.notifications_none);
    }

    return StreamBuilder(
      stream: _broadcasts,
      builder: (context, broadcastSnapshot) {
        return StreamBuilder(
          stream: _orders,
          builder: (context, orderSnapshot) {
            return StreamBuilder<Set<String>>(
              stream: _readKeys,
              builder: (context, readSnapshot) {
                final broadcasts = broadcastSnapshot.data;
                final orders = orderSnapshot.data;
                final readKeys = readSnapshot.data;
                final count = broadcasts == null ||
                        orders == null ||
                        readKeys == null
                    ? 0
                    : broadcasts.where((item) {
                            final key = NotificationService.instance.readKey(
                              NotificationService.broadcastReadType,
                              item.id,
                            );
                            return !readKeys.contains(key);
                          }).length +
                          orders.where((item) {
                            final key = NotificationService.instance.readKey(
                              NotificationService.orderReadType,
                              item.id,
                            );
                            return !readKeys.contains(key);
                          }).length;

                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    const Icon(Icons.notifications_none),
                    if (count > 0)
                      Positioned(
                        top: -7,
                        right: -9,
                        child: Container(
                          constraints: const BoxConstraints(
                            minWidth: 17,
                            minHeight: 17,
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          decoration: const BoxDecoration(
                            color: AppColors.error,
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            count > 99 ? '99+' : '$count',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 9,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }
}
