import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import 'floor_painter.dart';

/// The blue of buttons and marked tabs. Darker than [mapBlue], so that text
/// can be read on it.
const actionBlue = Color(0xFF007ACC);
const quietInk = Color(0xFF5B6172);

/// The text of buttons after which something is gone.
const takesAwayRed = Color(0xFFC62828);
const _line = Color(0xFFE3E5EC);

/// An answer to a question.
class Choice<T> {
  final String label;
  final T value;

  /// Whether this is what most people want.
  final bool main;

  /// Whether something is gone afterwards.
  final bool takesAway;

  const Choice(
    this.label,
    this.value, {
    this.main = false,
    this.takesAway = false,
  });
}

/// Ask a question with a few answers. Null when it was dismissed.
Future<T?> choose<T>(
  BuildContext context, {
  required String title,
  required String text,
  required List<Choice<T>> options,
}) {
  return showDialog<T>(
    context: context,
    builder: (context) => Dialog(
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: BarScroll(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(title, style: sheetTitleStyle),
                    const SizedBox(height: 6),
                    Text(text, style: sheetTextStyle),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
              child: PanelButtons([
                for (final option in options)
                  GuideAction(
                    option.label,
                    () => Navigator.pop(context, option.value),
                    main: option.main,
                    takesAway: option.takesAway,
                  ),
              ]),
            ),
          ],
        ),
      ),
    ),
  );
}

const sheetTitleStyle = TextStyle(
  fontSize: 19,
  height: 1.25,
  fontWeight: FontWeight.w700,
  color: mapInk,
);
const sheetTextStyle =
    TextStyle(fontSize: 15, height: 1.4, color: Color(0xFF4A5063));

const cardTitleStyle = TextStyle(
  fontSize: 16,
  height: 1.3,
  fontWeight: FontWeight.w600,
  color: mapInk,
);
const cardTextStyle = TextStyle(fontSize: 13, height: 1.4, color: quietInk);

/// A white box with round corners, on a gray page.
class WhiteCard extends StatelessWidget {
  final VoidCallback? onTap;
  final Widget child;
  const WhiteCard({super.key, this.onTap, required this.child});

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: mapInk.withValues(alpha: 0.08)),
        ),
        clipBehavior: Clip.antiAlias,
        child: onTap == null ? child : InkWell(onTap: onTap, child: child),
      );
}

/// Scrolls when the space is not enough, with a bar that shows it.
class BarScroll extends StatefulWidget {
  final Axis direction;
  final EdgeInsets padding;
  final Widget child;

  const BarScroll({
    super.key,
    this.direction = Axis.vertical,
    this.padding = EdgeInsets.zero,
    required this.child,
  });

  @override
  State<BarScroll> createState() => _BarScrollState();
}

class _BarScrollState extends State<BarScroll> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scrollbar(
        controller: _scroll,
        thumbVisibility: true,
        child: SingleChildScrollView(
          controller: _scroll,
          scrollDirection: widget.direction,
          padding: widget.padding,
          child: widget.child,
        ),
      );
}

/// The top of a screen: a way back, and what it shows.
class ScreenHeader extends StatelessWidget {
  final String title;
  final Widget? trailing;

  /// A button with an icon, instead of [trailing].
  final HeaderAction? action;
  const ScreenHeader(this.title, {super.key, this.trailing, this.action});

  static const _back = 52.0;
  static const _titleStyle = TextStyle(
    fontFamily: appFontFamily,
    fontSize: 17,
    fontWeight: FontWeight.w700,
    color: mapInk,
  );

  @override
  Widget build(BuildContext context) {
    final action = this.action;
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: _line)),
      ),
      child: Row(
        children: [
          IconButton(
            onPressed: () => Navigator.maybePop(context),
            tooltip: 'Back',
            constraints:
                const BoxConstraints.tightFor(width: _back, height: 52),
            icon: const Icon(Icons.arrow_back_rounded, color: mapInk),
          ),
          Expanded(
            // One line, so larger text would only show less of it.
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.3,
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _titleStyle,
              ),
            ),
          ),
          if (action != null)
            _HeaderButton(action, showsLabel: _hasSpaceFor(action, context))
          else
            trailing ?? const SizedBox(width: 16),
        ],
      ),
    );
  }

  /// Whether the text of the button fits too. A title that would be complete
  /// without it goes first.
  bool _hasSpaceFor(HeaderAction action, BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    double widthOf(String text, TextStyle style, TextScaler scaler) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width;
    }

    final screen = MediaQuery.sizeOf(context).width;
    if (scaler.scale(15) / 15 * 220 > screen) return false;
    final title = widthOf(
        this.title, _titleStyle, scaler.clamp(maxScaleFactor: 1.3));
    final label = widthOf(action.label, panelButtonText, scaler);
    final left = screen - _back - _HeaderButton.iconWidth(context);
    return title > left || title <= left - label - _HeaderButton.gap;
  }
}

