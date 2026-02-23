import 'package:flutter_riverpod/flutter_riverpod.dart';

class MetricHistoryNotifier extends StateNotifier<List<double?>> {
  MetricHistoryNotifier() : super([]);

  static const _maxLen = 10;

  void push(double? value) {
    final next = [...state, value];
    if (next.length > _maxLen) next.removeAt(0);
    state = next;
  }
}
