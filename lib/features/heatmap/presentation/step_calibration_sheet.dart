import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _kStepLengthKey = 'heatmap_step_length';
const _defaultStepLength = 0.7;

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

/// Show a bottom sheet that walks the user through step length calibration.
///
/// Flow: walk 10 steps → enter the actual distance → compute step length.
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
  final _controller = TextEditingController();
  double? _currentLength;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final len = await getStepLength();
    if (mounted) setState(() => _currentLength = len);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      padding: EdgeInsets.fromLTRB(24, 24, 24, 24 + bottomInset),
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
            'Calibrate Step Length',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: Color(0xFF1A1A2E),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Walk exactly 10 normal steps along a measured distance '
            '(e.g. a hallway). Then enter the total distance below.',
            style: TextStyle(
              fontSize: 13,
              color: const Color(0xFF1A1A2E).withValues(alpha: 0.5),
              height: 1.4,
            ),
          ),
          const SizedBox(height: 8),
          if (_currentLength != null)
            Text(
              'Current: ${_currentLength!.toStringAsFixed(2)} m/step',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF0099FF).withValues(alpha: 0.7),
              ),
            ),
          const SizedBox(height: 16),
          // Input
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _controller,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    hintText: 'Distance walked (meters)',
                    hintStyle: TextStyle(
                      color: const Color(0xFF1A1A2E).withValues(alpha: 0.25),
                    ),
                    filled: true,
                    fillColor: const Color(0xFFF5F5F7),
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 14),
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
              ),
            ],
          ),
          const SizedBox(height: 16),
          // Buttons
          Row(
            children: [
              // Reset to default
              Expanded(
                child: GestureDetector(
                  onTap: () async {
                    await setStepLength(_defaultStepLength);
                    if (context.mounted) {
                      Navigator.pop(context, _defaultStepLength);
                    }
                  },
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
                      'Reset (${_defaultStepLength}m)',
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
                  onTap: _saving ? null : _onSave,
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
      ),
    );
  }

  Future<void> _onSave() async {
    final text = _controller.text.trim();
    final distance = double.tryParse(text);
    if (distance == null || distance <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid distance in meters')),
      );
      return;
    }

    setState(() => _saving = true);

    final stepLength = distance / 10;
    await setStepLength(stepLength);

    if (mounted) Navigator.pop(context, stepLength);
  }
}
