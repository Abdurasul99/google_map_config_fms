import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:http/http.dart' as http;

import '../../constants/constants.dart';
import '../../model/infra_model.dart';
import '../../model/object_model.dart';
import '../../model/vehicle_model.dart';
import '../../viewmodel/controller/infra_controller.dart';
import '../../viewmodel/controller/object_controller.dart';
import '../../viewmodel/controller/user_controller.dart';
import '../../viewmodel/controller/vehicle_controller.dart';

// ---------------------------------------------------------------------------
// Enums
// ---------------------------------------------------------------------------

enum MapEntityType { vehicle, infra }

// ---------------------------------------------------------------------------
// Math helpers
// ---------------------------------------------------------------------------

double degreesToRadians(double degrees) {
  return degrees * pi / 180.0;
}

double radiansToDegrees(double radiansValue) {
  return radiansValue * 180.0 / pi;
}

// ---------------------------------------------------------------------------
// UTM Zone 52N  ←→  WGS-84 conversion
// ---------------------------------------------------------------------------

class Wgs84Coordinate {
  final double latitudeDegrees;
  final double longitudeDegrees;
  const Wgs84Coordinate({
    required this.latitudeDegrees,
    required this.longitudeDegrees,
  });
}

Wgs84Coordinate convertUtmZone52NToWgs84({
  required double eastingMeters,
  required double northingMeters,
}) {
  const double a = 6378137.0;
  const double f = 1.0 / 298.257223563;
  const double k0 = 0.9996;
  const int zone = 52;

  final double e2 = f * (2.0 - f);
  final double ep2 = e2 / (1.0 - e2);
  final double e1 = (1.0 - sqrt(1.0 - e2)) / (1.0 + sqrt(1.0 - e2));

  final double x = eastingMeters - 500000.0;
  final double y = northingMeters;
  final double centralMeridian = (zone - 1) * 6.0 - 180.0 + 3.0;

  final double M = y / k0;
  final double mu = M / (a * (1.0 - e2 / 4.0 - 3.0 * e2 * e2 / 64.0 - 5.0 * e2 * e2 * e2 / 256.0));

  final double phi1 = mu +
      (3.0 * e1 / 2.0 - 27.0 * e1 * e1 * e1 / 32.0) * sin(2.0 * mu) +
      (21.0 * e1 * e1 / 16.0 - 55.0 * e1 * e1 * e1 * e1 / 32.0) * sin(4.0 * mu) +
      (151.0 * e1 * e1 * e1 / 96.0) * sin(6.0 * mu) +
      (1097.0 * e1 * e1 * e1 * e1 / 512.0) * sin(8.0 * mu);

  final double sinP = sin(phi1);
  final double cosP = cos(phi1);
  final double tanP = tan(phi1);
  final double N1 = a / sqrt(1.0 - e2 * sinP * sinP);
  final double T1 = tanP * tanP;
  final double C1 = ep2 * cosP * cosP;
  final double R1 = a * (1.0 - e2) / pow(1.0 - e2 * sinP * sinP, 1.5);
  final double D = x / (N1 * k0);

  final double lat = phi1 -
      (N1 * tanP / R1) *
          (D * D / 2.0 -
              (5.0 + 3.0 * T1 + 10.0 * C1 - 4.0 * C1 * C1 - 9.0 * ep2) * D * D * D * D / 24.0 +
              (61.0 + 90.0 * T1 + 298.0 * C1 + 45.0 * T1 * T1 - 252.0 * ep2 - 3.0 * C1 * C1) *
                  D *
                  D *
                  D *
                  D *
                  D *
                  D /
                  720.0);

  final double lon = degreesToRadians(centralMeridian) +
      (D -
              (1.0 + 2.0 * T1 + C1) * D * D * D / 6.0 +
              (5.0 - 2.0 * C1 + 28.0 * T1 - 3.0 * C1 * C1 + 8.0 * ep2 + 24.0 * T1 * T1) * D * D * D * D * D / 120.0) /
          cosP;

  return Wgs84Coordinate(
    latitudeDegrees: radiansToDegrees(lat),
    longitudeDegrees: radiansToDegrees(lon),
  );
}

// ---------------------------------------------------------------------------
// Heading / coordinate helpers
// ---------------------------------------------------------------------------

double normalizeHeading(double h) {
  double n = h % 360.0;
  if (n < 0.0) n += 360.0;
  return n;
}

bool isValidUtmCoordinate(double e, double n) {
  return e >= 100000 && e <= 900000 && n >= 0 && n <= 10000000;
}

bool isValidLatLng(double lat, double lon) {
  return lat >= -90.0 && lat <= 90.0 && lon >= -180.0 && lon <= 180.0;
}

double haversineMeters(LatLng a, LatLng b) {
  const double R = 6371000.0;
  final double dLat = degreesToRadians(b.latitude - a.latitude);
  final double dLon = degreesToRadians(b.longitude - a.longitude);
  final double h = sin(dLat / 2) * sin(dLat / 2) +
      cos(degreesToRadians(a.latitude)) * cos(degreesToRadians(b.latitude)) * sin(dLon / 2) * sin(dLon / 2);
  return R * 2.0 * atan2(sqrt(h), sqrt(1.0 - h));
}

double shortestAngleDelta(double from, double to) {
  double d = normalizeHeading(to) - normalizeHeading(from);
  if (d > 180.0) d -= 360.0;
  if (d < -180.0) d += 360.0;
  return d;
}

LatLng lerpLatLng(LatLng a, LatLng b, double t) {
  final double ct = t.clamp(0.0, 1.0);
  return LatLng(
    a.latitude + (b.latitude - a.latitude) * ct,
    a.longitude + (b.longitude - a.longitude) * ct,
  );
}

double bearingBetween(LatLng from, LatLng to) {
  final double lat1 = degreesToRadians(from.latitude);
  final double lat2 = degreesToRadians(to.latitude);
  final double dLon = degreesToRadians(to.longitude - from.longitude);
  final double y = sin(dLon) * cos(lat2);
  final double x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon);
  return normalizeHeading(radiansToDegrees(atan2(y, x)));
}

// ---------------------------------------------------------------------------
// API helpers
// ---------------------------------------------------------------------------

/// Returns auth headers with x-access-token from UserController.
/// All backend routes use verifyToken middleware, so we MUST include the token.
Map<String, String> _getAuthHeaders() {
  final Map<String, String> headers = <String, String>{
    'Content-Type': 'application/json; charset=utf-8',
  };

  try {
    final String accessToken = Get.find<UserController>().accessToken ?? '';
    if (accessToken.isNotEmpty) {
      headers['x-access-token'] = accessToken;
    }
  } catch (_) {
    // UserController not registered yet
  }

  return headers;
}

/// Builds a URI for the API server.
/// Handles both "host:port" format and full "http://host:port" format.
Uri buildApiUri(String path, [Map<String, String>? queryParams]) {
  String server = kApiServer;
  if (server.startsWith('http://') || server.startsWith('https://')) {
    final Uri parsed = Uri.parse(server);
    final String base = parsed.path.endsWith('/') ? parsed.path.substring(0, parsed.path.length - 1) : parsed.path;
    return parsed.replace(path: '$base$path', queryParameters: queryParams);
  }
  if (kIsWeb && Uri.base.scheme == 'https') {
    return Uri.https(server, path, queryParams);
  }
  return Uri.http(server, path, queryParams);
}

// ---------------------------------------------------------------------------
// Station / waypoint definitions
// ---------------------------------------------------------------------------

class KiapiWaypointData {
  final double lat;
  final double lon;
  final String name;
  final String shortLabel;
  const KiapiWaypointData({
    required this.lat,
    required this.lon,
    required this.name,
    required this.shortLabel,
  });
}

