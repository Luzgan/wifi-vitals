import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import 'package:path_provider/path_provider.dart';

import '../data/models/heatmap_point.dart';
import '../data/models/heatmap_session.dart';
import '../data/models/room_label.dart';
import '../data/models/wall_segment.dart';
import '../data/services/idw_service.dart';
import '../providers/heatmap_providers.dart';
import 'widgets/heatmap_painter.dart';
import 'widgets/path_painter.dart';

enum _ViewMode { path, heatmap, both }
enum _EditMode { none, wall, label }

class SessionDetailScreen extends ConsumerStatefulWidget {
  final String sessionId;
  const SessionDetailScreen({super.key, required this.sessionId});

  @override
  ConsumerState<SessionDetailScreen> createState() =>
      _SessionDetailScreenState();
}

class _SessionDetailScreenState extends ConsumerState<SessionDetailScreen> {
  HeatmapSession? _session;
  List<HeatmapPoint> _points = [];
  List<WallSegment> _walls = [];
  List<RoomLabel> _labels = [];
  bool _loading = true;
  _ViewMode _viewMode = _ViewMode.heatmap;
  _EditMode _editMode = _EditMode.none;
  IdwGrid? _grid;
  int _selectedFloor = 0;
  List<int> _availableFloors = [0];

  // ── Wall drawing state ──
  Offset? _dragStartWorld;
  Offset? _dragCurrentWorld;
  bool _isDragging = false;
  int? _selectedWallId;
  final _overlayNotifier = ValueNotifier<int>(0);

  // ── Wall moving state ──
  bool _isMovingWall = false;
  List<_MovingWallEndpoint> _movingEndpoints = [];
  Offset? _wallDragAnchorWorld;

  // ── Label editing state ──
  int? _selectedLabelId;
  Offset? _labelDragWorld;
  bool _isLabelDragging = false;

  // For PNG export
  final _repaintKey = GlobalKey();

  static const _idw = IdwService();

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _overlayNotifier.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    final db = ref.read(heatmapDatabaseProvider);
    final session = await db.getSession(widget.sessionId);
    final points = await db.getPoints(widget.sessionId);
    final walls = await db.getWalls(widget.sessionId);
    final labels = await db.getLabels(widget.sessionId);

    // Detect available floors
    final floors = points.map((p) => p.floor).toSet().toList()..sort();
    if (floors.isEmpty) floors.add(0);

    // Compute IDW grid for current floor
    final floorPoints = points.where((p) => p.floor == 0).toList();
    final grid = floorPoints.length >= 2 ? _idw.compute(floorPoints) : null;

