import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/models/survey_floor.dart';
import 'floor_painter.dart';
import 'signal_color.dart';

/// Ask a question with a few answers: label, value, and whether the answer
/// takes something away. Null when it was dismissed.
Future<T?> choose<T>(
  BuildContext context, {
  required String title,
  String? text,
  required List<(String, T, bool)> options,
}) {
  return showDialog<T>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: text == null ? null : Text(text),
      actions: [
        for (final (label, value, takesAway) in options)
          TextButton(
            onPressed: () => Navigator.pop(context, value),
            child: Text(
              label,
              style: takesAway ? const TextStyle(color: signalWeak) : null,
            ),
          ),
      ],
    ),
  );
}

/// The floors of a home. A tap on the one that is shown changes it.
class FloorTabs extends StatelessWidget {
  final List<SurveyFloor> floors;
  final int selected;
  final ValueChanged<SurveyFloor> onSelected;
  final ValueChanged<SurveyFloor> onEdit;
  final VoidCallback onAdd;

  const FloorTabs({
    super.key,
    required this.floors,
    required this.selected,
    required this.onSelected,
    required this.onEdit,
    required this.onAdd,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
        children: [
          for (final floor in floors)
            floor.level == selected
                ? _Tab(
                    label: floor.name,
                    icon: Icons.edit_rounded,
                    selected: true,
                    onTap: () => onEdit(floor),
                  )
                : _Tab(label: floor.name, onTap: () => onSelected(floor)),
          _Tab(label: 'Add floor', icon: Icons.add_rounded, onTap: onAdd),
        ],
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  final String label;
  final bool selected;
  final IconData? icon;
  final VoidCallback onTap;

  const _Tab({
    required this.label,
    required this.onTap,
    this.selected = false,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final color = selected ? mapBlue : mapInk.withValues(alpha: 0.6);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        alignment: Alignment.center,
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: selected
              ? mapBlue.withValues(alpha: 0.1)
              : const Color(0xFFF5F5F7),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
            if (icon != null) ...[
              const SizedBox(width: 6),
              Icon(icon, size: 14, color: color),
            ],
          ],
        ),
      ),
    );
  }
}

class ModeButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const ModeButton({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = selected ? Colors.white : mapBlue;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 48,
        decoration: BoxDecoration(
          color: selected ? mapBlue : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: mapBlue.withValues(alpha: 0.4)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// What to do next.
class PanelHint extends StatelessWidget {
  final String title;
  final String text;
  const PanelHint(this.title, this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: mapInk,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13,
            height: 1.35,
            color: mapInk.withValues(alpha: 0.6),
          ),
        ),
      ],
    );
  }
}

/// Something that is selected, and what can be done with it.
class PanelSelection extends StatelessWidget {
  final String title;
  final String? detail;

  /// Shown as a dot in front of the title.
  final Color? color;

  /// Label, action, and whether it takes something away.
  final List<(String, VoidCallback, bool)> actions;

  const PanelSelection({
    super.key,
    required this.title,
    this.detail,
    this.color,
    required this.actions,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        if (color != null) ...[
          Container(
            width: 14,
            height: 14,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: mapInk,
                ),
              ),
              if (detail != null)
                Text(
                  detail!,
                  style: TextStyle(
                    fontSize: 13,
                    color: mapInk.withValues(alpha: 0.6),
                  ),
                ),
            ],
          ),
        ),
        for (final (label, onTap, takesAway) in actions)
          TextButton(
            onPressed: onTap,
            style: TextButton.styleFrom(
              foregroundColor: takesAway ? signalWeak : mapBlue,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              textStyle: const TextStyle(
                fontFamily: appFontFamily,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
            child: Text(label),
          ),
      ],
    );
  }
}

/// What the colors mean, and a line of text.
class PanelLegend extends StatelessWidget {
  final String text;
  const PanelLegend(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    final small = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w500,
      color: mapInk.withValues(alpha: 0.6),
    );
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Row(
          children: [
            Text('-90', style: small),
            const SizedBox(width: 8),
            Expanded(
              child: Container(
                height: 8,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(4),
                  gradient: const LinearGradient(
                    colors: [signalWeak, signalMiddle, signalStrong],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text('-30 dBm', style: small),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          text,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: mapInk,
          ),
        ),
      ],
    );
  }
}
