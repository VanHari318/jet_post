import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_enums.dart';
import '../../../core/network/openroute_client.dart';
import '../../../core/services/firebase_service.dart';
import '../../../core/utils/app_dialogs.dart';
import '../../../models/saved_address_model.dart';
import '../services/customer_service.dart';

/// Màn hình Quản lý Danh bạ Địa chỉ Quen thuộc (Task 1.7)
/// Cho phép thêm, xóa các địa chỉ Nhà riêng / Cơ quan / Khác với 3 cách chọn vị trí:
/// 1. Tìm kiếm địa chỉ
/// 2. Chấm điểm trực tiếp trên bản đồ OSM
/// 3. Lấy vị trí GPS hiện tại
class SavedAddressesScreen extends StatefulWidget {
  const SavedAddressesScreen({super.key});

  @override
  State<SavedAddressesScreen> createState() => _SavedAddressesScreenState();
}

class _SavedAddressesScreenState extends State<SavedAddressesScreen> {
  final String _userId = FirebaseService.currentUserId ?? '';

  IconData _getIconForLabel(AddressLabel label) {
    switch (label) {
      case AddressLabel.home:
        return Icons.home_rounded;
      case AddressLabel.work:
        return Icons.business_rounded;
      case AddressLabel.other:
        return Icons.location_on_rounded;
    }
  }

  String _getTextForLabel(AddressLabel label) {
    switch (label) {
      case AddressLabel.home:
        return 'Nhà riêng';
      case AddressLabel.work:
        return 'Cơ quan';
      case AddressLabel.other:
        return 'Khác';
    }
  }

