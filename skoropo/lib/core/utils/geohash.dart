/// Minimal geohash encoder.
/// Precision 6 ≈ 1.2km × 0.6km — good for 10km radius queries.
class Geohash {
  static const _base32 = '0123456789bcdefghjkmnpqrstuvwxyz';

  static String encode(double lat, double lng, {int precision = 6}) {
    var minLat = -90.0, maxLat = 90.0;
    var minLng = -180.0, maxLng = 180.0;
    var hash = '';
    var bits = 0, hashValue = 0;
    var isEven = true;

    while (hash.length < precision) {
      final double mid;
      if (isEven) {
        mid = (minLng + maxLng) / 2;
        if (lng >= mid) { hashValue = (hashValue << 1) | 1; minLng = mid; }
        else             { hashValue =  hashValue << 1;      maxLng = mid; }
      } else {
        mid = (minLat + maxLat) / 2;
        if (lat >= mid) { hashValue = (hashValue << 1) | 1; minLat = mid; }
        else             { hashValue =  hashValue << 1;      maxLat = mid; }
      }
      isEven = !isEven;
      if (++bits == 5) {
        hash += _base32[hashValue];
        bits = 0; hashValue = 0;
      }
    }
    return hash;
  }

  /// Returns the [start, end] string pairs for a Firestore range query
  /// that covers the 9 geohash cells (target + 8 neighbours) at [precision].
  /// Use with .orderBy('geohash').startAt([start]).endAt([end]).
  ///
  /// For a rough 10km radius use precision = 4 (≈ 40×20km cell).
  /// For a 1km radius use precision = 6.
  static List<List<String>> queryBounds(double lat, double lng,
      {int precision = 4}) {
    final center = encode(lat, lng, precision: precision);
    final neighbors = _neighbors(center);
    final hashes = [center, ...neighbors];
    hashes.sort();
    // Merge consecutive ranges
    final bounds = <List<String>>[];
    var start = hashes.first;
    var prev  = hashes.first;
    for (final h in hashes.skip(1)) {
      // consecutive if they differ only in last char and are adjacent in base32
      final prevIdx = _base32.indexOf(prev[prev.length - 1]);
      final hIdx    = _base32.indexOf(h[h.length - 1]);
      if (h.substring(0, h.length - 1) == prev.substring(0, prev.length - 1) &&
          hIdx == prevIdx + 1) {
        prev = h;
      } else {
        bounds.add([start, '$prev~']);
        start = h; prev = h;
      }
    }
    bounds.add([start, '$prev~']);
    return bounds;
  }

  // ── Neighbours ────────────────────────────────────────────
  static List<String> _neighbors(String hash) {
    final decoded = _decode(hash);
    final lat = decoded[0], lng = decoded[1];
    final latErr = decoded[2], lngErr = decoded[3];
    return [
      encode(lat + 2 * latErr, lng,              precision: hash.length),
      encode(lat - 2 * latErr, lng,              precision: hash.length),
      encode(lat,              lng + 2 * lngErr, precision: hash.length),
      encode(lat,              lng - 2 * lngErr, precision: hash.length),
      encode(lat + 2 * latErr, lng + 2 * lngErr, precision: hash.length),
      encode(lat + 2 * latErr, lng - 2 * lngErr, precision: hash.length),
      encode(lat - 2 * latErr, lng + 2 * lngErr, precision: hash.length),
      encode(lat - 2 * latErr, lng - 2 * lngErr, precision: hash.length),
    ];
  }

  // Returns [lat, lng, latErr, lngErr]
  static List<double> _decode(String hash) {
    var minLat = -90.0, maxLat = 90.0;
    var minLng = -180.0, maxLng = 180.0;
    var isEven = true;
    for (final c in hash.split('')) {
      final val = _base32.indexOf(c);
      for (var bit = 4; bit >= 0; bit--) {
        final bitVal = (val >> bit) & 1;
        if (isEven) {
          final mid = (minLng + maxLng) / 2;
          if (bitVal == 1) { minLng = mid; } else { maxLng = mid; }
        } else {
          final mid = (minLat + maxLat) / 2;
          if (bitVal == 1) { minLat = mid; } else { maxLat = mid; }
        }
        isEven = !isEven;
      }
    }
    return [
      (minLat + maxLat) / 2, (minLng + maxLng) / 2,
      (maxLat - minLat) / 2, (maxLng - minLng) / 2,
    ];
  }
}
