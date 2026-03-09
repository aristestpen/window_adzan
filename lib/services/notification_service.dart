import 'package:flutter/foundation.dart';
import 'package:local_notifier/local_notifier.dart';

/// Service untuk menampilkan notifikasi desktop Windows
/// menggunakan package local_notifier.
class NotificationService {
  bool _isInitialized = false;

  /// Inisialisasi notifier. Harus dipanggil sekali saat startup.
  Future<void> init() async {
    if (_isInitialized) return;
    await localNotifier.setup(
      appName: 'Window Adzan',
      shortcutPolicy: ShortcutPolicy.requireCreate,
    );
    _isInitialized = true;
  }

  /// Tampilkan notifikasi adzan.
  ///
  /// [prayerName] — nama salat, misal "Dzuhur"
  /// [cityName]   — nama kota, misal "Jakarta"
  /// [onClicked]  — callback opsional saat notifikasi diklik
  Future<void> showAdzanNotification({
    required String prayerName,
    required String cityName,
    VoidCallback? onClicked,
  }) async {
    if (!_isInitialized) await init();

    final notification = LocalNotification(
      title: '🕌 Waktu $prayerName Telah Tiba',
      body: 'Waktu $prayerName telah tiba untuk wilayah $cityName.\n'
          'Mari tunaikan ibadah salat.',
    );

    notification.onShow = () {
      debugPrint('[NotificationService] Notifikasi ditampilkan: $prayerName');
    };

    notification.onClick = () {
      debugPrint('[NotificationService] Notifikasi diklik: $prayerName');
      onClicked?.call();
    };

    await notification.show();
  }
}
