import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../infrastructure/auth/active_account_scope.dart';

/// Satu item perlengkapan pendakian (termasuk gunung tinggi / salju ekstrem).
@immutable
class PackingItem {
  const PackingItem({
    required this.id,
    required this.name,
    required this.category,
    this.isCustom = false,
  });

  final String id;
  final String name;
  final String category;
  final bool isCustom;

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'name': name,
        'category': category,
        'is_custom': isCustom,
      };

  static PackingItem? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id']?.toString().trim() ?? '';
    final name = raw['name']?.toString().trim() ?? '';
    final category = raw['category']?.toString().trim() ?? 'Lainnya';
    if (id.isEmpty || name.isEmpty) return null;
    return PackingItem(
      id: id,
      name: name,
      category: category,
      isCustom: raw['is_custom'] == true,
    );
  }
}

/// Katalog lengkap perlengkapan pendakian (tropis hingga gunung bersalju/ekstrem).
const List<PackingItem> kDefaultPackingCatalog = <PackingItem>[
  // Tas & Tidur
  PackingItem(id: 'carrier', name: 'Carrier / Daypack + Rain Cover', category: 'Tas & Tidur'),
  PackingItem(id: 'tenda', name: 'Tenda 3–4 Musim & Footprint', category: 'Tas & Tidur'),
  PackingItem(id: 'sleeping_bag', name: 'Sleeping Bag (Termal / Ekstrem)', category: 'Tas & Tidur'),
  PackingItem(id: 'matras', name: 'Matras Insulasi / Sleeping Pad', category: 'Tas & Tidur'),
  PackingItem(id: 'bivvy', name: 'Bivvy Bag / Emergency Shelter', category: 'Tas & Tidur'),

  // Pakaian & Suhu Ekstrem
  PackingItem(id: 'base_layer', name: 'Thermal Base Layer (Atasan & Celana)', category: 'Pakaian & Dingin'),
  PackingItem(id: 'fleece', name: 'Mid Layer Fleece / Polar', category: 'Pakaian & Dingin'),
  PackingItem(id: 'down_jacket', name: 'Jaket Bulu Angsa (Down Jacket)', category: 'Pakaian & Dingin'),
  PackingItem(id: 'hardshell', name: 'Jaket Hardshell / Windproof Waterproof', category: 'Pakaian & Dingin'),
  PackingItem(id: 'raincoat', name: 'Jas Hujan / Ponco Darurat', category: 'Pakaian & Dingin'),
  PackingItem(id: 'pants', name: 'Celana Gunung Quick-Dry', category: 'Pakaian & Dingin'),
  PackingItem(id: 'extra_clothes', name: 'Baju & Kaus Kaki Ganti Kering (Dry Bag)', category: 'Pakaian & Dingin'),
  PackingItem(id: 'insulated_gloves', name: 'Sarung Tangan Tahan Air / Insulated', category: 'Pakaian & Dingin'),
  PackingItem(id: 'beanie_buff', name: 'Kupluk / Balaclava / Buff', category: 'Pakaian & Dingin'),

  // Alas Kaki & Salju / Medan Ekstrem
  PackingItem(id: 'hiking_boots', name: 'Sepatu Gunung / Mountaineering Boots', category: 'Kaki & Ekstrem'),
  PackingItem(id: 'gaiters', name: 'Gaiter Lumpur / Salju', category: 'Kaki & Ekstrem'),
  PackingItem(id: 'trekking_pole', name: 'Trekking Pole (Sepasang)', category: 'Kaki & Ekstrem'),
  PackingItem(id: 'crampon', name: 'Crampon / Microspikes Es & Salju', category: 'Kaki & Ekstrem'),
  PackingItem(id: 'ice_axe', name: 'Ice Axe / Kapak Es & Helm Gunung', category: 'Kaki & Ekstrem'),
  PackingItem(id: 'snow_goggles', name: 'Kacamata UV / Snow Goggles', category: 'Kaki & Ekstrem'),

  // Logistik & Memasak
  PackingItem(id: 'water', name: 'Air Minum / Water Bladder + Filter', category: 'Logistik & Masak'),
  PackingItem(id: 'food', name: 'Makanan Utama & Camilan Berkalori Tinggi', category: 'Logistik & Masak'),
  PackingItem(id: 'stove_gas', name: 'Kompor & Gas High-Altitude + Korek', category: 'Logistik & Masak'),
  PackingItem(id: 'nesting', name: 'Nesting, Sendok & Mug', category: 'Logistik & Masak'),
  PackingItem(id: 'electrolyte', name: 'Oralit / Minuman Elektrolit', category: 'Logistik & Masak'),

  // Navigasi, Penerangan & Keselamatan
  PackingItem(id: 'headlamp', name: 'Headlamp + Baterai Cadangan', category: 'Navigasi & P3K'),
  PackingItem(id: 'powerbank', name: 'Powerbank + Kabel Charger', category: 'Navigasi & P3K'),
  PackingItem(id: 'first_aid', name: 'Kotak P3K & Obat Pribadi', category: 'Navigasi & P3K'),
  PackingItem(id: 'thermal_blanket', name: 'Emergency Foil Blanket', category: 'Navigasi & P3K'),
  PackingItem(id: 'whistle', name: 'Peluit Darurat & Pisau Lipat', category: 'Navigasi & P3K'),
  PackingItem(id: 'trash_bag', name: 'Trash Bag (Bawa Turun Sampah)', category: 'Navigasi & P3K'),
  PackingItem(id: 'id_permit', name: 'Identitas Diri (KTP) & SIMAKSI', category: 'Navigasi & P3K'),
];