    if (mounted) {
      setState(() {
        _session = session;
        _points = points;
        _walls = walls;
        _labels = labels;
        _grid = grid;
        _availableFloors = floors;
        _selectedFloor = floors.first;
        _loading = false;
      });
    }
  }

  List<HeatmapPoint> get _floorPoints =>
      _points.where((p) => p.floor == _selectedFloor).toList();

  void _switchFloor(int floor) {
    final floorPts = _points.where((p) => p.floor == floor).toList();
    setState(() {
      _selectedFloor = floor;
      _grid = floorPts.length >= 2 ? _idw.compute(floorPts) : null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    if (_session == null) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Session not found'),
              const SizedBox(height: 16),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Go back'),
              ),
            ],
          ),
        ),
      );
    }

    final fp = _floorPoints;
    final rssiValues = fp.map((p) => p.rssi).toList();
    final minRssi = rssiValues.isEmpty
        ? 0
        : rssiValues.reduce((a, b) => a < b ? a : b);
    final maxRssi = rssiValues.isEmpty
        ? 0
        : rssiValues.reduce((a, b) => a > b ? a : b);
    final avgRssi = rssiValues.isEmpty
        ? 0
        : (rssiValues.reduce((a, b) => a + b) / rssiValues.length).round();
    final deadZones = fp.where((p) => p.rssi < -80).length;

    return Scaffold(
      backgroundColor: const Color(0xFFF5F5F7),
      body: SafeArea(
        child: Column(
          children: [
            // ── Header ──
            Container(
              color: Colors.white,
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      GestureDetector(
                        onTap: () => Navigator.pop(context),
                        child: const Icon(Icons.arrow_back_rounded,
                            color: Color(0xFF1A1A2E)),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: GestureDetector(
                          onTap: _onRename,
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  _session!.name,
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF1A1A2E),
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Icon(Icons.edit_rounded,
                                  size: 14,
                                  color: const Color(0xFF1A1A2E)
                                      .withValues(alpha: 0.25)),
                            ],
                          ),
                        ),
                      ),
                      // Export button
                      GestureDetector(
                        onTap: _exportPng,
                        child: Container(
                          padding: const EdgeInsets.all(6),
                          child: Icon(Icons.share_rounded,
                              size: 20,
                              color: const Color(0xFF1A1A2E)
                                  .withValues(alpha: 0.4)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // Stats
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _Stat(label: 'Points', value: '${fp.length}'),
                      _Stat(
                          label: 'Best',
                          value: '$maxRssi dBm',
                          color: const Color(0xFF00C853)),
                      _Stat(
                          label: 'Avg',
                          value: '$avgRssi dBm',
                          color: const Color(0xFFFF9100)),
                      _Stat(
                          label: 'Worst',
                          value: '$minRssi dBm',
                          color: const Color(0xFFFF5252)),
                      if (deadZones > 0)
                        _Stat(
                            label: 'Dead',
                            value: '$deadZones',
                            color: const Color(0xFFFF5252)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // View mode + edit toggles
                  Row(
                    children: [
                      _ViewModeToggle(
                        value: _viewMode,
                        onChanged: (m) => setState(() => _viewMode = m),
                      ),
                      const Spacer(),
                      // Edit tools
                      _EditButton(
                        icon: Icons.border_color_rounded,
                        label: 'Wall',
                        active: _editMode == _EditMode.wall,
                        onTap: () => setState(() {
                          _editMode = _editMode == _EditMode.wall
                              ? _EditMode.none
                              : _EditMode.wall;
                          _clearEditState();
                        }),
                      ),
                      const SizedBox(width: 6),
                      _EditButton(
                        icon: Icons.label_outline_rounded,
                        label: 'Label',
                        active: _editMode == _EditMode.label,
                        onTap: () => setState(() {
                          _editMode = _editMode == _EditMode.label
                              ? _EditMode.none
                              : _EditMode.label;
                          _clearEditState();
                        }),
                      ),
                    ],
                  ),
                  // Floor selector (if multi-floor)
                  if (_availableFloors.length > 1) ...[
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 30,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: _availableFloors.map((f) {
                          final sel = f == _selectedFloor;
                          return Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: GestureDetector(
                              onTap: () => _switchFloor(f),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12),
                                decoration: BoxDecoration(
                                  color: sel
                                      ? const Color(0xFF0099FF)
                                      : const Color(0xFFF5F5F7),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  'Floor $f',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: sel
                                        ? Colors.white
                                        : const Color(0xFF1A1A2E)
                                            .withValues(alpha: 0.4),
                                  ),
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ],
                ],
              ),
            ),

            // ── Map ──
            Expanded(
              child: Container(
                margin: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: const Color(0xFF1A1A2E).withValues(alpha: 0.06),
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: _editMode != _EditMode.none
                      ? GestureDetector(
                          onPanStart: _onPanStart,
                          onPanUpdate: _onPanUpdate,
                          onPanEnd: _onPanEnd,
                          onTapUp: _onTapUp,
                          child: Stack(
                            children: [
                              RepaintBoundary(
                                key: _repaintKey,
                                child: CustomPaint(
                                  painter: _buildPainter(),
                                  size: Size.infinite,
                                ),
                              ),
                              CustomPaint(
                                painter: _buildOverlayPainter(),
                                size: Size.infinite,
                              ),
                            ],
                          ),
                        )
                      : InteractiveViewer(
                          minScale: 0.5,
                          maxScale: 5.0,
                          child: RepaintBoundary(
                            key: _repaintKey,
                            child: CustomPaint(
                              painter: _buildPainter(),
                              size: Size.infinite,
                            ),
                          ),
                        ),
                ),
              ),
            ),

            // ── Edit hint ──
            if (_editMode == _EditMode.wall)
              Padding(
                padding:
                    const EdgeInsets.only(bottom: 4, left: 20, right: 20),
                child: _selectedWallId != null
                    ? Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Text(
                            'Wall selected',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              color: Color(0xFFFF5252),
                            ),
                          ),
                          const SizedBox(width: 8),
                          GestureDetector(
                            onTap: _deleteSelectedWall,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFF5252),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: const Text(
                                'Delete',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          GestureDetector(
                            onTap: () {
                              setState(() => _selectedWallId = null);
                              _repaintOverlay();
                            },
                            child: Text(
                              'Cancel',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF1A1A2E)
                                    .withValues(alpha: 0.4),
                              ),
                            ),
                          ),
                        ],
                      )
                    : Text(
                        'Drag to draw \u2022 Drag wall to move \u2022 Tap to select',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFF1A1A2E)
                              .withValues(alpha: 0.4),
                        ),
                      ),
              ),
            if (_editMode == _EditMode.label)
              Padding(
                padding:
                    const EdgeInsets.only(bottom: 4, left: 20, right: 20),
                child: _selectedLabelId != null
                    ? Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Flexible(
                            child: Text(
                              _labels
                                      .where(
                                          (l) => l.id == _selectedLabelId)
                                      .firstOrNull
                                      ?.name ??
                                  'Label',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF0099FF),
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          GestureDetector(
                            onTap: _renameSelectedLabel,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFF0099FF),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: const Text(
                                'Rename',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          GestureDetector(
                            onTap: _deleteSelectedLabel,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFF5252),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: const Text(
                                'Delete',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          GestureDetector(
                            onTap: () {
                              setState(() => _selectedLabelId = null);
                              _repaintOverlay();
                            },
                            child: Text(
                              'Cancel',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF1A1A2E)
                                    .withValues(alpha: 0.4),
                              ),
                            ),
                          ),
                        ],
                      )
                    : Text(
                        'Tap to place label \u2022 Tap label to edit',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFF1A1A2E)
                              .withValues(alpha: 0.4),
                        ),
                      ),
              ),

            // ── Legend ──
            const _GradientLegend(),
          ],
        ),
      ),
    );
  }

  CustomPainter _buildPainter() {
    final fp = _floorPoints;
    final hidingLabelId = _isLabelDragging ? _selectedLabelId : null;
    final hidingWallIds = _isMovingWall
        ? _movingEndpoints.map((e) => e.wallId).toSet()
        : null;

    switch (_viewMode) {
      case _ViewMode.path:
        return PathPainter(points: fp, showCurrentPosition: false);
      case _ViewMode.heatmap:
        if (_grid != null) {
          return HeatmapPainter(
            grid: _grid!,
            points: fp,
            walls: _walls,
            labels: _labels,
            showPath: false,
            showDots: true,
            draggingLabelId: hidingLabelId,
            hiddenWallIds: hidingWallIds,
          );
        }
        return PathPainter(points: fp, showCurrentPosition: false);
      case _ViewMode.both:
        if (_grid != null) {
          return HeatmapPainter(
            grid: _grid!,
            points: fp,
            walls: _walls,
            labels: _labels,
            showPath: true,
            showDots: true,
            opacity: 0.45,
            draggingLabelId: hidingLabelId,
            hiddenWallIds: hidingWallIds,
          );
        }
        return PathPainter(points: fp, showCurrentPosition: false);
    }
  }

  // ── Overlay painter builder ──

  WallEditOverlayPainter? _buildOverlayPainter() {
    if (_editMode == _EditMode.none) return null;

    // Determine if endpoint snap is active (only for new wall drawing, not moving)
    Offset? activeSnap;
    if (_editMode == _EditMode.wall &&
        !_isMovingWall &&
        _isDragging &&
        _dragCurrentWorld != null) {
      final renderBox = _repaintKey.currentContext?.findRenderObject();
      if (renderBox != null && renderBox is RenderBox) {
        final raw = _dragCurrentWorld!;
        final snapped = _snapToEndpoint(raw, renderBox.size);
        if (snapped != raw) activeSnap = snapped;
      }
    }

    // Get label name for full-text drag rendering
    String? draggingLabelName;
    if (_isLabelDragging && _selectedLabelId != null) {
      draggingLabelName = _labels
          .where((l) => l.id == _selectedLabelId)
          .firstOrNull
          ?.name;
    }

    return WallEditOverlayPainter(
      walls: _walls,
      labels: _labels,
      points: _floorPoints,
      grid: _grid,
      dragStart: (_editMode == _EditMode.wall && !_isMovingWall)
          ? _dragStartWorld
          : null,
      dragCurrent: (_editMode == _EditMode.wall && !_isMovingWall)
          ? _dragCurrentWorld
          : null,
      isDragging: _editMode == _EditMode.wall && _isDragging && !_isMovingWall,
      selectedWallId: _selectedWallId,
      snappedEndpoint: activeSnap,
      movedWalls: _computeMovedWalls(),
      isMovingWall: _isMovingWall,
      selectedLabelId: _selectedLabelId,
      labelDragPos: _labelDragWorld,
      isLabelDragging: _isLabelDragging,
      draggingLabelName: draggingLabelName,
      repaint: _overlayNotifier,
    );
  }

  void _repaintOverlay() => _overlayNotifier.value++;

  // ── Unified gesture handlers (route by edit mode) ──

  void _onPanStart(DragStartDetails details) {
    if (_editMode == _EditMode.wall) {
      _onWallPanStart(details);
    } else if (_editMode == _EditMode.label) {
      _onLabelPanStart(details);
    }
  }

  void _onPanUpdate(DragUpdateDetails details) {
    if (_editMode == _EditMode.wall) {
      _onWallPanUpdate(details);
    } else if (_editMode == _EditMode.label) {
      _onLabelPanUpdate(details);
    }
  }

  void _onPanEnd(DragEndDetails details) {
    if (_editMode == _EditMode.wall) {
      _onWallPanEnd(details);
    } else if (_editMode == _EditMode.label) {
      _onLabelPanEnd(details);
    }
  }

  // ── Wall drag handlers (draw new + move existing) ──

  void _onWallPanStart(DragStartDetails details) {
    final renderBox = _repaintKey.currentContext?.findRenderObject();
    if (renderBox == null || renderBox is! RenderBox) return;

    final localPos = renderBox.globalToLocal(details.globalPosition);
    final size = renderBox.size;
    final world = _canvasToWorld(localPos, size);
    if (world == null) return;

    // Priority 1: Near an existing wall endpoint → move endpoint + snap group
    final endpointHit = _findNearestWallEndpoint(localPos, size);
    if (endpointHit != null) {
      final snappedGroup = _findSnappedEndpoints(endpointHit.worldPos);
      setState(() {
        _isMovingWall = true;
        _movingEndpoints = snappedGroup;
        _wallDragAnchorWorld = endpointHit.worldPos;
        _dragCurrentWorld = endpointHit.worldPos;
        _isDragging = true;
        _selectedWallId = null;
      });
      _repaintOverlay();
      return;
    }

    // Priority 2: Near an existing wall body → move entire segment
    final bodyHit = _findNearestWallBody(localPos, size);
    if (bodyHit != null) {
      final wall = _walls.firstWhere((w) => w.id == bodyHit);
      setState(() {
        _isMovingWall = true;
        _movingEndpoints = [
          _MovingWallEndpoint(
              wallId: wall.id!, isStart: true, originalPos: Offset(wall.x1, wall.y1)),
          _MovingWallEndpoint(
              wallId: wall.id!, isStart: false, originalPos: Offset(wall.x2, wall.y2)),
        ];
        _wallDragAnchorWorld = world;
        _dragCurrentWorld = world;
        _isDragging = true;
        _selectedWallId = null;
      });
      _repaintOverlay();
      return;
    }

    // Priority 3: Empty space → draw new wall
    final snapped = _snapToEndpoint(world, size);
    setState(() {
      _isMovingWall = false;
      _movingEndpoints = [];
      _dragStartWorld = snapped;
      _dragCurrentWorld = snapped;
      _isDragging = false;
      _selectedWallId = null;
    });
    _repaintOverlay();
  }

  void _onWallPanUpdate(DragUpdateDetails details) {
    final renderBox = _repaintKey.currentContext?.findRenderObject();
    if (renderBox == null || renderBox is! RenderBox) return;

    final localPos = renderBox.globalToLocal(details.globalPosition);
    final size = renderBox.size;
    final world = _canvasToWorld(localPos, size);
    if (world == null) return;

    if (_isMovingWall) {
      _dragCurrentWorld = world;
      _repaintOverlay();
      return;
    }

    // New wall drawing
    if (_dragStartWorld == null) return;
    final startCanvas = _worldToCanvas(_dragStartWorld!, size);
    if (startCanvas != null && !_isDragging) {
      if ((localPos - startCanvas).distance > 10) {
        _isDragging = true;
      }
    }

    if (_isDragging) {
      final snappedAngle = _applyAngleSnap(_dragStartWorld!, world);
      final snappedEndpoint = _snapToEndpoint(snappedAngle, size);
      _dragCurrentWorld = snappedEndpoint;
      _repaintOverlay();
    }
  }

  void _onWallPanEnd(DragEndDetails details) {
    if (_isMovingWall) {
      _finishWallMove();
      return;
    }

    // New wall drawing
    if (_dragStartWorld == null) return;
    if (_isDragging && _dragCurrentWorld != null) {
      final wall = WallSegment(
        sessionId: widget.sessionId,
        x1: _dragStartWorld!.dx,
        y1: _dragStartWorld!.dy,
        x2: _dragCurrentWorld!.dx,
        y2: _dragCurrentWorld!.dy,
      );

      ref.read(heatmapDatabaseProvider).addWall(wall).then((id) {
        setState(() {
          _walls.add(WallSegment(
            id: id,
            sessionId: wall.sessionId,
            x1: wall.x1,
            y1: wall.y1,
            x2: wall.x2,
            y2: wall.y2,
          ));
        });
      });
    }

    setState(() {
      _dragStartWorld = null;
      _dragCurrentWorld = null;
      _isDragging = false;
    });
    _repaintOverlay();
  }

  void _finishWallMove() {
    if (_wallDragAnchorWorld == null || _dragCurrentWorld == null) {
      _resetWallMoveState();
      return;
    }

    final delta = _dragCurrentWorld! - _wallDragAnchorWorld!;
    final db = ref.read(heatmapDatabaseProvider);

    // Group endpoints by wallId
    final wallUpdates = <int, Map<String, double>>{};
    for (final ep in _movingEndpoints) {
      final newPos = ep.originalPos + delta;
      wallUpdates.putIfAbsent(ep.wallId, () => {});
      if (ep.isStart) {
        wallUpdates[ep.wallId]!['x1'] = newPos.dx;
        wallUpdates[ep.wallId]!['y1'] = newPos.dy;
      } else {
        wallUpdates[ep.wallId]!['x2'] = newPos.dx;
        wallUpdates[ep.wallId]!['y2'] = newPos.dy;
      }
    }

    // Persist and update in-memory
    for (final entry in wallUpdates.entries) {
      final wallId = entry.key;
      final updates = entry.value;
      db.updateWall(wallId,
        x1: updates['x1'],
        y1: updates['y1'],
        x2: updates['x2'],
        y2: updates['y2'],
      );

      final idx = _walls.indexWhere((w) => w.id == wallId);
      if (idx >= 0) {
        final old = _walls[idx];
        _walls[idx] = WallSegment(
          id: old.id,
          sessionId: old.sessionId,
          x1: updates['x1'] ?? old.x1,
          y1: updates['y1'] ?? old.y1,
          x2: updates['x2'] ?? old.x2,
          y2: updates['y2'] ?? old.y2,
        );
      }
    }

    setState(() => _resetWallMoveState());
    _repaintOverlay();
  }

  void _resetWallMoveState() {
    _isMovingWall = false;
    _movingEndpoints = [];
    _wallDragAnchorWorld = null;
    _dragCurrentWorld = null;
    _isDragging = false;
  }

  // ── Label drag-to-move handlers ──

  void _onLabelPanStart(DragStartDetails details) {
    if (_selectedLabelId == null) return;

    final renderBox = _repaintKey.currentContext?.findRenderObject();
    if (renderBox == null || renderBox is! RenderBox) return;

    final localPos = renderBox.globalToLocal(details.globalPosition);
    final size = renderBox.size;

    // Only start drag if near the selected label
    final label =
        _labels.where((l) => l.id == _selectedLabelId).firstOrNull;
    if (label == null) return;

    final labelCanvas = _worldToCanvas(Offset(label.x, label.y), size);
    if (labelCanvas == null) return;

    if ((localPos - labelCanvas).distance < 40) {
      final world = _canvasToWorld(localPos, size);
      if (world == null) return;
      setState(() {
        _isLabelDragging = true;
        _labelDragWorld = world;
      });
      _repaintOverlay();
    }
  }

  void _onLabelPanUpdate(DragUpdateDetails details) {
    if (!_isLabelDragging) return;

    final renderBox = _repaintKey.currentContext?.findRenderObject();
    if (renderBox == null || renderBox is! RenderBox) return;

    final localPos = renderBox.globalToLocal(details.globalPosition);
    final size = renderBox.size;
    final world = _canvasToWorld(localPos, size);
    if (world == null) return;

    _labelDragWorld = world;
    _repaintOverlay();
  }

  void _onLabelPanEnd(DragEndDetails details) {
    if (!_isLabelDragging || _selectedLabelId == null) {
      _isLabelDragging = false;
      return;
    }

    final newPos = _labelDragWorld;
    if (newPos != null) {
      final id = _selectedLabelId!;
      ref
          .read(heatmapDatabaseProvider)
          .updateLabel(id, x: newPos.dx, y: newPos.dy)
          .then((_) {
        setState(() {
          final idx = _labels.indexWhere((l) => l.id == id);
          if (idx >= 0) {
            final old = _labels[idx];
            _labels[idx] = RoomLabel(
              id: old.id,
              sessionId: old.sessionId,
              x: newPos.dx,
              y: newPos.dy,
              name: old.name,
            );
          }
        });
      });
    }

    setState(() {
      _isLabelDragging = false;
      _labelDragWorld = null;
    });
    _repaintOverlay();
  }

  // ── Tap handler (wall deletion + label placement) ──

  void _onTapUp(TapUpDetails details) {
    final renderBox = _repaintKey.currentContext?.findRenderObject();
    if (renderBox == null || renderBox is! RenderBox) return;

    final localPos = renderBox.globalToLocal(details.globalPosition);
    final size = renderBox.size;

    if (_editMode == _EditMode.label) {
      _handleLabelTapOrSelect(localPos, size);
    } else if (_editMode == _EditMode.wall) {
      _handleWallSelection(localPos, size);
    }
  }

  void _handleWallSelection(Offset canvasPos, Size size) {
    const hitThreshold = 20.0;

    int? closestId;
    double closestDist = double.infinity;

    for (final w in _walls) {
      final p1 = _worldToCanvas(Offset(w.x1, w.y1), size);
      final p2 = _worldToCanvas(Offset(w.x2, w.y2), size);
      if (p1 == null || p2 == null) continue;

      final dist = _distanceToSegment(canvasPos, p1, p2);
      if (dist < hitThreshold && dist < closestDist) {
        closestDist = dist;
        closestId = w.id;
      }
    }

    setState(() => _selectedWallId = closestId);
    _repaintOverlay();
  }

  void _deleteSelectedWall() {
    if (_selectedWallId == null) return;
    final id = _selectedWallId!;
    ref.read(heatmapDatabaseProvider).deleteWall(id).then((_) {
      setState(() {
        _walls.removeWhere((w) => w.id == id);
        _selectedWallId = null;
      });
      _repaintOverlay();
    });
  }

  // ── Coordinate transforms ──

  Offset? _canvasToWorld(Offset canvasPos, Size size) {
    final t = _computeTransform(size);
    if (t == null) return null;
    final worldX = (canvasPos.dx - t.offX) / t.scale;
    final worldY = -(canvasPos.dy - t.offY) / t.scale;
    return Offset(worldX, worldY);
  }

  Offset? _worldToCanvas(Offset world, Size size) {
    final t = _computeTransform(size);
    if (t == null) return null;
    return t.toCanvas(world.dx, world.dy);
  }

  CanvasTransform? _computeTransform(Size size) {
    return CanvasTransform.compute(
      points: _floorPoints,
      grid: _grid,
      size: size,
    );
  }

  // ── Geometry helpers ──

  /// Distance from point P to line segment AB (canvas/pixel coords).
  double _distanceToSegment(Offset p, Offset a, Offset b) {
    final ab = b - a;
    final ap = p - a;
    final abLenSq = ab.dx * ab.dx + ab.dy * ab.dy;
    if (abLenSq < 1e-10) return (p - a).distance;
    final t = ((ap.dx * ab.dx + ap.dy * ab.dy) / abLenSq).clamp(0.0, 1.0);
    final closest = Offset(a.dx + t * ab.dx, a.dy + t * ab.dy);
    return (p - closest).distance;
  }

  /// Apply 90° angle snapping if within 15° of horizontal/vertical.
  Offset _applyAngleSnap(Offset start, Offset rawEnd) {
    final dx = rawEnd.dx - start.dx;
    final dy = rawEnd.dy - start.dy;
    final angle = math.atan2(dy, dx).abs() % (math.pi / 2);
    const snapThreshold = 15 * math.pi / 180;

    if (angle < snapThreshold || (math.pi / 2 - angle) < snapThreshold) {
      if (dx.abs() > dy.abs()) {
        return Offset(rawEnd.dx, start.dy);
      } else {
        return Offset(start.dx, rawEnd.dy);
      }
    }
    return rawEnd;
  }

  /// Snap world position to nearest existing wall endpoint within 20px.
  Offset _snapToEndpoint(Offset world, Size size) {
    final t = _computeTransform(size);
    if (t == null) return world;

    const pixelThreshold = 20.0;
    final worldThreshold = pixelThreshold / t.scale;

    Offset? closest;
    double closestDist = double.infinity;

    for (final w in _walls) {
      for (final ep in [Offset(w.x1, w.y1), Offset(w.x2, w.y2)]) {
        final dist = (world - ep).distance;
        if (dist < worldThreshold && dist < closestDist) {
          closestDist = dist;
          closest = ep;
        }
      }
    }

    return closest ?? world;
  }

  /// Find nearest wall endpoint within pixel threshold. Returns world pos + wall info.
  ({Offset worldPos, int wallId, bool isStart})? _findNearestWallEndpoint(
      Offset canvasPos, Size size,
      {double pixelThreshold = 20.0}) {
    double closestDist = double.infinity;
    ({Offset worldPos, int wallId, bool isStart})? closest;

    for (final w in _walls) {
      if (w.id == null) continue;
      final p1Canvas = _worldToCanvas(Offset(w.x1, w.y1), size);
      final p2Canvas = _worldToCanvas(Offset(w.x2, w.y2), size);
      if (p1Canvas != null) {
        final dist = (canvasPos - p1Canvas).distance;
        if (dist < pixelThreshold && dist < closestDist) {
          closestDist = dist;
          closest = (
            worldPos: Offset(w.x1, w.y1),
            wallId: w.id!,
            isStart: true
          );
        }
      }
      if (p2Canvas != null) {
        final dist = (canvasPos - p2Canvas).distance;
        if (dist < pixelThreshold && dist < closestDist) {
          closestDist = dist;
          closest = (
            worldPos: Offset(w.x2, w.y2),
            wallId: w.id!,
            isStart: false
          );
        }
      }
    }
    return closest;
  }

  /// Find all wall endpoints at [worldPos] within epsilon (snapped group).
  List<_MovingWallEndpoint> _findSnappedEndpoints(Offset worldPos) {
    const epsilon = 0.05;
    final result = <_MovingWallEndpoint>[];

    for (final w in _walls) {
      if (w.id == null) continue;
      if ((Offset(w.x1, w.y1) - worldPos).distance < epsilon) {
        result.add(_MovingWallEndpoint(
          wallId: w.id!,
          isStart: true,
          originalPos: Offset(w.x1, w.y1),
        ));
      }
      if ((Offset(w.x2, w.y2) - worldPos).distance < epsilon) {
        result.add(_MovingWallEndpoint(
          wallId: w.id!,
          isStart: false,
          originalPos: Offset(w.x2, w.y2),
        ));
      }
    }
    return result;
  }

  /// Find nearest wall body (segment, not endpoint) within pixel threshold.
  int? _findNearestWallBody(Offset canvasPos, Size size,
      {double pixelThreshold = 20.0}) {
    double closestDist = double.infinity;
    int? closestId;

    for (final w in _walls) {
      if (w.id == null) continue;
      final p1 = _worldToCanvas(Offset(w.x1, w.y1), size);
      final p2 = _worldToCanvas(Offset(w.x2, w.y2), size);
      if (p1 == null || p2 == null) continue;

      final dist = _distanceToSegment(canvasPos, p1, p2);
      if (dist < pixelThreshold && dist < closestDist) {
        closestDist = dist;
        closestId = w.id;
      }
    }
    return closestId;
  }

  /// Compute wall segments at their displaced positions during a move drag.
  List<WallSegment> _computeMovedWalls() {
    if (!_isMovingWall ||
        _wallDragAnchorWorld == null ||
        _dragCurrentWorld == null) {
      return [];
    }

    final delta = _dragCurrentWorld! - _wallDragAnchorWorld!;
    final affectedWallIds = _movingEndpoints.map((e) => e.wallId).toSet();
    final result = <WallSegment>[];

    for (final wallId in affectedWallIds) {
      final wall = _walls.where((w) => w.id == wallId).firstOrNull;
      if (wall == null) continue;
      var newX1 = wall.x1, newY1 = wall.y1, newX2 = wall.x2, newY2 = wall.y2;

      for (final ep in _movingEndpoints.where((e) => e.wallId == wallId)) {
        final newPos = ep.originalPos + delta;
        if (ep.isStart) {
          newX1 = newPos.dx;
          newY1 = newPos.dy;
        } else {
          newX2 = newPos.dx;
          newY2 = newPos.dy;
        }
      }

      result.add(WallSegment(
        id: wallId,
        sessionId: wall.sessionId,
        x1: newX1,
        y1: newY1,
        x2: newX2,
        y2: newY2,
      ));
    }
    return result;
  }

  // ── Label tap / select / create ──

  void _handleLabelTapOrSelect(Offset canvasPos, Size size) {
    final nearId = _findNearestLabel(canvasPos, size);

    if (nearId != null) {
      // Tapped on a label
      if (_selectedLabelId == nearId) {
        // Tap same label → deselect
        setState(() => _selectedLabelId = null);
      } else {
        // Select this label
        setState(() => _selectedLabelId = nearId);
      }
      _repaintOverlay();
    } else {
      // Tapped empty area
      if (_selectedLabelId != null) {
        // Deselect current label
        setState(() => _selectedLabelId = null);
        _repaintOverlay();
      } else {
        // Create new label
        final world = _canvasToWorld(canvasPos, size);
        if (world != null) _createNewLabel(world);
      }
    }
  }

  int? _findNearestLabel(Offset canvasPos, Size size) {
    const hitThreshold = 30.0;
    int? closestId;
    double closestDist = double.infinity;

    for (final l in _labels) {
      final lCanvas = _worldToCanvas(Offset(l.x, l.y), size);
      if (lCanvas == null) continue;
      final dist = (canvasPos - lCanvas).distance;
      if (dist < hitThreshold && dist < closestDist) {
        closestDist = dist;
        closestId = l.id;
      }
    }
    return closestId;
  }

  Future<void> _createNewLabel(Offset world) async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: const Text('Room Name'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration:
              const InputDecoration(hintText: 'e.g. Kitchen, Bedroom'),
          onSubmitted: (v) => Navigator.pop(dCtx, v),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dCtx),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(dCtx, controller.text),
              child: const Text('Add')),
        ],
      ),
    );

    if (name != null && name.trim().isNotEmpty) {
      final label = RoomLabel(
        sessionId: widget.sessionId,
        x: world.dx,
        y: world.dy,
        name: name.trim(),
      );
      final id = await ref.read(heatmapDatabaseProvider).addLabel(label);
      setState(() {
        _labels.add(RoomLabel(
          id: id,
          sessionId: label.sessionId,
          x: label.x,
          y: label.y,
          name: label.name,
        ));
      });
    }
  }

  Future<void> _renameSelectedLabel() async {
    if (_selectedLabelId == null) return;
    final label =
        _labels.where((l) => l.id == _selectedLabelId).firstOrNull;
    if (label == null) return;

    final controller = TextEditingController(text: label.name);
    final newName = await showDialog<String>(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: const Text('Rename Label'),
        content: TextField(
          controller: controller,
          autofocus: true,
          onSubmitted: (v) => Navigator.pop(dCtx, v),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dCtx),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(dCtx, controller.text),
              child: const Text('Save')),
        ],
      ),
    );

    if (newName != null && newName.trim().isNotEmpty) {
      final id = _selectedLabelId!;
      await ref
          .read(heatmapDatabaseProvider)
          .updateLabel(id, name: newName.trim());
      setState(() {
        final idx = _labels.indexWhere((l) => l.id == id);
        if (idx >= 0) {
          final old = _labels[idx];
          _labels[idx] = RoomLabel(
            id: old.id,
            sessionId: old.sessionId,
            x: old.x,
            y: old.y,
            name: newName.trim(),
          );
        }
      });
    }
  }

  void _deleteSelectedLabel() {
    if (_selectedLabelId == null) return;
    final id = _selectedLabelId!;
    ref.read(heatmapDatabaseProvider).deleteLabel(id).then((_) {
      setState(() {
        _labels.removeWhere((l) => l.id == id);
        _selectedLabelId = null;
      });
      _repaintOverlay();
    });
  }

  void _clearEditState() {
    _dragStartWorld = null;
    _dragCurrentWorld = null;
    _isDragging = false;
    _selectedWallId = null;
    _isMovingWall = false;
    _movingEndpoints = [];
    _wallDragAnchorWorld = null;
    _selectedLabelId = null;
    _labelDragWorld = null;
    _isLabelDragging = false;
  }

  // ── Session rename ──

  Future<void> _onRename() async {
    final controller = TextEditingController(text: _session!.name);
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename Survey'),
        content: TextField(
          controller: controller,
          autofocus: true,
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, controller.text),
              child: const Text('Save')),
        ],
      ),
    );

    if (newName != null && newName.trim().isNotEmpty) {
      await ref
          .read(heatmapDatabaseProvider)
          .renameSession(widget.sessionId, newName.trim());
      ref.read(heatmapSessionsProvider.notifier).load();
      setState(() {
        _session = _session!.copyWith(name: newName.trim());
      });
    }
  }

  // ── PNG export ──

  Future<void> _exportPng() async {
    try {
      final boundary = _repaintKey.currentContext?.findRenderObject();
      if (boundary == null || boundary is! RenderRepaintBoundary) return;

      final image = await boundary.toImage(pixelRatio: 3.0);
      final byteData =
          await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return;

      final dir = await getTemporaryDirectory();
      final filePath =
          '${dir.path}/heatmap_${DateTime.now().millisecondsSinceEpoch}.png';
      final file = File(filePath);
      await file.writeAsBytes(byteData.buffer.asUint8List());

      await Share.shareXFiles([XFile(file.path)],
          text: 'WiFi Heatmap: ${_session!.name}');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Export failed: $e')),
        );
      }
    }
  }
}