  Future<LatLng?> _fetchCurrentGps(BuildContext dialogContext) async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      if (dialogContext.mounted) {
        AppDialogs.showWarning(
          dialogContext,
          title: 'GPS Chưa Bật',
          message: 'Vui lòng bật dịch vụ định vị (GPS) trên thiết bị.',
        );
      }
      return null;
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      if (dialogContext.mounted) {
        AppDialogs.showWarning(
          dialogContext,
          title: 'Thiếu Quyền Vị Trí',
          message: 'Vui lòng cấp quyền truy cập vị trí để lấy tọa độ hiện tại.',
        );
      }
      return null;
    }

    final pos = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 10),
      ),
    );
    return LatLng(pos.latitude, pos.longitude);
  }

  void _showAddAddressDialog() {
    AddressLabel selectedLabel = AddressLabel.home;
    final addressController = TextEditingController();
    final customNameController = TextEditingController();
    LatLng? selectedLatLng;
    bool isSearching = false;
    bool isGettingGps = false;
    bool hasNetworkError = false;
    bool isProgrammaticTextUpdate = false;
    List<PlaceResult> searchResults = [];
    Timer? debounceTimer;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final bottomInset = MediaQuery.of(ctx).viewInsets.bottom;
        final bottomPadding = MediaQuery.of(ctx).padding.bottom;

        return StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            void setAddressText(String text, LatLng coords) {
              isProgrammaticTextUpdate = true;
              addressController.text = text;
              isProgrammaticTextUpdate = false;
              selectedLatLng = coords;
              searchResults = [];
              hasNetworkError = false;
            }

            return SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.only(
                  left: 20,
                  right: 20,
                  top: 20,
                  bottom: bottomInset + (bottomPadding > 0 ? 12 : 20),
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Header
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Thêm Địa Chỉ Mới',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: isDark
                                  ? AppColors.textPrimaryDark
                                  : AppColors.textPrimaryLight,
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close),
                            onPressed: () {
                              debounceTimer?.cancel();
                              Navigator.pop(ctx);
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // BƯỚC 1: Chọn icon -> phân loại
                      Text(
                        '1. Phân loại địa điểm:',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: isDark
                              ? AppColors.textSecondaryDark
                              : AppColors.textSecondaryLight,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          _buildLabelChoice(
                            label: AddressLabel.home,
                            current: selectedLabel,
                            icon: Icons.home_rounded,
                            title: 'Nhà riêng',
                            onTap: () => setSheetState(
                                () => selectedLabel = AddressLabel.home),
                          ),
                          const SizedBox(width: 8),
                          _buildLabelChoice(
                            label: AddressLabel.work,
                            current: selectedLabel,
                            icon: Icons.business_rounded,
                            title: 'Cơ quan',
                            onTap: () => setSheetState(
                                () => selectedLabel = AddressLabel.work),
                          ),
                          const SizedBox(width: 8),
                          _buildLabelChoice(
                            label: AddressLabel.other,
                            current: selectedLabel,
                            icon: Icons.location_on_rounded,
                            title: 'Khác',
                            onTap: () => setSheetState(
                                () => selectedLabel = AddressLabel.other),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      // BƯỚC 2: Chọn địa điểm (3 cách)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '2. Chọn địa điểm:',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: isDark
                                  ? AppColors.textSecondaryDark
                                  : AppColors.textSecondaryLight,
                            ),
                          ),
                          if (selectedLatLng != null)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: AppColors.successBg,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.check_circle,
                                      size: 13, color: AppColors.success),
                                  SizedBox(width: 4),
                                  Text(
                                    'Đã khóa tọa độ',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.success,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),

                      // Cách 2a: Thanh tìm kiếm địa chỉ
                      TextField(
                        controller: addressController,
                        decoration: InputDecoration(
                          hintText: 'Nhập tên đường, địa danh để tìm...',
                          prefixIcon: const Icon(Icons.search,
                              color: AppColors.primary),
                          suffixIcon: addressController.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.clear, size: 18),
                                  onPressed: () {
                                    debounceTimer?.cancel();
                                    setSheetState(() {
                                      addressController.clear();
                                      selectedLatLng = null;
                                      searchResults = [];
                                      hasNetworkError = false;
                                    });
                                  },
                                )
                              : null,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onChanged: (val) {
                          if (isProgrammaticTextUpdate) return;
                          // Nếu người dùng sửa text thủ công, xóa tọa độ cũ để tránh lệch vị trí
                          if (selectedLatLng != null) {
                            setSheetState(() => selectedLatLng = null);
                          }
                          debounceTimer?.cancel();
                          final trimmed = val.trim();
                          if (trimmed.length < 2) {
                            setSheetState(() {
                              searchResults = [];
                              isSearching = false;
                              hasNetworkError = false;
                            });
                            return;
                          }
                          setSheetState(() {
                            isSearching = true;
                            hasNetworkError = false;
                          });
                          debounceTimer =
                              Timer(const Duration(milliseconds: 400), () async {
                            final outcome =
                                await OpenRouteClient.searchPlacesWithStatus(
                              trimmed,
                              userLat: selectedLatLng?.latitude,
                              userLng: selectedLatLng?.longitude,
                            );
                            if (!sheetCtx.mounted) return;
                            setSheetState(() {
                              searchResults = outcome.results;
                              hasNetworkError = outcome.hasNetworkError;
                              isSearching = false;
                            });
                          });
                        },
                      ),
                      const SizedBox(height: 10),

                      // Cách 2b (Mở bản đồ) & Cách 2c (Vị trí hiện tại)
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: isGettingGps
                                  ? null
                                  : () async {
                                      LatLng initial =
                                          selectedLatLng ??
                                              const LatLng(21.0285, 105.8542);
                                      if (selectedLatLng == null) {
                                        try {
                                          final pos = await Geolocator
                                              .getLastKnownPosition();
                                          if (pos != null) {
                                            initial = LatLng(
                                                pos.latitude, pos.longitude);
                                          }
                                        } catch (_) {}
                                      }
                                      if (!sheetCtx.mounted) return;
                                      final picked = await Navigator.push<
                                          ({LatLng latLng, String address})>(
                                        sheetCtx,
                                        MaterialPageRoute(
                                          builder: (_) =>
                                              _MapLocationPickerScreen(
                                            initialCenter: initial,
                                          ),
                                        ),
                                      );
                                      if (picked != null && sheetCtx.mounted) {
                                        setSheetState(() {
                                          setAddressText(
                                              picked.address, picked.latLng);
                                        });
                                      }
                                    },
                              icon: const Icon(Icons.map_outlined, size: 18),
                              label: const Text(
                                'Chọn trên bản đồ',
                                style: TextStyle(fontSize: 12),
                              ),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.primary,
                                side:
                                    const BorderSide(color: AppColors.primary),
                                padding:
                                    const EdgeInsets.symmetric(vertical: 10),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: isGettingGps
                                  ? null
                                  : () async {
                                      setSheetState(() => isGettingGps = true);
                                      try {
                                        final gps =
                                            await _fetchCurrentGps(sheetCtx);
                                        if (gps == null) return;
                                        final reverseName =
                                            await OpenRouteClient
                                                .reverseGeocode(
                                          gps.latitude,
                                          gps.longitude,
                                        );
                                        if (!sheetCtx.mounted) return;
                                        final fallbackText =
                                            'Vị trí hiện tại (${gps.latitude.toStringAsFixed(5)}, ${gps.longitude.toStringAsFixed(5)})';
                                        setSheetState(() {
                                          setAddressText(
                                            reverseName ?? fallbackText,
                                            gps,
                                          );
                                        });
                                      } catch (_) {
                                        if (sheetCtx.mounted) {
                                          AppDialogs.showError(
                                            sheetCtx,
                                            title: 'Lỗi GPS',
                                            message:
                                                'Không thể lấy vị trí hiện tại. Vui lòng thử lại.',
                                          );
                                        }
                                      } finally {
                                        if (sheetCtx.mounted) {
                                          setSheetState(
                                              () => isGettingGps = false);
                                        }
                                      }
                                    },
                              icon: isGettingGps
                                  ? const SizedBox(
                                      width: 15,
                                      height: 15,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2),
                                    )
                                  : const Icon(Icons.my_location_rounded,
                                      size: 18),
                              label: Text(
                                isGettingGps
                                    ? 'Đang định vị...'
                                    : 'Vị trí hiện tại',
                                style: const TextStyle(fontSize: 12),
                              ),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.secondary,
                                side: const BorderSide(
                                    color: AppColors.secondary),
                                padding:
                                    const EdgeInsets.symmetric(vertical: 10),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),

                      if (isSearching) ...[
                        const SizedBox(height: 12),
                        const Center(
                          child: SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      ],

                      if (hasNetworkError &&
                          !isSearching &&
                          searchResults.isEmpty) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: AppColors.warningBg,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Row(
                            children: [
                              Icon(Icons.wifi_off_rounded,
                                  color: AppColors.warning, size: 18),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Máy chủ tìm kiếm đang bận hoặc mất mạng. Hãy dùng "Chọn trên bản đồ" hoặc "Vị trí hiện tại".',
                                  style: TextStyle(fontSize: 12),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],

                      // Kết quả gợi ý địa điểm
                      if (searchResults.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Container(
                          constraints: const BoxConstraints(maxHeight: 170),
                          decoration: BoxDecoration(
                            color: isDark
                                ? AppColors.cardDark
                                : AppColors.backgroundLight,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: isDark
                                  ? AppColors.borderDark
                                  : AppColors.borderLight,
                            ),
                          ),
                          child: ListView.separated(
                            shrinkWrap: true,
                            itemCount: searchResults.length,
                            separatorBuilder: (_, _) =>
                                const Divider(height: 1),
                            itemBuilder: (context, i) {
                              final place = searchResults[i];
                              return ListTile(
                                dense: true,
                                leading: const Icon(Icons.location_on,
                                    color: AppColors.primary, size: 18),
                                title: Text(
                                  place.title,
                                  style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Text(
                                  place.subtitle,
                                  style: const TextStyle(fontSize: 11),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                onTap: () {
                                  setSheetState(() {
                                    setAddressText(
                                      place.displayName,
                                      LatLng(place.latitude, place.longitude),
                                    );
                                  });
                                },
                              );
                            },
                          ),
                        ),
                      ],

                      const SizedBox(height: 16),

                      // BƯỚC 3: Ô viết tên địa điểm (người dùng tự đặt)
                      Text(
                        '3. Tên gợi nhớ (tùy chọn với Nhà riêng/Cơ quan):',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: isDark
                              ? AppColors.textSecondaryDark
                              : AppColors.textSecondaryLight,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: customNameController,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: InputDecoration(
                          hintText: selectedLabel == AddressLabel.home
                              ? 'VD: Nhà riêng, Chung cư Vinhomes...'
                              : selectedLabel == AddressLabel.work
                                  ? 'VD: Công ty, Văn phòng...'
                                  : 'VD: Trường học, Nhà bạn, Quán quen...',
                          prefixIcon: Icon(
                            _getIconForLabel(selectedLabel),
                            color: AppColors.primary,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),

                      const SizedBox(height: 20),

                      // Nút Lưu địa chỉ
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: () async {
                            final text = addressController.text.trim();
                            if (text.isEmpty) {
                              AppDialogs.showError(
                                ctx,
                                title: 'Thiếu Địa Chỉ',
                                message:
                                    'Vui lòng tìm kiếm, chấm trên bản đồ hoặc lấy vị trí hiện tại.',
                              );
                              return;
                            }

                            if (selectedLatLng == null) {
                              AppDialogs.showWarning(
                                ctx,
                                title: 'Chưa Xác Định Tọa Độ',
                                message:
                                    'Vui lòng chọn một địa điểm từ danh sách gợi ý, bấm "Chọn trên bản đồ" hoặc "Vị trí hiện tại" để chốt tọa độ chính xác.',
                              );
                              return;
                            }

                            final customName = customNameController.text.trim();
                            if (selectedLabel == AddressLabel.other &&
                                customName.isEmpty) {
                              AppDialogs.showWarning(
                                ctx,
                                title: 'Thiếu Tên Gợi Nhớ',
                                message:
                                    'Với phân loại "Khác", vui lòng đặt tên địa điểm (VD: Trường học, Nhà ngoại...) để dễ phân biệt.',
                              );
                              return;
                            }

                            try {
                              await CustomerService.instance.addSavedAddress(
                                userId: _userId,
                                label: selectedLabel,
                                customName: customName.isNotEmpty
                                    ? customName
                                    : _getTextForLabel(selectedLabel),
                                addressText: text,
                                lat: selectedLatLng!.latitude,
                                lng: selectedLatLng!.longitude,
                              );

                              debounceTimer?.cancel();
                              if (ctx.mounted) {
                                Navigator.pop(ctx);
                              }
                              if (mounted) {
                                AppDialogs.showSuccess(
                                  context,
                                  title: 'Thành Công',
                                  message: 'Địa chỉ đã được lưu vào danh bạ!',
                                );
                              }
                            } catch (e) {
                              if (ctx.mounted) {
                                AppDialogs.showError(ctx,
                                    title: 'Lỗi', message: '$e');
                              }
                            }
                          },
                          child: const Text(
                            'Lưu Vào Danh Bạ',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildLabelChoice({
    required AddressLabel label,
    required AddressLabel current,
    required IconData icon,
    required String title,
    required VoidCallback onTap,
  }) {
    final isSelected = label == current;
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: isSelected ? AppColors.primaryLight : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isSelected ? AppColors.primary : AppColors.borderLight,
              width: isSelected ? 1.5 : 1,
            ),
          ),
          child: Column(
            children: [
              Icon(icon,
                  color: isSelected ? AppColors.primary : Colors.grey, size: 20),
              const SizedBox(height: 4),
              Text(
                title,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                  color: isSelected ? AppColors.primary : Colors.grey,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Địa Chỉ Đã Lưu'),
        elevation: 0,
      ),
      body: StreamBuilder<List<SavedAddressModel>>(
        stream: CustomerService.instance.streamSavedAddresses(_userId),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          final addresses = snapshot.data ?? [];

          if (addresses.isEmpty) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.bookmark_border_rounded,
                      size: 64, color: AppColors.primary.withAlpha(120)),
                  const SizedBox(height: 16),
                  Text(
                    'Chưa có địa chỉ nào được lưu',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: isDark
                          ? AppColors.textPrimaryDark
                          : AppColors.textPrimaryLight,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Lưu Nhà riêng hoặc Cơ quan để đặt xe siêu tốc 1 chạm!',
                    style: TextStyle(
                      fontSize: 13,
                      color: isDark
                          ? AppColors.textSecondaryDark
                          : AppColors.textSecondaryLight,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 20),
                  ElevatedButton.icon(
                    onPressed: _showAddAddressDialog,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 12),
                    ),
                    icon: const Icon(Icons.add),
                    label: const Text('Thêm Địa Chỉ Đầu Tiên'),
                  ),
                ],
              ),
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
            itemCount: addresses.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final addr = addresses[index];
              final icon = _getIconForLabel(addr.label);
              final labelTag = _getTextForLabel(addr.label);
              final titleText = addr.displayTitle;

              return Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: isDark ? AppColors.cardDark : AppColors.cardLight,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isDark ? AppColors.borderDark : AppColors.borderLight,
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.primaryLight,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(icon, color: AppColors.primary, size: 22),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  titleText,
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                    color: isDark
                                        ? AppColors.textPrimaryDark
                                        : AppColors.textPrimaryLight,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (titleText != labelTag) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: AppColors.primaryLight,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    labelTag,
                                    style: const TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.primary,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            addr.addressText,
                            style: TextStyle(
                              fontSize: 12,
                              color: isDark
                                  ? AppColors.textSecondaryDark
                                  : AppColors.textSecondaryLight,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline,
                          color: AppColors.error, size: 20),
                      tooltip: 'Xóa địa chỉ',
                      onPressed: () async {
                        final confirm = await AppDialogs.showConfirm(
                          context,
                          title: 'Xóa Địa Chỉ',
                          message:
                              'Bạn có chắc chắn muốn xóa "$titleText" khỏi danh bạ?',
                          confirmText: 'Xóa',
                          cancelText: 'Hủy',
                        );
                        if (confirm == true) {
                          await CustomerService.instance
                              .deleteSavedAddress(_userId, addr.id);
                        }
                      },
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showAddAddressDialog,
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_location_alt_outlined),
        label: const Text('Thêm Địa Chỉ'),
      ),
    );
  }
}

