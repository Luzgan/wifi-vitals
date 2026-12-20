import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _kStepLengthKey = 'heatmap_step_length';
const _kUserHeightKey = 'heatmap_user_height';
const _defaultStepLength = 0.7;
const _defaultHeightCm = 170.0;
const _stepLengthFactor = 0.415;

/// Whether the user has explicitly calibrated their step length.
Future<bool> hasCalibrated() async {
  final prefs = await SharedPreferences.getInstance();
  return prefs.containsKey(_kStepLengthKey);
}

/// Read the persisted step length, or return the default.
Future<double> getStepLength() async {
  final prefs = await SharedPreferences.getInstance();
  return prefs.getDouble(_kStepLengthKey) ?? _defaultStepLength;
}

/// Persist a custom step length.
Future<void> setStepLength(double value) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setDouble(_kStepLengthKey, value);
}

/// Read persisted user height in cm.
Future<double> _getUserHeight() async {
  final prefs = await SharedPreferences.getInstance();
  return prefs.getDouble(_kUserHeightKey) ?? _defaultHeightCm;
}

/// Persist user height in cm.
Future<void> _setUserHeight(double cm) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setDouble(_kUserHeightKey, cm);
}

/// Compute step length from height in cm.
double _heightToStepLength(double heightCm) {
  return heightCm * _stepLengthFactor / 100;
}

/// Step length in meters from the typed distance of 10 steps.
///
/// Accepts a comma or a point. Null when it is not a distance that 10 walking
/// steps can cover.
@visibleForTesting
double? parseStepLength(String text) {
  final distance = double.tryParse(text.trim().replaceAll(',', '.'));
  if (distance == null || distance < 3 || distance > 10) return null;
  return distance / 10;
}

/// Show a bottom sheet for step length calibration via height slider.
Future<double?> showStepCalibrationSheet(BuildContext context) {
  return showModalBottomSheet<double>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => const _CalibrationSheet(),
  );
}

class _CalibrationSheet extends StatefulWidget {
  const _CalibrationSheet();

  @override
  State<_CalibrationSheet> createState() => _CalibrationSheetState();
}

class _CalibrationSheetState extends State<_CalibrationSheet> {
  double _heightCm = _defaultHeightCm;
  bool _showAdvanced = false;
  bool _loading = true;

