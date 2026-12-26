import 'package:material_ui/material_ui.dart';

import '../chat_api.dart';
import '../text_direction.dart';
import 'action_engine.dart';
import 'action_request.dart';
import 'action_text.dart';

enum ActionStep { working, asking, saved, undone, ready, opened, problem }

/// One request in the chat, from the user's message to its result. It lives
/// only on this screen; the saved note or reminder is kept by the engine.
class ActionItem extends ChangeNotifier {
  ActionItem({
    required this.message,
    required this.after,
    required this.request,
    required this.engine,
    required this.arabic,
    this.apps = const {},
  }) : label = switch (request) {
         ReminderRequest(:final label) => label,
         NoteRequest(:final text) => text,
         WebsiteRequest(:final url) => url,
         _ => '',
       },
       at = switch (request) {
         ReminderRequest(repeats: false, :final at) => at,
         _ => null,
       };

  final String message;

  /// The last chat message above this card, if any.
  final int? after;
  final ActionRequest request;
  final Future<ActionEngine> Function() engine;
  final bool arabic;

  /// The apps the request may mean, as component → name.
  final Map<String, String> apps;
  final String id = generationId();
  String label;
  DateTime? at;
  ActionStep step = ActionStep.working;
  Object? failure;

  /// Android may delay this reminder until exact timing is allowed.
  bool late = false;
  bool _saved = false;
  bool _disposed = false;

  bool get reminder => request is ReminderRequest;
  bool get _complete =>
      label.isNotEmpty &&
      (reminder
          ? at != null && label.runes.length <= ActionEngine.maxLabel
          : true);

  /// Saves at once when nothing is missing; opening always waits for a tap.
  Future<void> start() async {
    switch (request) {
      case WebsiteRequest() || AppRequest():
        _show(ActionStep.ready);
      case _ when _complete:
        await save();
      case _:
        _show(ActionStep.asking);
    }
  }

  Future<void> save() => _try(() async {
    final actions = await engine();
    if (reminder) {
      await actions.setReminder(id, label, at!, arabic: arabic);
      late = await _isLate();
    } else {
      await actions.saveNote(id, label);
    }
    _saved = true;
    return ActionStep.saved;
  });

  Future<bool> _isLate() async {
    try {
      return !await (await engine()).exactTiming();
    } on Object {
      return false; // The reminder itself is saved; this is only a hint.
    }
  }

  Future<void> allowExactTiming() async {
    try {
      await (await engine()).allowExactTiming();
    } on Object {
      // The card keeps saying that the reminder may be late.
    }
  }

  /// Looks again after the user returns from Android settings.
  Future<void> recheck() async {
    if (!late) return;
    late = await _isLate();
    if (!_disposed) notifyListeners();
  }

  Future<void> change({String? text, DateTime? time}) async {
    label = text ?? label;
    at = time ?? at;
    if (_complete) {
      await save();
    } else {
      _show(ActionStep.asking);
    }
  }

  Future<void> undo() => _try(() async {
    final actions = await engine();
    await (reminder ? actions.cancelReminder(id) : actions.deleteNote(id));
    _saved = false;
    return ActionStep.undone;
  });

  Future<void> open([String? app]) => _try(() async {
    final actions = await engine();
    await (app == null ? actions.openWebsite(label) : actions.openApp(app));
    return ActionStep.opened;
  });

  Future<void> _try(Future<ActionStep> Function() task) async {
    if (_busy) return;
    _busy = true;
    _show(ActionStep.working);
    try {
      _show(await task());
    } on Object catch (error) {
      failure = error;
      _show(ActionStep.problem);
    } finally {
      _busy = false;
    }
  }

  var _busy = false;

