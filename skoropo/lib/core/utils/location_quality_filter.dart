import 'dart:math';

/// Filters raw GPS points to remove noise, cold-start jitter, and impossible jumps.
///
/// Pipeline for each incoming point:
///   1. Cold-start: discard the first [_warmup] points while GPS hardware settles.
///   2. Accuracy:   discard if horizontal accuracy > [_maxAccuracyM] metres.
///   3. Jump:       discard if implied speed since last accepted point > [_maxSpeedKmh].
class LocationQualityFilter {
  static const double _maxAccuracyM = 50.0;
  static const double _maxSpeedKmh  = 200.0;
  static const int    _warmup       = 3;

  final List<_FilterPoint> _history = [];
  int _count = 0;

  bool shouldAccept({
    required double   lat,
    required double   lng,
    required double   accuracyM,
    required double   speedKmh,
    required DateTime timestamp,
  }) {
    // 1. Cold start
    if (_count < _warmup) {
      _count++;
      return false;
    }

    // 2. Poor accuracy
    if (accuracyM > _maxAccuracyM) return false;

    // 3. GPS jump detection
    if (_history.isNotEmpty) {
      final last  = _history.last;
      final distM = _haversineM(last.lat, last.lng, lat, lng);
      final secs  = timestamp.difference(last.timestamp).inSeconds;
      if (secs > 0 && (distM / secs) * 3.6 > _maxSpeedKmh) return false;
    }

    _history.add(_FilterPoint(lat, lng, timestamp));
    if (_history.length > 10) _history.removeAt(0);
    return true;
  }

  void reset() {
    _history.clear();
    _count = 0;
  }

  static double _haversineM(double lat1, double lng1, double lat2, double lng2) {
    const r    = 6371000.0;
    final dLat = (lat2 - lat1) * pi / 180;
    final dLng = (lng2 - lng1) * pi / 180;
    final a    = sin(dLat / 2) * sin(dLat / 2) +
        cos(lat1 * pi / 180) * cos(lat2 * pi / 180) *
        sin(dLng / 2) * sin(dLng / 2);
    return r * 2 * atan2(sqrt(a), sqrt(1 - a));
  }
}

class _FilterPoint {
  final double   lat, lng;
  final DateTime timestamp;
  const _FilterPoint(this.lat, this.lng, this.timestamp);
}