/// Màn hình chọn vị trí bằng ghim cố định ở trung tâm bản đồ OSM
class _MapLocationPickerScreen extends StatefulWidget {
  final LatLng initialCenter;

  const _MapLocationPickerScreen({required this.initialCenter});

  @override
  State<_MapLocationPickerScreen> createState() =>
      _MapLocationPickerScreenState();
}

class _MapLocationPickerScreenState extends State<_MapLocationPickerScreen> {
  final MapController _mapController = MapController();
  late LatLng _centerLatLng;
  String _resolvedAddress = 'Đang xác định địa chỉ...';
  bool _isResolving = false;
  Timer? _reverseDebounce;

  @override
  void initState() {
    super.initState();
    _centerLatLng = widget.initialCenter;
    _resolveAddress(_centerLatLng);
  }

  @override
  void dispose() {
    _reverseDebounce?.cancel();
    super.dispose();
  }

  Future<void> _resolveAddress(LatLng target) async {
    setState(() => _isResolving = true);
    final name =
        await OpenRouteClient.reverseGeocode(target.latitude, target.longitude);
    if (!mounted) return;
    setState(() {
      _resolvedAddress = name ??
          'Tọa độ: ${target.latitude.toStringAsFixed(5)}, ${target.longitude.toStringAsFixed(5)}';
      _isResolving = false;
    });
  }