  void _show(ActionStep next) {
    if (_disposed) return;
    step = next;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class ActionCard extends StatelessWidget {
  const ActionCard({super.key, required this.item, required this.onChat});
  final ActionItem item;

  /// Sends the message as ordinary chat instead.
  final VoidCallback? onChat;

  String tr(String english, String arabic) => item.arabic ? arabic : english;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: item,
    builder: (context, _) {
      final theme = Theme.of(context);
      final website = item.request is WebsiteRequest;
      final app = item.request is AppRequest;
      final (title, detail) = _words(context);
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 560),
          margin: const EdgeInsetsDirectional.only(top: 5, bottom: 5, end: 48),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(22),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(switch (item.step) {
                    ActionStep.problem => Icons.error_outline,
                    ActionStep.undone => Icons.undo,
                    _ when website => Icons.language,
                    _ when app => Icons.apps,
                    _ when item.reminder => Icons.alarm,
                    _ => Icons.sticky_note_2_outlined,
                  }, color: theme.colorScheme.primary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Semantics(
                      liveRegion: true,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            textDirection: contentDirection(title),
                            maxLines: 6,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium,
                          ),
                          if (detail != null)
                            Text(detail, style: theme.textTheme.bodyMedium),
                          if (item.step == ActionStep.saved && item.late)
                            Text(
                              lateReminders(item.arabic),
                              style: theme.textTheme.bodySmall,
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              if (item.step == ActionStep.working)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 10),
                  child: LinearProgressIndicator(),
                )
              else
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 4,
                    children: _buttons(context),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );

  (String, String?) _words(BuildContext context) {
    final when = item.at == null
        ? null
        : actionTime(context, item.at!, item.arabic);
    final named = item.label.isEmpty
        ? (item.reminder ? tr('Reminder', 'تذكير') : tr('Note', 'ملاحظة'))
        : item.label;
    return switch (item.step) {
      ActionStep.problem => (
        item.request is AppRequest ? tr('Open app', 'فتح تطبيق') : named,
        item.request is WebsiteRequest && !validHttps(item.label)
            ? tr(
                'I can only open secure links that start with https://.',
                'أفتح فقط الروابط الآمنة التي تبدأ بـ https://.',
              )
            : actionProblem(item.failure!, item.arabic),
      ),
      ActionStep.undone => (
        named,
        item.reminder
            ? tr('Reminder removed', 'أُلغي التذكير')
            : tr('Note removed', 'حُذفت الملاحظة'),
      ),
      ActionStep.asking when item.label.isEmpty => (
        item.reminder
            ? tr('What should I remind you about?', 'بماذا أذكّرك؟')
            : tr('What should I write down?', 'ماذا أكتب؟'),
        when,
      ),
      ActionStep.asking when item.label.runes.length > ActionEngine.maxLabel =>
        (named, tr('Please shorten this title.', 'اختصر هذا العنوان من فضلك.')),
      ActionStep.asking => (
        named,
        switch (item.request) {
          ReminderRequest(repeats: true) => tr(
            'I can’t repeat reminders yet. When should I remind you once?',
            'لا أستطيع تكرار التذكيرات بعد. متى أذكّرك مرة واحدة؟',
          ),
          _ => tr('When should I remind you?', 'متى أذكّرك؟'),
        },
      ),
      _ => switch (item.request) {
        AppRequest(:final name) when item.apps.isEmpty => (
          name.isEmpty
              ? tr('Which app?', 'أي تطبيق؟')
              : tr(
                  'I can’t find an app called “$name”.',
                  'لا أجد تطبيقًا باسم «$name».',
                ),
          name.isEmpty
              ? tr(
                  'Tell me its name, like “open YouTube”.',
                  'اكتب اسمه، مثل «افتح يوتيوب».',
                )
              : null,
        ),
        AppRequest() => (
          item.apps.length == 1
              ? item.apps.values.single
              : tr('Which app?', 'أي تطبيق؟'),
          item.step == ActionStep.opened ? tr('Opened', 'فُتح') : null,
        ),
        WebsiteRequest() => (
          item.label,
          item.step == ActionStep.opened ? tr('Opened', 'فُتح') : null,
        ),
        ReminderRequest() => (named, when),
        _ => (
          named,
          item.step == ActionStep.saved
              ? tr('Note saved', 'حُفظت الملاحظة')
              : null,
        ),
      },
    };
  }

  List<Widget> _buttons(BuildContext context) {
    Widget button(String text, VoidCallback? onPressed) =>
        TextButton(onPressed: onPressed, child: Text(text));
    final edit = button(tr('Edit', 'تعديل'), () => _edit(context));
    final chat = button(tr('Just chat', 'مجرد محادثة'), onChat);
    switch (item.step) {
      case ActionStep.working || ActionStep.undone:
        return const [];
      case ActionStep.saved:
        return [
          if (item.late)
            button(allowExactLabel(item.arabic), item.allowExactTiming),
          button(tr('Undo', 'تراجع'), item.undo),
          edit,
        ];
      case ActionStep.asking when !item.reminder || item.label.isEmpty:
        return [chat, button(tr('Add it', 'اكتبها'), () => _edit(context))];
      case ActionStep.asking
          when item.label.runes.length > ActionEngine.maxLabel:
        return [chat, edit];
      case ActionStep.asking:
        return [
          for (final time in _suggestions())
            ActionChip(
              label: Text(actionTime(context, time, item.arabic)),
              onPressed: () => item.change(time: time),
            ),
          button(tr('Pick a time', 'اختر الوقت'), () async {
            final day = (item.request as ReminderRequest).day;
            final time = await pickReminderTime(
              context,
              day == null ? null : DateTime(day.year, day.month, day.day, 9),
            );
            if (time != null) await item.change(time: time);
          }),
          chat,
        ];
      case ActionStep.problem when item._saved:
        return [button(tr('Undo', 'تراجع'), item.undo), edit];
      case ActionStep.problem
          when item.request is ReminderRequest || item.request is NoteRequest:
        return [edit, button(tr('Try again', 'إعادة المحاولة'), item.save)];
      case ActionStep.ready || ActionStep.opened || ActionStep.problem:
        return [
          if (item.request is WebsiteRequest && validHttps(item.label))
            FilledButton(onPressed: item.open, child: Text(tr('Open', 'فتح'))),
          for (final app in item.apps.entries)
            FilledButton(
              onPressed: () => item.open(app.key),
              child: Text(
                item.apps.length == 1 ? tr('Open', 'فتح') : _appName(app),
              ),
            ),
          if (item.apps.isEmpty && item.request is AppRequest) chat,
        ];
    }
  }

  /// Two apps can share a name; the package tells them apart.
  String _appName(MapEntry<String, String> app) =>
      item.apps.values.where((name) => name == app.value).length > 1
      ? '${app.value} (${app.key.split('/').first})'
      : app.value;

  List<DateTime> _suggestions() {
    final now = DateTime.now();
    final request = item.request as ReminderRequest;
    DateTime at(DateTime day, int offset, int hour) =>
        DateTime(day.year, day.month, day.day + offset, hour);
    return [
      if (request.repeats && request.at != null)
        request.at!
      else if (request.day case final day?) ...[
        at(day, 0, 9),
        at(day, 0, 13),
        at(day, 0, 18),
      ] else ...[
        DateTime(now.year, now.month, now.day, now.hour + 1, now.minute),
        at(now, 0, 18),
        at(now, 1, 9),
      ],
    ].where((time) => time.isAfter(now)).toList();
  }

  Future<void> _edit(BuildContext context) async {
    if (item.reminder) {
      final result = await editReminder(
        context,
        item.label,
        item.at,
        item.arabic,
      );
      if (result != null) {
        await item.change(text: result.text, time: result.at);
      }
    } else {
      final text = await editNoteText(context, item.label, item.arabic);
      if (text != null) await item.change(text: text);
    }
  }
}
