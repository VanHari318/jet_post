import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import '../../../core/utils/app_logger.dart';
import '../../../models/delivery_model.dart';
import '../../../models/ride_model.dart';
import '../../user/services/user_service.dart';
import '../../../core/constants/app_enums.dart';
import '../../../core/utils/geohash_util.dart';

/// Loại chuyến đi của tài xế
enum TripType { ride, delivery }

/// Controller quản lý luồng nghiệp vụ khi tài xế đang thực hiện chuyến đi
/// Xử lý: cập nhật trạng thái theo từng bước, hủy chuyến, kết thúc chuyến
class DriverTripController {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  final String tripId;
  final TripType tripType;
  final String driverUid;

  // ── State Notifiers ──────────────────────────────────────────────────────
  final ValueNotifier<RideModel?> currentRide = ValueNotifier(null);
  final ValueNotifier<DeliveryModel?> currentDelivery = ValueNotifier(null);
  final ValueNotifier<bool> isUpdating = ValueNotifier(false);
  final ValueNotifier<String?> errorMessage = ValueNotifier(null);

  StreamSubscription<DocumentSnapshot>? _tripSub;
  bool _cancellationReleaseRequested = false;

  DriverTripController({
    required this.tripId,
    required this.tripType,
    required this.driverUid,
  });

  // ── Khởi tạo: lắng nghe realtime trip document ───────────────────────────
  void init() {
    _listenTrip();
  }

  Future<void> updateDriverLocation(
    double latitude,
    double longitude,
    double heading,
  ) async {
    if (driverUid.isEmpty) return;
    try {
      await _firestore.collection('drivers').doc(driverUid).update({
        'currentLat': latitude,
        'currentLng': longitude,
        'heading': heading,
        'geohash': GeohashUtil.encode(latitude, longitude, precision: 6),
        'lastActiveAt': FieldValue.serverTimestamp(),
      });
    } catch (error) {
      debugPrint('Không thể đồng bộ vị trí tài xế: $error');
      errorMessage.value = 'Không thể đồng bộ vị trí tài xế.';
    }
  }

  /// Lắng nghe realtime document của chuyến đang thực hiện
  void _listenTrip() {
    final collection = tripType == TripType.ride ? 'rides' : 'deliveries';

    _tripSub = _firestore
        .collection(collection)
        .doc(tripId)
        .snapshots()
        .listen(
          (snap) {
            if (!snap.exists) return;
            if (tripType == TripType.ride) {
              final ride = RideModel.fromFirestore(snap);
              currentRide.value = ride;
              if (ride.status == RideStatus.cancelled &&
                  !_cancellationReleaseRequested) {
                _cancellationReleaseRequested = true;
                unawaited(_releaseDriver());
              }
            } else {
              final delivery = DeliveryModel.fromFirestore(snap);
              currentDelivery.value = delivery;
              if (delivery.status == DeliveryStatus.cancelled &&
                  !_cancellationReleaseRequested) {
                _cancellationReleaseRequested = true;
                unawaited(_releaseDriver());
              }
            }
          },
          onError: (e) {
            errorMessage.value = 'Lỗi đồng bộ dữ liệu chuyến đi.';
          },
        );
  }

  // ── Advance Status — Xe Ôm ───────────────────────────────────────────────