const List<KiapiWaypointData> kiapiRoadWaypoints = <KiapiWaypointData>[
  KiapiWaypointData(lat: 35.8714, lon: 128.5960, name: 'Station 0 - Daegu Station', shortLabel: 'S0'),
  KiapiWaypointData(lat: 35.8683, lon: 128.6057, name: 'Station 1 - Dongdaegu', shortLabel: 'S1'),
  KiapiWaypointData(lat: 35.8537, lon: 128.6286, name: 'Station 2 - Suseong', shortLabel: 'S2'),
  KiapiWaypointData(lat: 35.8620, lon: 128.6150, name: 'Station 3 - Beomeo', shortLabel: 'S3'),
  KiapiWaypointData(lat: 35.8750, lon: 128.6100, name: 'Station 4 - Chilseong', shortLabel: 'S4'),
];

const double kiapiCenterLat = 35.8714;
const double kiapiCenterLon = 128.5960;
const double kiapiInfraLat = 35.8714;
const double kiapiInfraLon = 128.5960;

// ---------------------------------------------------------------------------
// Vehicle tracking data (per vehicle)
// ---------------------------------------------------------------------------

class VehicleTrackingData {
  LatLng? targetPosition;
  LatLng? displayPosition;
  double targetHeading;
  double displayHeading;
  bool hasReceivedFirstPosition;
  VehicleInfo? vehicleInfo;
  List<DetectedObject> objects;
  int lastUpdateMs;

  VehicleTrackingData()
      : targetPosition = null,
        displayPosition = null,
        targetHeading = 0.0,
        displayHeading = 0.0,
        hasReceivedFirstPosition = false,
        vehicleInfo = null,
        objects = <DetectedObject>[],
        lastUpdateMs = 0;
}

// ---------------------------------------------------------------------------
// Object-type visual helpers
// ---------------------------------------------------------------------------

Color getObjectTypeColor(int t) {
  switch (t) {
    case 1:
      return const Color(0xFF1976D2);
    case 2:
      return const Color(0xFFE65100);
    case 3:
      return const Color(0xFF2E7D32);
    case 4:
      return const Color(0xFFF9A825);
    case 5:
      return const Color(0xFFC62828);
    default:
      return const Color(0xFF757575);
  }
}

String getObjectTypeName(int t) {
  switch (t) {
    case 1:
      return 'Car';
    case 2:
      return 'Truck';
    case 3:
      return 'Bus';
    case 4:
      return 'Pedestrian';
    case 5:
      return 'Motorcycle';
    default:
      return 'Unknown';
  }
}

String getObjectTypeNameKorean(int t) {
  switch (t) {
    case 1:
      return '\uC2B9\uC6A9\uCC28';
    case 2:
      return '\uD2B8\uB7ED';
    case 3:
      return '\uBC84\uC2A4';
    case 4:
      return '\uBCF4\uD589\uC790';
    case 5:
      return '\uC774\uB968\uCC28';
    default:
      return '\uBBF8\uD655\uC778';
  }
}

String getObjectTypeEmoji(int t) {
  switch (t) {
    case 1:
      return '\u{1F697}';
    case 2:
      return '\u{1F69A}';
    case 3:
      return '\u{1F68C}';
    case 4:
      return '\u{1F6B6}';
    case 5:
      return '\u{1F3CD}';
    default:
      return '\u2753';
  }
}

double getObjectTypeHue(int t) {
  switch (t) {
    case 1:
      return BitmapDescriptor.hueAzure;
    case 2:
      return BitmapDescriptor.hueOrange;
    case 3:
      return BitmapDescriptor.hueGreen;
    case 4:
      return BitmapDescriptor.hueYellow;
    case 5:
      return BitmapDescriptor.hueRed;
    default:
      return BitmapDescriptor.hueRose;
  }
}

// ---------------------------------------------------------------------------
// Main widget
// ---------------------------------------------------------------------------

class InfraVehicleMapPanel extends StatefulWidget {
  const InfraVehicleMapPanel({super.key});

  @override
  State<InfraVehicleMapPanel> createState() => _InfraVehicleMapPanelState();
}

class _InfraVehicleMapPanelState extends State<InfraVehicleMapPanel> {
  // ── Camera ──────────────────────────────────────────────────────────────
  static const CameraPosition _initialCamera = CameraPosition(target: LatLng(kiapiCenterLat, kiapiCenterLon), zoom: 14);

  GoogleMapController? _mapController;

  // ── Controllers ─────────────────────────────────────────────────────────
  late final VehicleController _vehicleCtrl;
  late final InfraController _infraCtrl;
  late final ObjectController _objectCtrl;

  // ── Lifecycle flags ─────────────────────────────────────────────────────
  bool _disposed = false;
  bool _realtimeEnabled = true;

  // ── Entity selection ────────────────────────────────────────────────────
  MapEntityType _entityType = MapEntityType.vehicle;
  int? _selectedVehicleId;
  int? _selectedInfraId;
  int _selectedStationIdx = 0;
  bool _showWaypoints = true;

  // ── Vehicle tracking ────────────────────────────────────────────────────
  Map<int, VehicleTrackingData> _tracked = <int, VehicleTrackingData>{};

  // ── Infra tracking ──────────────────────────────────────────────────────
  InfraInfo? _infraInfo;
  List<DetectedObject> _infraObjects = <DetectedObject>[];

  // ── Map objects ─────────────────────────────────────────────────────────
  Set<Marker> _markers = <Marker>{};
  Set<Polyline> _polylines = <Polyline>{};

  // ── Custom marker icons ─────────────────────────────────────────────────
  BitmapDescriptor? _vehicleIcon;
  BitmapDescriptor? _vehicleSelectedIcon;
  BitmapDescriptor? _infraIcon;
  List<BitmapDescriptor> _stationIcons = <BitmapDescriptor>[];
  List<BitmapDescriptor> _stationLabelIcons = <BitmapDescriptor>[];
  Map<int, BitmapDescriptor> _objectIcons = <int, BitmapDescriptor>{};

  // ── Database polling ────────────────────────────────────────────────────
  Timer? _dbPollTimer;
  static const int _dbPollIntervalMs = 2000;

  // ── Smooth interpolation ────────────────────────────────────────────────
  Timer? _interpTimer;
  static const int _interpIntervalMs = 33;
  static const double _posLerpFactor = 0.18;
  static const double _headLerpFactor = 0.15;
  static const double _convergenceThreshold = 0.0000005;
  static const double _convergenceHeadingDeg = 0.5;
  static const double _teleportDistM = 500.0;

  // ── Marker rebuild throttle ─────────────────────────────────────────────
  int _lastMarkerRebuildMs = 0;
  static const int _markerRebuildThrottleMs = 60;
  int _markerSeq = 0;
  bool _initialMarkersBuilt = false;

  // ── Camera follow ───────────────────────────────────────────────────────
  bool _cameraFollows = true;
  int _lastCameraMoveMs = 0;
  static const int _cameraCooldownMs = 3000;

  // ── Route polyline (optional) ───────────────────────────────────────────
  List<LatLng> _routePoints = <LatLng>[];
  bool _routeLoaded = false;
  Map<String, List<LatLng>> _routeCache = <String, List<LatLng>>{};

  // =========================================================================
  // Lifecycle
  // =========================================================================

  @override
  void initState() {
    super.initState();
    _vehicleCtrl = Get.isRegistered<VehicleController>() ? Get.find<VehicleController>() : Get.put(VehicleController());
    _infraCtrl = Get.isRegistered<InfraController>() ? Get.find<InfraController>() : Get.put(InfraController());
    _objectCtrl = Get.isRegistered<ObjectController>() ? Get.find<ObjectController>() : Get.put(ObjectController());

    _startInterpolationTimer();
    _initAsync();
  }