// ── Reusable widgets ──

class _ViewModeToggle extends StatelessWidget {
  final _ViewMode value;
  final ValueChanged<_ViewMode> onChanged;

  const _ViewModeToggle({required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 30,
      decoration: BoxDecoration(
        color: const Color(0xFFF5F5F7),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Chip('Path', value == _ViewMode.path,
              () => onChanged(_ViewMode.path)),
          _Chip('Heatmap', value == _ViewMode.heatmap,
              () => onChanged(_ViewMode.heatmap)),
          _Chip('Both', value == _ViewMode.both,
              () => onChanged(_ViewMode.both)),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _Chip(this.label, this.selected, this.onTap);

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: selected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 3,
                    offset: const Offset(0, 1),
                  ),
                ]
              : null,
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: selected
                ? const Color(0xFF0099FF)
                : const Color(0xFF1A1A2E).withValues(alpha: 0.35),
          ),
        ),
      ),
    );
  }
}

class _EditButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _EditButton({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: active ? const Color(0xFF0099FF) : const Color(0xFFF5F5F7),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon,
                size: 14,
                color: active
                    ? Colors.white
                    : const Color(0xFF1A1A2E).withValues(alpha: 0.4)),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: active
                    ? Colors.white
                    : const Color(0xFF1A1A2E).withValues(alpha: 0.4),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GradientLegend extends StatelessWidget {
  const _GradientLegend();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        children: [
          Container(
            height: 10,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(5),
              gradient: const LinearGradient(
                colors: [
                  Color(0xFFFF5252),
                  Color(0xFFFF9100),
                  Color(0xFF00C853),
                ],
              ),
            ),
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '-90 dBm',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w500,
                  color: const Color(0xFF1A1A2E).withValues(alpha: 0.4),
                ),
              ),
              Text(
                'Signal Strength',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF1A1A2E).withValues(alpha: 0.5),
                ),
              ),
              Text(
                '-30 dBm',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w500,
                  color: const Color(0xFF1A1A2E).withValues(alpha: 0.4),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MovingWallEndpoint {
  final int wallId;
  final bool isStart;
  final Offset originalPos;

  const _MovingWallEndpoint({
    required this.wallId,
    required this.isStart,
    required this.originalPos,
  });
}

class _Stat extends StatelessWidget {
  final String label;
  final String value;
  final Color? color;

  const _Stat({required this.label, required this.value, this.color});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: color ?? const Color(0xFF1A1A2E),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w500,
            color: const Color(0xFF1A1A2E).withValues(alpha: 0.4),
          ),
        ),
      ],
    );
  }
}
