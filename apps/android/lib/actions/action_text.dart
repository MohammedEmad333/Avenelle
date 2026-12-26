import 'package:material_ui/material_ui.dart';

import 'action_engine.dart';

/// What went wrong, in words the user can act on.
String actionProblem(Object failure, bool arabic) {
  String tr(String english, String arabicText) => arabic ? arabicText : english;
  final code = failure is ActionException ? failure.code : 'failed';
  return switch (code) {
    'notifications_off' || 'permission_denied' => tr(
      'Notifications are off, so I can’t remind you. Turn them on for this app in Android settings, then try again.',
      'الإشعارات معطّلة، فلا أستطيع تذكيرك. فعّل إشعارات التطبيق من إعدادات أندرويد ثم أعد المحاولة.',
    ),
    'past' => tr(
      'That time has passed or is more than a year away.',
      'هذا الوقت مضى أو يبعد أكثر من سنة.',
    ),
    'too_long' => tr('That text is too long.', 'هذا النص طويل جدًا.'),
    'note_limit' => tr(
      'You already have ${ActionEngine.maxNotes} notes, the most I can keep. Delete one first.',
      'لديك ${ActionEngine.maxNotes} ملاحظة، وهو أقصى ما أحفظه. احذف واحدة أولًا.',
    ),
    'uncertain' => tr(
      'Your phone didn’t confirm it. Check before trying again.',
      'لم يؤكد هاتفك ذلك. تحقّق قبل إعادة المحاولة.',
    ),
    'unavailable' => tr(
      'That app or page can’t be opened now.',
      'لا يمكن فتح هذا التطبيق أو الموقع الآن.',
    ),
    _ => tr('That didn’t work.', 'لم ينجح ذلك.'),
  };
}

String lateReminders(bool arabic) => arabic
    ? 'قد يصل التذكير متأخرًا بضع دقائق.'
    : 'Reminders may arrive a few minutes late.';

String allowExactLabel(bool arabic) =>
    arabic ? 'السماح بالوقت الدقيق' : 'Allow exact time';

String actionTime(BuildContext context, DateTime at, bool arabic) {
  final now = DateTime.now();
  final days = DateTime.utc(
    at.year,
    at.month,
    at.day,
  ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
  final words = MaterialLocalizations.of(context);
  final day = switch (days) {
    0 => arabic ? 'اليوم' : 'Today',
    1 => arabic ? 'غدًا' : 'Tomorrow',
    _ => words.formatMediumDate(at),
  };
  final time = words.formatTimeOfDay(
    TimeOfDay.fromDateTime(at),
    alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
  );
  return '$day${arabic ? '،' : ','} $time';
}

Future<DateTime?> pickReminderTime(
  BuildContext context,
  DateTime? initial,
) async {
  final now = DateTime.now();
  final start = initial != null && initial.isAfter(now)
      ? initial
      : now.add(const Duration(hours: 1));
  final date = await showDatePicker(
    context: context,
    initialDate: start,
    firstDate: now,
    lastDate: now.add(const Duration(days: 365)),
  );
  if (date == null || !context.mounted) return null;
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(start),
  );
  return time == null
      ? null
      : DateTime(date.year, date.month, date.day, time.hour, time.minute);
}

Future<String?> editNoteText(
  BuildContext context,
  String initial,
  bool arabic,
) async {
  final result = await showDialog<_Edited>(
    context: context,
    builder: (_) => _EditDialog(text: initial, arabic: arabic),
  );
  return result?.text;
}

Future<({String text, DateTime? at})?> editReminder(
  BuildContext context,
  String label,
  DateTime? at,
  bool arabic,
) => showDialog<_Edited>(
  context: context,
  builder: (_) =>
      _EditDialog(text: label, at: at, reminder: true, arabic: arabic),
);

typedef _Edited = ({String text, DateTime? at});

class _EditDialog extends StatefulWidget {
  const _EditDialog({
    required this.text,
    required this.arabic,
    this.at,
    this.reminder = false,
  });
  final String text;
  final DateTime? at;
  final bool reminder;
  final bool arabic;

  @override
  State<_EditDialog> createState() => _EditDialogState();
}

class _EditDialogState extends State<_EditDialog> {
  late final _text = TextEditingController(text: widget.text);
  late DateTime? _at = widget.at;
  String tr(String english, String arabic) => widget.arabic ? arabic : english;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final limit = widget.reminder
        ? ActionEngine.maxLabel
        : ActionEngine.maxNote;
    return AlertDialog(
      scrollable: true,
      title: Text(
        widget.reminder ? tr('Reminder', 'تذكير') : tr('Note', 'ملاحظة'),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('action-text'),
            controller: _text,
            autofocus: widget.text.isEmpty,
            maxLength: limit,
            minLines: widget.reminder ? 1 : 3,
            maxLines: widget.reminder ? 3 : 8,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: widget.reminder
                  ? tr('What about?', 'بماذا أذكّرك؟')
                  : tr('What should I write down?', 'ماذا أكتب؟'),
            ),
          ),
          if (widget.reminder)
            OutlinedButton.icon(
              onPressed: () async {
                final at = await pickReminderTime(context, _at);
                if (at != null && mounted) setState(() => _at = at);
              },
              icon: const Icon(Icons.schedule),
              label: Text(
                _at == null
                    ? tr('Choose a time', 'اختر الوقت')
                    : actionTime(context, _at!, widget.arabic),
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Cancel', 'إلغاء')),
        ),
        FilledButton(
          onPressed:
              _text.text.trim().isEmpty ||
                  _text.text.trim().runes.length > limit
              ? null
              : () =>
                    Navigator.pop(context, (text: _text.text.trim(), at: _at)),
          child: Text(tr('Save', 'حفظ')),
        ),
      ],
    );
  }
}
