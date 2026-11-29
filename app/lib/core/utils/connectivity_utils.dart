import 'package:connectivity_plus/connectivity_plus.dart';

/// Mengembalikan `true` jika ada transport internet nyata (bukan `none` atau
/// antarmuka non-internet).
bool hasInternetTransport(List<ConnectivityResult> results) => results.any(
      (r) =>
          r == ConnectivityResult.wifi ||
          r == ConnectivityResult.mobile ||
          r == ConnectivityResult.ethernet ||
          r == ConnectivityResult.vpn ||
          r == ConnectivityResult.other,
    );
