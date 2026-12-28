import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../data/models/heatmap_session.dart';
import '../data/models/router_spot.dart';
import '../data/models/survey_floor.dart';
import '../providers/heatmap_providers.dart';
import 'rooms_screen.dart';
import 'survey_screen.dart';
import 'widgets/floor_painter.dart' show mapInk;
import 'widgets/map_dialogs.dart';
import 'widgets/plan_picture.dart';
import 'widgets/survey_parts.dart';
import 'widgets/survey_texts.dart';

/// One map: its rooms, and its surveys. Every survey starts here.
class MapScreen extends ConsumerStatefulWidget {
  final String mapId;

  /// Whether the map was just made. It then begins with adding the rooms.
  final bool isNew;

  const MapScreen({super.key, required this.mapId, this.isNew = false});

  @override
  ConsumerState<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends ConsumerState<MapScreen> {
  /// Messages of this screen only, so that none covers a survey.
  final _messages = GlobalKey<ScaffoldMessengerState>();

  /// Whether another screen is open or on its way.
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (widget.isNew) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _editRooms());
    }
  }

  /// Show another screen. One at a time, also after a double tap.
  Future<void> _open(Widget screen) async {
    final open = ref.read(surveyOpenProvider.notifier);
    _messages.currentState?.clearSnackBars();
    open.state = true;
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => screen));
    open.state = false;
  }

  void _say(String text) {
    _messages.currentState?.showSnackBar(SnackBar(
      content: Text(text),
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 3),
      backgroundColor: mapInk,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ));
  }

  Future<void> _editRooms() async {
    if (_busy || !mounted) return;
    _busy = true;
    await _open(RoomsScreen(mapId: widget.mapId));
    _busy = false;
    if (!mounted) return;
    refreshMaps(ref);
    final entry = await ref.read(mapProvider(widget.mapId).future);
    if (!mounted || entry == null) return;
    if (entry.hasPlan) {
      _say('${entry.map.name} is saved.');
    } else if (widget.isNew) {
      // Nobody wants a new map that stayed empty.
      await ref.read(heatmapDatabaseProvider).deleteMap(widget.mapId);
      if (mounted) _close();
    }
  }

  /// Leave a map that does not exist anymore.
  void _close() {
    ref.invalidate(mapsProvider);
    Navigator.pop(context);
  }

  Future<void> _newSurvey() async {
    if (_busy) return;
    _busy = true;
    final db = ref.read(heatmapDatabaseProvider);
    final last = (await db.getSessions(widget.mapId)).firstOrNull;
    // Most routers never move.
    final routers =
        last == null ? const <RouterSpot>[] : await db.getRouters(last.id);
    final session = HeatmapSession(
      id: const Uuid().v4(),
      mapId: widget.mapId,
      createdAt: DateTime.now(),
    );
    await db.createSession(session, routers: routers);
    _busy = false;
    if (!mounted) return;
    await _openSurvey(
      session.id,
      // Once for every map.
      asksForRouter: routers.isEmpty && !(last?.knowsRouters ?? false),
    );
  }

  Future<void> _openSurvey(
    String id, {
    bool viewing = false,
    bool asksForRouter = false,
  }) async {
    if (_busy) return;
    _busy = true;
    final db = ref.read(heatmapDatabaseProvider);
    final before = await db.getPoints(id);
    if (!mounted) return;
    await _open(SurveyScreen(
      mapId: widget.mapId,
      sessionId: id,
      viewing: viewing,
      asksForRouter: asksForRouter,
    ));
    _busy = false;

    final points = await db.getPoints(id);
    // One without readings is not kept.
    if (points.isEmpty) await db.deleteSession(id);
    if (!mounted) return;
    refreshMaps(ref);
    if (points.isNotEmpty && points.length != before.length) {
      _say('The survey is saved.');
    }
  }

  Future<void> _showMenu(MapEntry entry) async {
    final deleted = await showMapMenu(context, ref, entry);
    if (deleted && mounted) _close();
  }

  @override
  Widget build(BuildContext context) {
    final loaded = ref.watch(mapProvider(widget.mapId));
    final surveys = ref.watch(surveysProvider(widget.mapId)).valueOrNull;
    final entry = loaded.valueOrNull;
    if (entry == null) {
      return loaded.isLoading
          ? const LoadingScreen()
          : const MissingScreen('This map does not exist');
    }

    return ScaffoldMessenger(
      key: _messages,
      child: Scaffold(
        backgroundColor: Colors.white,
        bottomNavigationBar: _BottomButton(
          entry.hasPlan
              ? GuideAction('New survey', _newSurvey, main: true)
              : GuideAction('Add rooms', _editRooms, main: true),
        ),
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              ScreenHeader(
                entry.map.name,
                trailing: IconButton(
                  onPressed: () => _showMenu(entry),
                  tooltip: 'Rename or delete this map',
                  constraints:
                      const BoxConstraints.tightFor(width: 48, height: 52),
                  icon: const Icon(Icons.more_vert_rounded,
                      size: 22, color: quietInk),
                ),
              ),
              Expanded(
                child: ColoredBox(
                  color: const Color(0xFFF5F5F7),
                  child: Scrollbar(
                    child: ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: 1 + (surveys?.length ?? 0),
                      itemBuilder: (context, i) => i == 0
                          ? _Top(
                              entry: entry,
                              isMeasured: surveys?.isNotEmpty ?? true,
                              onEdit: _editRooms,
                            )
                          : _SurveyRow(
                              entry: entry,
                              surveys: surveys!,
                              index: i - 1,
                              onTap: () => _openSurvey(
                                  surveys[i - 1].session.id,
                                  viewing: true),
                            ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BottomButton extends StatelessWidget {
  final GuideAction action;
  const _BottomButton(this.action);

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Color(0xFFE3E5EC))),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
          child: SizedBox(
            width: double.infinity,
            child: PanelButton(action, height: 52),
          ),
        ),
      ),
    );
  }
}

const _sectionStyle = TextStyle(
  fontSize: 17,
  height: 1.3,
  fontWeight: FontWeight.w700,
  color: mapInk,
);

/// The rooms, and the title of the surveys below them.
class _Top extends StatelessWidget {
  final MapEntry entry;
  final bool isMeasured;
  final VoidCallback onEdit;

  const _Top({
    required this.entry,
    required this.isMeasured,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Rooms', style: _sectionStyle),
                Text(mapSizeText(entry), style: cardTextStyle),
              ],
            ),
            if (entry.hasPlan)
              PanelButton(GuideAction('Edit rooms', onEdit), height: 44),
          ],
        ),
        if (entry.hasPlan) ...[
          const SizedBox(height: 10),
          _Floors(entry),
        ],
        const SizedBox(height: 22),
        const Text('Surveys', style: _sectionStyle),
        const SizedBox(height: 8),
        if (!isMeasured)
          Text(
            entry.hasPlan
                ? 'None yet. Start one to see where your WiFi is strong and '
                    'where it isn\'t.'
                : 'None yet. Add your rooms first.',
            style:
                const TextStyle(fontSize: 15, height: 1.4, color: quietInk),
          ),
      ],
    );
  }
}

