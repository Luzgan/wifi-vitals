import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import 'floor_painter.dart';
import 'signal_color.dart';

/// The blue of buttons and marked tabs. Darker than [mapBlue], so that text
/// can be read on it.
const actionBlue = Color(0xFF007ACC);
const quietInk = Color(0xFF5B6172);
const _line = Color(0xFFE3E5EC);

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
      scrollable: true,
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

/// The two things to do on a plan, as tabs.
class SurveyTabs extends StatelessWidget {
  final bool drawing;
  final ValueChanged<bool> onChanged;
  const SurveyTabs({super.key, required this.drawing, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: _line)),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _tab('Rooms', selected: drawing, onTap: () => onChanged(true)),
            _tab('Measure', selected: !drawing, onTap: () => onChanged(false)),
          ],
        ),
      ),
    );
  }

  Widget _tab(
    String label, {
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: Semantics(
        selected: selected,
        button: true,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            alignment: Alignment.center,
            padding: const EdgeInsets.fromLTRB(6, 8, 6, 5),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  width: 3,
                  color: selected ? mapBlue : Colors.transparent,
                ),
              ),
            ),
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: selected ? actionBlue : quietInk,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The floor on the screen, with arrows to the ones above and below.
///
/// A swipe does the same as an arrow, a tap opens the list of floors.
class FloorBar extends StatelessWidget {
  final String name;

  /// Which floor it is, counted from the lowest, which is 1.
  final int number;
  final int count;

  /// Go one floor up (1) or down (-1).
  final ValueChanged<int> onStep;
  final VoidCallback onOpenList;

  const FloorBar({
    super.key,
    required this.name,
    required this.number,
    required this.count,
    required this.onStep,
    required this.onOpenList,
  });

  @override
  Widget build(BuildContext context) {
    final several = count > 1;
    return GestureDetector(
      onHorizontalDragEnd: (details) {
        final speed = details.primaryVelocity ?? 0;
        if (speed.abs() > 100) onStep(speed < 0 ? 1 : -1);
      },
      child: Container(
        constraints: const BoxConstraints(minHeight: 52),
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(bottom: BorderSide(color: _line)),
        ),
        child: Row(
          children: [
            if (several)
              _arrow(Icons.chevron_left_rounded, 'Floor below',
                  number > 1 ? () => onStep(-1) : null),
            Expanded(
              child: InkWell(
                onTap: onOpenList,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                  child: Column(
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          height: 1.2,
                          fontWeight: FontWeight.w700,
                          color: mapInk,
                        ),
                      ),
                      Text(
                        several
                            ? 'Floor $number of $count'
                            : 'Tap to add a floor',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          height: 1.2,
                          color: quietInk,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (several)
              _arrow(Icons.chevron_right_rounded, 'Floor above',
                  number < count ? () => onStep(1) : null),
          ],
        ),
      ),
    );
  }

  Widget _arrow(IconData icon, String tooltip, VoidCallback? onTap) =>
      IconButton(
        onPressed: onTap,
        tooltip: tooltip,
        constraints: const BoxConstraints.tightFor(width: 56, height: 52),
        icon: Icon(icon, size: 32),
        color: actionBlue,
        disabledColor: const Color(0xFFC5CAD6),
      );
}

/// A button of the [GuidePanel].
class GuideAction {
  final String label;

  /// Used when [label] needs more than two lines.
  final String? shortLabel;

  /// Whether this is what the user should do next.
  final bool main;
  final VoidCallback onTap;

  const GuideAction(
    this.label,
    this.onTap, {
    this.shortLabel,
    this.main = false,
  });
}

/// Says where the user is, what to do next, and has the buttons for it.
///
/// When the space is not enough, the text scrolls. The buttons always stay.
class GuidePanel extends StatefulWidget {
  final String title;
  final String? count;
  final String text;

  /// More to choose from, below the text.
  final Widget? choices;
  final List<GuideAction> actions;

  const GuidePanel({
    super.key,
    required this.title,
    this.count,
    required this.text,
    this.choices,
    this.actions = const [],
  });

  @override
  State<GuidePanel> createState() => _GuidePanelState();
}

class _GuidePanelState extends State<GuidePanel> {
  static const _textStyle =
      TextStyle(fontSize: 14, height: 1.35, color: Color(0xFF4A5063));

