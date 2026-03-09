import 'dart:async';

import 'package:adhan/adhan.dart';

/// Model untuk menyimpan informasi waktu salat berikutnya
class NextPrayerInfo {
  final String name;
  final DateTime time;
  final Duration remaining;

  NextPrayerInfo({
    required this.name,
    required this.time,
    required this.remaining,
  });

  /// Format sisa waktu menjadi "Xj Ym Zd"
  String get remainingFormatted {
    final hours = remaining.inHours;
    final minutes = remaining.inMinutes.remainder(60);
    final seconds = remaining.inSeconds.remainder(60);

    if (hours > 0) {
      return '${hours}j ${minutes}m ${seconds}d';
    } else if (minutes > 0) {
      return '${minutes}m ${seconds}d';
    } else {
      return '${seconds}d';
    }
  }
}

/// Model untuk menyimpan jadwal 5 waktu salat
class DailyPrayerSchedule {
  final DateTime subuh;
  final DateTime syuruq;
  final DateTime dzuhur;
  final DateTime ashar;
  final DateTime maghrib;
  final DateTime isya;

  DailyPrayerSchedule({
    required this.subuh,
    required this.syuruq,
    required this.dzuhur,
    required this.ashar,
    required this.maghrib,
    required this.isya,
  });

  /// Mendapatkan semua waktu salat sebagai `Map<nama, waktu>`
  Map<String, DateTime> toMap() {
    return {
      'Subuh': subuh,
      'Syuruq': syuruq,
      'Dzuhur': dzuhur,
      'Ashar': ashar,
      'Maghrib': maghrib,
      'Isya': isya,
    };
  }
}

/// Service untuk menghitung waktu salat menggunakan package adhan.
///
/// Menggunakan metode perhitungan Singapore (MUIS) yang cocok untuk
/// wilayah Indonesia, Malaysia, dan Singapura.
/// Fajr angle: 20°, Isha angle: 18°, Madhab: Shafi'i.
class PrayerTimeService {
  double latitude;
  double longitude;
  final CalculationParameters _params;

  final _locationUpdateController = StreamController<void>.broadcast();

  /// Stream yang dipanggil setiap kali ada perubahan pada latitude atau longitude.
  Stream<void> get onLocationUpdated => _locationUpdateController.stream;

  /// Membuat instance PrayerTimeService.
  ///
  /// [latitude] dan [longitude] adalah koordinat lokasi.
  /// Contoh:
  /// ```dart
  /// // Jakarta (WIB, UTC+7)
  /// final service = PrayerTimeService(
  ///   latitude: -6.2088,
  ///   longitude: 106.8456,
  /// );
  ///
  /// // Makassar
  /// final service = PrayerTimeService(
  ///   latitude: -5.1477,
  ///   longitude: 119.4327,
  /// );
  /// ```
  PrayerTimeService({
    required this.latitude,
    required this.longitude,
  }) : _params = _createCalculationParams();

  /// Mengupdate koordinat lokasi.
  void updateLocation(double newLatitude, double newLongitude) {
    if (latitude != newLatitude || longitude != newLongitude) {
      latitude = newLatitude;
      longitude = newLongitude;
      _locationUpdateController.add(null);
    }
  }

  /// Menutup stream dari controller untuk menghindari memory leak.
  void dispose() {
    _locationUpdateController.close();
  }

  /// Membuat parameter perhitungan dengan metode Singapore (MUIS).
  /// Metode ini menggunakan Fajr 20° dan Isha 18° yang sesuai
  /// dengan standar Kemenag RI.
  static CalculationParameters _createCalculationParams() {
    final params = CalculationMethod.singapore.getParameters();
    params.madhab = Madhab.shafi;
    return params;
  }

  /// Mendapatkan objek PrayerTimes dari package adhan untuk tanggal tertentu.
  PrayerTimes _getPrayerTimes({DateTime? date}) {
    final coordinates = Coordinates(latitude, longitude);
    final targetDate = date ?? DateTime.now();
    final dateComponents = DateComponents.from(targetDate);
    return PrayerTimes(
      coordinates,
      dateComponents,
      _params,
    );
  }

  /// Mendapatkan jadwal 5 waktu salat hari ini + syuruq.
  ///
  /// Mengembalikan [DailyPrayerSchedule] berisi waktu:
  /// Subuh, Syuruq (terbit), Dzuhur, Ashar, Maghrib, Isya.
  DailyPrayerSchedule getTodaySchedule() {
    final prayerTimes = _getPrayerTimes();
    return DailyPrayerSchedule(
      subuh: prayerTimes.fajr,
      syuruq: prayerTimes.sunrise,
      dzuhur: prayerTimes.dhuhr,
      ashar: prayerTimes.asr,
      maghrib: prayerTimes.maghrib,
      isya: prayerTimes.isha,
    );
  }

  /// Mendapatkan nama salat dalam Bahasa Indonesia dari enum Prayer.
  String _prayerName(Prayer prayer) {
    switch (prayer) {
      case Prayer.fajr:
        return 'Subuh';
      case Prayer.sunrise:
        return 'Syuruq';
      case Prayer.dhuhr:
        return 'Dzuhur';
      case Prayer.asr:
        return 'Ashar';
      case Prayer.maghrib:
        return 'Maghrib';
      case Prayer.isha:
        return 'Isya';
      case Prayer.none:
        return '-';
    }
  }

  /// Mendapatkan informasi waktu salat berikutnya.
  ///
  /// Mengembalikan [NextPrayerInfo] berisi:
  /// - Nama salat berikutnya (dalam Bahasa Indonesia)
  /// - Waktu salat berikutnya ([DateTime])
  /// - Sisa waktu menuju salat berikutnya ([Duration])
  ///
  /// Jika semua waktu salat hari ini sudah lewat (setelah Isya),
  /// maka akan mengembalikan Subuh keesokan harinya.
  NextPrayerInfo? getNextPrayer() {
    final now = DateTime.now();
    final prayerTimes = _getPrayerTimes();
    final nextPrayer = prayerTimes.nextPrayer();

    // Jika semua waktu salat hari ini sudah lewat → ambil Subuh besok
    if (nextPrayer == Prayer.none) {
      final tomorrow = now.add(const Duration(days: 1));
      final tomorrowPrayerTimes = _getPrayerTimes(date: tomorrow);
      final fajrTomorrow = tomorrowPrayerTimes.fajr;
      return NextPrayerInfo(
        name: 'Subuh',
        time: fajrTomorrow,
        remaining: fajrTomorrow.difference(now),
      );
    }

    final nextTime = prayerTimes.timeForPrayer(nextPrayer);
    if (nextTime == null) return null;

    return NextPrayerInfo(
      name: _prayerName(nextPrayer),
      time: nextTime,
      remaining: nextTime.difference(now),
    );
  }

  /// Mendapatkan nama waktu salat yang sedang berlangsung saat ini.
  ///
  /// Contoh: Jika sekarang pukul 13:00 dan Dzuhur pukul 12:00,
  /// maka akan mengembalikan "Dzuhur".
  String getCurrentPrayerName() {
    final prayerTimes = _getPrayerTimes();
    final currentPrayer = prayerTimes.currentPrayer();
    return _prayerName(currentPrayer);
  }
}
