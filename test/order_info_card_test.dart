import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jet_post/modules/driver/widgets/order_info_card.dart';

void main() {
  Widget buildCard({
    required double price,
    double driverBonus = 0,
    String? driverPromotionName,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: OrderInfoCard(
          pickupLabel: 'Điểm đón',
          pickupAddress: 'Điểm A',
          pickupLat: 0,
          pickupLng: 0,
          dropoffLabel: 'Điểm đến',
          dropoffAddress: 'Điểm B',
          dropoffLat: 0,
          dropoffLng: 0,
          distanceKm: 3.6,
          price: price,
          driverBonus: driverBonus,
          driverPromotionName: driverPromotionName,
        ),
      ),
    );
  }

  testWidgets('shows driver fare, promotion, and total', (tester) async {
    await tester.pumpWidget(
      buildCard(
        price: 27720,
        driverBonus: 3000,
        driverPromotionName: 'Thưởng tài xế',
      ),
    );

    expect(find.text('Tổng 30.720đ'), findsOneWidget);
    expect(find.text('Cước tài xế: 27.720đ'), findsOneWidget);
    expect(find.text('Thưởng tài xế: +3.000đ'), findsOneWidget);
  });

  testWidgets('keeps the normal fare display when there is no bonus', (
    tester,
  ) async {
    await tester.pumpWidget(buildCard(price: 27720));

    expect(find.text('27.720đ'), findsOneWidget);
    expect(find.textContaining('Ưu đãi tài xế'), findsNothing);
  });
}
