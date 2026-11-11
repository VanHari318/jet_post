import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../core/constants/app_colors.dart';
import '../../../models/system_notification_model.dart';
import '../../../models/user_model.dart';
import '../../../models/user_notification_model.dart';
import '../services/notification_service.dart';
import '../services/user_service.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  late final Future<UserModel?> _profileFuture;

  @override
  void initState() {
    super.initState();
    _profileFuture = UserService.instance.getCurrentUserProfile();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<UserModel?>(
      future: _profileFuture,
      builder: (context, profileSnapshot) {
        if (profileSnapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (profileSnapshot.hasError) {
          return Scaffold(
            appBar: AppBar(title: const Text('Thông báo')),
            body: Center(
              child: Text('Không tải được hồ sơ: ${profileSnapshot.error}'),
            ),
          );
        }

        final user = profileSnapshot.data;
        if (user == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Thông báo')),
            body: const Center(
              child: Text('Vui lòng đăng nhập để xem thông báo.'),
            ),
          );
        }

        return DefaultTabController(
          length: 2,
          child: Scaffold(
            appBar: AppBar(
              title: const Text('Thông báo'),
              bottom: const TabBar(
                tabs: [
                  Tab(icon: Icon(Icons.local_offer_outlined), text: 'Ưu đãi'),
                  Tab(
                    icon: Icon(Icons.receipt_long_outlined),
                    text: 'Đơn hàng',
                  ),
                ],
              ),
            ),
            body: TabBarView(
              children: [
                _BroadcastList(user: user),
                _OrderNotificationList(user: user),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _BroadcastList extends StatefulWidget {
  final UserModel user;

  const _BroadcastList({required this.user});

  @override
  State<_BroadcastList> createState() => _BroadcastListState();
}

class _BroadcastListState extends State<_BroadcastList> {
  late final Stream<List<SystemNotificationModel>> _broadcastStream;
  late final Stream<Set<String>> _readStream;

  @override
  void initState() {
    super.initState();
    _broadcastStream = NotificationService.instance.watchBroadcasts(
      widget.user.role,
    );
    _readStream = NotificationService.instance.watchReadNotificationKeys(
      widget.user.id,
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<SystemNotificationModel>>(
      stream: _broadcastStream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _StreamError(message: '${snapshot.error}');
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final items = snapshot.data!;
        if (items.isEmpty) return const _EmptyNotifications();
        return StreamBuilder<Set<String>>(
          stream: _readStream,
          builder: (context, readSnapshot) {
            if (readSnapshot.hasError) {
              return _StreamError(message: '${readSnapshot.error}');
            }
            if (!readSnapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final readKeys = readSnapshot.data!;
            return ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: items.length,
              itemBuilder: (context, index) {
                final item = items[index];
                final readKey = NotificationService.instance.readKey(
                  NotificationService.broadcastReadType,
                  item.id,
                );
                return _NotificationCard(
                  title: item.title,
                  body: item.body,
                  createdAt: item.createdAt,
                  icon: Icons.local_offer_outlined,
                  color: AppColors.secondary,
                  isRead: readKeys.contains(readKey),
                  onTap: () => _markRead(
                    context,
                    userId: widget.user.id,
                    type: NotificationService.broadcastReadType,
                    notificationId: item.id,
                  ),
                );
              },
            );
          },
        );
      },
    );
  }
}

class _OrderNotificationList extends StatefulWidget {
  final UserModel user;

  const _OrderNotificationList({required this.user});

  @override
  State<_OrderNotificationList> createState() => _OrderNotificationListState();
}

class _OrderNotificationListState extends State<_OrderNotificationList> {
  late final Stream<List<UserNotificationModel>> _orderStream;
  late final Stream<Set<String>> _readStream;

  @override
  void initState() {
    super.initState();
    _orderStream = NotificationService.instance.watchOrderNotifications(
      widget.user.id,
    );
    _readStream = NotificationService.instance.watchReadNotificationKeys(
      widget.user.id,
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<UserNotificationModel>>(
      stream: _orderStream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _StreamError(message: '${snapshot.error}');
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final items = snapshot.data!;
        if (items.isEmpty) return const _EmptyNotifications();
        return StreamBuilder<Set<String>>(
          stream: _readStream,
          builder: (context, readSnapshot) {
            if (readSnapshot.hasError) {
              return _StreamError(message: '${readSnapshot.error}');
            }
            if (!readSnapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final readKeys = readSnapshot.data!;
            return ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: items.length,
              itemBuilder: (context, index) {
                final item = items[index];
                final readKey = NotificationService.instance.readKey(
                  NotificationService.orderReadType,
                  item.id,
                );
                return _NotificationCard(
                  title: item.title,
                  body: item.body,
                  createdAt: item.createdAt,
                  icon: Icons.receipt_long_outlined,
                  color: AppColors.primary,
                  isRead: readKeys.contains(readKey),
                  onTap: () => _markRead(
                    context,
                    userId: widget.user.id,
                    type: NotificationService.orderReadType,
                    notificationId: item.id,
                  ),
                );
              },
            );
          },
        );
      },
    );
  }
}

Future<void> _markRead(
  BuildContext context, {
  required String userId,
  required String type,
  required String notificationId,
}) async {
  try {
    await NotificationService.instance.markNotificationRead(
      uid: userId,
      type: type,
      notificationId: notificationId,
    );
  } catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Không thể cập nhật trạng thái đã đọc: $error')),
    );
  }
}

class _NotificationCard extends StatelessWidget {
  final String title;
  final String body;
  final DateTime createdAt;
  final IconData icon;
  final Color color;
  final bool isRead;
  final VoidCallback onTap;

  const _NotificationCard({
    required this.title,
    required this.body,
    required this.createdAt,
    required this.icon,
    required this.color,
    required this.isRead,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: isRead
          ? Theme.of(context).colorScheme.surface
          : Colors.red.withAlpha(18),
      child: ListTile(
        onTap: isRead ? null : onTap,
        leading: CircleAvatar(
          backgroundColor: color.withAlpha(25),
          child: Icon(icon, color: color),
        ),
        trailing: isRead
            ? null
            : const Icon(Icons.circle, color: Colors.red, size: 10),
        title: Text(
          title,
          style: TextStyle(
            fontWeight: isRead ? FontWeight.w500 : FontWeight.bold,
          ),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Text(
            '$body\n${DateFormat('dd/MM/yyyy HH:mm').format(createdAt)}',
          ),
        ),
        isThreeLine: true,
      ),
    );
  }
}

class _EmptyNotifications extends StatelessWidget {
  const _EmptyNotifications();

  @override
  Widget build(BuildContext context) =>
      const Center(child: Text('Chưa có thông báo nào.'));
}

class _StreamError extends StatelessWidget {
  final String message;

  const _StreamError({required this.message});

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text('Không tải được thông báo: $message'),
    ),
  );
}