/// Penyimpanan 2 tahap Packing List (Tahap 1: pilih barang, Tahap 2: ceklis barang
/// yang sudah masuk tas) yang terhubung ke halaman Siapkan Pendakian & Peta.
class PackingListStore extends ChangeNotifier {
  PackingListStore({SharedPreferences? prefs}) : _prefs = prefs;

  static PackingListStore? _instance;
  static PackingListStore get instance => _instance ??= PackingListStore();

  @visibleForTesting
  static void setInstanceForTesting(PackingListStore? store) {
    _instance = store;
  }

  static const String _keySelected = 'hiqeo_packing_selected_v2';
  static const String _keyPacked = 'hiqeo_packing_packed_v2';
  static const String _keyStage1Done = 'hiqeo_packing_stage1_done_v2';
  static const String _keyCustomItems = 'hiqeo_packing_custom_items_v2';

  SharedPreferences? _prefs;
  bool _loaded = false;
  String? _loadedNamespace;
  Set<String> _selectedIds = <String>{};
  Set<String> _packedIds = <String>{};
  bool _stage1Done = false;
  List<PackingItem> _customItems = <PackingItem>[];

  String _scopedKey(String base) => ActiveAccountScope.namespacedKey(base);

  bool get isLoaded => _loaded;
  bool get stage1Done => _stage1Done;
  Set<String> get selectedIds => Set<String>.unmodifiable(_selectedIds);
  Set<String> get packedIds => Set<String>.unmodifiable(_packedIds);
  List<PackingItem> get customItems => List<PackingItem>.unmodifiable(_customItems);

  List<PackingItem> get catalog => <PackingItem>[
        ...kDefaultPackingCatalog,
        ..._customItems,
      ];

  bool get hasPackingList => _selectedIds.isNotEmpty;

  List<PackingItem> get selectedItems => catalog
      .where((item) => _selectedIds.contains(item.id))
      .toList(growable: false);

  List<PackingItem> get missingItems => selectedItems
      .where((item) => !_packedIds.contains(item.id))
      .toList(growable: false);

  bool get allPacked => hasPackingList && missingItems.isEmpty;

  Future<SharedPreferences> _getPrefs() async =>
      _prefs ??= await SharedPreferences.getInstance();