  @override
  void dispose() {
    _disposed = true;
    _dbPollTimer?.cancel();
    _interpTimer?.cancel();
    _mapController?.dispose();
    super.dispose();
  }

  // =========================================================================
  // Async initialisation
  // =========================================================================

  Future<void> _initAsync() async {
    await _createCustomMarkers();
    if (_disposed) return;

    await _initData();
    if (_disposed) return;

    _startDbPolling();
    _forceRebuildMarkers();
  }

  Future<void> _initData() async {
    if (!_vehicleCtrl.hasToken) {
      await _waitForToken();
    }
    if (_disposed) return;
    await _vehicleCtrl.reqLoadVehicles();
    if (_disposed) return;

    if (_vehicleCtrl.vehicles.isNotEmpty) {
      final int? firstId = _vehicleCtrl.vehicles.first.vehicleId;
      if (firstId != null) _selectedVehicleId = firstId;
    }
    _selectedInfraId = 0;

    await _pollStatusData();

    if (!_disposed && mounted) setState(() {});
  }

  Future<void> _waitForToken() async {
    for (int i = 0; i < 300; i++) {
      if (_disposed) return;
      if (_vehicleCtrl.hasToken) return;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  // =========================================================================
  // DATABASE POLLING (replaces MQTT)
  // =========================================================================

  void _startDbPolling() {
    _dbPollTimer?.cancel();
    _dbPollTimer = Timer.periodic(
      const Duration(milliseconds: _dbPollIntervalMs),
      (_) => _pollStatusData(),
    );
  }

  Future<void> _pollStatusData() async {
    if (_disposed || !mounted || !_realtimeEnabled) return;

    if (_entityType == MapEntityType.vehicle) {
      await _fetchVehicleStatusFromDb();
    } else {
      await _fetchInfraStatusFromDb();
    }
  }

  // =========================================================================
  // BUG FIX: Vehicle status fetching
  //
  // OLD (BROKEN — caused 404):
  //   final response = await http.get(
  //     Uri.http(kApiServer, '/api/vehicle-status/latest'),
  //   );
  //
  // Problems:
  //   1. Used GET — backend only accepts POST (see vehicle.js routes)
  //   2. Wrong path: /api/vehicle-status/latest doesn't exist
  //      Correct path: /api/vehicle/status
  //   3. No auth header — backend requires verifyToken (x-access-token)
  //   4. No JSON body — backend expects { limit, offset } in POST body
  //
  // NEW (FIXED):
  //   Uses POST /api/vehicle/status with:
  //   - x-access-token header from UserController
  //   - JSON body with limit/offset
  //   - Correct response parsing: { code, message, body: { items, totalCount } }
  // =========================================================================

  Future<void> _fetchVehicleStatusFromDb() async {
    try {
      final Uri uri = buildApiUri('/api/vehicle/status');

      // FIX: Use POST with auth headers and JSON body (not GET)
      final http.Response resp = await http
          .post(
            uri,
            headers: _getAuthHeaders(),
            body: jsonEncode(<String, dynamic>{
              'limit': 1000,
              'offset': 0,
            }),
          )
          .timeout(const Duration(seconds: 5));

      if (resp.statusCode != 200) {
        if (kDebugMode) debugPrint('[POLL] Vehicle status HTTP ${resp.statusCode}');
        return;
      }

      final dynamic decoded = jsonDecode(resp.body);

      // Backend response format: { code: "0000", message: "success", body: { items: [...], totalCount: N } }
      List<dynamic> vehicleList = <dynamic>[];

      if (decoded is Map<String, dynamic>) {
        final dynamic body = decoded['body'];
        if (body is Map<String, dynamic>) {
          // body: { items: [...], totalCount: N }
          final dynamic items = body['items'];
          if (items is List) {
            vehicleList = items;
          }
        } else if (body is List) {
          vehicleList = body;
        } else if (decoded.containsKey('data') && decoded['data'] is List) {
          vehicleList = decoded['data'] as List;
        }
      } else if (decoded is List) {
        vehicleList = decoded;
      }

      final int nowMs = DateTime.now().millisecondsSinceEpoch;

      for (final dynamic item in vehicleList) {
        if (item is! Map<String, dynamic>) continue;
        final Map<String, dynamic> v = item;

        final int vehicleId = _parseInt(v['vehicle_id']) ?? _parseInt(v['vehicleId']) ?? 0;
        if (vehicleId <= 0) continue;

        // Backend aliases: pos_x_m, pos_y_m (from SQL SELECT ... AS pos_x_m)
        final double rawX = _parseDouble(v['pos_x_m']) ??
            _parseDouble(v['position_x']) ??
            _parseDouble(v['positionX']) ??
            0.0;
        final double rawY = _parseDouble(v['pos_y_m']) ??
            _parseDouble(v['position_y']) ??
            _parseDouble(v['positionY']) ??
            0.0;

        final LatLng vehicleLatLng = _convertRawToLatLng(rawX, rawY);
        if (!isValidLatLng(vehicleLatLng.latitude, vehicleLatLng.longitude)) continue;

        // Backend aliases: heading_deg
        final double heading = normalizeHeading(
            _parseDouble(v['heading_deg']) ??
            _parseDouble(v['orientation_heading']) ??
            _parseDouble(v['orientationHeading']) ??
            0.0);

        // Backend aliases: kph, mps
        final double kph = _parseDouble(v['kph']) ??
            _parseDouble(v['velocity_kph']) ??
            _parseDouble(v['velocityKph']) ??
            0.0;
        final double mps = _parseDouble(v['mps']) ??
            _parseDouble(v['velocity_mps']) ??
            _parseDouble(v['velocityMps']) ??
            kph / 3.6;

        final int navsat = _parseInt(v['navsat']) ?? 4;
        final int tsMs = _parseInt(v['time_stamp_ms']) ??
            _parseInt(v['timeStampMs']) ??
            _parseInt(v['time_stamp']) ??
            nowMs;
        final double posZ = _parseDouble(v['pos_z_m']) ??
            _parseDouble(v['position_z']) ??
            _parseDouble(v['positionZ']) ??
            0.0;

        final List<DetectedObject> objects = _parseObjectsFromJson(v['objects']);

        final VehicleInfo vInfo = VehicleInfo(
          id: _parseInt(v['id']) ?? 0,
          vehicleId: vehicleId,
          timeStampMs: tsMs,
          navsat: navsat,
          velocityKph: kph,
          velocityMps: mps,
          positionX: vehicleLatLng.latitude,
          positionY: vehicleLatLng.longitude,
          positionZ: posZ,
          orientationHeading: heading,
          numberOfObjects: objects.length,
        );

        VehicleTrackingData tracking = _tracked[vehicleId] ?? VehicleTrackingData();
        tracking.vehicleInfo = vInfo;
        tracking.objects = objects;

        if (!tracking.hasReceivedFirstPosition) {
          tracking.targetPosition = vehicleLatLng;
          tracking.displayPosition = vehicleLatLng;
          tracking.targetHeading = heading;
          tracking.displayHeading = heading;
          tracking.hasReceivedFirstPosition = true;
          tracking.lastUpdateMs = nowMs;
        } else {
          final double dist = haversineMeters(
            tracking.targetPosition ?? vehicleLatLng,
            vehicleLatLng,
          );
          if (dist >= 0.5) {
            tracking.targetPosition = vehicleLatLng;
            tracking.lastUpdateMs = nowMs;
          }
          final double hDelta = shortestAngleDelta(tracking.targetHeading, heading).abs();
          if (hDelta >= 0.5) {
            tracking.targetHeading = heading;
          }
        }

        _tracked[vehicleId] = tracking;

        if (_selectedVehicleId == null) {
          _selectedVehicleId = vehicleId;
        }
      }

      // Camera follow selected vehicle
      if (_selectedVehicleId != null && _tracked.containsKey(_selectedVehicleId)) {
        final VehicleTrackingData t = _tracked[_selectedVehicleId!]!;
        final LatLng? pos = t.displayPosition ?? t.targetPosition;
        if (pos != null && _cameraFollows) {
          final int now = DateTime.now().millisecondsSinceEpoch;
          if (now - _lastCameraMoveMs >= _cameraCooldownMs) {
            _lastCameraMoveMs = now;
            _moveCameraTo(pos);
          }
        }
      }

      _rebuildMarkersThrottled();
    } catch (e) {
      if (kDebugMode) debugPrint('[POLL] Vehicle status error: $e');
    }
  }

  // =========================================================================
  // BUG FIX: Infra status fetching
  //
  // Same fix pattern: use POST with auth headers to /api/infra/status
  // Backend route: router.post('/status', verifyToken, infraControllers.status)
  // =========================================================================

  Future<void> _fetchInfraStatusFromDb() async {
    try {
      final Uri uri = buildApiUri('/api/infra/status');

      // FIX: Use POST with auth headers (not GET)
      final http.Response resp = await http
          .post(
            uri,
            headers: _getAuthHeaders(),
            body: jsonEncode(<String, dynamic>{
              'limit': 1000,
              'offset': 0,
            }),
          )
          .timeout(const Duration(seconds: 5));

      if (resp.statusCode != 200) {
        if (kDebugMode) debugPrint('[POLL] Infra status HTTP ${resp.statusCode}');
        return;
      }

      final dynamic decoded = jsonDecode(resp.body);

      // Backend response: { code, message, body: { items: [...], totalCount } }
      List<dynamic> infraList = <dynamic>[];

      if (decoded is Map<String, dynamic>) {
        final dynamic body = decoded['body'];
        if (body is Map<String, dynamic>) {
          final dynamic items = body['items'];
          if (items is List) {
            infraList = items;
          }
        } else if (body is List) {
          infraList = body;
        } else if (decoded.containsKey('data') && decoded['data'] is List) {
          infraList = decoded['data'] as List;
        }
      } else if (decoded is List) {
        infraList = decoded;
      }

      for (final dynamic item in infraList) {
        if (item is! Map<String, dynamic>) continue;
        final Map<String, dynamic> inf = item;

        final int infraId = _parseInt(inf['infra_id']) ?? _parseInt(inf['infraId']) ?? 0;
        final int tsMs = _parseInt(inf['time_stamp_ms']) ?? _parseInt(inf['timeStampMs']) ?? 0;
        final List<DetectedObject> objects = _parseObjectsFromJson(inf['objects']);

        _infraInfo = InfraInfo(
          id: _parseInt(inf['id']) ?? 0,
          infraId: infraId,
          timeStampMs: tsMs,
          numberOfObjects: _parseInt(inf['number_of_objects']) ?? objects.length,
        );
        _infraObjects = objects;
      }

      _buildInfraMarkers();
    } catch (e) {
      if (kDebugMode) debugPrint('[POLL] Infra status error: $e');
    }
  }

  // =========================================================================
  // JSON parse helpers
  // =========================================================================

  int? _parseInt(dynamic v) {
    if (v == null) return null;
    if (v is int) return v;
    if (v is double) return v.toInt();
    return int.tryParse(v.toString());
  }

  double? _parseDouble(dynamic v) {
    if (v == null) return null;
    if (v is double) return v;
    if (v is int) return v.toDouble();
    return double.tryParse(v.toString());
  }

  LatLng _convertRawToLatLng(double rawX, double rawY) {
    if (rawX > 1000 && rawY > 1000) {
      if (isValidUtmCoordinate(rawX, rawY)) {
        final Wgs84Coordinate wgs = convertUtmZone52NToWgs84(eastingMeters: rawX, northingMeters: rawY);
        return LatLng(wgs.latitudeDegrees, wgs.longitudeDegrees);
      }
    }
    return LatLng(rawX, rawY);
  }

  List<DetectedObject> _parseObjectsFromJson(dynamic objList) {
    final List<DetectedObject> result = <DetectedObject>[];
    if (objList is! List) return result;

    for (int i = 0; i < objList.length; i++) {
      final dynamic o = objList[i];
      if (o is! Map<String, dynamic>) continue;

      final double rawX = _parseDouble(o['position_x']) ?? _parseDouble(o['positionX']) ?? 0.0;
      final double rawY = _parseDouble(o['position_y']) ?? _parseDouble(o['positionY']) ?? 0.0;
      final LatLng objLatLng = _convertRawToLatLng(rawX, rawY);
      if (!isValidLatLng(objLatLng.latitude, objLatLng.longitude)) continue;

      result.add(DetectedObject(
        detectedObjectId: i,
        objectId: _parseInt(o['object_id']) ?? _parseInt(o['objectId']) ?? i,
        age: _parseInt(o['age']) ?? 0,
        score: _parseDouble(o['score']) ?? 0.0,
        objectType: _parseInt(o['object_type']) ?? _parseInt(o['objectType']) ?? 0,
        width: _parseDouble(o['width']) ?? 0.0,
        depth: _parseDouble(o['depth']) ?? 0.0,
        height: _parseDouble(o['height']) ?? 0.0,
        positionX: objLatLng.latitude,
        positionY: objLatLng.longitude,
        positionZ: _parseDouble(o['position_z']) ?? _parseDouble(o['positionZ']) ?? 0.0,
        orientationHeading: _parseDouble(o['orientation_heading']) ?? _parseDouble(o['orientationHeading']) ?? 0.0,
      ));
    }
    return result;
  }

  // =========================================================================
  // Smooth interpolation timer (~30 fps)
  // =========================================================================

  void _startInterpolationTimer() {
    _interpTimer?.cancel();
    _interpTimer = Timer.periodic(
      const Duration(milliseconds: _interpIntervalMs),
      (_) => _interpolateStep(),
    );
  }

  void _interpolateStep() {
    if (_disposed || !mounted || !_realtimeEnabled) return;
    if (_entityType != MapEntityType.vehicle) return;
    if (_tracked.isEmpty) return;

    bool anyChanged = false;

    for (final VehicleTrackingData tracking in _tracked.values) {
      if (tracking.targetPosition == null || tracking.displayPosition == null) {
        continue;
      }

      final LatLng target = tracking.targetPosition!;
      final LatLng current = tracking.displayPosition!;

      final double latDiff = (target.latitude - current.latitude).abs();
      final double lonDiff = (target.longitude - current.longitude).abs();
      final double headDelta = shortestAngleDelta(tracking.displayHeading, tracking.targetHeading);

      final bool posConverged = latDiff < _convergenceThreshold && lonDiff < _convergenceThreshold;
      final bool headConverged = headDelta.abs() < _convergenceHeadingDeg;

      if (posConverged && headConverged) continue;

      final double dist = haversineMeters(current, target);

      if (dist > _teleportDistM) {
        tracking.displayPosition = target;
        tracking.displayHeading = tracking.targetHeading;
        anyChanged = true;
        continue;
      }

      if (dist < 0.5) {
        if (!posConverged) {
          tracking.displayPosition = target;
          anyChanged = true;
        }
        if (!headConverged) {
          tracking.displayHeading = tracking.targetHeading;
          anyChanged = true;
        }
        continue;
      }

      final double factor = dist > 100.0
          ? 0.12
          : dist > 30.0
              ? 0.16
              : _posLerpFactor;

      final double newLat = current.latitude + (target.latitude - current.latitude) * factor;
      final double newLon = current.longitude + (target.longitude - current.longitude) * factor;
      tracking.displayPosition = LatLng(newLat, newLon);
      anyChanged = true;

      if (!headConverged) {
        if (headDelta.abs() < 2.0) {
          tracking.displayHeading = tracking.targetHeading;
        } else {
          tracking.displayHeading = normalizeHeading(tracking.displayHeading + headDelta * _headLerpFactor);
        }
      }
    }

    if (anyChanged) {
      _rebuildMarkersThrottled();
    }
  }

  // =========================================================================
  // Marker rebuilding
  // =========================================================================

  void _forceRebuildMarkers() {
    _lastMarkerRebuildMs = 0;
    _initialMarkersBuilt = false;
    _rebuildMarkersThrottled();
  }

  void _rebuildMarkersThrottled() {
    if (_disposed || !mounted) return;
    if (_entityType != MapEntityType.vehicle) return;

    final int now = DateTime.now().millisecondsSinceEpoch;
    if (_initialMarkersBuilt && now - _lastMarkerRebuildMs < _markerRebuildThrottleMs) {
      return;
    }
    _lastMarkerRebuildMs = now;

    final Set<Marker> newMarkers = <Marker>{};

    final BitmapDescriptor normalIcon = _vehicleIcon ?? BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueBlue);
    final BitmapDescriptor selIcon =
        _vehicleSelectedIcon ?? BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure);

    for (final MapEntry<int, VehicleTrackingData> entry in _tracked.entries) {
      final int vid = entry.key;
      final VehicleTrackingData t = entry.value;
      final LatLng? pos = t.displayPosition ?? t.targetPosition;
      if (pos == null) continue;
      if (!isValidLatLng(pos.latitude, pos.longitude)) continue;

      final bool isSel = vid == _selectedVehicleId;
      _markerSeq++;

      final String speedTxt = t.vehicleInfo?.velocityKph?.toStringAsFixed(1) ?? '-';
      final String headTxt = normalizeHeading(t.displayHeading).toStringAsFixed(0);
      final int objCount = t.objects.length;

      newMarkers.add(Marker(
        markerId: MarkerId('vehicle_$vid'),
        position: pos,
        icon: isSel ? selIcon : normalIcon,
        anchor: const Offset(0.5, 0.5),
        rotation: normalizeHeading(t.displayHeading),
        flat: true,
        zIndex: isSel ? 1000.0 : 800.0,
        infoWindow: InfoWindow(
          title: 'Vehicle $vid',
          snippet: '$speedTxt kph | $headTxt\u00B0 | $objCount obj',
        ),
        onTap: () {
          if (_disposed || !mounted) return;
          setState(() {
            _selectedVehicleId = vid;
          });
          _moveCameraTo(pos);
        },
      ));

      for (int oi = 0; oi < t.objects.length; oi++) {
        final DetectedObject obj = t.objects[oi];
        final double? oLat = obj.positionX;
        final double? oLon = obj.positionY;
        if (oLat == null || oLon == null) continue;
        if (!isValidLatLng(oLat, oLon)) continue;

        final int oType = obj.objectType ?? 0;

        newMarkers.add(Marker(
          markerId: MarkerId('obj_v${vid}_$oi'),
          position: LatLng(oLat, oLon),
          icon: _objectIconFor(oType),
          anchor: const Offset(0.5, 0.5),
          zIndex: 600.0,
          infoWindow: InfoWindow(
            title: '${getObjectTypeEmoji(oType)} ${getObjectTypeName(oType)} (${getObjectTypeNameKorean(oType)})',
            snippet: 'ID: ${obj.objectId ?? oi} | Score: ${((obj.score ?? 0.0) * 100).toStringAsFixed(0)}%',
          ),
        ));
      }
    }

    if (_showWaypoints) {
      for (int i = 0; i < kiapiRoadWaypoints.length; i++) {
        final KiapiWaypointData wp = kiapiRoadWaypoints[i];
        final bool isSel = i == _selectedStationIdx;

        newMarkers.add(Marker(
          markerId: MarkerId('station_$i'),
          position: LatLng(wp.lat, wp.lon),
          icon: _stationIconFor(i),
          anchor: const Offset(0.5, 1.0),
          zIndex: isSel ? 900.0 : 500.0,
          infoWindow: InfoWindow(
            title: wp.name,
            snippet: isSel ? 'DESTINATION' : 'Tap to set destination',
          ),
          onTap: () {
            if (_disposed || !mounted) return;
            setState(() {
              _selectedStationIdx = i;
            });
            _forceRebuildMarkers();
          },
        ));

        newMarkers.add(Marker(
          markerId: MarkerId('station_label_$i'),
          position: LatLng(wp.lat + 0.0006, wp.lon),
          icon: _stationLabelIconFor(i),
          anchor: const Offset(0.5, 1.0),
          zIndex: isSel ? 901.0 : 501.0,
          flat: false,
        ));
      }
    }

    if (kDebugMode) {
      debugPrint('[MAP] Markers rebuilt: vehicles=${_tracked.length}, total=${newMarkers.length}');
    }

    setState(() {
      _markers = newMarkers;
      _initialMarkersBuilt = true;
    });
  }

