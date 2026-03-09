import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bitsdojo_window/bitsdojo_window.dart';
import 'package:flutter/material.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:hijri_date/hijri.dart';
import 'package:http/http.dart' as http;
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:system_tray/system_tray.dart';
import 'package:windows_single_instance/windows_single_instance.dart';

import 'services/adzan_timer_service.dart';
import 'services/notification_service.dart';
import 'services/prayer_time_service.dart';

void main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();

  await WindowsSingleInstance.ensureSingleInstance(
    args,
    "window_adzan_instance",
    onSecondWindow: (args) {
      appWindow.show();
    },
  );

  // Inisialisasi locale Indonesia untuk format tanggal
  await initializeDateFormatting('id_ID', null);

  // Inisialisasi notification service sebelum runApp
  final notificationService = NotificationService();
  await notificationService.init();

  runApp(WindowAdzanApp(notificationService: notificationService));

  // Konfigurasi jendela: kecil, frameless, pojok kanan bawah, hidden
  doWhenWindowReady(() {
    const initialSize = Size(320, 420);
    appWindow.minSize = initialSize;
    appWindow.size = initialSize;
    appWindow.title = 'Window Adzan';

    // Posisikan di pojok kanan bawah (di atas taskbar)
    _positionWindowBottomRight(initialSize);

    // Jangan tampilkan jendela saat startup — tetap hidden
    appWindow.hide();
  });
}

/// Posisikan jendela di pojok kanan bawah layar
void _positionWindowBottomRight(Size windowSize) {
  // Gunakan alignment bottomRight dari bitsdojo_window
  appWindow.alignment = Alignment.bottomRight;
}

// ============================================================================
// APP ROOT
// ============================================================================

class WindowAdzanApp extends StatelessWidget {
  final NotificationService notificationService;

  const WindowAdzanApp({super.key, required this.notificationService});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Window Adzan',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0D1B2A),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF4ECCA3),
          secondary: Color(0xFF1B2838),
          surface: Color(0xFF0D1B2A),
        ),
      ),
      home: HomeScreen(notificationService: notificationService),
    );
  }
}

// ============================================================================
// HOME SCREEN — Main widget with SystemTray + Prayer Schedule
// ============================================================================

class HomeScreen extends StatefulWidget {
  final NotificationService notificationService;

  const HomeScreen({super.key, required this.notificationService});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final SystemTray _systemTray = SystemTray();
  final AppWindow _appWindow = AppWindow();

  // Nama kota untuk notifikasi
  String _cityName = 'Mencari lokasi...';

  // Koordinat default awal: Jakarta (sementara)
  final PrayerTimeService _prayerService = PrayerTimeService(
    latitude: -6.2088,
    longitude: 106.8456,
  );

  late final AdzanTimerService _adzanTimer;

  Timer? _countdownTimer;
  NextPrayerInfo? _nextPrayer;
  DailyPrayerSchedule? _todaySchedule;
  bool _isMuted = false;
  bool _isWindowVisible = false;

  late final StreamSubscription<void> _locationSubscription;
  Timer? _autoUpdateLocationTimer;

  @override
  void initState() {
    super.initState();

    // Inisialisasi background adzan timer
    _adzanTimer = AdzanTimerService(
      prayerService: _prayerService,
      notificationService: widget.notificationService,
      cityName: _cityName,
      isMuted: _isMuted,
      onAdzanTriggered: () {
        // Refresh data saat adzan terpicu
        if (mounted) {
          _refreshPrayerData();
        }
      },
    );
    _adzanTimer.start();

    _initSystemTray();
    _refreshPrayerData();
    _startCountdownTimer();
    _loadInitialLocation();

    // Dengarkan perubahan lokasi dari PrayerTimeService
    _locationSubscription = _prayerService.onLocationUpdated.listen((_) {
      if (mounted) _refreshPrayerData();
    });

    // Cek update lokasi setiap 60 menit secara otomatis (khusus auto GPS)
    _autoUpdateLocationTimer = Timer.periodic(const Duration(minutes: 60), (_) {
      _checkAutoLocation();
    });
  }

  // --------------------------------------------------------------------------
  // GEOLOCATION & SEARCH
  // --------------------------------------------------------------------------

  Future<void> _checkAutoLocation() async {
    final prefs = await SharedPreferences.getInstance();
    // Update otomatis hanya dijalankan bila tidak ada lokasi manual tersimpan
    if (prefs.getString('city') == null) {
      debugPrint('[AutoUpdate] Melakukan auto-update GPS (60 menit)...');
      await _getCurrentLocation();
    }
  }