/// The button at the right of a [ScreenHeader].
class HeaderAction {
  final String label;
  final Widget Function(double size, Color color) icon;
  final VoidCallback onTap;
  const HeaderAction(this.label, {required this.icon, required this.onTap});
}

class _HeaderButton extends StatelessWidget {
  final HeaderAction action;
  final bool showsLabel;
  const _HeaderButton(this.action, {required this.showsLabel});

  static const gap = 7.0;
  static const _left = 10.0;
  static const _right = 16.0;

  static double _iconSize(BuildContext context) =>
      MediaQuery.textScalerOf(context)
          .clamp(maxScaleFactor: 1.4)
          .scale(22);
  static double iconWidth(BuildContext context) =>
      _left + _iconSize(context) + _right;

  @override
  Widget build(BuildContext context) {
    final icon = action.icon(_iconSize(context), actionBlue);
    return TextButton(
      onPressed: action.onTap,
      style: const ButtonStyle(
        minimumSize: WidgetStatePropertyAll(Size(48, 48)),
        padding: WidgetStatePropertyAll(
            EdgeInsets.only(left: _left, right: _right)),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder()),
        textStyle: WidgetStatePropertyAll(panelButtonText),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        foregroundColor: WidgetStatePropertyAll(actionBlue),
      ),
      child: showsLabel
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                icon,
                const SizedBox(width: gap),
                Text(action.label, maxLines: 1),
              ],
            )
          : Tooltip(message: action.label, child: icon),
    );
  }
}

class LoadingScreen extends StatelessWidget {
  const LoadingScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: CircularProgressIndicator()));
}

class MissingScreen extends StatelessWidget {
  final String text;
  const MissingScreen(this.text, {super.key});

  @override
  Widget build(BuildContext context) =>
      Scaffold(appBar: AppBar(), body: Center(child: Text(text)));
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

  /// Whether something is gone afterwards.
  final bool takesAway;
  final VoidCallback onTap;

  const GuideAction(
    this.label,
    this.onTap, {
    this.shortLabel,
    this.main = false,
    this.takesAway = false,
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
              child: PanelButtons(widget.actions),
            ),
        ],
      ),
    );
  }
}

/// Buttons in one row, where the first one can give way. When that is not
/// enough, they go below each other.
class PanelButtons extends StatelessWidget {
  final List<GuideAction> actions;
  const PanelButtons(this.actions, {super.key});

  static const _padding = PanelButton.padding;
  static const _space = 8.0;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    TextPainter layout(String label, double width) => TextPainter(
          text: TextSpan(text: label, style: panelButtonText),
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

  Widget _button(String label, GuideAction action) =>
      PanelButton(action, label: label);
}

const panelButtonText = TextStyle(
  fontFamily: appFontFamily,
  fontSize: 15,
  height: 1.2,
  fontWeight: FontWeight.w700,
);

/// One button: blue for what comes next, or else white.
class PanelButton extends StatelessWidget {
  static const padding = 18.0;

  final GuideAction action;

  /// Null for the one of [action].
  final String? label;
  final double height;

  const PanelButton(this.action, {super.key, this.label, this.height = 48});

  @override
  Widget build(BuildContext context) {
    final main = action.main;
    final style = ButtonStyle(
      minimumSize: WidgetStatePropertyAll(Size(0, height)),
      padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: padding, vertical: 6)),
      shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
      textStyle: const WidgetStatePropertyAll(panelButtonText),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.standard,
      backgroundColor:
          WidgetStatePropertyAll(main ? actionBlue : Colors.white),
      foregroundColor: WidgetStatePropertyAll(main
          ? Colors.white
          : action.takesAway
              ? takesAwayRed
              : mapInk),
      side: main
          ? null
          : const WidgetStatePropertyAll(BorderSide(color: Color(0xFFB9C0CE))),
    );
    final text = Text(
      label ?? action.label,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.center,
    );
    return main
        ? FilledButton(onPressed: action.onTap, style: style, child: text)
        : OutlinedButton(onPressed: action.onTap, style: style, child: text);
  }
}
