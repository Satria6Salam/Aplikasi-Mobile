import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../services/device_location_service.dart';
import '../services/nearby_store_service.dart';
import 'safe_change_notifier.dart';

enum NearbyStatus { idle, locating, searching, ready, failed }

/// State layar Toko Terdekat: posisi HP, radius, filter jenis, dan hasil.
class NearbyStoresViewModel extends ChangeNotifier with SafeChangeNotifier {
  NearbyStoresViewModel({required NearbyStoreService service})
      : _service = service;

  /// Pilihan radius pencarian (meter).
  static const List<int> radiusOptions = <int>[1000, 2000, 5000, 10000];

  final NearbyStoreService _service;

  NearbyStatus _status = NearbyStatus.idle;
  String? _message;
  LocationAccess? _access;
  LatLng? _position;
  double? _accuracy;
  int _radius = 1000;
  String? _kindFilter;
  List<NearbyStore> _stores = <NearbyStore>[];
  NearbyStore? _selected;
  int? _expandedFrom;
  int _token = 0;

  NearbyStatus get status => _status;
  bool get isBusy =>
      _status == NearbyStatus.locating || _status == NearbyStatus.searching;
  String? get message => _message;
  LatLng? get position => _position;
  double? get accuracyMeters => _accuracy;
  int get radius => _radius;
  String? get kindFilter => _kindFilter;
  NearbyStore? get selected => _selected;

  /// Radius awal yang diperluas otomatis karena tidak ada toko di sana.
  int? get expandedFrom => _expandedFrom;

  /// Izin/GPS bermasalah: tampilkan tombol ke pengaturan lokasi.
  bool get needsLocationSettings =>
      _access == LocationAccess.serviceDisabled ||
      _access == LocationAccess.deniedForever;

  /// Semua toko hasil pencarian.
  List<NearbyStore> get allStores => _stores;

  /// Toko setelah filter jenis.
  List<NearbyStore> get stores => _kindFilter == null
      ? _stores
      : _stores
          .where((NearbyStore s) => s.kind.label == _kindFilter)
          .toList();

  /// Jenis toko yang ada di hasil, terbanyak lebih dulu.
  List<String> get kinds {
    final Map<String, int> count = <String, int>{};
    for (final NearbyStore s in _stores) {
      count[s.kind.label] = (count[s.kind.label] ?? 0) + 1;
    }
    final List<String> labels = count.keys.toList()
      ..sort((String a, String b) => count[b]!.compareTo(count[a]!));
    return labels;
  }

  /// Membaca GPS lalu mencari toko di sekitarnya.
  Future<void> load() async {
    final int token = ++_token;
    _status = NearbyStatus.locating;
    _message = 'Membaca posisi GPS...';
    safeNotify();

    final DeviceLocationResult gps = await _service.currentPosition();
    if (token != _token) return;
    _access = gps.access;
    final DevicePosition? p = gps.position;
    if (p == null) {
      _status = NearbyStatus.failed;
      _message = gps.message ?? 'Posisi HP tidak dapat dibaca.';
      safeNotify();
      return;
    }
    _position = p.point;
    _accuracy = p.accuracyMeters;
    await _search(token, expand: true);
  }

  /// Mencari ulang dengan radius lain dari posisi yang sama.
  Future<void> setRadius(int meters) async {
    if (meters == _radius) return;
    _radius = meters;
    if (_position == null) {
      safeNotify();
      return;
    }
    await _search(++_token);
  }

  void setKindFilter(String? label) {
    _kindFilter = label == _kindFilter ? null : label;
    if (_selected != null && !stores.contains(_selected)) _selected = null;
    safeNotify();
  }

  void select(NearbyStore? store) {
    _selected = store;
    safeNotify();
  }

  Future<bool> openLocationSettings() => _service.openLocationSettings();

  /// Mencari toko di [_radius]. Dengan [expand], radius diperbesar
  /// otomatis sampai ada toko (data peta di desa sering masih sedikit).
  Future<void> _search(int token, {bool expand = false}) async {
    final LatLng? center = _position;
    if (center == null) return;
    final int start = _radius;
    _expandedFrom = null;
    try {
      List<NearbyStore> found;
      while (true) {
        _status = NearbyStatus.searching;
        _message = _radius == start
            ? 'Mencari toko dalam radius ${_radiusLabel(_radius)}...'
            : 'Belum ada toko, memperluas ke ${_radiusLabel(_radius)}...';
        safeNotify();
        found = await _service.search(center, radiusMeters: _radius);
        if (token != _token) return;
        final int next = radiusOptions.indexOf(_radius) + 1;
        if (!expand || found.isNotEmpty || next >= radiusOptions.length) break;
        _radius = radiusOptions[next];
      }
      if (_radius != start && found.isNotEmpty) _expandedFrom = start;
      _stores = found;
      _selected = null;
      if (_kindFilter != null && !kinds.contains(_kindFilter)) {
        _kindFilter = null;
      }
      _status = NearbyStatus.ready;
      _message = null;
    } on NearbyStoreException catch (e) {
      if (token != _token) return;
      _status = NearbyStatus.failed;
      _message = e.message;
    }
    safeNotify();
  }

  static String _radiusLabel(int meters) =>
      meters < 1000 ? '$meters m' : '${meters ~/ 1000} km';

  static String radiusLabel(int meters) => _radiusLabel(meters);
}
