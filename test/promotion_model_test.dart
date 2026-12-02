import 'package:flutter_test/flutter_test.dart';
import 'package:jet_post/models/system_notification_model.dart';

void main() {
  group('SystemNotificationModel promotion amounts', () {
    SystemNotificationModel promotion({
      required String type,
      required double value,
    }) {
      return SystemNotificationModel(
        id: 'promotion',
        title: 'Promotion',
        body: '',
        isPromotion: true,
        discountType: type,
        discountValue: value,
        createdBy: 'admin',
        createdAt: DateTime(2026),
      );
    }

    test('calculates percentage discounts and driver bonuses', () {
      final offer = promotion(type: 'PERCENT', value: 20);

      expect(offer.adjustmentFor(10000), 2000);
      expect(offer.customerPriceFor(10000), 8000);
    });

    test('calculates fixed amounts and prevents negative customer fares', () {
      final offer = promotion(type: 'VND', value: 4000);
      final largeOffer = promotion(type: 'VND', value: 15000);

      expect(offer.adjustmentFor(10000), 4000);
      expect(offer.customerPriceFor(10000), 6000);
      expect(largeOffer.customerPriceFor(10000), 0);
    });

    test('only applies a promotion inside its validity window', () {
      final offer = SystemNotificationModel(
        id: 'scheduled',
        title: 'Promotion',
        body: '',
        isPromotion: true,
        startsAt: DateTime(2026, 11, 25),
        expiresAt: DateTime(2026, 11, 26),
        createdBy: 'admin',
        createdAt: DateTime(2026, 11, 25),
      );

      expect(offer.isActiveAt(DateTime(2026, 11, 24, 23, 59)), isFalse);
      expect(offer.isActiveAt(DateTime(2026, 11, 25, 12)), isTrue);
      expect(offer.isActiveAt(DateTime(2026, 11, 26)), isFalse);
    });
  });
}