  Future<void> _loadInitialLocation() async {
    final prefs = await SharedPreferences.getInstance();
    final double? lat = prefs.getDouble('lat');
    final double? lng = prefs.getDouble('lng');
    final String? city = prefs.getString('city');

    if (lat != null && lng != null && city != null) {
      // Gunakan lokasi manual yang tersimpan
      if (mounted) {
        setState(() {
          _cityName = city;
        });
      }
      _adzanTimer.cityName = city;
      _prayerService.updateLocation(lat, lng);
      _refreshPrayerData();
    } else {
      // Jika belum ada, gunakan fitur Geolocation otomatis
      await _getCurrentLocation();
    }
  }

  Future<void> _getCurrentLocation() async {
    bool serviceEnabled;
    LocationPermission permission;

    serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      _fallbackToJakarta();
      return;
    }

    permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        _fallbackToJakarta();
        return;
      }
    }

    if (permission == LocationPermission.deniedForever) {
      _fallbackToJakarta();
      return;
    }

    try {
      final Position position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.medium,
      );

      _prayerService.updateLocation(position.latitude, position.longitude);

      try {
        final List<Placemark> placemarks = await placemarkFromCoordinates(
          position.latitude,
          position.longitude,
        );
        if (placemarks.isNotEmpty) {
          final placemark = placemarks.first;
          if (mounted) {
            setState(() {
              _cityName = placemark.subAdministrativeArea ??
                  placemark.locality ??
                  'Lokasi Terdeteksi';
              _cityName = _cityName
                  .replaceAll('Kabupaten ', '')
                  .replaceAll('Kota ', '');
            });
          }
        }
      } catch (e) {
        if (mounted) {
          setState(() {
            _cityName = 'Lokasi Terdeteksi';
          });
        }
      }

      _adzanTimer.cityName = _cityName;
      _refreshPrayerData();
    } catch (e) {
      _fallbackToJakarta();
    }
  }

  Future<void> _searchLocation(String query) async {
    if (query.trim().isEmpty) return;

    if (!mounted) return;
    setState(() {
      _cityName = 'Mencari...';
    });

    try {
      final url = Uri.parse(
          'https://geocoding-api.open-meteo.com/v1/search?name=${Uri.encodeComponent(query)}&count=1&language=id&format=json');
      final response = await http.get(url);

      if (response.statusCode == 200) {
        final Map<String, dynamic> data = json.decode(response.body);
        if (data.containsKey('results') && data['results'].isNotEmpty) {
          final result = data['results'][0];
          final double lat = double.parse(result['latitude'].toString());
          final double lon = double.parse(result['longitude'].toString());
          final String city = result['name'].toString();

          // Simpan ke SharedPreferences
          final prefs = await SharedPreferences.getInstance();
          await prefs.setDouble('lat', lat);
          await prefs.setDouble('lng', lon);
          await prefs.setString('city', city);

          if (!mounted) return;
          setState(() {
            _cityName = city;
          });
          _adzanTimer.cityName = city;
          _prayerService.updateLocation(lat, lon);
          if (mounted) _refreshPrayerData();
        } else {
          debugPrint('[Search] No results found for query: $query');
          _fallbackToJakarta(); // Jika kota tidak ditemukan
        }
      } else {
        debugPrint(
            '[Search] HTTP Error: ${response.statusCode} - ${response.body}');
        _fallbackToJakarta();
      }
    } catch (e, stacktrace) {
      debugPrint('[Search] Exception: $e');
      debugPrint('[Search] Stacktrace: $stacktrace');
      _fallbackToJakarta();
    }
  }

  void _showSearchDialog() {
    final TextEditingController controller = TextEditingController();
    showDialog(
      context: context,
      builder: (context) {
        return Dialog(
          backgroundColor: const Color(0xFF1B2838),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(
              color: const Color(0xFF4ECCA3).withValues(alpha: 0.2),
            ),
          ),
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Cari Kota',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: controller,
                  autofocus: true,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    hintText: 'Masukkan nama kota...',
                    hintStyle:
                        const TextStyle(color: Colors.white38, fontSize: 12),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.05),
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide:
                          const BorderSide(color: Color(0xFF4ECCA3), width: 1),
                    ),
                    prefixIcon: const Icon(Icons.search_rounded,
                        color: Colors.white38, size: 18),
                  ),
                  onSubmitted: (value) {
                    Navigator.pop(context);
                    _searchLocation(value);
                  },
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text('Batal',
                          style:
                              TextStyle(color: Colors.white38, fontSize: 12)),
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: () {
                        Navigator.pop(context);
                        _searchLocation(controller.text);
                      },
                      style: TextButton.styleFrom(
                        backgroundColor:
                            const Color(0xFF4ECCA3).withValues(alpha: 0.15),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 6),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                      child: const Text('Cari',
                          style: TextStyle(
                              color: Color(0xFF4ECCA3), fontSize: 12)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _resetToCurrentLocation() async {
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      _showLocationErrorDialog(
        'Layanan Lokasi Windows Dinonaktifkan',
        'Harap aktifkan fitur "Location" di pengaturan Windows Anda agar aplikasi bisa mendeteksi posisi Anda.',
        onOpenSettings: () => Geolocator.openLocationSettings(),
      );
      return;
    }

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        _showLocationErrorDialog(
          'Izin Lokasi Ditolak',
          'Aplikasi membutuhkan izin akses lokasi untuk menentukan jadwal salat secara akurat.',
          // openAppSettings lebih tepat jika izin ditolak agar user bisa mengizinkan opsi aplikasinya
          onOpenSettings: () => Geolocator.openAppSettings(),
        );
        return;
      }
    }

    if (permission == LocationPermission.deniedForever) {
      _showLocationErrorDialog(
        'Izin Lokasi Diblokir Permanen',
        'Izin lokasi telah diblokir secara permanen di tingkat sistem. Silakan periksa pengaturan privasi Windows Anda.',
        onOpenSettings: () => Geolocator.openAppSettings(),
      );
      return;
    }

    // Jika semua izin aman, baru hapus memori dan cari ulang
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('lat');
    await prefs.remove('lng');
    await prefs.remove('city');

    if (mounted) {
      setState(() {
        _cityName = 'Mencari lokasi...';
      });
    }

    await _getCurrentLocation();
  }

  void _showLocationErrorDialog(String title, String content,
      {VoidCallback? onOpenSettings}) {
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: const Color(0xFF16213E),
          title: Text(title, style: const TextStyle(color: Colors.white)),
          content: Text(content, style: const TextStyle(color: Colors.white70)),
          actions: [
            if (onOpenSettings != null)
              TextButton(
                onPressed: () {
                  Navigator.pop(context); // Tutup dialog dulu
                  onOpenSettings(); // Baru buka pengaturan
                },
                child: const Text('Buka Pengaturan',
                    style: TextStyle(color: Colors.blueAccent)),
              ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Tutup',
                  style: TextStyle(color: Color(0xFF4ECCA3))),
            ),
          ],
        );
      },
    );
  }

  void _fallbackToJakarta() {
    if (mounted) {
      setState(() {
        _cityName = 'Jakarta (Default)';
      });
      _adzanTimer.cityName = 'Jakarta (Default)';
      _prayerService.updateLocation(-6.2088, 106.8456);
      _refreshPrayerData();
    }
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _autoUpdateLocationTimer?.cancel();
    _locationSubscription.cancel();
    _adzanTimer.dispose();
    _prayerService.dispose();
    super.dispose();
  }

  // --------------------------------------------------------------------------
  // SYSTEM TRAY SETUP
  // --------------------------------------------------------------------------

  Future<void> _initSystemTray() async {
    await _systemTray.initSystemTray(
      title: 'Window Adzan',
      iconPath: 'assets/app_icon.ico',
      toolTip: 'Window Adzan - Jadwal Salat',
    );

    // Menu klik kanan
    final Menu menu = Menu();
    await menu.buildFrom([
      MenuItemLabel(
        label: 'Show Schedule',
        onClicked: (menuItem) => _toggleWindow(forceShow: true),
      ),
      MenuSeparator(),
      MenuItemCheckbox(
        label: 'Mute Notifications',
        checked: _isMuted,
        onClicked: (menuItem) async {
          setState(() => _isMuted = !_isMuted);
          _adzanTimer.isMuted = _isMuted;
          await menuItem.setCheck(_isMuted);
        },
      ),
      MenuSeparator(),
      MenuItemLabel(
        label: 'Exit',
        onClicked: (menuItem) {
          _appWindow.close();
          exit(0);
        },
      ),
    ]);
    await _systemTray.setContextMenu(menu);

    // Event handler: klik kiri = show/hide, klik kanan = context menu
    _systemTray.registerSystemTrayEventHandler((eventName) {
      if (eventName == kSystemTrayEventClick) {
        _toggleWindow();
      } else if (eventName == kSystemTrayEventRightClick) {
        _systemTray.popUpContextMenu();
      }
    });
  }

  // --------------------------------------------------------------------------
  // WINDOW VISIBILITY
  // --------------------------------------------------------------------------

  void _toggleWindow({bool forceShow = false}) {
    if (forceShow || !_isWindowVisible) {
      _positionWindowBottomRight(const Size(320, 420));
      appWindow.show();
      setState(() => _isWindowVisible = true);
    } else {
      appWindow.hide();
      setState(() => _isWindowVisible = false);
    }
  }

  // --------------------------------------------------------------------------
  // PRAYER DATA & COUNTDOWN
  // --------------------------------------------------------------------------

  void _refreshPrayerData() {
    setState(() {
      _todaySchedule = _prayerService.getTodaySchedule();
      _nextPrayer = _prayerService.getNextPrayer();
    });
    _updateTrayTooltip();
  }

  void _startCountdownTimer() {
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      setState(() {
        _nextPrayer = _prayerService.getNextPrayer();
      });
      _updateTrayTooltip();
    });
  }

  void _updateTrayTooltip() {
    if (_nextPrayer != null) {
      _systemTray.setToolTip(
        'Window Adzan\n${_nextPrayer!.name}: ${_nextPrayer!.remainingFormatted}',
      );
    }
  }

  // --------------------------------------------------------------------------
  // UI BUILD
  // --------------------------------------------------------------------------

  // Design tokens
  static const _accent = Color(0xFF4ECCA3);
  static const _bgDark = Color(0xFF0D1B2A);
  static const _bgMid = Color(0xFF1B2838);
  static const _bgCard = Color(0xFF162032);
  static const _textPrimary = Colors.white;
  static const _textSecondary = Color(0xFFB0BEC5);
  static const _textMuted = Color(0xFF607D8B);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [_bgMid, _bgDark],
          ),
          borderRadius: BorderRadius.all(Radius.circular(12)),
        ),
        child: Column(
          children: [
            _buildTitleBar(),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Column(
                  children: [
                    _buildDateHeader(),
                    const SizedBox(height: 12),
                    _buildCountdownHero(),
                    const SizedBox(height: 16),
                    _buildScheduleSection(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Title Bar ──────────────────────────────────────────────────────────────

  Widget _buildTitleBar() {
    return WindowTitleBarBox(
      child: Container(
        decoration: BoxDecoration(
          color: _bgMid.withValues(alpha: 0.5),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
        ),
        child: Row(
          children: [
            Expanded(
              child: MoveWindow(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: Image.asset(
                          'assets/window-adzan.JPG',
                          width: 22,
                          height: 22,
                          fit: BoxFit.cover,
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        'Window Adzan',
                        style: TextStyle(
                          color: _textPrimary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            _buildWindowButton(
              icon: Icons.remove_rounded,
              onTap: () {
                appWindow.hide();
                setState(() => _isWindowVisible = false);
              },
            ),
            _buildWindowButton(
              icon: Icons.close_rounded,
              isClose: true,
              onTap: () {
                appWindow.hide();
                setState(() => _isWindowVisible = false);
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWindowButton({
    required IconData icon,
    required VoidCallback onTap,
    bool isClose = false,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        hoverColor: isClose
            ? Colors.red.withValues(alpha: 0.2)
            : Colors.white.withValues(alpha: 0.08),
        child: SizedBox(
          width: 36,
          height: 32,
          child: Icon(icon,
              color: isClose ? const Color(0xFFEF5350) : Colors.white54,
              size: 15),
        ),
      ),
    );
  }

  // ── Date & Location Header ─────────────────────────────────────────────────

  Widget _buildDateHeader() {
    final hijri = HijriDate.now();
    return Column(
      children: [
        // Location row
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.location_on_rounded,
                color: _accent.withValues(alpha: 0.7), size: 13),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                _cityName,
                style: const TextStyle(
                  color: _accent,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 2),
            _buildIconAction(
              icon: Icons.edit_rounded,
              tooltip: 'Ubah Lokasi Manual',
              onTap: _showSearchDialog,
            ),
            _buildIconAction(
              icon: Icons.my_location_rounded,
              tooltip: 'Kembali ke Lokasi Saat Ini (GPS)',
              onTap: _resetToCurrentLocation,
            ),
          ],
        ),
        const SizedBox(height: 6),
        // Tanggal Masehi
        Text(
          DateFormat('EEEE, dd MMMM yyyy', 'id_ID').format(DateTime.now()),
          style: const TextStyle(
            color: _textSecondary,
            fontSize: 11,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 2),
        // Tanggal Hijriah
        Text(
          '${hijri.hDay} ${hijri.longMonthName} ${hijri.hYear} H',
          style: const TextStyle(
            color: _textMuted,
            fontSize: 10,
            fontWeight: FontWeight.w400,
          ),
        ),
      ],
    );
  }

  Widget _buildIconAction({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      textStyle: const TextStyle(fontSize: 10, color: Colors.white),
      decoration: BoxDecoration(
        color: const Color(0xFF263238),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(5.0),
            child: Icon(icon, color: _textMuted, size: 13),
          ),
        ),
      ),
    );
  }

  // ── Countdown Hero ─────────────────────────────────────────────────────────

  Widget _buildCountdownHero() {
    final next = _nextPrayer;
    final timeFormat = DateFormat('HH:mm');

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            _accent.withValues(alpha: 0.2),
            _accent.withValues(alpha: 0.05),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: _accent.withValues(alpha: 0.15),
          width: 1,
        ),
      ),
      child: Column(
        children: [
          Text(
            'SALAT BERIKUTNYA',
            style: TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.w700,
              color: _accent.withValues(alpha: 0.7),
              letterSpacing: 2.5,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                next?.name ?? '-',
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: _textPrimary,
                  letterSpacing: 0.5,
                ),
              ),
              const SizedBox(width: 10),
              Container(
                width: 1,
                height: 18,
                color: _textMuted.withValues(alpha: 0.4),
              ),
              const SizedBox(width: 10),
              Text(
                next != null ? timeFormat.format(next.time) : '--:--',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                  color: _textSecondary,
                  fontFamily: 'Consolas',
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          // Countdown pill
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
            decoration: BoxDecoration(
              color: _accent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: _accent.withValues(alpha: 0.25),
                width: 1,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.timer_outlined,
                    color: _accent.withValues(alpha: 0.8), size: 16),
                const SizedBox(width: 8),
                Text(
                  next?.remainingFormatted ?? '--:--:--',
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: _accent,
                    fontFamily: 'Consolas',
                    letterSpacing: 3,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── Schedule Section ───────────────────────────────────────────────────────

  Widget _buildScheduleSection() {
    if (_todaySchedule == null) {
      return const Padding(
        padding: EdgeInsets.all(32),
        child: Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(
              color: _accent,
              strokeWidth: 2,
            ),
          ),
        ),
      );
    }

    final schedule = _todaySchedule!.toMap();
    final currentPrayer = _prayerService.getCurrentPrayerName();
    final timeFormat = DateFormat('HH:mm');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Section label
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            'JADWAL HARI INI',
            style: TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.w700,
              color: _textMuted.withValues(alpha: 0.7),
              letterSpacing: 2,
            ),
          ),
        ),
        // Schedule items
        ...schedule.entries.map((entry) {
          final isActive = entry.key == currentPrayer;
          final isPassed = entry.value.isBefore(DateTime.now());

          return Container(
            margin: const EdgeInsets.only(bottom: 4),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(
              color: isActive
                  ? _accent.withValues(alpha: 0.1)
                  : _bgCard.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(10),
              border: isActive
                  ? Border.all(color: _accent.withValues(alpha: 0.3), width: 1)
                  : null,
            ),
            child: Row(
              children: [
                // Icon container
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: isActive
                        ? _accent.withValues(alpha: 0.15)
                        : Colors.white.withValues(alpha: 0.04),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    _prayerIcon(entry.key),
                    color: isActive
                        ? _accent
                        : isPassed
                            ? _textMuted.withValues(alpha: 0.4)
                            : _textMuted,
                    size: 16,
                  ),
                ),
                const SizedBox(width: 12),
                // Prayer name
                Expanded(
                  child: Text(
                    entry.key,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                      color: isActive
                          ? _accent
                          : isPassed
                              ? _textMuted.withValues(alpha: 0.5)
                              : _textSecondary,
                    ),
                  ),
                ),
                // Time
                Text(
                  timeFormat.format(entry.value),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                    fontFamily: 'Consolas',
                    color: isActive
                        ? _accent
                        : isPassed
                            ? _textMuted.withValues(alpha: 0.4)
                            : _textSecondary.withValues(alpha: 0.8),
                  ),
                ),
                // Active indicator dot
                if (isActive) ...[
                  const SizedBox(width: 8),
                  Container(
                    width: 6,
                    height: 6,
                    decoration: const BoxDecoration(
                      color: _accent,
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
              ],
            ),
          );
        }),
      ],
    );
  }

  IconData _prayerIcon(String name) {
    switch (name) {
      case 'Subuh':
        return Icons.dark_mode_outlined;
      case 'Syuruq':
        return Icons.wb_sunny_outlined;
      case 'Dzuhur':
        return Icons.wb_sunny;
      case 'Ashar':
        return Icons.wb_twilight;
      case 'Maghrib':
        return Icons.nightlight_round;
      case 'Isya':
        return Icons.nights_stay_outlined;
      default:
        return Icons.access_time;
    }
  }
}