  void _buildInfraMarkers() {
    if (_disposed || !mounted) return;

    final Set<Marker> newMarkers = <Marker>{};

    final BitmapDescriptor iIcon = _infraIcon ?? BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen);

    newMarkers.add(Marker(
      markerId: const MarkerId('infra_fixed'),
      position: const LatLng(kiapiInfraLat, kiapiInfraLon),
      icon: iIcon,
      anchor: const Offset(0.5, 0.5),
      infoWindow: InfoWindow(
        title: 'KIAPI Infrastructure Sensor',
        snippet: 'Fixed (${kiapiInfraLat.toStringAsFixed(5)}, ${kiapiInfraLon.toStringAsFixed(5)})',
      ),
    ));

    for (int i = 0; i < _infraObjects.length; i++) {
      final DetectedObject obj = _infraObjects[i];
      final double? oLat = obj.positionX;
      final double? oLon = obj.positionY;
      if (oLat == null || oLon == null) continue;
      if (!isValidLatLng(oLat, oLon)) continue;

      final int oType = obj.objectType ?? 0;
      newMarkers.add(Marker(
        markerId: MarkerId('infra_obj_$i'),
        position: LatLng(oLat, oLon),
        icon: _objectIconFor(oType),
        anchor: const Offset(0.5, 0.5),
        infoWindow: InfoWindow(
          title: '${getObjectTypeEmoji(oType)} ${getObjectTypeName(oType)} (${getObjectTypeNameKorean(oType)})',
          snippet: 'ID: ${obj.objectId ?? i} | Score: ${((obj.score ?? 0.0) * 100).toStringAsFixed(0)}%',
        ),
      ));
    }