  final _scroll = ScrollController();

  @override
  void didUpdateWidget(GuidePanel old) {
    super.didUpdateWidget(old);
    // A new text is read from its beginning.
    final isNew = old.text != widget.text || old.title != widget.title;
    if (isNew && _scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.count;
    final choices = widget.choices;
    // Two lines are always there, so that the plan keeps its size.
    final twoLines = 2 *
        MediaQuery.textScalerOf(context).scale(_textStyle.fontSize!) *
        _textStyle.height!;
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: _line)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: Scrollbar(
              controller: _scroll,
              thumbVisibility: true,
              child: SingleChildScrollView(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      children: [
                        Text(
                          widget.title,
                          style: const TextStyle(
                            fontSize: 17,
                            height: 1.28,
                            fontWeight: FontWeight.w700,
                            color: mapInk,
                          ),
                        ),
                        if (count != null)
                          Text(
                            count,
                            style:
                                const TextStyle(fontSize: 13, color: quietInk),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                          minHeight: choices == null ? twoLines : 0),
                      child: Text(widget.text, style: _textStyle),
                    ),
                    if (choices != null) ...[
                      const SizedBox(height: 10),
                      choices,
                    ],
                  ],
                ),
              ),
            ),
          ),
          if (widget.actions.isEmpty)
            const SizedBox(height: 12)
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
              child: _GuideButtons(widget.actions),
            ),
        ],
      ),
    );
  }
}

/// Buttons in one row, where the first one can give way. When that is not
/// enough, they go below each other.
class _GuideButtons extends StatelessWidget {
  final List<GuideAction> actions;
  const _GuideButtons(this.actions);

  static const _style = TextStyle(
    fontFamily: appFontFamily,
    fontSize: 15,
    height: 1.2,
    fontWeight: FontWeight.w700,
  );
  static const _padding = 18.0;
  static const _space = 8.0;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    TextPainter layout(String label, double width) => TextPainter(
          text: TextSpan(text: label, style: _style),
          textDirection: TextDirection.ltr,
          textScaler: scaler,
          maxLines: 2,
        )..layout(maxWidth: width);

    double widthOf(String label) {
      final painter = layout(label, double.infinity);
      final width = painter.width;
      painter.dispose();
      return width;
    }

    bool fits(String label, double width) {
      if (width <= 0) return false;
      // On two lines at most, and without breaking a word.
      if (label.split(' ').any((word) => widthOf(word) > width)) return false;
      final painter = layout(label, width);
      final fits = !painter.didExceedMaxLines;
      painter.dispose();
      return fits;
    }

    return LayoutBuilder(builder: (context, constraints) {
      final others = actions.skip(1).fold(
          0.0, (sum, a) => sum + widthOf(a.label) + 2 * _padding + 2 + _space);
      final left = constraints.maxWidth - others - 2 * _padding - 2;
      final first = actions.first;
      final label =
          fits(first.label, left) ? first.label : first.shortLabel ?? first.label;
      if (!fits(label, left)) {
        return Align(
          alignment: Alignment.centerLeft,
          child: Wrap(
            spacing: _space,
            runSpacing: _space,
            children: [
              for (final action in actions) _button(action.label, action),
            ],
          ),
        );
      }
      return Row(
        children: [
          Flexible(child: _button(label, first)),
          for (final action in actions.skip(1)) ...[
            const SizedBox(width: _space),
            _button(action.label, action),
          ],
        ],
      );
    });
  }

  Widget _button(String label, GuideAction action) {
    final style = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(0, 48)),
      padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: _padding, vertical: 6)),
      shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
      textStyle: const WidgetStatePropertyAll(_style),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.standard,
      backgroundColor:
          WidgetStatePropertyAll(action.main ? actionBlue : Colors.white),
      foregroundColor:
          WidgetStatePropertyAll(action.main ? Colors.white : mapInk),
      side: action.main
          ? null
          : const WidgetStatePropertyAll(BorderSide(color: Color(0xFFB9C0CE))),
    );
    final text = Text(label, maxLines: 2, overflow: TextOverflow.ellipsis);
    return action.main
        ? FilledButton(onPressed: action.onTap, style: style, child: text)
        : OutlinedButton(onPressed: action.onTap, style: style, child: text);
  }
}
