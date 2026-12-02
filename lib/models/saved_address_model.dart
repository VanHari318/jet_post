import 'package:cloud_firestore/cloud_firestore.dart';
import '../core/constants/app_enums.dart';
import '../core/network/openroute_client.dart';

/// Thực thể Dữ liệu Địa chỉ Quen thuộc (Saved Addresses Sub-collection)
/// Nằm trong đường dẫn: users/{userId}/saved_addresses/{addrId}
class SavedAddressModel {
  final String id; // ID tự sinh Auto ID
  final String userId; // Khóa ngoại liên kết USERS.id
  final AddressLabel label; // Nhà riêng | Cơ quan | Khác
  final String? customName; // Tên gợi nhớ do người dùng đặt (VD: Trường học, Nhà ngoại)
  final String addressText; // Tên địa chỉ hiển thị (VD: Đại học Thủy Lợi, 175 Tây Sơn)
  final double lat; // Vĩ độ
  final double lng; // Kinh độ
  final DateTime createdAt; // Thời điểm lưu

  SavedAddressModel({
    required this.id,
    required this.userId,
    this.label = AddressLabel.home,
    this.customName,
    required this.addressText,
    required this.lat,
    required this.lng,
    required this.createdAt,
  });

  /// Tên hiển thị ưu tiên customName nếu có, ngược lại dùng tên phân loại mặc định
  String get displayTitle {
    final trimmed = customName?.trim();
    if (trimmed != null && trimmed.isNotEmpty) return trimmed;
    switch (label) {
      case AddressLabel.home:
        return 'Nhà riêng';
      case AddressLabel.work:
        return 'Cơ quan';
      case AddressLabel.other:
        return 'Địa chỉ khác';
    }
  }

  factory SavedAddressModel.fromFirestore(DocumentSnapshot doc, String userId) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    return SavedAddressModel(
      id: doc.id,
      userId: userId,
      label: AddressLabel.fromFirestore(data['label'] as String?),
      customName: data['customName'] as String?,
      addressText: data['addressText'] as String? ?? '',
      lat: (data['lat'] as num?)?.toDouble() ?? 0.0,
      lng: (data['lng'] as num?)?.toDouble() ?? 0.0,
      createdAt: (data['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toFirestore() {
    return {
      'label': label.toFirestore(),
      if (customName != null && customName!.trim().isNotEmpty)
        'customName': customName!.trim(),
      'addressText': addressText,
      'lat': lat,
      'lng': lng,
      'createdAt': Timestamp.fromDate(createdAt),
    };
  }

  /// Chuyển đổi sang PlaceResult để ưu tiên hiển thị trong thanh tìm kiếm
  PlaceResult toPlaceResult() {
    final category = switch (label) {
      AddressLabel.home => 'saved_home',
      AddressLabel.work => 'saved_work',
      AddressLabel.other => 'saved_other',
    };
    return PlaceResult(
      title: displayTitle,
      subtitle: addressText,
      displayName: addressText,
      latitude: lat,
      longitude: lng,
      category: category,
    );
  }
}
