import '../../../core/services/firebase_service.dart';
import '../../../models/system_notification_model.dart';

class PromotionService {
  PromotionService._();
  static final PromotionService instance = PromotionService._();

  Future<SystemNotificationModel?> getActivePromotion(
    String targetGroup,
  ) async {
    final snapshot = await FirebaseService.firestore
        .collection(FirebaseService.colSystemNotifications)
        .where('targetGroup', whereIn: ['ALL', targetGroup])
        .get();
    final now = DateTime.now();
    final promotions =
        snapshot.docs
            .map(SystemNotificationModel.fromFirestore)
            .where((promotion) => promotion.isActiveAt(now))
            .toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return promotions.isEmpty ? null : promotions.first;
  }
}