  Future<void> _moveToMyLocation() async {
    try {
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 8),
        ),
      );
      final target = LatLng(pos.latitude, pos.longitude);
      _mapController.move(target, 16.5);
      _centerLatLng = target;
      _resolveAddress(target);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Không thể lấy vị trí GPS hiện tại.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Chấm Điểm Trên Bản Đồ'),
        elevation: 0,
      ),
      body: Stack(
        children: [
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: widget.initialCenter,
              initialZoom: 16.0,
              onPositionChanged: (camera, hasGesture) {
                if (!hasGesture) return;
                _centerLatLng = camera.center;
                _reverseDebounce?.cancel();
                _reverseDebounce = Timer(const Duration(milliseconds: 500), () {
                  if (mounted) _resolveAddress(_centerLatLng);
                });
              },
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                fallbackUrl:
                    'https://a.tile.openstreetmap.fr/osmfr/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.example.jet_post/1.0',
                maxZoom: 19,
              ),
            ],
          ),

          // Ghim cố định ở chính giữa bản đồ
          IgnorePointer(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 36),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.black87,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Text(
                        'Kéo bản đồ để chọn vị trí',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Icon(
                      Icons.location_on_rounded,
                      color: AppColors.error,
                      size: 46,
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Nút về vị trí hiện tại
          Positioned(
            right: 16,
            bottom: 185,
            child: FloatingActionButton.small(
              heroTag: 'picker_my_location',
              backgroundColor: isDark ? AppColors.surfaceDark : Colors.white,
              foregroundColor: AppColors.primary,
              onPressed: _moveToMyLocation,
              child: const Icon(Icons.my_location_rounded),
            ),
          ),

          // Thẻ hiển thị địa chỉ + nút xác nhận ở đáy
          Positioned(
            left: 16,
            right: 16,
            bottom: 20,
            child: SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: isDark ? AppColors.surfaceDark : Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withAlpha(35),
                      blurRadius: 14,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.place_rounded,
                            color: AppColors.primary, size: 22),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _isResolving
                              ? const Text(
                                  'Đang tra cứu tên đường...',
                                  style: TextStyle(
                                      fontSize: 13, color: Colors.grey),
                                )
                              : Text(
                                  _resolvedAddress,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ElevatedButton(
                      onPressed: _isResolving
                          ? null
                          : () {
                              Navigator.pop(context, (
                                latLng: _centerLatLng,
                                address: _resolvedAddress,
                              ));
                            },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text(
                        'Xác Nhận Vị Trí Này',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
