import 'package:material_ui/material_ui.dart';

import '../../data/models/heatmap_point.dart';
import '../../data/models/room.dart';
import '../../data/services/survey_guide.dart';

String roomsText(int count) => count == 1 ? '1 room' : '$count rooms';
String floorsText(int count) => count == 1 ? '1 floor' : '$count floors';
String spotsText(int count) => count == 1 ? '1 spot' : '$count spots';

String nameOf(Room room) =>
    room.name.isEmpty ? 'Room without a name' : room.name;

/// How far a survey is, like "5 of 7 rooms measured".
String progressText(SurveyResult result) {
  // Maps from before version 1.1 can be without rooms.
  if (result.rooms == 0) return '${spotsText(result.spots)} measured';
  return result.isComplete
      ? 'Every room measured'
      : '${result.measuredRooms} of ${roomsText(result.rooms)} measured';
}

/// Where the signal is the weakest, like "Weakest spot: Bedroom". A list has
/// the shorter "Weakest: Bedroom".
String weakestText(SurveyResult result, {bool short = false}) {
  final start = short ? 'Weakest' : 'Weakest spot';
  return switch (result) {
    SurveyResult(rooms: 0) => 'Weakest spot',
    SurveyResult(weakestRoom: final room?) => '$start: ${nameOf(room)}',
    _ => '$start: outside your rooms',
  };
}

/// Never split over two lines, like "-79" at the end of one and "dBm" below.
String unbroken(String text) => text.replaceAll(' ', '\u00A0');

String signalText(HeatmapPoint point) =>
    unbroken(point.connected ? '${point.rssi} dBm' : 'no WiFi');

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

bool isSameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// A day like "21 Dec 2026", or [today] when it is.
String dayText(DateTime at, {String today = 'today'}) =>
    isSameDay(at, DateTime.now())
        ? today
        : unbroken('${at.day} ${_months[at.month - 1]} ${at.year}');

/// The time of a day the way the phone shows it, like "14:05" or "2:05 PM".
String timeText(BuildContext context, DateTime at) =>
    unbroken(MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(at),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    ));