  /// Chuyển sang trạng thái kế tiếp cho cuốc xe ôm
  /// accepted → arrivedPickup → inProgress → completed
  Future<bool> advanceRideStatus() async {
    final ride = currentRide.value;
    if (ride == null || isUpdating.value) return false;

    final nextStatus = _nextRideStatus(ride.status);
    if (nextStatus == null) return false;

    isUpdating.value = true;
    errorMessage.value = null;

    try {
      final updateData = <String, dynamic>{'status': nextStatus.toFirestore()};

      // Ghi timestamp khi hoàn thành
      if (nextStatus == RideStatus.completed) {
        updateData['completedAt'] = FieldValue.serverTimestamp();
      }

      await _firestore.collection('rides').doc(tripId).update(updateData);
      await _notifyOrderStatus(
        recipientUid: ride.customerId,
        recipientName: ride.customerName,
        orderId: ride.id,
        orderType: 'ride',
        title: _rideStatusTitle(nextStatus),
        body: _rideStatusMessage(nextStatus),
      );

      // Khi hoàn thành → cập nhật lại trạng thái tài xế
      if (nextStatus == RideStatus.completed) {
        await _releaseDriver(
          isCompleted: true,
          fare: ride.originalPrice ?? ride.price,
          bonus: ride.driverBonus,
        );
      }

      return true;
    } catch (e) {
      errorMessage.value = 'Không thể cập nhật trạng thái. Vui lòng thử lại.';
      return false;
    } finally {
      isUpdating.value = false;
    }
  }

  /// Tính trạng thái kế tiếp cho RideStatus
  RideStatus? _nextRideStatus(RideStatus current) {
    switch (current) {
      case RideStatus.accepted:
        return RideStatus.arrivedPickup;
      case RideStatus.arrivedPickup:
        return RideStatus.inProgress;
      case RideStatus.inProgress:
        return RideStatus.completed;
      default:
        return null; // Không thể tiến thêm
    }
  }

  // ── Advance Status — Giao Hàng ───────────────────────────────────────────

  /// Chuyển sang trạng thái kế tiếp cho đơn giao hàng
  /// accepted → pickedUp → inTransit
  Future<bool> advanceDeliveryStatus({String? pickupPhotoUrl}) async {
    final delivery = currentDelivery.value;
    if (delivery == null || isUpdating.value) return false;

    final nextStatus = _nextDeliveryStatus(delivery.status);
    if (nextStatus == null) return false;

    isUpdating.value = true;
    errorMessage.value = null;

    try {
      final updateData = <String, dynamic>{'status': nextStatus.toFirestore()};

      if (pickupPhotoUrl != null && pickupPhotoUrl.isNotEmpty) {
        updateData['pickupPhotoUrl'] = pickupPhotoUrl;
      }

      // Ghi timestamp khi hoàn thành giao hàng
      if (nextStatus == DeliveryStatus.completed) {
        updateData['deliveredAt'] = FieldValue.serverTimestamp();
      }

      await _firestore.collection('deliveries').doc(tripId).update(updateData);
      await _notifyOrderStatus(
        recipientUid: delivery.senderId,
        recipientName: delivery.senderName,
        orderId: delivery.id,
        orderType: 'delivery',
        title: _deliveryStatusTitle(nextStatus),
        body: _deliveryStatusMessage(nextStatus),
      );

      // Khi hoàn thành → cập nhật lại trạng thái tài xế
      if (nextStatus == DeliveryStatus.completed) {
        await _releaseDriver(
          isCompleted: true,
          fare: delivery.originalPrice ?? delivery.price,
          bonus: delivery.driverBonus,
        );
      }

      return true;
    } catch (e) {
      errorMessage.value = 'Không thể cập nhật trạng thái. Vui lòng thử lại.';
      return false;
    } finally {
      isUpdating.value = false;
    }
  }

  Future<void> _notifyOrderStatus({
    required String recipientUid,
    required String recipientName,
    required String orderId,
    required String orderType,
    required String title,
    required String body,
  }) async {
    try {
      await UserService.instance.sendOrderStatusUpdate(
        recipientUid: recipientUid,
        recipientName: recipientName,
        orderId: orderId,
        orderType: orderType,
        title: title,
        body: body,
      );
    } catch (error, stackTrace) {
      AppLogger.error(
        'DriverTripController',
        'Không gửi được thông báo/chat trạng thái đơn $orderId',
        error,
        stackTrace,
      );
    }
  }

  String _rideStatusTitle(RideStatus status) {
    switch (status) {
      case RideStatus.accepted:
        return 'Tài xế đã nhận đơn';
      case RideStatus.arrivedPickup:
        return 'Tài xế đã đến điểm đón';
      case RideStatus.inProgress:
        return 'Chuyến đi đang diễn ra';
      case RideStatus.completed:
        return 'Chuyến đi đã hoàn thành';
      default:
        return 'Cập nhật đơn hàng';
    }
  }

