import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart';

/// Prefiks layer kustom milik Hiqeo yang wajib selalu dipertahankan.
const List<String> _hiqeoCustomLayerPrefixes = <String>[
  'nama-',
  'hiqeo-',
  'kartu-',
];

/// Menentukan apakah layer bawaan gaya Mapbox harus disembunyikan agar peta
/// hanya menampilkan kontur/satelit dasar ditambah overlay rute Hiqeo.
bool shouldHideMapboxBaseLayer(String layerId, String layerType) {
  final id = layerId.trim().toLowerCase();
  if (id.isEmpty) return false;
  for (final prefix in _hiqeoCustomLayerPrefixes) {
    if (id.startsWith(prefix)) return false;
  }

  final type = layerType.trim().toLowerCase();
  if (type == 'symbol') return true;

  return id.contains('poi') ||
      id.contains('label') ||
      id.startsWith('settlement') ||
      id.contains('place-') ||
      id.contains('natural-point') ||
      id.contains('landmark') ||
      id.contains('road-number') ||
      id.contains('highway-shield') ||
      id.contains('transit') ||
      id.contains('airport');
}

/// Menyembunyikan seluruh layer POI, label tempat, ikon gunung bawaan, nama
/// wilayah, dan label jalan/landmark bawaan Mapbox pada style yang aktif.
///
/// Aman dipanggil berulang kali setiap kali gaya peta dimuat atau berganti
/// antara Default dan Satelit.
Future<void> hideMapboxDefaultPoiAndLabelLayers(StyleManager style) async {
  try {
    final layers = await style.getStyleLayers();
    final tasks = <Future<void>>[];
    for (final layer in layers) {
      if (layer == null) continue;
      if (shouldHideMapboxBaseLayer(layer.id, layer.type)) {
        tasks.add(
          style
              .setStyleLayerProperty(layer.id, 'visibility', 'none')
              .catchError((Object _) {}),
        );
      }
    }
    if (tasks.isNotEmpty) {
      await Future.wait<void>(tasks);
    }
  } catch (_) {}
}