  Future<void> load({bool force = false}) async {
    final ns = ActiveAccountScope.storageNamespace();
    if (_loaded && !force && _loadedNamespace == ns) return;
    _loadedNamespace = ns;
    final prefs = await _getPrefs();
    _selectedIds =
        (prefs.getStringList(_scopedKey(_keySelected)) ?? const <String>[])
            .toSet();
    _packedIds =
        (prefs.getStringList(_scopedKey(_keyPacked)) ?? const <String>[])
            .where(_selectedIds.contains)
            .toSet();
    _stage1Done = prefs.getBool(_scopedKey(_keyStage1Done)) ?? false;
    if (_selectedIds.isEmpty) {
      _stage1Done = false;
    }
    _customItems = <PackingItem>[];
    final rawCustom = prefs.getString(_scopedKey(_keyCustomItems));
    if (rawCustom != null && rawCustom.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawCustom);
        if (decoded is List) {
          _customItems = decoded
              .map(PackingItem.fromJson)
              .whereType<PackingItem>()
              .toList();
        }
      } catch (_) {
        _customItems = <PackingItem>[];
      }
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> _persist() async {
    _loadedNamespace = ActiveAccountScope.storageNamespace();
    final prefs = await _getPrefs();
    await prefs.setStringList(_scopedKey(_keySelected), _selectedIds.toList());
    await prefs.setStringList(_scopedKey(_keyPacked), _packedIds.toList());
    await prefs.setBool(_scopedKey(_keyStage1Done), _stage1Done);
    await prefs.setString(
      _scopedKey(_keyCustomItems),
      jsonEncode(_customItems.map((e) => e.toJson()).toList()),
    );
  }

  /// Mengosongkan daftar perlengkapan di memori dan memuat milik akun aktif.
  Future<void> resetForAccountChange() async {
    _selectedIds.clear();
    _packedIds.clear();
    _stage1Done = false;
    _customItems = <PackingItem>[];
    _loaded = false;
    _loadedNamespace = null;
    notifyListeners();
    try {
      await load();
    } catch (_) {}
  }

  Future<void> toggleSelectItem(String id) async {
    if (!_loaded) await load();
    if (_selectedIds.contains(id)) {
      _selectedIds.remove(id);
      _packedIds.remove(id);
    } else {
      _selectedIds.add(id);
    }
    if (_selectedIds.isEmpty) {
      _stage1Done = false;
    }
    await _persist();
    notifyListeners();
  }

  Future<void> addCustomItem(String name, {String category = 'Tambahan'}) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    if (!_loaded) await load();
    final id = 'custom_${DateTime.now().microsecondsSinceEpoch}';
    final item = PackingItem(
      id: id,
      name: trimmed,
      category: category,
      isCustom: true,
    );
    _customItems = <PackingItem>[..._customItems, item];
    _selectedIds.add(id);
    await _persist();
    notifyListeners();
  }

  Future<void> finishStage1() async {
    if (!_loaded) await load();
    if (_selectedIds.isEmpty) return;
    _stage1Done = true;
    _packedIds = _packedIds.intersection(_selectedIds);
    await _persist();
    notifyListeners();
  }

  Future<void> editStage1() async {
    if (!_loaded) await load();
    _stage1Done = false;
    await _persist();
    notifyListeners();
  }

  Future<void> togglePackedItem(String id) async {
    if (!_loaded) await load();
    if (!_selectedIds.contains(id)) return;
    if (_packedIds.contains(id)) {
      _packedIds.remove(id);
    } else {
      _packedIds.add(id);
    }
    await _persist();
    notifyListeners();
  }

  /// Menerapkan paket cepat 1-ketuk pada Tahap 1 secara atomik.
  Future<void> applyPreset(Iterable<String> itemIds) async {
    if (!_loaded) await load();
    final validIds = catalog.map((e) => e.id).toSet();
    final nextSelected = <String>{
      for (final id in itemIds)
        if (validIds.contains(id)) id,
    };
    _selectedIds = nextSelected;
    _packedIds = _packedIds.intersection(_selectedIds);
    _stage1Done = false;
    await _persist();
    notifyListeners();
  }

  /// Menandai seluruh barang Tahap 2 sebagai sudah/belum masuk tas dalam 1 ketukan.
  Future<void> setAllPacked(bool packed) async {
    if (!_loaded) await load();
    if (_selectedIds.isEmpty) return;
    _packedIds = packed ? Set<String>.from(_selectedIds) : <String>{};
    await _persist();
    notifyListeners();
  }

  Future<void> clearAll() async {
    _selectedIds.clear();
    _packedIds.clear();
    _stage1Done = false;
    try {
      await _persist();
    } catch (_) {}
    notifyListeners();
  }
}

