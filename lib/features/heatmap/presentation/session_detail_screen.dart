import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import 'package:path_provider/path_provider.dart';

import '../data/models/heatmap_point.dart';
import '../data/models/heatmap_session.dart';
import '../data/models/room_label.dart';
import '../data/models/wall_segment.dart';
import '../data/services/idw_service.dart';
import '../../../core/platform/platform_capabilities.dart';
import '../providers/heatmap_providers.dart';
import 'widgets/floor_card_selector.dart';
import 'widgets/heatmap_painter.dart';
import 'widgets/signal_color.dart';
import 'widgets/survey_image.dart';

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
  IdwGrid _grid = IdwGrid.empty();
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

  /// The map before zooming. Touches are converted to its coordinates.
  final _mapKey = GlobalKey();

  /// Zoom and position of the map. Kept while walls and labels are edited.
  final _zoom = TransformationController();

  static const _idw = IdwService();

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _overlayNotifier.dispose();
    _zoom.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    final db = ref.read(heatmapDatabaseProvider);
    final session = await db.getSession(widget.sessionId);
    var points = await db.getPoints(widget.sessionId);
    final walls = await db.getWalls(widget.sessionId);
    final labels = await db.getLabels(widget.sessionId);

    // Without multi-floor there is no way to switch floors, so every reading
    // belongs on the one map. Older surveys have readings marked as another
    // floor.
    if (!PlatformCapabilities.enableMultiFloor) {
      points = [for (final p in points) p.copyWith(floor: 0)];
    }
    final floors = points.map((p) => p.floor).toSet().toList()..sort();
    if (floors.isEmpty) floors.add(0);
    final grid = _idw
        .compute(points.where((p) => p.floor == floors.first).toList());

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
      _grid = _idw.compute(floorPts);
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

    // Precompute per-floor stats for the stacked card selector.
    final floorStatsMap = <int, FloorStats>{};
    for (final f in _availableFloors) {
      final pts = _points.where((p) => p.floor == f).toList();
      if (pts.isEmpty) {
        floorStatsMap[f] = const FloorStats(
            pointCount: 0, avgRssi: 0, minRssi: 0, maxRssi: 0);
      } else {
        final rssiVals = pts.map((p) => p.rssi).toList();
        floorStatsMap[f] = FloorStats(
          pointCount: pts.length,
          avgRssi: (rssiVals.reduce((a, b) => a + b) / rssiVals.length).round(),
          minRssi: rssiVals.reduce((a, b) => a < b ? a : b),
          maxRssi: rssiVals.reduce((a, b) => a > b ? a : b),
        );
      }
    }

    final fp = _floorPoints;
    final rssiValues = [
      for (final p in fp)
        if (p.connected) p.rssi,
    ];
    final hasSignal = rssiValues.isNotEmpty;
    final lostConnection = rssiValues.length < fp.length;
    final best = hasSignal ? '${rssiValues.reduce(math.max)} dBm' : '--';
    final average = hasSignal
        ? '${(rssiValues.reduce((a, b) => a + b) / rssiValues.length).round()} dBm'
        : '--';
    final worst = lostConnection
        ? 'No WiFi'
        : hasSignal
            ? '${rssiValues.reduce(math.min)} dBm'
            : '--';
    final deadZones = fp.where(isDeadZone).length;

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
                        onTap: fp.isEmpty ? null : _exportPng,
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
                          value: best,
                          color: const Color(0xFF00C853)),
                      _Stat(
                          label: 'Avg',
                          value: average,
                          color: const Color(0xFFFF9100)),
                      _Stat(
                          label: 'Worst',
                          value: worst,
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
                  // Floor selector (if multi-floor and feature enabled)
                  if (PlatformCapabilities.enableMultiFloor && _availableFloors.length > 1) ...[
                    const SizedBox(height: 10),
                    FloorCardSelector(
                      floors: _availableFloors,
                      selectedFloor: _selectedFloor,
                      floorStats: floorStatsMap,
                      onFloorSelected: _switchFloor,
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
                  child: fp.isEmpty
                      ? Center(
                          child: Text(
                            'No readings in this survey',
                            style: TextStyle(
                              fontSize: 13,
                              color: const Color(0xFF1A1A2E)
                                  .withValues(alpha: 0.5),
                            ),
                          ),
                        )
                      : _buildMap(),
                ),
              ),
            ),

            // The legend and the edit tools share one place, so the map keeps
            // its size when editing begins.
            SizedBox(
              height: 52,
              child: switch (_editMode) {
                _EditMode.none => const _GradientLegend(),
                _EditMode.wall => _buildWallTools(),
                _EditMode.label => _buildLabelTools(),
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWallTools() {
    if (_selectedWallId == null) {
      return const _EditHint(
          'Drag to draw \u2022 Drag wall to move \u2022 Tap to select');
    }
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Text(
          'Wall selected',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: Color(0xFFFF5252),
          ),
        ),
        _ToolButton(
          label: 'Delete',
          color: const Color(0xFFFF5252),
          onTap: _deleteSelectedWall,
        ),
        _ToolButton(
          label: 'Cancel',
          onTap: () {
            setState(() => _selectedWallId = null);
            _repaintOverlay();
          },
        ),
      ],
    );
  }

  Widget _buildLabelTools() {
    if (_selectedLabelId == null) {
      return const _EditHint('Tap to place label \u2022 Tap label to edit');
    }
    final name =
        _labels.where((l) => l.id == _selectedLabelId).firstOrNull?.name;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Flexible(
          child: Text(
            name ?? 'Label',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Color(0xFF0099FF),
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        _ToolButton(
          label: 'Rename',
          color: const Color(0xFF0099FF),
          onTap: _renameSelectedLabel,
        ),
        _ToolButton(
          label: 'Delete',
          color: const Color(0xFFFF5252),
          onTap: _deleteSelectedLabel,
        ),
        _ToolButton(
          label: 'Cancel',
          onTap: () {
            setState(() => _selectedLabelId = null);
            _repaintOverlay();
          },
        ),
      ],
    );
  }

  Widget _buildMap() {
    final editing = _editMode != _EditMode.none;
    return InteractiveViewer(
      transformationController: _zoom,
      minScale: 1,
      maxScale: 5,
      // While editing, a finger draws or moves instead of panning the map.
      panEnabled: !editing,
      scaleEnabled: !editing,
      child: GestureDetector(
        key: _mapKey,
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: DragStartBehavior.down,
        onPanStart: editing ? _onPanStart : null,
        onPanUpdate: editing ? _onPanUpdate : null,
        onPanEnd: editing ? _onPanEnd : null,
        onTapUp: editing ? _onTapUp : null,
        child: Stack(
          fit: StackFit.expand,
          children: [
            RepaintBoundary(child: CustomPaint(painter: _buildPainter())),
            if (editing) CustomPaint(painter: _buildOverlayPainter()),
          ],
        ),
      ),
    );
  }

  HeatmapPainter _buildPainter() {
    final fp = _floorPoints;
    final hidingLabelId = _isLabelDragging ? _selectedLabelId : null;
    final hidingWallIds = _isMovingWall
        ? _movingEndpoints.map((e) => e.wallId).toSet()
        : null;

    return HeatmapPainter(
      grid: _grid,
      points: fp,
      walls: _walls,
      labels: _labels,
      showHeatmap: _viewMode != _ViewMode.path,
      showPath: _viewMode != _ViewMode.heatmap,
      colorPath: _viewMode == _ViewMode.path,
      opacity: _viewMode == _ViewMode.both ? 0.45 : 0.55,
      draggingLabelId: hidingLabelId,
      hiddenWallIds: hidingWallIds,
    );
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
      final renderBox = _mapKey.currentContext?.findRenderObject();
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
    final renderBox = _mapKey.currentContext?.findRenderObject();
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
    final renderBox = _mapKey.currentContext?.findRenderObject();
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
      if ((localPos - startCanvas).distance > _touch(10)) {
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
        if (!mounted) return;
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

    final renderBox = _mapKey.currentContext?.findRenderObject();
    if (renderBox == null || renderBox is! RenderBox) return;

    final localPos = renderBox.globalToLocal(details.globalPosition);
    final size = renderBox.size;

    // Only start drag if near the selected label
    final label =
        _labels.where((l) => l.id == _selectedLabelId).firstOrNull;
    if (label == null) return;

    final labelCanvas = _worldToCanvas(Offset(label.x, label.y), size);
    if (labelCanvas == null) return;

    if ((localPos - labelCanvas).distance < _touch(40)) {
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

    final renderBox = _mapKey.currentContext?.findRenderObject();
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
        if (!mounted) return;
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
    final renderBox = _mapKey.currentContext?.findRenderObject();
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
    final hitThreshold = _touch(20);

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
      if (!mounted) return;
      setState(() {
        _walls.removeWhere((w) => w.id == id);
        _selectedWallId = null;
      });
      _repaintOverlay();
    });
  }

  // ── Coordinate transforms ──

  Offset? _canvasToWorld(Offset canvasPos, Size size) =>
      _computeTransform(size)?.toWorld(canvasPos);

  Offset? _worldToCanvas(Offset world, Size size) =>
      _computeTransform(size)?.toCanvas(world.dx, world.dy);

  CanvasTransform? _computeTransform(Size size) =>
      CanvasTransform.compute(grid: _grid, size: size);

  /// Convert a length on the screen to a length on the zoomed map, so that a
  /// finger is equally precise at every zoom.
  double _touch(double screenPixels) =>
      screenPixels / _zoom.value.getMaxScaleOnAxis();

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

    final worldThreshold = _touch(20) / t.scale;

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
      Offset canvasPos, Size size) {
    final pixelThreshold = _touch(20);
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
  int? _findNearestWallBody(Offset canvasPos, Size size) {
    final pixelThreshold = _touch(20);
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
    final hitThreshold = _touch(30);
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

    if (!mounted) return;
    if (name != null && name.trim().isNotEmpty) {
      final label = RoomLabel(
        sessionId: widget.sessionId,
        x: world.dx,
        y: world.dy,
        name: name.trim(),
      );
      final id = await ref.read(heatmapDatabaseProvider).addLabel(label);
      if (!mounted) return;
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

    if (!mounted) return;
    if (newName != null && newName.trim().isNotEmpty) {
      final id = label.id!;
      await ref
          .read(heatmapDatabaseProvider)
          .updateLabel(id, name: newName.trim());
      if (!mounted) return;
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
      if (!mounted) return;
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

    if (!mounted) return;
    if (newName != null && newName.trim().isNotEmpty) {
      await ref
          .read(heatmapDatabaseProvider)
          .renameSession(widget.sessionId, newName.trim());
      if (!mounted) return;
      ref.read(heatmapSessionsProvider.notifier).load();
      setState(() {
        _session = _session!.copyWith(name: newName.trim());
      });
    }
  }

  // ── PNG export ──

  Future<void> _exportPng() async {
    final session = _session!;
    try {
      final image = await renderSurveyImage(
        title: session.name,
        createdAt: session.createdAt,
        painter: _buildPainter(),
      );
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (byteData == null) return;

      final dir = await getTemporaryDirectory();
      final file = File(
          '${dir.path}/heatmap_${DateTime.now().millisecondsSinceEpoch}.png');
      await file.writeAsBytes(byteData.buffer.asUint8List());

      await Share.shareXFiles([XFile(file.path)],
          text: 'WiFi Heatmap: ${session.name}');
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

class _EditHint extends StatelessWidget {
  final String text;
  const _EditHint(this.text);

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: const Color(0xFF1A1A2E).withValues(alpha: 0.5),
        ),
      ),
    );
  }
}

/// A small button below the map. The area around it can be tapped too.
class _ToolButton extends StatelessWidget {
  final String label;

  /// Background. Null makes it a plain text button.
  final Color? color;
  final VoidCallback onTap;

  const _ToolButton({required this.label, required this.onTap, this.color});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 11, 0, 11),
        child: Container(
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: color == null
                  ? const Color(0xFF1A1A2E).withValues(alpha: 0.5)
                  : Colors.white,
            ),
          ),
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