/// A small picture of every floor. One alone gets the whole width.
class _Floors extends StatelessWidget {
  final MapEntry entry;
  const _Floors(this.entry);

  @override
  Widget build(BuildContext context) {
    final floors = entry.floors;
    if (floors.length == 1) return _tile(floors.single, double.infinity);
    final textScale = MediaQuery.textScalerOf(context).scale(13) / 13;
    final width = 132 * math.min<double>(textScale, 1.5);
    return BarScroll(
      direction: Axis.horizontal,
      // Space for the bar.
      padding: const EdgeInsets.only(bottom: 10),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, floor) in floors.indexed) ...[
              if (i > 0) const SizedBox(width: 10),
              _tile(floor, width),
            ],
          ],
        ),
      ),
    );
  }

  Widget _tile(SurveyFloor floor, double width) => SizedBox(
        width: width,
        child: WhiteCard(
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PlanPicture(
                  floor: floor.level,
                  rooms: entry.rooms,
                  oldWalls: entry.oldWalls,
                  height: 116,
                ),
                const SizedBox(height: 6),
                Text(
                  floor.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    height: 1.3,
                    fontWeight: FontWeight.w600,
                    color: mapInk,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

class _SurveyRow extends StatelessWidget {
  final MapEntry entry;
  final List<SurveyEntry> surveys;
  final int index;
  final VoidCallback onTap;

  const _SurveyRow({
    required this.entry,
    required this.surveys,
    required this.index,
    required this.onTap,
  });

  /// The day, and the time too when there were several on that day.
  String _when(BuildContext context) {
    final at = surveys[index].session.createdAt;
    final day = onOneLine(
        context, dayText(at, today: index == 0 ? 'today' : 'Today'));
    final several = surveys
        .where((survey) => isSameDay(survey.session.createdAt, at))
        .skip(1)
        .isNotEmpty;
    return several
        ? '$day, ${onOneLine(context, timeText(context, at))}'
        : day;
  }

  @override
  Widget build(BuildContext context) {
    final (session: _, :points, :result) = surveys[index];
    final isLast = index == 0;
    final weakest = result.weakest;
    final size = isLast ? 84.0 : 56.0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: WhiteCard(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Row(
            children: [
              PlanPicture(
                floor: pictureFloor(entry.rooms, points),
                rooms: entry.rooms,
                points: points,
                oldWalls: entry.oldWalls,
                width: size,
                height: size,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${isLast ? 'Last survey, ' : ''}${_when(context)}',
                      style: cardTitleStyle,
                    ),
                    Text(progressText(result), style: cardTextStyle),
                    if (weakest != null)
                      Text(
                        '${weakestText(result, short: true)}, '
                        '${onOneLine(context, signalText(weakest))}',
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: cardTextStyle,
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              const Icon(Icons.chevron_right_rounded,
                  size: 22, color: quietInk),
            ],
          ),
        ),
      ),
    );
  }
}
