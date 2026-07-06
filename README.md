# 🕌 Window Adzan

Aplikasi desktop Windows untuk menampilkan jadwal salat di **System Tray**. Dibangun dengan Flutter, berjalan di background, dan menampilkan notifikasi desktop saat waktu adzan tiba.

## ✨ Fitur Utama

- **System Tray Native** — Ikon di pojok kanan bawah Windows, selalu aktif di background secara *silent*.
- **Jadwal Salat Akurat** — Perhitungan otomatis 5 waktu salat + Syuruq menggunakan metode Singapore/MUIS (direkomendasikan untuk Indonesia).
- **Tanggal Hijriah** — Menampilkan tanggal Hijriah (kalender Islam) otomatis berdasarkan konversi Umm al-Qura.
- **Notifikasi Desktop** — Pemberitahuan otomatis (Windows Toast) saat waktu salat tiba (meskipun jendela tersembunyi).
- **Single Instance** — Hanya satu aplikasi yang berjalan; klik shortcut kedua kali akan membuka jendela yang sudah berjalan.
- **Frameless Window** — Jendela UI *floating* tanpa *border*, dirancang menyatu dengan taskbar Windows.
- **Mute Toggle** — Opsi untuk membungkam notifikasi langsung dari menu system tray.

## 📍 Fitur Lokasi Cerdas

- **Deteksi Lokasi Otomatis (GPS)** — Memanfaatkan layanan lokasi murni Windows untuk mendeteksi posisi lintang & bujur PC Anda.
- **Auto-Update Background** — Melakukan pembaruan koordinat secara otomatis setiap 60 menit untuk mengakomodasi perpindahan kota (sangat cocok untuk pengguna Laptop).
- **Pencarian Kota Manual** — Mendukung input manual nama kota menggunakan layanan gratis **Open-Meteo Geocoding API**.
- **Persistent Storage** — Pilihan lokasi Anda disimpan secara permanen, sehingga tidak perlu mencari ulang saat PC di-*restart*.

## 📦 Dependencies Utama

| Package | Fungsi |
|---|---|
| [`adhan`](https://pub.dev/packages/adhan) | Inti perhitungan waktu salat / astronomi |
| [`system_tray`](https://pub.dev/packages/system_tray) | System tray icon & *context menu* |
| [`bitsdojo_window`](https://pub.dev/packages/bitsdojo_window) | Manajemen *frameless window* & *hide on startup* |
| [`local_notifier`](https://pub.dev/packages/local_notifier) | Memanggil notifikasi desktop bawaan OS |
| [`geolocator`](https://pub.dev/packages/geolocator) | Akses GPS & perizinan Windows |
| [`geocoding`](https://pub.dev/packages/geocoding) | Reverse geocoding koordinat → nama kota |
| [`hijri_date`](https://pub.dev/packages/hijri_date) | Konversi & tampilan tanggal Hijriah (Umm al-Qura) |
| [`windows_single_instance`](https://pub.dev/packages/windows_single_instance) | Menjamin hanya satu instance aplikasi berjalan |
| [`shared_preferences`](https://pub.dev/packages/shared_preferences) | Penyimpanan *cache* lokasi lokal |
| [`http`](https://pub.dev/packages/http) | HTTP client untuk pencarian kota (Open-Meteo API) |
| [`intl`](https://pub.dev/packages/intl) | Format tanggal dengan locale Indonesia |

## 🚀 Instalasi & Menjalankan

```bash
# Dapatkan seluruh dependensi
flutter pub get

# Jalankan secara native di Windows
flutter run -d windows
```

> **Catatan Build:** Pastikan Anda memiliki instalasi Visual Studio (C++ Desktop Development) yang memadai untuk melakukan *compile* pada modul Windows.

## 📋 Panduan Penggunaan (System Tray)

| Aksi | Hasil |
|---|---|
| **Klik Kiri (Ikon)** | *Toggle* (memunculkan atau menyembunyikan) jendela antarmuka jadwal. |
| **Klik Kanan (Ikon)** | Membuka *Context Menu* utama. |
| **Show Schedule** | Memaksa jendela antarmuka untuk tampil. |
| **Mute Notifications** | Mengaktifkan mode *silent* (jadwal tetap berjalan, tapi notifikasi desktop dimatikan). |
| **Exit** | Menutup aplikasi secara total. |

## 📸 Tangkapan Layar (Screenshots)

Berikut adalah beberapa tangkapan layar dari aplikasi **Window Adzan**:

### 1. Antarmuka Utama (Main UI)
Jendela melayang (*frameless floating window*) yang menampilkan hitung mundur adzan berikutnya, informasi tanggal Hijriah & Masehi, status koordinat GPS/Kota, serta tabel jadwal salat lengkap.

![Antarmuka Utama](assets/image-app.png)

### 2. Notifikasi Desktop (Windows Toast Notification)
Pemberitahuan bawaan Windows yang akan muncul secara *real-time* di pojok kanan bawah desktop ketika waktu salat tiba.

![Notifikasi Desktop](assets/image_notif.JPG)