  String _rideStatusMessage(RideStatus status) {
    switch (status) {
      case RideStatus.accepted:
        return 'Tài xế đã nhận cuốc của bạn. Vui lòng kiểm tra chi tiết chuyến đi.';
      case RideStatus.arrivedPickup:
        return 'Tài xế đã đến điểm đón của bạn.';
      case RideStatus.inProgress:
        return 'Chuyến đi của bạn đang được thực hiện.';
      case RideStatus.completed:
        return 'Chuyến đi đã hoàn thành. Cảm ơn bạn đã sử dụng JetPost!';
      default:
        return 'Trạng thái đơn hàng của bạn đã được cập nhật.';
    }
  }

  String _deliveryStatusTitle(DeliveryStatus status) {
    switch (status) {
      case DeliveryStatus.accepted:
        return 'Tài xế đã nhận đơn giao hàng';
      case DeliveryStatus.pickedUp:
        return 'Tài xế đã lấy hàng';
      case DeliveryStatus.inTransit:
        return 'Đơn hàng đang được giao';
      case DeliveryStatus.completed:
        return 'Đơn hàng đã giao thành công';
      default:
        return 'Cập nhật đơn hàng';
    }
  }

  String _deliveryStatusMessage(DeliveryStatus status) {
    switch (status) {
      case DeliveryStatus.accepted:
        return 'Tài xế đã nhận đơn giao hàng của bạn.';
      case DeliveryStatus.pickedUp:
        return 'Tài xế đã đến lấy hàng.';
      case DeliveryStatus.inTransit:
        return 'Đơn hàng đang trên đường giao đến người nhận.';
      case DeliveryStatus.completed:
        return 'Đơn hàng đã được giao thành công.';
      default:
        return 'Trạng thái đơn hàng của bạn đã được cập nhật.';
    }
  }

  /// Hoàn thành giao hàng với mã OTP và ảnh PoD
  /// inTransit → completed
  Future<bool> completeDelivery({
    required String enteredOtp,
    String? podPhotoUrl,
  }) async {
    final delivery = currentDelivery.value;
    if (delivery == null || isUpdating.value) return false;

    // Kiểm tra OTP bàn giao (nếu đơn có cài đặt OTP)
    final correctOtp = delivery.handoverOtp?.trim();
    if (correctOtp != null && correctOtp.isNotEmpty) {
      if (enteredOtp.trim() != correctOtp) {
        errorMessage.value =
            'Mã OTP người nhận cung cấp không chính xác. Vui lòng kiểm tra lại!';
        return false;
      }
    }

    isUpdating.value = true;
    errorMessage.value = null;

    try {
      final updateData = <String, dynamic>{
        'status': DeliveryStatus.completed.toFirestore(),
        'deliveredAt': FieldValue.serverTimestamp(),
      };

      if (podPhotoUrl != null && podPhotoUrl.isNotEmpty) {
        updateData['podPhotoUrl'] = podPhotoUrl;
      }

      await _firestore.collection('deliveries').doc(tripId).update(updateData);
      await _notifyOrderStatus(
        recipientUid: delivery.senderId,
        recipientName: delivery.senderName,
        orderId: delivery.id,
        orderType: 'delivery',
        title: _deliveryStatusTitle(DeliveryStatus.completed),
        body: _deliveryStatusMessage(DeliveryStatus.completed),
      );

      // Giải phóng tài xế sau khi hoàn thành
      await _releaseDriver(
        isCompleted: true,
        fare: delivery.originalPrice ?? delivery.price,
        bonus: delivery.driverBonus,
      );

      return true;
    } catch (e) {
      errorMessage.value = 'Không thể hoàn tất giao hàng. Vui lòng thử lại.';
      return false;
    } finally {
      isUpdating.value = false;
    }
  }

