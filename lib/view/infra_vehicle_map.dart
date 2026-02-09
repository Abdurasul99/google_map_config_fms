import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../model/vehicle_model.dart';
import '../viewmodel/repository/vehicle_repository.dart';

// ---------------------------------------------------------------------------
// Marker size constants (reduced from original sizes)
// ---------------------------------------------------------------------------
const double kVehicleMarkerSize = 48.0;       // was 64
const double kVehicleMarkerLargeSize = 52.0;  // was 72
const double kStationMarkerSize = 36.0;       // was 52
const double kObjectMarkerSize = 32.0;        // was 42

// ---------------------------------------------------------------------------
// InfraVehicleMap — displays vehicles, stations & objects on the map
// ---------------------------------------------------------------------------
class InfraVehicleMap extends StatefulWidget {
  const InfraVehicleMap({super.key});

  @override
  State<InfraVehicleMap> createState() => _InfraVehicleMapState();
}

class _InfraVehicleMapState extends State<InfraVehicleMap> {
  final VehicleRepository _vehicleRepository = VehicleRepository();
  List<VehicleInfo> _vehicleStatuses = <VehicleInfo>[];
  Timer? _pollTimer;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _startPolling();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  // ---------- Polling --------------------------------------------------

  void _startPolling() {
    _pollStatusData();
    _pollTimer = Timer.periodic(
      const Duration(seconds: 10),
      (_) => _pollStatusData(),
    );
  }

  Future<void> _pollStatusData() async {
    if (_isLoading) return;
    _isLoading = true;

    try {
      final List<VehicleInfo> statuses = await _fetchVehicleStatusFromDb();
      if (mounted) {
        setState(() {
          _vehicleStatuses = statuses;
        });
      }
    } catch (e) {
      debugPrint('[POLL] Vehicle status error: $e');
    } finally {
      _isLoading = false;
    }
  }

  /// Fetches vehicle statuses using VehicleRepository (POST /api/vehicle/status).
  ///
  /// BUG FIX: The old implementation used a raw http.get call to
  /// /api/vehicle-status/latest which does not exist on the server (404).
  /// Now we use the repository's requestAllLatestVehicleInfo() which
  /// calls the correct endpoint: POST /api/vehicle/status.
  Future<List<VehicleInfo>> _fetchVehicleStatusFromDb() async {
    // OLD (broken):
    //   final response = await http.get(
    //     Uri.http(kApiServer, '/api/vehicle-status/latest'),
    //   );
    //   → 404 Not Found
    //
    // NEW (correct): use VehicleRepository which calls POST /api/vehicle/status
    final List<VehicleInfo> result =
        await _vehicleRepository.requestAllLatestVehicleInfo();
    debugPrint('[POLL] Vehicle status fetched: ${result.length} items');
    return result;
  }

  // ---------- Build ----------------------------------------------------

  @override
  Widget build(BuildContext context) {
    // NOTE: _buildStationSelector() has been removed from the build tree
    return Column(
      children: <Widget>[
        Expanded(
          child: _buildMapArea(),
        ),
        // Station selector removed — no longer calling _buildStationSelector()
      ],
    );
  }