/// Status persiapan pendakian solo (tanpa grup).
@immutable
class SoloHikePlan {
  const SoloHikePlan({
    required this.mountainId,
    required this.mountainName,
    this.trailId,
    this.trailName,
    this.isStarted = false,
  });

  final String mountainId;
  final String mountainName;
  final String? trailId;
  final String? trailName;
  final bool isStarted;

  SoloHikePlan copyWith({
    String? trailId,
    String? trailName,
    bool? isStarted,
  }) =>
      SoloHikePlan(
        mountainId: mountainId,
        mountainName: mountainName,
        trailId: trailId ?? this.trailId,
        trailName: trailName ?? this.trailName,
        isStarted: isStarted ?? this.isStarted,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'mountain_id': mountainId,
        'mountain_name': mountainName,
        'trail_id': trailId,
        'trail_name': trailName,
        'is_started': isStarted,
      };

  static SoloHikePlan? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final mountainId = raw['mountain_id']?.toString().trim() ?? '';
    final mountainName = raw['mountain_name']?.toString().trim() ?? '';
    if (mountainId.isEmpty || mountainName.isEmpty) return null;
    return SoloHikePlan(
      mountainId: mountainId,
      mountainName: mountainName,
      trailId: raw['trail_id']?.toString(),
      trailName: raw['trail_name']?.toString(),
      isStarted: raw['is_started'] == true,
    );
  }
}

/// Store global untuk rencana pendakian solo aktif.
class GroupHikePlanStore extends ChangeNotifier {
  GroupHikePlanStore({SharedPreferences? prefs}) : _prefs = prefs;

  static GroupHikePlanStore? _instance;
  static GroupHikePlanStore get instance => _instance ??= GroupHikePlanStore();

  @visibleForTesting
  static void setInstanceForTesting(GroupHikePlanStore? store) {
    _instance = store;
  }

  static const String _keySoloPlan = 'hiqeo_active_solo_hike_plan_v1';

  SharedPreferences? _prefs;
  bool _loaded = false;
  String? _loadedNamespace;
  SoloHikePlan? _soloPlan;

  String _scopedPlanKey(String base) => ActiveAccountScope.namespacedKey(base);

  SoloHikePlan? get soloPlan => _soloPlan;

  Future<SharedPreferences> _getPrefs() async =>
      _prefs ??= await SharedPreferences.getInstance();

  Future<void> load({bool force = false}) async {
    final ns = ActiveAccountScope.storageNamespace();
    if (_loaded && !force && _loadedNamespace == ns) return;
    _loadedNamespace = ns;
    _soloPlan = null;
    final prefs = await _getPrefs();
    final rawSolo = prefs.getString(_scopedPlanKey(_keySoloPlan));
    if (rawSolo != null && rawSolo.isNotEmpty) {
      try {
        _soloPlan = SoloHikePlan.fromJson(jsonDecode(rawSolo));
      } catch (_) {
        _soloPlan = null;
      }
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> resetForAccountChange() async {
    _soloPlan = null;
    _loaded = false;
    _loadedNamespace = null;
    notifyListeners();
    try {
      await load();
    } catch (_) {}
  }

  Future<void> setSoloPlan(SoloHikePlan? plan) async {
    _loadedNamespace = ActiveAccountScope.storageNamespace();
    _soloPlan = plan;
    final prefs = await _getPrefs();
    if (plan == null) {
      await prefs.remove(_scopedPlanKey(_keySoloPlan));
    } else {
      await prefs.setString(
        _scopedPlanKey(_keySoloPlan),
        jsonEncode(plan.toJson()),
      );
    }
    notifyListeners();
  }

  Future<void> clearSoloPlan() => setSoloPlan(null);

  /// Dipanggil otomatis saat sesi tracking pendakian berakhir untuk mereset
  /// status persiapan Beranda.
  Future<void> completeAndResetAfterHike() async {
    _soloPlan = null;
    try {
      final prefs = await _getPrefs();
      await prefs.remove(_scopedPlanKey(_keySoloPlan));
    } catch (_) {}
    notifyListeners();
  }
}
