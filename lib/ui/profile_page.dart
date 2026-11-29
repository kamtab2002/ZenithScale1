import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/models.dart';
import '../data/store.dart';
import '../util/jalali.dart';

/// Create or edit a user profile. Pops with the saved [Profile].
class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key, this.profile});
  final Profile? profile;

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _initials;
  late final TextEditingController _height;

  late int _jy;
  late int _jm;
  late int _jd;
  bool _male = true;
  int _activity = 3;
  int _userNo = 1;

  late final int _thisJalaliYear;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _thisJalaliYear = gregorianToJalali(now.year, now.month, now.day)[0];
    final p = widget.profile;
    _name = TextEditingController(text: p?.name ?? '');
    _initials = TextEditingController(text: p?.initials ?? '');
    _height = TextEditingController(text: p?.heightCm.toString() ?? '');
    if (p != null) {
      final j = gregorianToJalali(p.birthYear, p.birthMonth, p.birthDay);
      _jy = j[0];
      _jm = j[1];
      _jd = j[2];
      _male = p.male;
      _activity = p.activity;
      _userNo = (p.slot ?? 1).clamp(1, 9).toInt();
    } else {
      _jy = _thisJalaliYear - 30;
      _jm = 1;
      _jd = 1;
    }
  }

  @override
  void dispose() {
    for (final c in [_name, _initials, _height]) {
      c.dispose();
    }
    super.dispose();
  }

  int get _daysInMonth => _jm <= 6 ? 31 : 30;

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (_jd > _daysInMonth) _jd = _daysInMonth;
    final g = jalaliToGregorian(_jy, _jm, _jd);
    final old = widget.profile;
    final height = int.parse(_height.text.trim());
    final initials = _initials.text.trim().toUpperCase();

    final bodyChanged = old == null ||
        old.birthYear != g[0] ||
        old.birthMonth != g[1] ||
        old.birthDay != g[2] ||
        old.heightCm != height ||
        old.male != _male ||
        old.activity != _activity ||
        old.initials != initials;

    final p = old ??
        Profile(
          id: DateTime.now().microsecondsSinceEpoch.toString(),
          name: '',
          initials: '',
          birthYear: g[0],
          birthMonth: g[1],
          birthDay: g[2],
          heightCm: height,
          male: _male,
          activity: _activity,
        );
    p
      ..name = _name.text.trim()
      ..initials = initials
      ..birthYear = g[0]
      ..birthMonth = g[1]
      ..birthDay = g[2]
      ..heightCm = height
      ..male = _male
      ..activity = _activity;
    if (bodyChanged) p.needsSync = true;

    p.slot = _userNo;

    await Store.saveProfile(p);
    if (mounted) Navigator.pop(context, p);
  }

  Future<void> _delete() async {
    final p = widget.profile;
    if (p == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف پروفایل'),
        content: const Text('پروفایل و همه‌ی اندازه‌گیری‌های ذخیره‌شده در گوشی حذف می‌شود.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حذف')),
        ],
      ),
    );
    if (ok != true) return;
    await Store.deleteProfile(p.id);
    if (mounted) Navigator.pop(context);
  }

  Widget _dropdown<T>({
    required String label,
    required T value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
  }) {
    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          isExpanded: true,
          items: items,
          onChanged: onChanged,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isNew = widget.profile == null;
    return Scaffold(
      appBar: AppBar(
        title: Text(isNew ? 'پروفایل جدید' : 'ویرایش پروفایل'),
        actions: [
          if (!isNew)
            IconButton(icon: const Icon(Icons.delete_outline), onPressed: _delete),
        ],
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'نام', border: OutlineInputBorder()),
              validator: (v) => (v == null || v.trim().isEmpty) ? 'نام را وارد کنید' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _initials,
              textDirection: TextDirection.ltr,
              textCapitalization: TextCapitalization.characters,
              maxLength: 3,
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]'))],
              decoration: const InputDecoration(
                labelText: 'حروف اختصاری (اختیاری)',
                helperText: 'حداکثر ۳ حرف یا عدد انگلیسی',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            Text('تاریخ تولد (شمسی)', style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: _dropdown<int>(
                    label: 'روز',
                    value: _jd > _daysInMonth ? _daysInMonth : _jd,
                    items: [
                      for (var d = 1; d <= _daysInMonth; d++)
                        DropdownMenuItem(value: d, child: Text(faDigits('$d'))),
                    ],
                    onChanged: (v) => setState(() => _jd = v ?? _jd),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: _dropdown<int>(
                    label: 'ماه',
                    value: _jm,
                    items: [
                      for (var m = 1; m <= 12; m++)
                        DropdownMenuItem(value: m, child: Text(jalaliMonthNames[m - 1])),
                    ],
                    onChanged: (v) => setState(() => _jm = v ?? _jm),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: _dropdown<int>(
                    label: 'سال',
                    value: _jy,
                    items: [
                      for (var y = _thisJalaliYear - 10; y >= _thisJalaliYear - 100; y--)
                        DropdownMenuItem(value: y, child: Text(faDigits('$y'))),
                    ],
                    onChanged: (v) => setState(() => _jy = v ?? _jy),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _height,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'قد (سانتی‌متر)',
                border: OutlineInputBorder(),
              ),
              validator: (v) {
                final h = int.tryParse(v ?? '');
                if (h == null || h < 100 || h > 220) return 'بین ۱۰۰ تا ۲۲۰';
                return null;
              },
            ),
            const SizedBox(height: 12),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('مرد'), icon: Icon(Icons.male)),
                ButtonSegment(value: false, label: Text('زن'), icon: Icon(Icons.female)),
              ],
              selected: {_male},
              onSelectionChanged: (s) => setState(() => _male = s.first),
            ),
            const SizedBox(height: 12),
            _dropdown<int>(
              label: 'سطح فعالیت',
              value: _activity,
              items: [
                for (var i = 1; i <= 5; i++)
                  DropdownMenuItem(value: i, child: Text(activityDescriptions[i - 1])),
              ],
              onChanged: (v) => setState(() => _activity = v ?? _activity),
            ),
            const SizedBox(height: 20),
            const Divider(),
            Text('ترازو', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            _dropdown<int>(
              label: 'شماره‌ی کاربر روی ترازو',
              value: _userNo,
              items: [
                for (var i = 1; i <= 9; i++)
                  DropdownMenuItem(value: i, child: Text(faDigits('کاربر $i'))),
              ],
              onChanged: (v) => setState(() => _userNo = v ?? _userNo),
            ),
            const SizedBox(height: 4),
            Text(
              'اگر چند نفر از ترازو استفاده می‌کنند، برای هر نفر شماره‌ی متفاوتی انتخاب کنید.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 20),
            FilledButton(onPressed: _save, child: const Text('ذخیره')),
          ],
        ),
      ),
    );
  }
}