  Widget _buildMapArea() {
    return Stack(
      children: <Widget>[
        // Map placeholder
        Container(
          color: Colors.grey[200],
          child: const Center(child: Text('Map View')),
        ),
        // Vehicle markers
        ..._vehicleStatuses.map((VehicleInfo info) {
          return Positioned(
            left: (info.longitude ?? 0) * 2,
            top: (info.latitude ?? 0) * 2,
            child: CustomPaint(
              size: const Size(kVehicleMarkerSize, kVehicleMarkerSize),
              painter: _VehicleMarkerPainter(info: info),
            ),
          );
        }),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Vehicle marker painter
// ---------------------------------------------------------------------------
class _VehicleMarkerPainter extends CustomPainter {
  _VehicleMarkerPainter({required this.info});

  final VehicleInfo info;

  @override
  void paint(Canvas canvas, Size size) {
    final double cx = size.width / 2;
    final double cy = size.height / 2;
    final double radius = size.width / 2 - 2;

    // Outer circle
    final Paint bgPaint = Paint()
      ..color = _statusColor(info.status)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(Offset(cx, cy), radius, bgPaint);

    // Border
    final Paint borderPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    canvas.drawCircle(Offset(cx, cy), radius, borderPaint);

    // Direction indicator
    if (info.heading != null) {
      final double angle = (info.heading! - 90) * math.pi / 180;
      final double arrowLen = radius * 0.7;
      final Offset tip = Offset(
        cx + arrowLen * math.cos(angle),
        cy + arrowLen * math.sin(angle),
      );
      final Paint arrowPaint = Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(Offset(cx, cy), tip, arrowPaint);
    }
  }

  Color _statusColor(String? status) {
    switch (status?.toLowerCase()) {
      case 'moving':
        return Colors.green;
      case 'idle':
        return Colors.orange;
      case 'stopped':
        return Colors.red;
      default:
        return Colors.blueGrey;
    }
  }

  @override
  bool shouldRepaint(covariant _VehicleMarkerPainter oldDelegate) =>
      oldDelegate.info != info;
}

// ---------------------------------------------------------------------------
// Station marker painter (size reduced: 52 → 36)
// ---------------------------------------------------------------------------
class StationMarkerPainter extends CustomPainter {
  StationMarkerPainter({required this.label, this.isSelected = false});

  final String label;
  final bool isSelected;

  @override
  void paint(Canvas canvas, Size size) {
    final double cx = size.width / 2;
    final double cy = size.height / 2;
    final double radius = size.width / 2 - 1;

    final Paint bgPaint = Paint()
      ..color = isSelected ? Colors.blue : Colors.indigo
      ..style = PaintingStyle.fill;
    canvas.drawCircle(Offset(cx, cy), radius, bgPaint);

    final Paint borderPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.drawCircle(Offset(cx, cy), radius, borderPaint);

    // Station icon (simplified tower glyph)
    final Paint iconPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;

    final double iconH = radius * 0.8;
    final double top = cy - iconH / 2;
    final double bottom = cy + iconH / 2;

    // Vertical mast
    canvas.drawLine(Offset(cx, top), Offset(cx, bottom), iconPaint);
    // Antenna cross-bars
    canvas.drawLine(
      Offset(cx - radius * 0.35, top + iconH * 0.25),
      Offset(cx + radius * 0.35, top + iconH * 0.25),
      iconPaint,
    );
    canvas.drawLine(
      Offset(cx - radius * 0.22, top + iconH * 0.45),
      Offset(cx + radius * 0.22, top + iconH * 0.45),
      iconPaint,
    );
  }

  @override
  bool shouldRepaint(covariant StationMarkerPainter oldDelegate) =>
      oldDelegate.label != label || oldDelegate.isSelected != isSelected;
}

// ---------------------------------------------------------------------------
// Object marker painter (size reduced: 42 → 32, improved glyphs)
// ---------------------------------------------------------------------------
enum ObjectType { sensor, camera, barrier, light, unknown }

class ObjectMarkerPainter extends CustomPainter {
  ObjectMarkerPainter({
    required this.objectType,
    this.isActive = true,
  });

  final ObjectType objectType;
  final bool isActive;

  @override
  void paint(Canvas canvas, Size size) {
    final double cx = size.width / 2;
    final double cy = size.height / 2;
    final double radius = size.width / 2 - 1;

    // Background
    final Paint bgPaint = Paint()
      ..color = isActive ? Colors.teal : Colors.grey
      ..style = PaintingStyle.fill;
    canvas.drawRoundRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, 0, size.width, size.height),
        Radius.circular(radius * 0.35),
      ),
      bgPaint,
    );

    // Border
    final Paint borderPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    canvas.drawRoundRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, 0, size.width, size.height),
        Radius.circular(radius * 0.35),
      ),
      borderPaint,
    );

    _paintObjectGlyph(canvas, cx, cy, radius);
  }

  /// Improved glyph drawing with cleaner, more distinct shapes
  /// and better proportions for the smaller 32px marker size.
  void _paintObjectGlyph(Canvas canvas, double cx, double cy, double r) {
    final Paint p = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final double s = r * 0.55; // scale factor for glyph

    switch (objectType) {
      case ObjectType.sensor:
        // Wi-Fi / signal arcs — three concentric arcs radiating from center-bottom
        final Offset origin = Offset(cx, cy + s * 0.3);
        // Small dot at origin
        canvas.drawCircle(origin, 1.8, p..style = PaintingStyle.fill);
        p.style = PaintingStyle.stroke;
        for (int i = 1; i <= 3; i++) {
          final double arcR = s * 0.35 * i;
          canvas.drawArc(
            Rect.fromCircle(center: origin, radius: arcR),
            -math.pi * 0.75,
            math.pi * 0.5,
            false,
            p,
          );
        }
        break;

      case ObjectType.camera:
        // Clean camera body + lens
        final double bodyW = s * 1.3;
        final double bodyH = s * 0.85;
        final RRect body = RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(cx + s * 0.1, cy), width: bodyW, height: bodyH),
          const Radius.circular(2),
        );
        canvas.drawRRect(body, p);
        // Lens circle
        canvas.drawCircle(Offset(cx + s * 0.1, cy), bodyH * 0.3, p);
        // Lens inner dot
        canvas.drawCircle(
          Offset(cx + s * 0.1, cy),
          bodyH * 0.12,
          p..style = PaintingStyle.fill,
        );
        p.style = PaintingStyle.stroke;
        // Viewfinder bump
        final Path bump = Path()
          ..moveTo(cx - s * 0.35, cy - bodyH / 2)
          ..lineTo(cx - s * 0.2, cy - bodyH / 2 - s * 0.25)
          ..lineTo(cx + s * 0.05, cy - bodyH / 2 - s * 0.25)
          ..lineTo(cx + s * 0.15, cy - bodyH / 2);
        canvas.drawPath(bump, p);
        break;

      case ObjectType.barrier:
        // Boom barrier: post + angled arm
        final double postX = cx - s * 0.4;
        final double baseY = cy + s * 0.5;
        final double topY = cy - s * 0.5;
        // Post
        canvas.drawLine(Offset(postX, baseY), Offset(postX, topY), p..strokeWidth = 2.2);
        p.strokeWidth = 1.6;
        // Arm (raised at angle)
        canvas.drawLine(
          Offset(postX, topY + s * 0.1),
          Offset(cx + s * 0.7, cy - s * 0.3),
          p..strokeWidth = 2.0,
        );
        p.strokeWidth = 1.6;
        // Stripes on arm
        final double armDx = (cx + s * 0.7 - postX);
        final double armDy = (cy - s * 0.3 - topY - s * 0.1);
        for (int i = 1; i <= 3; i++) {
          final double t = i / 4;
          final double sx = postX + armDx * t;
          final double sy = topY + s * 0.1 + armDy * t;
          canvas.drawLine(
            Offset(sx - 1.5, sy - 2),
            Offset(sx + 1.5, sy + 2),
            p..strokeWidth = 1.2,
          );
        }
        p.strokeWidth = 1.6;
        // Base plate
        canvas.drawLine(
          Offset(postX - s * 0.25, baseY),
          Offset(postX + s * 0.25, baseY),
          p..strokeWidth = 2.0,
        );
        p.strokeWidth = 1.6;
        break;

      case ObjectType.light:
        // Traffic light: rounded rectangle with three circles
        final double boxW = s * 0.7;
        final double boxH = s * 1.4;
        final RRect box = RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(cx, cy), width: boxW, height: boxH),
          const Radius.circular(3),
        );
        canvas.drawRRect(box, p);
        // Three lights
        final double lightR = boxW * 0.22;
        final double spacing = boxH / 4;
        final List<Color> colors = <Color>[Colors.red, Colors.amber, Colors.green];
        for (int i = 0; i < 3; i++) {
          final double ly = cy - spacing + spacing * i;
          final Paint lightPaint = Paint()
            ..color = colors[i].withAlpha(180)
            ..style = PaintingStyle.fill;
          canvas.drawCircle(Offset(cx, ly), lightR, lightPaint);
          canvas.drawCircle(Offset(cx, ly), lightR, p);
        }
        // Pole below
        canvas.drawLine(
          Offset(cx, cy + boxH / 2),
          Offset(cx, cy + boxH / 2 + s * 0.3),
          p,
        );
        break;

      case ObjectType.unknown:
        // Question mark
        final ui.ParagraphBuilder builder = ui.ParagraphBuilder(
          ui.ParagraphStyle(textAlign: TextAlign.center, fontSize: s * 1.1),
        )
          ..pushStyle(ui.TextStyle(color: Colors.white, fontWeight: FontWeight.bold))
          ..addText('?');
        final ui.Paragraph paragraph = builder.build()
          ..layout(ui.ParagraphConstraints(width: s * 2));
        canvas.drawParagraph(
          paragraph,
          Offset(cx - s, cy - s * 0.55),
        );
        break;
    }
  }

  @override
  bool shouldRepaint(covariant ObjectMarkerPainter oldDelegate) =>
      oldDelegate.objectType != objectType || oldDelegate.isActive != isActive;
}