    if (_showWaypoints) {
      for (int i = 0; i < kiapiRoadWaypoints.length; i++) {
        final KiapiWaypointData wp = kiapiRoadWaypoints[i];
        newMarkers.add(Marker(
          markerId: MarkerId('station_$i'),
          position: LatLng(wp.lat, wp.lon),
          icon: _stationIconFor(i),
          anchor: const Offset(0.5, 1.0),
          zIndex: 500.0,
          infoWindow: InfoWindow(title: wp.name, snippet: 'Station'),
        ));
        newMarkers.add(Marker(
          markerId: MarkerId('station_label_$i'),
          position: LatLng(wp.lat + 0.0006, wp.lon),
          icon: _stationLabelIconFor(i),
          anchor: const Offset(0.5, 1.0),
          zIndex: 501.0,
          flat: false,
        ));
      }
    }

    setState(() {
      _markers = newMarkers;
    });
  }

  // =========================================================================
  // Icon helpers
  // =========================================================================

  BitmapDescriptor _stationIconFor(int idx) {
    if (_stationIcons.isNotEmpty && idx < _stationIcons.length) {
      return _stationIcons[idx];
    }
    return BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueViolet);
  }

  BitmapDescriptor _stationLabelIconFor(int idx) {
    if (_stationLabelIcons.isNotEmpty && idx < _stationLabelIcons.length) {
      return _stationLabelIcons[idx];
    }
    return BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueViolet);
  }

  BitmapDescriptor _objectIconFor(int objectType) {
    return _objectIcons[objectType] ?? BitmapDescriptor.defaultMarkerWithHue(getObjectTypeHue(objectType));
  }

  int _totalObjectCount() {
    int total = 0;
    for (final VehicleTrackingData t in _tracked.values) {
      total += t.objects.length;
    }
    return total;
  }

  void _moveCameraTo(LatLng pos) {
    if (_mapController != null && isValidLatLng(pos.latitude, pos.longitude)) {
      _mapController!.animateCamera(CameraUpdate.newLatLng(pos));
    }
  }

  // =========================================================================
  // Custom marker creation (canvas-based)
  // =========================================================================

  Future<BitmapDescriptor> _canvasMarker({
    required int sizePx,
    required void Function(Canvas c, double s) painter,
  }) async {
    final ui.PictureRecorder rec = ui.PictureRecorder();
    final Canvas canvas = Canvas(rec);
    painter(canvas, sizePx.toDouble());
    final ui.Image img = await rec.endRecording().toImage(sizePx, sizePx);
    final ByteData? bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null) throw Exception('marker image bytes null');
    return BitmapDescriptor.bytes(bytes.buffer.asUint8List());
  }

  Future<BitmapDescriptor> _textLabelMarker({
    required String text,
    required Color bgColor,
    required Color textColor,
    double fontSize = 13.0,
    double paddingH = 10.0,
    double paddingV = 6.0,
    double borderRadius = 8.0,
  }) async {
    final TextPainter tp = TextPainter(
      textDirection: TextDirection.ltr,
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: textColor,
          fontSize: fontSize,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
    tp.layout();

    final int w = (tp.width + paddingH * 2).ceil();
    final int h = (tp.height + paddingV * 2 + 8).ceil();

    final ui.PictureRecorder rec = ui.PictureRecorder();
    final Canvas canvas = Canvas(rec);

    final RRect rr = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble() - 8),
      Radius.circular(borderRadius),
    );
    final Paint bgPaint = Paint()..color = bgColor;
    canvas.drawRRect(rr, bgPaint);

    final Paint borderPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.drawRRect(rr, borderPaint);

    final Path arrow = Path()
      ..moveTo(w / 2 - 5, h.toDouble() - 8)
      ..lineTo(w / 2.0, h.toDouble())
      ..lineTo(w / 2 + 5, h.toDouble() - 8)
      ..close();
    canvas.drawPath(arrow, bgPaint);

    tp.paint(canvas, Offset(paddingH, paddingV));

    final ui.Image img = await rec.endRecording().toImage(w, h);
    final ByteData? bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null) throw Exception('label marker bytes null');
    return BitmapDescriptor.bytes(bytes.buffer.asUint8List());
  }

  void _paintShadow(Canvas c, double s, double r) {
    c.drawCircle(
      Offset(s / 2 + 2, s / 2 + 2.5),
      r,
      Paint()
        ..color = const Color(0x40000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
  }

  void _paintBg(Canvas c, double s, double r, Color col) {
    c.drawCircle(Offset(s / 2, s / 2), r, Paint()..color = col);
    c.drawCircle(
      Offset(s / 2, s / 2),
      r,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = max(2.5, s * 0.055),
    );
  }

  void _paintText(Canvas c, double s, String txt, double fs, Color col) {
    final TextPainter tp = TextPainter(
      textDirection: TextDirection.ltr,
      text: TextSpan(
        text: txt,
        style: TextStyle(
          color: col,
          fontSize: fs,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.5,
        ),
      ),
    );
    tp.layout();
    tp.paint(c, Offset((s - tp.width) / 2, (s - tp.height) / 2));
  }

  void _paintVehicleGlyph(Canvas c, double s) {
    final double cx = s / 2, cy = s / 2, sc = s / 60;
    final Paint p = Paint()..color = Colors.white;
    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(cx, cy + 3 * sc), width: 28 * sc, height: 16 * sc),
        Radius.circular(3.5 * sc),
      ),
      p,
    );
    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(cx, cy - 7 * sc), width: 20 * sc, height: 12 * sc),
        Radius.circular(3.5 * sc),
      ),
      p,
    );
    final Paint wp = Paint()..color = const Color(0x99000000);
    c.drawCircle(Offset(cx - 10 * sc, cy + 11 * sc), 3.5 * sc, wp);
    c.drawCircle(Offset(cx + 10 * sc, cy + 11 * sc), 3.5 * sc, wp);
  }

  void _paintInfraGlyph(Canvas c, double s) {
    final double cx = s / 2, cy = s / 2, sc = s / 56;
    final Paint p = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5 * sc
      ..strokeCap = StrokeCap.round;
    c.drawLine(Offset(cx, cy - 16 * sc), Offset(cx, cy + 14 * sc), p);
    final Paint fp = Paint()..color = Colors.white;
    c.drawCircle(Offset(cx, cy - 18 * sc), 4 * sc, fp);
    c.drawArc(
      Rect.fromCircle(center: Offset(cx, cy - 18 * sc), radius: 11 * sc),
      -pi * 0.15,
      pi * 0.30,
      false,
      p,
    );
    c.drawArc(
      Rect.fromCircle(center: Offset(cx, cy - 18 * sc), radius: 16 * sc),
      -pi * 0.15,
      pi * 0.30,
      false,
      p,
    );
  }

  void _paintObjectGlyph(Canvas c, double s, int t) {
    final double cx = s / 2, cy = s / 2, sc = s / 40;
    final Paint p = Paint()..color = Colors.white;
    switch (t) {
      case 1:
        c.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(center: Offset(cx, cy + sc), width: 18 * sc, height: 10 * sc),
              Radius.circular(2.5 * sc),
            ),
            p);
        c.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(center: Offset(cx, cy - 5 * sc), width: 12 * sc, height: 7 * sc),
              Radius.circular(2.5 * sc),
            ),
            p);
        break;
      case 2:
        c.drawRect(
            Rect.fromCenter(
              center: Offset(cx - 2.5 * sc, cy),
              width: 16 * sc,
              height: 12 * sc,
            ),
            p);
        c.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(center: Offset(cx + 9 * sc, cy + sc), width: 7 * sc, height: 10 * sc),
              Radius.circular(2 * sc),
            ),
            p);
        break;
      case 3:
        c.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(center: Offset(cx, cy), width: 20 * sc, height: 12 * sc),
              Radius.circular(2.5 * sc),
            ),
            p);
        break;
      case 4:
        c.drawCircle(Offset(cx, cy - 6 * sc), 3.5 * sc, p);
        c.drawRect(
            Rect.fromCenter(
              center: Offset(cx, cy + 2.5 * sc),
              width: 7 * sc,
              height: 10 * sc,
            ),
            p);
        break;
      case 5:
        final Paint sp = Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.8 * sc
          ..strokeCap = StrokeCap.round;
        c.drawCircle(Offset(cx - 5 * sc, cy + 5 * sc), 4 * sc, sp);
        c.drawCircle(Offset(cx + 5 * sc, cy + 5 * sc), 4 * sc, sp);
        c.drawRect(
            Rect.fromCenter(
              center: Offset(cx, cy - 2.5 * sc),
              width: 7 * sc,
              height: 10 * sc,
            ),
            p);
        break;
      default:
        _paintText(c, s, '?', max(12, s * 0.45), Colors.white);
    }
  }

  Future<void> _createCustomMarkers() async {
    try {
      _vehicleIcon = await _canvasMarker(
          sizePx: 64,
          painter: (Canvas c, double s) {
            final double r = s * 0.44;
            _paintShadow(c, s, r);
            _paintBg(c, s, r, const Color(0xFF1976D2));
            _paintVehicleGlyph(c, s);
          });

      _vehicleSelectedIcon = await _canvasMarker(
          sizePx: 72,
          painter: (Canvas c, double s) {
            final double r = s * 0.46;
            _paintShadow(c, s, r);
            _paintBg(c, s, r, const Color(0xFF0D47A1));
            _paintVehicleGlyph(c, s);
          });

      _infraIcon = await _canvasMarker(
          sizePx: 64,
          painter: (Canvas c, double s) {
            final double r = s * 0.44;
            _paintShadow(c, s, r);
            _paintBg(c, s, r, const Color(0xFF43A047));
            _paintInfraGlyph(c, s);
          });

      _stationIcons = <BitmapDescriptor>[];
      for (int i = 0; i < kiapiRoadWaypoints.length; i++) {
        _stationIcons.add(await _canvasMarker(
            sizePx: 52,
            painter: (Canvas c, double s) {
              final double r = s * 0.44;
              _paintShadow(c, s, r);
              _paintBg(c, s, r, const Color(0xFF7B1FA2));
              _paintText(c, s, kiapiRoadWaypoints[i].shortLabel, max(15, s * 0.34), Colors.white);
            }));
      }

      _stationLabelIcons = <BitmapDescriptor>[];
      for (int i = 0; i < kiapiRoadWaypoints.length; i++) {
        _stationLabelIcons.add(await _textLabelMarker(
          text: kiapiRoadWaypoints[i].name,
          bgColor: const Color(0xFF7B1FA2),
          textColor: Colors.white,
          fontSize: 12.0,
        ));
      }

      _objectIcons = <int, BitmapDescriptor>{};
      for (int t = 0; t <= 5; t++) {
        _objectIcons[t] = await _canvasMarker(
            sizePx: 42,
            painter: (Canvas c, double s) {
              final double r = s * 0.42;
              _paintShadow(c, s, r);
              _paintBg(c, s, r, getObjectTypeColor(t));
              _paintObjectGlyph(c, s, t);
            });
      }

      if (kDebugMode) debugPrint('[MAP] Custom markers created');
    } catch (e) {
      if (kDebugMode) debugPrint('[MAP] Marker creation fallback: $e');

      _vehicleIcon = BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueBlue);
      _vehicleSelectedIcon = BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure);
      _infraIcon = BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen);

      _stationIcons = List<BitmapDescriptor>.generate(
        kiapiRoadWaypoints.length,
        (_) => BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueViolet),
      );
      _stationLabelIcons = List<BitmapDescriptor>.generate(
        kiapiRoadWaypoints.length,
        (_) => BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueViolet),
      );

      _objectIcons = <int, BitmapDescriptor>{};
      for (int t = 0; t <= 5; t++) {
        _objectIcons[t] = BitmapDescriptor.defaultMarkerWithHue(getObjectTypeHue(t));
      }
    }
  }

  // =========================================================================
  // UI BUILD
  // =========================================================================

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFFF0F4F8),
      child: Row(
        children: <Widget>[
          _buildSidePanel(),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              children: <Widget>[
                Expanded(
                  child: Stack(
                    children: <Widget>[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: GoogleMap(
                          initialCameraPosition: _initialCamera,
                          onMapCreated: (GoogleMapController ctrl) {
                            _mapController = ctrl;
                            if (_entityType == MapEntityType.infra) {
                              _buildInfraMarkers();
                            } else {
                              _forceRebuildMarkers();
                            }
                          },
                          markers: _markers,
                          polylines: _polylines,
                          myLocationEnabled: false,
                          myLocationButtonEnabled: false,
                          zoomControlsEnabled: true,
                          mapType: MapType.normal,
                        ),
                      ),
                      Positioned(top: 10, left: 10, child: _buildEntitySegment()),
                      Positioned(bottom: 10, left: 10, child: _buildLegend()),
                      Positioned(bottom: 10, right: 10, child: _buildStats()),
                      if (_realtimeEnabled && _tracked.isEmpty && _infraInfo == null)
                        Positioned(
                          top: 56,
                          left: 10,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(10),
                              boxShadow: const <BoxShadow>[
                                BoxShadow(color: Color(0x22000000), blurRadius: 6, offset: Offset(0, 2)),
                              ],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                    color: Colors.green,
                                    shape: BoxShape.circle,
                                    boxShadow: <BoxShadow>[
                                      BoxShadow(
                                        color: Colors.green.withValues(alpha: 0.5),
                                        blurRadius: 3,
                                        spreadRadius: 1,
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                const Text(
                                  'Polling database for data...',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF616161),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                _buildStationSelector(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── Entity type switcher ────────────────────────────────────────────────

  Widget _buildEntitySegment() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: const <BoxShadow>[
          BoxShadow(color: Color(0x22000000), blurRadius: 6, offset: Offset(0, 2)),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _buildEntityChip(MapEntityType.vehicle, '\uCC28\uB7C9 (Vehicle)'),
          _buildEntityChip(MapEntityType.infra, '\uC778\uD504\uB77C (Infra)'),
        ],
      ),
    );
  }

  Widget _buildEntityChip(MapEntityType type, String label) {
    final bool sel = _entityType == type;
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () {
        if (_entityType == type || _disposed || !mounted) return;
        setState(() {
          _entityType = type;
          _markers = <Marker>{};
          _polylines = <Polyline>{};
          _infraInfo = null;
          _infraObjects = <DetectedObject>[];
        });
        if (type == MapEntityType.infra) {
          _buildInfraMarkers();
          _moveCameraTo(const LatLng(kiapiCenterLat, kiapiCenterLon));
        } else {
          _forceRebuildMarkers();
          if (_selectedVehicleId != null && _tracked.containsKey(_selectedVehicleId)) {
            final LatLng? pos = _tracked[_selectedVehicleId!]!.displayPosition;
            if (pos != null) _moveCameraTo(pos);
          }
        }
        _pollStatusData();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        decoration: BoxDecoration(
          color: sel ? const Color(0xFF1976D2) : Colors.white,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: sel ? Colors.white : const Color(0xFF424242),
          ),
        ),
      ),
    );
  }

  // ── Side panel ──────────────────────────────────────────────────────────

  Widget _buildSidePanel() {
    return Container(
      width: 190,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: const <BoxShadow>[
          BoxShadow(color: Color(0x22000000), blurRadius: 6, offset: Offset(0, 2)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            decoration: const BoxDecoration(
              color: Color(0xFFF5F5F5),
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(12),
                topRight: Radius.circular(12),
              ),
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    _entityType == MapEntityType.vehicle ? 'Vehicles' : 'Infrastructure',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF212121),
                    ),
                  ),
                ),
                if (_realtimeEnabled)
                  Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      color: Colors.green,
                      shape: BoxShape.circle,
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: _entityType == MapEntityType.vehicle ? _buildVehicleList() : _buildInfraList(),
          ),
        ],
      ),
    );
  }

  Widget _buildVehicleList() {
    final Set<int> allIds = <int>{};
    for (final Vehicle v in _vehicleCtrl.vehicles) {
      if (v.vehicleId != null) allIds.add(v.vehicleId!);
    }
    allIds.addAll(_tracked.keys);
    final List<int> sorted = allIds.toList()..sort();

    if (sorted.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(14),
          child: Text('No vehicles', style: TextStyle(fontSize: 12, color: Color(0xFF9E9E9E))),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 6),
      itemCount: sorted.length,
      itemBuilder: (BuildContext ctx, int idx) {
        final int vid = sorted[idx];
        final bool sel = _selectedVehicleId == vid;
        final bool live = _tracked.containsKey(vid);
        String speed = '';
        if (live) {
          speed = '${_tracked[vid]!.vehicleInfo?.velocityKph?.toStringAsFixed(0) ?? '-'} kph';
        }

        return InkWell(
          onTap: () {
            if (sel) return;
            setState(() => _selectedVehicleId = vid);
            if (live) {
              final LatLng? pos = _tracked[vid]!.displayPosition;
              if (pos != null) _moveCameraTo(pos);
            }
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: sel ? const Color(0xFFE3F2FD) : Colors.white,
              border: Border(
                left: BorderSide(
                  color: sel ? const Color(0xFF1976D2) : Colors.transparent,
                  width: 4,
                ),
              ),
            ),
            child: Row(
              children: <Widget>[
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: sel ? const Color(0xFF1976D2) : const Color(0xFFE0E0E0),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    Icons.directions_car,
                    size: 16,
                    color: sel ? Colors.white : const Color(0xFF616161),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Vehicle $vid',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
                          color: sel ? const Color(0xFF1976D2) : const Color(0xFF424242),
                        ),
                      ),
                      if (speed.isNotEmpty) Text(speed, style: const TextStyle(fontSize: 10, color: Color(0xFF9E9E9E))),
                    ],
                  ),
                ),
                if (live)
                  Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      color: Color(0xFF4CAF50),
                      shape: BoxShape.circle,
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildInfraList() {
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 6),
      children: <Widget>[
        InkWell(
          onTap: () {
            if (!mounted || _disposed) return;
            setState(() {
              _selectedInfraId = 0;
              _infraInfo = null;
              _infraObjects = <DetectedObject>[];
              _markers = <Marker>{};
            });
            _buildInfraMarkers();
            _moveCameraTo(const LatLng(kiapiCenterLat, kiapiCenterLon));
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: const BoxDecoration(
              color: Color(0xFFE8F5E9),
              border: Border(left: BorderSide(color: Color(0xFF43A047), width: 4)),
            ),
            child: Row(
              children: <Widget>[
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: const Color(0xFF43A047),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  alignment: Alignment.center,
                  child: const Icon(Icons.cell_tower, size: 16, color: Colors.white),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'KIAPI Sensor',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF2E7D32),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ── Station selector bar ────────────────────────────────────────────────

  Widget _buildStationSelector() {
    return Container(
      height: 56,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Color(0xFFE0E0E0), width: 1)),
      ),
      child: Row(
        children: <Widget>[
          const Text(
            'Stations',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Color(0xFF424242)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: kiapiRoadWaypoints.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (BuildContext ctx, int idx) {
                final KiapiWaypointData wp = kiapiRoadWaypoints[idx];
                final bool sel = idx == _selectedStationIdx;
                return InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () {
                    if (_disposed || !mounted) return;
                    setState(() => _selectedStationIdx = idx);
                    _moveCameraTo(LatLng(wp.lat, wp.lon));
                    _forceRebuildMarkers();
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      color: sel ? const Color(0xFF7B1FA2) : const Color(0xFFD1C4E9),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      wp.name,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: sel ? Colors.white : const Color(0xFF424242),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  // ── Legend ───────────────────────────────────────────────────────────────

  Widget _buildLegend() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        boxShadow: const <BoxShadow>[
          BoxShadow(color: Color(0x22000000), blurRadius: 6, offset: Offset(0, 2)),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _legendItem(Icons.directions_car, const Color(0xFF1976D2), 'Vehicle'),
          const SizedBox(height: 3),
          _legendItem(Icons.directions_car, const Color(0xFF1976D2), 'Car (1)', small: true),
          _legendItem(Icons.local_shipping, const Color(0xFFE65100), 'Truck (2)', small: true),
          _legendItem(Icons.directions_bus, const Color(0xFF2E7D32), 'Bus (3)', small: true),
          _legendItem(Icons.directions_walk, const Color(0xFFF9A825), 'Pedestrian (4)', small: true),
          _legendItem(Icons.two_wheeler, const Color(0xFFC62828), 'Motorcycle (5)', small: true),
          const SizedBox(height: 3),
          _legendItem(Icons.place, const Color(0xFF7B1FA2), 'Station'),
        ],
      ),
    );
  }

  Widget _legendItem(IconData icon, Color color, String label, {bool small = false}) {
    final double iSz = small ? 10 : 12;
    final double bSz = small ? 14 : 18;
    final double fSz = small ? 9 : 11;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: small ? 1 : 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: bSz,
            height: bSz,
            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4)),
            alignment: Alignment.center,
            child: Icon(icon, size: iSz, color: Colors.white),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: fSz,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF616161),
            ),
          ),
        ],
      ),
    );
  }

  // ── Stats panel ─────────────────────────────────────────────────────────

  Widget _buildStats() {
    final int totalObj = _entityType == MapEntityType.vehicle ? _totalObjectCount() : _infraObjects.length;
    final int vCount = _tracked.length;

    String speed = '-';
    String heading = '-';
    if (_selectedVehicleId != null && _tracked.containsKey(_selectedVehicleId)) {
      final VehicleTrackingData t = _tracked[_selectedVehicleId!]!;
      speed = t.vehicleInfo?.velocityKph?.toStringAsFixed(0) ?? '-';
      heading = t.hasReceivedFirstPosition
          ? t.displayHeading.toStringAsFixed(0)
          : (t.vehicleInfo?.orientationHeading?.toStringAsFixed(0) ?? '-');
    }

    final String stLabel = kiapiRoadWaypoints[_selectedStationIdx].shortLabel;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        boxShadow: const <BoxShadow>[
          BoxShadow(color: Color(0x22000000), blurRadius: 6, offset: Offset(0, 2)),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (_entityType == MapEntityType.vehicle) ...<Widget>[
            const Icon(Icons.directions_car, size: 14, color: Color(0xFF1976D2)),
            const SizedBox(width: 4),
            Text('$vCount',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF424242))),
            const SizedBox(width: 10),
            const Icon(Icons.flag, size: 14, color: Color(0xFF7B1FA2)),
            const SizedBox(width: 4),
            Text(stLabel, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF424242))),
            const SizedBox(width: 10),
            const Icon(Icons.speed, size: 14, color: Color(0xFF1976D2)),
            const SizedBox(width: 4),
            Text('$speed kph',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF424242))),
            const SizedBox(width: 10),
            const Icon(Icons.explore, size: 14, color: Color(0xFF1976D2)),
            const SizedBox(width: 4),
            Text('$heading\u00B0',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF424242))),
            const SizedBox(width: 10),
          ],
          const Icon(Icons.visibility, size: 12, color: Color(0xFFFF9800)),
          const SizedBox(width: 4),
          Text('$totalObj obj',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF424242))),
        ],
      ),
    );
  }
}
