import 'package:material_ui/material_ui.dart';

import '../chat_api.dart';
import '../text_direction.dart';
import 'action_engine.dart';
import 'action_text.dart';

/// The user's saved notes and reminders.
class ActionListScreen extends StatefulWidget {
  const ActionListScreen({
    super.key,
    required this.engine,
    required this.arabic,
  });
  final ActionEngine engine;
  final bool arabic;

  @override
  State<ActionListScreen> createState() => _ActionListScreenState();
}

class _ActionListScreenState extends State<ActionListScreen>
    with WidgetsBindingObserver {
  List<Reminder>? _reminders;
  Object? _failure;
  bool _late = false;
  bool _busy = false;
  String _search = '';

  String tr(String english, String arabic) => widget.arabic ? arabic : english;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _run(null);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // A reminder may have fired while the app was away.
    if (state == AppLifecycleState.resumed) _run(null);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _run(Future<void> Function()? change) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failure = null;
    });
    Object? failure;
    try {
      await change?.call();
    } on Object catch (error) {
      failure = error;
    }
    List<Reminder>? reminders;
    var late = false;
    try {
      reminders = await widget.engine.reminders();
      late = !await widget.engine.exactTiming();
    } on Object catch (error) {
      failure ??= error;
    }
    if (!mounted) return;
    setState(() {
      _reminders = reminders ?? _reminders;
      _failure = failure;
      _late = late;
      _busy = false;
    });
  }

  Future<void> _editNote([String? id, String text = '']) async {
    final value = await editNoteText(context, text, widget.arabic);
    if (value == null || !mounted) return;
    await _run(() => widget.engine.saveNote(id ?? generationId(), value));
  }

  Future<void> _editReminder([Reminder? item]) async {
    final value = await editReminder(
      context,
      item?.label ?? '',
      item?.at,
      widget.arabic,
    );
    if (value == null || !mounted) return;
    final at = value.at ?? await pickReminderTime(context, null);
    if (at == null || !mounted) return;
    await _run(
      () => widget.engine.setReminder(
        item?.id ?? generationId(),
        value.text,
        at,
        arabic: widget.arabic,
      ),
    );
  }

  Future<void> _delete(
    String question,
    String text,
    Future<void> Function() task,
  ) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(question),
        content: SingleChildScrollView(child: Text(text)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Cancel', 'إلغاء')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Delete', 'حذف')),
          ),
        ],
      ),
    );
    if (sure == true && mounted) await _run(task);
  }

  String _status(Reminder item) => switch (item.status) {
    'pending' => actionTime(context, item.at, widget.arabic),
    'posted' =>
      '${tr('Done', 'تم')} · ${actionTime(context, item.at, widget.arabic)}',
    'permission_denied' => tr(
      'Not shown, because notifications were off',
      'لم يظهر لأن الإشعارات كانت معطّلة',
    ),
    _ => tr('It may not have been shown', 'ربما لم يظهر'),
  };

  /// Reads in its own direction, but lines up with the rest of the row.
  Widget _title(String text) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: Text(
      text,
      textDirection: contentDirection(text),
      maxLines: 6,
      overflow: TextOverflow.ellipsis,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final title = Theme.of(context).textTheme.titleLarge;
    final query = _search.trim().toLowerCase();
    final allNotes = widget.engine.notes.entries.toList().reversed;
    final notes = [
      for (final note in allNotes)
        if (note.value.toLowerCase().contains(query)) note,
    ];
    final reminders = [
      ...?_reminders?.where((item) => item.pending),
      ...?_reminders?.where((item) => !item.pending).toList().reversed,
    ];
    Widget heading(String text, String add, VoidCallback onAdd) => Row(
      children: [
        Expanded(child: Text(text, style: title)),
        IconButton(
          tooltip: add,
          onPressed: _busy ? null : onAdd,
          icon: const Icon(Icons.add),
        ),
      ],
    );
    Widget empty(String text) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Text(text),
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Notes & reminders', 'الملاحظات والتذكيرات')),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_busy) const LinearProgressIndicator(),
            if (_failure case final failure?)
              Semantics(
                liveRegion: true,
                child: Text(
                  actionProblem(failure, widget.arabic),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            heading(
              tr('Reminders', 'التذكيرات'),
              tr('Add reminder', 'إضافة تذكير'),
              _editReminder,
            ),
            if (_reminders != null && reminders.isEmpty)
              empty(
                tr(
                  'None yet. In the chat, try “Remind me to call Sara at 5”.',
                  'لا يوجد بعد. جرّب في المحادثة «ذكّرني أتصل بسارة الساعة 5».',
                ),
              ),
            if (_late && reminders.any((item) => item.pending))
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(lateReminders(widget.arabic)),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => _run(widget.engine.allowExactTiming),
                    child: Text(allowExactLabel(widget.arabic)),
                  ),
                ],
              ),
            for (final item in reminders)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(item.pending ? Icons.alarm : Icons.alarm_off),
                title: _title(item.label ?? tr('Reminder', 'تذكير')),
                subtitle: Text(_status(item)),
                onTap: _busy ? null : () => _editReminder(item),
                trailing: IconButton(
                  tooltip: tr('Delete reminder', 'حذف التذكير'),
                  icon: const Icon(Icons.delete_outline),
                  onPressed: _busy
                      ? null
                      : () => _delete(
                          tr('Delete this reminder?', 'حذف هذا التذكير؟'),
                          item.label ?? _status(item),
                          () => widget.engine.cancelReminder(item.id),
                        ),
                ),
              ),
            const SizedBox(height: 16),
            heading(
              tr('Notes', 'الملاحظات'),
              tr('Add note', 'إضافة ملاحظة'),
              _editNote,
            ),
            if (allNotes.length > 5 || query.isNotEmpty)
              TextField(
                onChanged: (value) => setState(() => _search = value),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  labelText: tr('Search notes', 'البحث في الملاحظات'),
                ),
              ),
            if (notes.isEmpty)
              empty(
                query.isEmpty
                    ? tr(
                        'None yet. In the chat, try “Make a note to buy milk”.',
                        'لا يوجد بعد. جرّب في المحادثة «أضيفي ملاحظة شراء الحليب».',
                      )
                    : tr('No matching notes', 'لا توجد ملاحظات مطابقة'),
              ),
            for (final note in notes)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: _title(note.value),
                onTap: _busy ? null : () => _editNote(note.key, note.value),
                trailing: IconButton(
                  tooltip: tr('Delete note', 'حذف الملاحظة'),
                  icon: const Icon(Icons.delete_outline),
                  onPressed: _busy
                      ? null
                      : () => _delete(
                          tr('Delete this note?', 'حذف هذه الملاحظة؟'),
                          note.value,
                          () => widget.engine.deleteNote(note.key),
                        ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
