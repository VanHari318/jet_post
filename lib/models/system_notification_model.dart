import 'package:cloud_firestore/cloud_firestore.dart';
import '../core/constants/app_enums.dart';

/// Thực thể Dữ liệu Thông Báo Phát Sóng (System Notifications Collection)
/// Quản trị viên Admin phát cảnh báo thời tiết, sự cố vận hành cho toàn hệ thống
class SystemNotificationModel {
  final String id; // Mã thông báo Auto ID
  final String title; // Tiêu đề thông báo
  final String body; // Nội dung hướng dẫn vận hành
  final String targetGroup; // ALL | DRIVERS | CUSTOMERS
  final NotificationPriority priority; // NORMAL | HIGH | URGENT
  final String createdBy; // UID quản trị viên phát sóng
  final DateTime createdAt; // Thời điểm phát thông báo
  final DateTime? expiresAt; // Thời điểm hết hạn hiển thị
  final bool isPromotion;
  final String? promotionName;
  final String? discountType;
  final double? discountValue;
  final String? promoCode;
  final DateTime? startsAt;

  SystemNotificationModel({
    required this.id,
    required this.title,
    required this.body,
    this.targetGroup = 'ALL',
    this.priority = NotificationPriority.normal,
    required this.createdBy,
    required this.createdAt,
    this.expiresAt,
    this.isPromotion = false,
    this.promotionName,
    this.discountType,
    this.discountValue,
    this.promoCode,
    this.startsAt,
  });

  double adjustmentFor(double fare) {
    final value = discountValue ?? 0;
    if (discountType == 'PERCENT') {
      return (fare * value / 100).roundToDouble();
    }
    return value.roundToDouble();
  }

  bool isActiveAt(DateTime time) =>
      isPromotion &&
      startsAt != null &&
      !startsAt!.isAfter(time) &&
      (expiresAt == null || expiresAt!.isAfter(time));

  double customerPriceFor(double fare) =>
      (fare - adjustmentFor(fare)).clamp(0, fare).toDouble();

  factory SystemNotificationModel.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    return SystemNotificationModel(
      id: doc.id,
      title: data['title'] as String? ?? '',
      body: data['body'] as String? ?? '',
      targetGroup: data['targetGroup'] as String? ?? 'ALL',
      priority: NotificationPriority.fromFirestore(data['priority'] as String?),
      createdBy: data['createdBy'] as String? ?? 'system_admin',
      createdAt: (data['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
      expiresAt: (data['expiresAt'] as Timestamp?)?.toDate(),
      isPromotion: data['isPromotion'] as bool? ?? false,
      promotionName: data['promotionName'] as String?,
      discountType: data['discountType'] as String?,
      discountValue: (data['discountValue'] as num?)?.toDouble(),
      promoCode: data['promoCode'] as String?,
      startsAt: (data['startsAt'] as Timestamp?)?.toDate(),
    );
  }

  Map<String, dynamic> toFirestore() {
    return {
      'title': title,
      'body': body,
      'targetGroup': targetGroup,
      'priority': priority.toFirestore(),
      'createdBy': createdBy,
      'createdAt': Timestamp.fromDate(createdAt),
      'expiresAt': expiresAt != null ? Timestamp.fromDate(expiresAt!) : null,
      'isPromotion': isPromotion,
      'promotionName': promotionName,
      'discountType': discountType,
      'discountValue': discountValue,
      'promoCode': promoCode,
      'startsAt': startsAt != null ? Timestamp.fromDate(startsAt!) : null,
    };
  }
}
