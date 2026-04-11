import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as gmaps;
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' as ll;
import '../theme/app_colors.dart';

/// A cross-platform map widget.
/// On Android: Google Maps (unchanged behaviour).
/// On Web:     OpenStreetMap via flutter_map.
class AppMap extends StatelessWidget {
  final double         lat;
  final double         lng;
  final double         zoom;
  final List<AppMapMarker>   markers;
  final List<AppMapPolyline> polylines;
  final void Function(AppMapController)? onMapCreated;

  const AppMap({
    super.key,
    required this.lat,
    required this.lng,
    this.zoom = 14.5,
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
        icon: m.isDot
            ? gmaps.BitmapDescriptor.defaultMarkerWithHue(gmaps.BitmapDescriptor.hueGreen)
            : m.isOrange
                ? gmaps.BitmapDescriptor.defaultMarkerWithHue(gmaps.BitmapDescriptor.hueOrange)
                : gmaps.BitmapDescriptor.defaultMarkerWithHue(gmaps.BitmapDescriptor.hueAzure),
        alpha: m.isDot ? 0.75 : 1.0,
      )).toSet(),
      polylines: cfg.polylines.map((p) => gmaps.Polyline(
        polylineId: gmaps.PolylineId(p.id),
        points: p.points.map((pt) => gmaps.LatLng(pt[0], pt[1])).toList(),
        color:  AppColors.orange,
        width:  3,
        patterns: [gmaps.PatternItem.dash(12), gmaps.PatternItem.gap(8)],
      )).toSet(),
      myLocationEnabled:      true,
      myLocationButtonEnabled: false,
      zoomControlsEnabled:    false,
      mapToolbarEnabled:      false,
      compassEnabled:         false,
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
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.example.skoropo',
        ),
        if (cfg.polylines.isNotEmpty)
          PolylineLayer(
            polylines: cfg.polylines.map((p) => Polyline(
              points: p.points.map((pt) => ll.LatLng(pt[0], pt[1])).toList(),
              color:  AppColors.orange,
              strokeWidth: 3,
            )).toList(),
          ),
        if (cfg.markers.isNotEmpty)
          MarkerLayer(
            markers: cfg.markers.map((m) => Marker(
              point:  ll.LatLng(m.lat, m.lng),
              width:  m.isDot ? 16 : 36,
              height: m.isDot ? 16 : 36,
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: m.isDot
                      ? const Color(0xFF4CAF50)
                      : m.isOrange
                          ? AppColors.orange
                          : const Color(0xFF2196F3),
                  boxShadow: const [BoxShadow(color: Color(0x44000000), blurRadius: 4)],
                ),
              ),
            )).toList(),
          ),
      ],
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

  void zoomIn() {
    _android?.animateCamera(gmaps.CameraUpdate.zoomIn());
    if (_web != null) {
      _web.move(_web.camera.center, _web.camera.zoom + 1);
    }
  }

  void zoomOut() {
    _android?.animateCamera(gmaps.CameraUpdate.zoomOut());
    if (_web != null) {
      _web.move(_web.camera.center, _web.camera.zoom - 1);
    }
  }

  void dispose() => _android?.dispose();
}

// ── Data classes ──────────────────────────────────────────
class AppMapMarker {
  final String id;
  final double lat;
  final double lng;
  final bool   isOrange; // true = orange (user), false = blue (assigned provider)
  final bool   isDot;    // true = small green dot (nearby online provider)
  const AppMapMarker({
    required this.id,
    required this.lat,
    required this.lng,
    this.isOrange = false,
    this.isDot    = false,
  });
}

class AppMapPolyline {
  final String         id;
  final List<List<double>> points; // [[lat,lng], [lat,lng]]
  const AppMapPolyline({required this.id, required this.points});
}