  // Advanced mode
  final _distanceController = TextEditingController();
  String? _distanceError;
  bool _savingAdvanced = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final height = await _getUserHeight();
    if (mounted) {
      setState(() {
        _heightCm = height;
        _loading = false;
      });
    }
  }

  @override
  void dispose() {
    _distanceController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final bottomPadding = MediaQuery.of(context).padding.bottom;

    return Container(
      padding: EdgeInsets.fromLTRB(24, 24, 24, 24 + bottomInset + bottomPadding),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Handle bar
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFF1A1A2E).withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            'Step Calibration',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: Color(0xFF1A1A2E),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Your height helps us measure distances accurately '
            'as you walk around.',
            style: TextStyle(
              fontSize: 13,
              color: const Color(0xFF1A1A2E).withValues(alpha: 0.5),
              height: 1.4,
            ),
          ),
          const SizedBox(height: 20),

          if (_loading)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else if (_showAdvanced)
            _buildAdvancedSection()
          else
            _buildHeightSliderSection(),
        ],
      ),
    );
  }

  Widget _buildHeightSliderSection() {
    final stepLength = _heightToStepLength(_heightCm);

    // Scale the person icon proportionally (0.8x at 140cm, 1.2x at 210cm)
    final personScale = 0.8 + (_heightCm - 140) / (210 - 140) * 0.4;

    return Column(
      children: [
        // Person visual + height display
        SizedBox(
          height: 80,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Transform.scale(
                // ignore: deprecated_member_use
                scale: personScale,
                child: Icon(
                  Icons.accessibility_new_rounded,
                  size: 40,
                  color: const Color(0xFF0099FF).withValues(alpha: 0.6),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${_heightCm.round()} cm',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF1A1A2E),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Slider
        SliderTheme(
          data: SliderThemeData(
            activeTrackColor: const Color(0xFF0099FF),
            inactiveTrackColor:
                const Color(0xFF0099FF).withValues(alpha: 0.12),
            thumbColor: const Color(0xFF0099FF),
            overlayColor: const Color(0xFF0099FF).withValues(alpha: 0.1),
            trackHeight: 4,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
          ),
          child: Slider(
            value: _heightCm,
            min: 140,
            max: 210,
            divisions: 70,
            onChanged: (v) => setState(() => _heightCm = v),
          ),
        ),
        // Range labels
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '140 cm',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w500,
                  color: const Color(0xFF1A1A2E).withValues(alpha: 0.35),
                ),
              ),
              Text(
                '210 cm',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w500,
                  color: const Color(0xFF1A1A2E).withValues(alpha: 0.35),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Step length preview
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
          decoration: BoxDecoration(
            color: const Color(0xFFF5F5F7),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.straighten_rounded,
                  size: 16,
                  color: const Color(0xFF1A1A2E).withValues(alpha: 0.35)),
              const SizedBox(width: 8),
              Text(
                'Step length: ${stepLength.toStringAsFixed(2)} m',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF1A1A2E).withValues(alpha: 0.6),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Buttons
        Row(
          children: [
            // Advanced
            Expanded(
              child: GestureDetector(
                onTap: () => setState(() => _showAdvanced = true),
                child: Container(
                  height: 48,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color:
                          const Color(0xFF1A1A2E).withValues(alpha: 0.12),
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    'Advanced',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color:
                          const Color(0xFF1A1A2E).withValues(alpha: 0.5),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            // Save
            Expanded(
              child: GestureDetector(
                onTap: _onSaveHeight,
                child: Container(
                  height: 48,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF0099FF), Color(0xFF7C4DFF)],
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  alignment: Alignment.center,
                  child: const Text(
                    'Save',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildAdvancedSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Walk exactly 10 normal steps along a measured distance '
          '(e.g. a hallway). Then enter the total distance below.',
          style: TextStyle(
            fontSize: 13,
            color: const Color(0xFF1A1A2E).withValues(alpha: 0.5),
            height: 1.4,
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _distanceController,
          onChanged: (_) {
            if (_distanceError != null) setState(() => _distanceError = null);
          },
          keyboardType:
              const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            hintText: 'Distance walked (meters)',
            errorText: _distanceError,
            errorMaxLines: 2,
            hintStyle: TextStyle(
              color: const Color(0xFF1A1A2E).withValues(alpha: 0.25),
            ),
            filled: true,
            fillColor: const Color(0xFFF5F5F7),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
            suffixText: 'meters for 10 steps',
            suffixStyle: TextStyle(
              fontSize: 11,
              color: const Color(0xFF1A1A2E).withValues(alpha: 0.35),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            // Back to slider
            Expanded(
              child: GestureDetector(
                onTap: () => setState(() => _showAdvanced = false),
                child: Container(
                  height: 48,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color:
                          const Color(0xFF1A1A2E).withValues(alpha: 0.12),
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    'Back',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color:
                          const Color(0xFF1A1A2E).withValues(alpha: 0.5),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            // Calculate & Save
            Expanded(
              child: GestureDetector(
                onTap: _savingAdvanced ? null : _onSaveAdvanced,
                child: Container(
                  height: 48,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF0099FF), Color(0xFF7C4DFF)],
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  alignment: Alignment.center,
                  child: const Text(
                    'Calculate & Save',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _onSaveHeight() async {
    final stepLength = _heightToStepLength(_heightCm);
    await _setUserHeight(_heightCm);
    await setStepLength(stepLength);
    if (mounted) Navigator.pop(context, stepLength);
  }

  Future<void> _onSaveAdvanced() async {
    final stepLength = parseStepLength(_distanceController.text);
    if (stepLength == null) {
      setState(() => _distanceError =
          'Enter the distance for 10 steps, between 3 and 10 meters');
      return;
    }

    setState(() => _savingAdvanced = true);

    await setStepLength(stepLength);

    if (mounted) Navigator.pop(context, stepLength);
  }
}
