import 'package:flutter/material.dart';

import '../util/jalali.dart';

/// Simple Jalali date picker dialog (year / month / day dropdowns).
Future<DateTime?> showJalaliDatePicker(BuildContext context, DateTime initial) {
  return showDialog<DateTime>(
    context: context,
    builder: (_) => _JalaliDialog(initial: initial),
  );
}

class _JalaliDialog extends StatefulWidget {
  const _JalaliDialog({required this.initial});
  final DateTime initial;

  @override
  State<_JalaliDialog> createState() => _JalaliDialogState();
}

class _JalaliDialogState extends State<_JalaliDialog> {
  late int _y;
  late int _m;
  late int _d;
  late final int _thisYear;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _thisYear = gregorianToJalali(now.year, now.month, now.day)[0];
    final j = gregorianToJalali(widget.initial.year, widget.initial.month, widget.initial.day);
    _y = j[0];
    _m = j[1];
    _d = j[2];
  }

  int get _days => _m <= 6 ? 31 : 30;

  Widget _box<T>(String label, T value, List<DropdownMenuItem<T>> items, ValueChanged<T?> onChanged) {
    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(value: value, isExpanded: true, items: items, onChanged: onChanged),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final day = _d > _days ? _days : _d;
    final firstYear = _y < _thisYear - 10 ? _y : _thisYear - 10;
    return AlertDialog(
      title: const Text('انتخاب تاریخ'),
      content: Row(
        children: [
          Expanded(
            child: _box<int>('روز', day, [
              for (var d = 1; d <= _days; d++) DropdownMenuItem(value: d, child: Text(faDigits('$d'))),
            ], (v) => setState(() => _d = v ?? _d)),
          ),
          const SizedBox(width: 6),
          Expanded(
            flex: 2,
            child: _box<int>('ماه', _m, [
              for (var m = 1; m <= 12; m++)
                DropdownMenuItem(value: m, child: Text(jalaliMonthNames[m - 1])),
            ], (v) => setState(() => _m = v ?? _m)),
          ),
          const SizedBox(width: 6),
          Expanded(
            flex: 2,
            child: _box<int>('سال', _y, [
              for (var y = _thisYear + 1; y >= firstYear; y--)
                DropdownMenuItem(value: y, child: Text(faDigits('$y'))),
            ], (v) => setState(() => _y = v ?? _y)),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('انصراف')),
        FilledButton(
          onPressed: () {
            final g = jalaliToGregorian(_y, _m, day);
            Navigator.pop(context, DateTime(g[0], g[1], g[2]));
          },
          child: const Text('تأیید'),
        ),
      ],
    );
  }
}
