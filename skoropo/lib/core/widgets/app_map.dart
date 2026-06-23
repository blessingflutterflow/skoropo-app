import 'dart:ui' as ui;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as gmaps;
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' as ll;
import '../theme/app_colors.dart';

/// Marker visual style — determines icon drawn on the map.
enum AppMapMarkerType {
  customer,    // orange circle, person icon
  provider,    // dark circle, motorcycle icon
  providerDot, // small green dot (nearby online provider)
}

/// A cross-platform map widget.
/// Android → Google Maps. Web → OpenStreetMap via flutter_map.
class AppMap extends StatelessWidget {
  final double               lat;
  final double               lng;
  final double               zoom;
  final List<AppMapMarker>   markers;
  final List<AppMapPolyline> polylines;
  final void Function(AppMapController)? onMapCreated;

  const AppMap({
    super.key,
    required this.lat,
    required this.lng,
    this.zoom      = 14.5,
    this.markers   = const [],
    this.polylines = const [],
    this.onMapCreated,
  });

  @override
  Widget build(BuildContext context) {
    if (kIsWeb) return _WebMap(this);
    return _AndroidMap(this);
  }
}

// ── Android (Google Maps) ─────────────────────────────────

class _AndroidMap extends StatefulWidget {
  final AppMap cfg;
  const _AndroidMap(this.cfg);
  @override
  State<_AndroidMap> createState() => _AndroidMapState();
}

class _AndroidMapState extends State<_AndroidMap> {
  gmaps.BitmapDescriptor? _customerIcon;
  gmaps.BitmapDescriptor? _providerIcon;
  gmaps.BitmapDescriptor? _dotIcon;

  @override
  void initState() {
    super.initState();
    _loadIcons();
  }

  Future<void> _loadIcons() async {
    final customer = await _buildCircleIcon(
      bg:     AppColors.orange,
      ring:   Colors.white,
      label:  'You',
      size:   88,
    );
    final provider = await _buildCircleIcon(
      bg:     AppColors.dark,
      ring:   AppColors.orange,
      label:  'Pro',
      size:   88,
    );
    final dot = await _buildDotIcon();
    if (mounted) {
      setState(() {
        _customerIcon = customer;
        _providerIcon = provider;
        _dotIcon      = dot;
      });
    }
  }

  /// Draws a filled circle with a short text label — used as a custom map pin.
  static Future<gmaps.BitmapDescriptor> _buildCircleIcon({
    required Color  bg,
    required Color  ring,
    required String label,
    required double size,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas   = Canvas(recorder, Rect.fromLTWH(0, 0, size, size));
    final cx       = size / 2;
    final cy       = size / 2;
    final r        = size / 2 - 6;

    // Drop shadow
    canvas.drawCircle(
      Offset(cx, cy + 3), r,
      Paint()
        ..color      = Colors.black.withValues(alpha: 0.22)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
    );

    // Fill
    canvas.drawCircle(Offset(cx, cy), r, Paint()..color = bg);

    // Ring
    canvas.drawCircle(
      Offset(cx, cy), r,
      Paint()
        ..color       = ring
        ..style       = PaintingStyle.stroke
        ..strokeWidth = 3,
    );

    // Label
    final para = (ui.ParagraphBuilder(
      ui.ParagraphStyle(
        textAlign:   TextAlign.center,
        fontSize:    size * 0.26,
        fontWeight:  FontWeight.bold,
      ),
    )
      ..pushStyle(ui.TextStyle(color: Colors.white))
      ..addText(label))
        .build()
      ..layout(ui.ParagraphConstraints(width: size));

    canvas.drawParagraph(para, Offset(0, cy - para.height / 2));

    final img  = await recorder.endRecording().toImage(size.toInt(), size.toInt());
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    return gmaps.BitmapDescriptor.bytes(data!.buffer.asUint8List());
  }

  static Future<gmaps.BitmapDescriptor> _buildDotIcon() async {
    const sz = 28.0;
    final recorder = ui.PictureRecorder();
    final canvas   = Canvas(recorder, Rect.fromLTWH(0, 0, sz, sz));
    canvas.drawCircle(
      Offset(sz / 2, sz / 2), sz / 2 - 3,
      Paint()..color = AppColors.success,
    );
    canvas.drawCircle(
      Offset(sz / 2, sz / 2), sz / 2 - 3,
      Paint()
        ..color       = Colors.white
        ..style       = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
    final img  = await recorder.endRecording().toImage(sz.toInt(), sz.toInt());
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    return gmaps.BitmapDescriptor.bytes(data!.buffer.asUint8List());
  }

  gmaps.BitmapDescriptor _iconFor(AppMapMarker m) {
    switch (m.markerType) {
      case AppMapMarkerType.customer:
        return _customerIcon ?? gmaps.BitmapDescriptor.defaultMarkerWithHue(gmaps.BitmapDescriptor.hueOrange);
      case AppMapMarkerType.provider:
        return _providerIcon ?? gmaps.BitmapDescriptor.defaultMarkerWithHue(gmaps.BitmapDescriptor.hueAzure);
      case AppMapMarkerType.providerDot:
        return _dotIcon ?? gmaps.BitmapDescriptor.defaultMarkerWithHue(gmaps.BitmapDescriptor.hueGreen);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cfg = widget.cfg;
    return gmaps.GoogleMap(
      initialCameraPosition: gmaps.CameraPosition(
        target: gmaps.LatLng(cfg.lat, cfg.lng),
        zoom:   cfg.zoom,
      ),
      onMapCreated: (ctrl) {
        cfg.onMapCreated?.call(AppMapController._android(ctrl));
      },
      markers: cfg.markers.map((m) => gmaps.Marker(
        markerId: gmaps.MarkerId(m.id),
        position: gmaps.LatLng(m.lat, m.lng),
        icon:     _iconFor(m),
        anchor:   const Offset(0.5, 0.5),
      )).toSet(),
      polylines: cfg.polylines.map((p) => gmaps.Polyline(
        polylineId: gmaps.PolylineId(p.id),
        points:     p.points.map((pt) => gmaps.LatLng(pt[0], pt[1])).toList(),
        color:      AppColors.orange,
        width:      4,
      )).toSet(),
      myLocationEnabled:       true,
      myLocationButtonEnabled: false,
      zoomControlsEnabled:     false,
      mapToolbarEnabled:       false,
      compassEnabled:          false,
    );
  }
}

// ── Web (OpenStreetMap via flutter_map) ───────────────────

class _WebMap extends StatefulWidget {
  final AppMap cfg;
  const _WebMap(this.cfg);
  @override
  State<_WebMap> createState() => _WebMapState();
}

class _WebMapState extends State<_WebMap> {
  late final MapController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = MapController();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.cfg.onMapCreated?.call(AppMapController._web(_ctrl));
    });
  }