  /// Tính trạng thái kế tiếp cho DeliveryStatus
  DeliveryStatus? _nextDeliveryStatus(DeliveryStatus current) {
    switch (current) {
      case DeliveryStatus.accepted:
        return DeliveryStatus.pickedUp;
      case DeliveryStatus.pickedUp:
        return DeliveryStatus.inTransit;
      case DeliveryStatus.inTransit:
        return DeliveryStatus.completed;
      default:
        return null;
    }
  }

  // ── Hủy Chuyến ───────────────────────────────────────────────────────────

  /// Tài xế hủy chuyến — cập nhật status cancelled lên Firestore
  Future<bool> cancelTrip(String reason) async {
    if (isUpdating.value) return false;
    isUpdating.value = true;
    errorMessage.value = null;

    try {
      final collection = tripType == TripType.ride ? 'rides' : 'deliveries';

      final cancelStatus = tripType == TripType.ride
          ? RideStatus.cancelled.toFirestore()
          : DeliveryStatus.cancelled.toFirestore();

      await _firestore.collection(collection).doc(tripId).update({
        'status': cancelStatus,
        'cancelReason': reason,
        'cancelledBy': 'driver',
      });

      if (tripType == TripType.ride) {
        final ride = currentRide.value;
        if (ride != null) {
          await _notifyOrderStatus(
            recipientUid: ride.customerId,
            recipientName: ride.customerName,
            orderId: ride.id,
            orderType: 'ride',
            title: 'Đơn hàng đã bị hủy',
            body: 'Tài xế đã hủy cuốc xe của bạn. Lý do: $reason',
          );
        }
      } else {
        final delivery = currentDelivery.value;
        if (delivery != null) {
          await _notifyOrderStatus(
            recipientUid: delivery.senderId,
            recipientName: delivery.senderName,
            orderId: delivery.id,
            orderType: 'delivery',
            title: 'Đơn hàng đã bị hủy',
            body: 'Tài xế đã hủy đơn giao hàng của bạn. Lý do: $reason',
          );
        }
      }

      // Giải phóng tài xế sau khi hủy
      await _releaseDriver();
      return true;
    } catch (e) {
      errorMessage.value = 'Không thể hủy chuyến. Vui lòng thử lại.';
      return false;
    } finally {
      isUpdating.value = false;
    }
  }

  // ── Helper: Giải phóng tài xế sau khi hoàn thành / hủy ──────────────────

  /// Đặt lại trạng thái tài xế về rảnh, tăng số chuyến và cộng thu nhập khi hoàn tất
  Future<void> _releaseDriver({
    bool isCompleted = false,
    double fare = 0,
    double bonus = 0,
  }) async {
    if (driverUid.isEmpty) return;
    try {
      final Map<String, dynamic> updateData = {
        'isBusy': false,
        'activeTripId': null,
        'lastActiveAt': FieldValue.serverTimestamp(),
      };

      final driverRef = _firestore.collection('drivers').doc(driverUid);
      if (!isCompleted) {
        await _firestore.runTransaction((transaction) async {
          final driverSnapshot = await transaction.get(driverRef);
          if (!driverSnapshot.exists ||
              driverSnapshot.data()?['activeTripId'] != tripId) {
            return;
          }
          transaction.update(driverRef, updateData);
        });
        return;
      }

      final earningsRef = _firestore
          .collection('driver_earnings')
          .doc(
            '${driverUid}__${tripType == TripType.ride ? 'ride' : 'delivery'}_$tripId',
          );
      final totalIncome = fare + bonus;

      await _firestore.runTransaction((transaction) async {
        final driverSnapshot = await transaction.get(driverRef);
        if (!driverSnapshot.exists ||
            driverSnapshot.data()?['activeTripId'] != tripId) {
          return;
        }
        final earningsSnapshot = await transaction.get(earningsRef);

        final completedUpdate = <String, dynamic>{...updateData};
        if (!earningsSnapshot.exists) {
          completedUpdate['totalTrips'] = FieldValue.increment(1);
          completedUpdate['walletBalance'] = FieldValue.increment(totalIncome);
          transaction.set(earningsRef, {
            'driverId': driverUid,
            'tripId': tripId,
            'tripType': tripType == TripType.ride ? 'ride' : 'delivery',
            'amount': totalIncome,
            'baseFare': fare,
            'promotionBonus': bonus,
            'description': tripType == TripType.ride
                ? 'Thu nhập cuốc xe ôm'
                : 'Thu nhập đơn giao hàng',
            'createdAt': FieldValue.serverTimestamp(),
          });
        }
        transaction.update(driverRef, completedUpdate);
      });
    } catch (e) {
      AppLogger.error(
        'DriverTripController',
        'Không thể cập nhật trạng thái tài xế hoặc ghi nhận thu nhập',
        e,
      );
      errorMessage.value = isCompleted
          ? 'Chuyến đã hoàn tất nhưng chưa thể cập nhật ví. Vui lòng thử lại.'
          : 'Không thể cập nhật trạng thái tài xế. Vui lòng thử lại.';
    }
  }

