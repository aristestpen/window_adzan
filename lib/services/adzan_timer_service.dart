import 'dart:async';

import 'package:flutter/foundation.dart';

import 'notification_service.dart';
import 'prayer_time_service.dart';

/// Background timer yang mengecek setiap menit apakah waktu sekarang
/// cocok dengan waktu salat. Jika cocok, picu notifikasi desktop.
///
/// Timer ini berjalan di background meskipun jendela aplikasi di-hide.
class AdzanTimerService {
  final PrayerTimeService prayerService;
  final NotificationService notificationService;
  String cityName;

  Timer? _timer;

  /// Set untuk melacak salat yang sudah dinotifikasi hari ini,
  /// agar tidak notifikasi ganda.
  final Set<String> _notifiedToday = {};

  /// Tanggal terakhir pengecekan (untuk reset tracking harian).
  int _lastCheckedDay = -1;

  /// Callback saat notifikasi dipicu (opsional, untuk update UI).
  VoidCallback? onAdzanTriggered;

  /// Flag mute — jika true, notifikasi tidak ditampilkan.
  bool isMuted = false;

  AdzanTimerService({
    required this.prayerService,
    required this.notificationService,
    required this.cityName,
    this.isMuted = false,
    this.onAdzanTriggered,
  });

  /// Mulai timer background. Cek setiap 30 detik.
  void start() {
    // Cek langsung saat start
    _checkPrayerTime();

    // Kemudian cek setiap 30 detik agar tidak miss pergantian menit
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      _checkPrayerTime();
    });

    debugPrint('[AdzanTimer] Background timer dimulai');
  }

  /// Hentikan timer.
  void stop() {
    _timer?.cancel();
    _timer = null;
    debugPrint('[AdzanTimer] Background timer dihentikan');
  }

  /// Cek apakah waktu sekarang cocok dengan salah satu waktu salat.
  void _checkPrayerTime() {
    final now = DateTime.now();

    // Reset tracking jika sudah berganti hari
    if (now.day != _lastCheckedDay) {
      _notifiedToday.clear();
      _lastCheckedDay = now.day;
      debugPrint('[AdzanTimer] Reset tracking harian (hari baru)');
    }

    final schedule = prayerService.getTodaySchedule();
    final prayerTimes = schedule.toMap();

    // Cek setiap waktu salat (skip Syuruq karena bukan waktu wajib)
    for (final entry in prayerTimes.entries) {
      // Skip Syuruq
      if (entry.key == 'Syuruq') continue;

      // Skip jika sudah dinotifikasi hari ini
      if (_notifiedToday.contains(entry.key)) continue;

      // Bandingkan jam dan menit saja
      if (now.hour == entry.value.hour && now.minute == entry.value.minute) {
        _triggerAdzan(entry.key);
      }
    }
  }

  /// Picu notifikasi adzan.
  void _triggerAdzan(String prayerName) {
    // Tandai sudah dinotifikasi
    _notifiedToday.add(prayerName);

    debugPrint('[AdzanTimer] ⏰ Waktu $prayerName tiba!');

    // Tampilkan notifikasi jika tidak di-mute
    if (!isMuted) {
      notificationService.showAdzanNotification(
        prayerName: prayerName,
        cityName: cityName,
        onClicked: onAdzanTriggered,
      );
    } else {
      debugPrint('[AdzanTimer] Notifikasi di-mute, skip tampilkan');
    }

    // Callback untuk update UI
    onAdzanTriggered?.call();
  }

  /// Dispose resources.
  void dispose() {
    stop();
  }
}