  Widget _webMarker(AppMapMarker m) {
    switch (m.markerType) {
      case AppMapMarkerType.customer:
        return _CircleMapPin(bg: AppColors.orange, ring: Colors.white, label: 'You');
      case AppMapMarkerType.provider:
        return _CircleMapPin(bg: AppColors.dark, ring: AppColors.orange, label: 'Pro');
      case AppMapMarkerType.providerDot:
        return Container(
          width: 14, height: 14,
          decoration: BoxDecoration(
            shape:  BoxShape.circle,
            color:  AppColors.success,
            border: Border.all(color: Colors.white, width: 2),
            boxShadow: const [BoxShadow(color: Color(0x44000000), blurRadius: 4)],
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final cfg = widget.cfg;
    return FlutterMap(
      mapController: _ctrl,
      options: MapOptions(
        initialCenter: ll.LatLng(cfg.lat, cfg.lng),
        initialZoom:   cfg.zoom,
      ),
      children: [
        TileLayer(
          urlTemplate:          'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.example.skoropo',
        ),
        if (cfg.polylines.isNotEmpty)
          PolylineLayer(
            polylines: cfg.polylines.map((p) => Polyline(
              points:      p.points.map((pt) => ll.LatLng(pt[0], pt[1])).toList(),
              color:       AppColors.orange,
              strokeWidth: 4,
            )).toList(),
          ),
        if (cfg.markers.isNotEmpty)
          MarkerLayer(
            markers: cfg.markers.map((m) {
              final sz = m.markerType == AppMapMarkerType.providerDot ? 14.0 : 56.0;
              return Marker(
                point:  ll.LatLng(m.lat, m.lng),
                width:  sz,
                height: sz,
                child:  _webMarker(m),
              );
            }).toList(),
          ),
      ],
    );
  }
}

/// A circular marker widget for the web map.
class _CircleMapPin extends StatelessWidget {
  final Color  bg;
  final Color  ring;
  final String label;
  const _CircleMapPin({required this.bg, required this.ring, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        shape:  BoxShape.circle,
        color:  bg,
        border: Border.all(color: ring, width: 2.5),
        boxShadow: const [
          BoxShadow(color: Color(0x33000000), blurRadius: 8, offset: Offset(0, 3)),
        ],
      ),
      alignment: Alignment.center,
      child: Text(
        label,
        style: const TextStyle(
          color:      Colors.white,
          fontSize:   13,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

// ── Controller abstraction ────────────────────────────────

class AppMapController {
  final gmaps.GoogleMapController? _android;
  final MapController?             _web;

  AppMapController._android(this._android) : _web = null;
  AppMapController._web(this._web)         : _android = null;

  void animateTo(double lat, double lng, {double zoom = 15.0}) {
    _android?.animateCamera(
      gmaps.CameraUpdate.newCameraPosition(
        gmaps.CameraPosition(target: gmaps.LatLng(lat, lng), zoom: zoom),
      ),
    );
    _web?.move(ll.LatLng(lat, lng), zoom);
  }

  void animateToBounds(double swLat, double swLng, double neLat, double neLng) {
    _android?.animateCamera(
      gmaps.CameraUpdate.newLatLngBounds(
        gmaps.LatLngBounds(
          southwest: gmaps.LatLng(swLat, swLng),
          northeast: gmaps.LatLng(neLat, neLng),
        ),
        72,
      ),
    );
  }

  void zoomIn() {
    _android?.animateCamera(gmaps.CameraUpdate.zoomIn());
    if (_web != null) _web.move(_web.camera.center, _web.camera.zoom + 1);
  }

  void zoomOut() {
    _android?.animateCamera(gmaps.CameraUpdate.zoomOut());
    if (_web != null) _web.move(_web.camera.center, _web.camera.zoom - 1);
  }

  void dispose() => _android?.dispose();
}

// ── Data classes ──────────────────────────────────────────

class AppMapMarker {
  final String           id;
  final double           lat;
  final double           lng;
  final AppMapMarkerType markerType;

  /// Legacy compat — old callers pass isOrange/isDot; map to markerType.
  const AppMapMarker({
    required this.id,
    required this.lat,
    required this.lng,
    bool isOrange = false,
    bool isDot    = false,
    AppMapMarkerType? type,
  }) : markerType = type ??
           (isDot
               ? AppMapMarkerType.providerDot
               : isOrange
                   ? AppMapMarkerType.customer
                   : AppMapMarkerType.provider);
}

class AppMapPolyline {
  final String             id;
  final List<List<double>> points; // [[lat, lng], ...]
  const AppMapPolyline({required this.id, required this.points});
}