  // ── Getter tiện ích ───────────────────────────────────────────────────────

  /// Lấy nhãn hành động swipe theo trạng thái hiện tại (Xe Ôm)
  String get rideSwipeLabel {
    switch (currentRide.value?.status) {
      case RideStatus.accepted:
        return 'Đã đến điểm đón';
      case RideStatus.arrivedPickup:
        return 'Đã đón khách — Bắt đầu chạy';
      case RideStatus.inProgress:
        return 'Đã đến điểm trả — Kết thúc chuyến';
      default:
        return '';
    }
  }

  /// Lấy nhãn hành động swipe theo trạng thái hiện tại (Giao Hàng)
  String get deliverySwipeLabel {
    switch (currentDelivery.value?.status) {
      case DeliveryStatus.accepted:
        return 'Đã đến lấy hàng';
      case DeliveryStatus.pickedUp:
        return 'Đã lấy hàng — Bắt đầu giao';
      case DeliveryStatus.inTransit:
        return 'Đã đến nơi giao — Hoàn thành đơn';
      default:
        return '';
    }
  }

  /// Lấy nội dung dialog xác nhận (Xe Ôm)
  String get rideConfirmMessage {
    switch (currentRide.value?.status) {
      case RideStatus.accepted:
        return 'Xác nhận bạn đã đến điểm đón khách?';
      case RideStatus.arrivedPickup:
        return 'Xác nhận đã đón khách và bắt đầu di chuyển?';
      case RideStatus.inProgress:
        return 'Xác nhận hoàn thành chuyến đi và trả khách tại điểm đến?';
      default:
        return '';
    }
  }

  /// Lấy nội dung dialog xác nhận (Giao Hàng)
  String get deliveryConfirmMessage {
    switch (currentDelivery.value?.status) {
      case DeliveryStatus.accepted:
        return 'Xác nhận bạn đã đến điểm lấy hàng?';
      case DeliveryStatus.pickedUp:
        return 'Xác nhận đã lấy hàng và bắt đầu giao?';
      case DeliveryStatus.inTransit:
        return 'Xác nhận đã giao hàng thành công tại địa chỉ người nhận?';
      default:
        return '';
    }
  }

  /// Kiểm tra trạng thái hiện tại có thể tiến thêm không
  bool get canAdvance {
    if (tripType == TripType.ride) {
      return _nextRideStatus(
            currentRide.value?.status ?? RideStatus.completed,
          ) !=
          null;
    } else {
      return _nextDeliveryStatus(
            currentDelivery.value?.status ?? DeliveryStatus.completed,
          ) !=
          null;
    }
  }

  // ── Dọn dẹp ──────────────────────────────────────────────────────────────
  void dispose() {
    _tripSub?.cancel();
    currentRide.dispose();
    currentDelivery.dispose();
    isUpdating.dispose();
    errorMessage.dispose();
  }
}
