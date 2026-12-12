import 'package:material_ui/material_ui.dart';

import '../chat_api.dart';
import 'action_engine.dart';

enum ActionIntent { apps, website, note, notes, reminder }

class ActionDraft {
  const ActionDraft(this.intent, [this.value = '']);
  final ActionIntent intent;
  final String value;

  static ActionDraft? fromChat(String message) {
    const phrases = <ActionIntent, List<String>>{
      ActionIntent.website: [
        'open https://',
        'open this website',
        'افتح https://',
        'افتح الموقع ',
      ],
      ActionIntent.apps: [
        'open my browser',
        'open browser',
        'open app',
        'افتح المتصفح',
        'افتح تطبيق',
      ],
      ActionIntent.note: [
        'create a note',
        'write a note',
        'أنشئ ملاحظة',
        'اكتب ملاحظة',
      ],
      ActionIntent.notes: [
        'show me my saved notes',
        'show notes',
        'اعرض ملاحظاتي',
      ],
      ActionIntent.reminder: ['remind me', 'ذكّرني', 'ذكرني'],
    };
    final query = message.trim();
    final lower = query.toLowerCase();
    for (final entry in phrases.entries) {
      for (final prefix in entry.value) {
        if (!lower.startsWith(prefix)) continue;
        if (lower.length > prefix.length &&
            !prefix.endsWith('https://') &&
            !prefix.endsWith(' ') &&
            !RegExp(r'[\s:,.]').hasMatch(lower[prefix.length])) {
          continue;
        }
        final value = prefix.endsWith('https://')
            ? query.substring(prefix.length - 8).trim()
            : query.substring(prefix.length).trim();
        return ActionDraft(entry.key, value);
      }
    }
    return null;
  }
}

class ActionScreen extends StatefulWidget {
  const ActionScreen({
    super.key,
    required this.engine,
    required this.arabic,
    this.draft,
  });

  final ActionEngine engine;
  final bool arabic;
  final ActionDraft? draft;

  @override
  State<ActionScreen> createState() => _ActionScreenState();
}

class _ActionScreenState extends State<ActionScreen>
    with WidgetsBindingObserver {
  ActionEngine get engine => widget.engine;
  ActionDraft? _draft;
  var _ready = false;
  var _busy = false;
  String? _status;
  String? _conversationResult;
  var _notes = <String, String>{};
  var _reminders = <ActionData>[];
  var _search = '';

  String tr(String english, String arabic) => widget.arabic ? arabic : english;
  String name(Capability capability) =>
      widget.arabic ? capability.arabic : capability.english;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _draft = widget.draft;
    _run(() async {
      await engine.open();
      if (!mounted) return;
      setState(() => _ready = true);
      await _refresh();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) engine.invalidateApprovals();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    engine.close();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() task) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      await task();
    } on Object catch (failure) {
      if (mounted) {
        final code = failure is ActionException ? failure.code : 'failed';
        setState(() => _status = _label(code));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _label(String code) => switch (code) {
    'completed' => tr('Completed', 'اكتمل'),
    'approved' => tr('Approved', 'تمت الموافقة'),
    'direct' => tr('Direct read', 'قراءة مباشرة'),
    'required' => tr('Approval required', 'تحتاج إلى موافقة'),
    'rejected' => tr('Rejected', 'رُفض'),
    'pending' || 'scheduled' => tr('Scheduled', 'مُجدول'),
    'posted' => tr('Notification posted', 'أُرسل الإشعار'),
    'cancelled' => tr('Cancelled', 'أُلغي'),
    'expired' => tr('Approval expired', 'انتهت صلاحية الموافقة'),
    'permission_denied' => tr(
      'Permission denied or disabled',
      'الإذن مرفوض أو معطّل',
    ),
    'approval_required' => tr(
      'Approval is no longer valid',
      'الموافقة لم تعد صالحة',
    ),
    'unavailable' => tr('Unavailable', 'غير متاح'),
    'delivering' || 'executing' || 'uncertain' => tr(
      'Outcome uncertain. Check before trying again.',
      'النتيجة غير مؤكدة. تحقّق قبل إعادة المحاولة.',
    ),
    'handoff' => tr('Android accepted the handoff', 'قبل أندرويد طلب الفتح'),
    'invalid_action' => tr(
      'Check the destination or action details',
      'تحقّق من الوجهة أو تفاصيل الإجراء',
    ),
    'saved' => tr('Saved', 'تم الحفظ'),
    'deleted' => tr('Deleted', 'تم الحذف'),
    'notes' ||
    'apps' ||
    'reminders' => tr('Results available', 'النتائج متاحة'),
    _ => tr('Action failed', 'تعذّر تنفيذ الإجراء'),
  };

  Future<Object?> _action(
    String id,
    ActionData data, {
    String? detail,
    bool assistant = false,
  }) async {
    final proposal = engine.propose(id, data, fromAssistant: assistant);
    if (proposal.capability.confirmation) {
      await engine.validateProposal(proposal);
      if (!mounted) return null;
      final approved = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(name(proposal.capability)),
          content: SingleChildScrollView(
            child: SelectableText(detail ?? name(proposal.capability)),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr('Reject', 'رفض')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(tr('Approve once', 'موافقة لمرة واحدة')),
            ),
          ],
        ),
      );
      if (!mounted) return null;
      if (approved != true) {
        await engine.reject(proposal);
        return null;
      }
      engine.approve(proposal);
    }
    final result = await engine.execute(proposal, arabic: widget.arabic);
    if (mounted && result is String) {
      setState(() {
        _status = _label(result);
        if (assistant) {
          _conversationResult =
              '${name(proposal.capability)} · ${_label(result)}';
        }
      });
    }
    return result;
  }

  Future<void> _refresh() async {
    final notes = engine.allowed(ActionPermission.notes)
        ? await _action('notes.list', {'query': _search}) as Map<String, String>
        : <String, String>{};
    if (!mounted) return;
    final reminders = engine.allowed(ActionPermission.reminders)
        ? await _action('reminders.list', const {}) as List<ActionData>
        : <ActionData>[];
    if (mounted) {
      setState(() {
        _notes = notes;
        _reminders = reminders;
      });
    }
  }

  Future<String?> _input(
    String title,
    String initial, {
    required int limit,
    int lines = 1,
  }) async {
    var value = initial;
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextFormField(
          initialValue: value,
          onChanged: (text) => value = text,
          maxLength: limit,
          maxLines: lines,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('Cancel', 'إلغاء')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, value.trim()),
            child: Text(tr('Review', 'مراجعة')),
          ),
        ],
      ),
    );
  }

  Future<void> _note({
    String? id,
    String initial = '',
    bool assistant = false,
  }) async {
    final value = await _input(
      tr('Note', 'ملاحظة'),
      initial,
      limit: 1500,
      lines: 5,
    );
    if (!mounted || value == null || value.isEmpty) return;
    await _action(
      id == null ? 'notes.create' : 'notes.edit',
      {'text': value, 'id': ?id},
      detail: value,
      assistant: assistant,
    );
    if (mounted) await _refresh();
  }

  Future<void> _website({String initial = '', bool assistant = false}) async {
    final url = initial.isEmpty
        ? await _input(tr('HTTPS URL', 'رابط HTTPS'), '', limit: 2048)
        : initial;
    if (!mounted || url == null || url.isEmpty) return;
    await _action(
      'web.open',
      {'target': url},
      detail: url,
      assistant: assistant,
    );
  }

  Future<void> _apps({bool assistant = false}) async {
    final apps = await _action('apps.list', const {}) as Map<String, String>;
    if (!mounted) return;
    if (apps.isEmpty) throw const ActionException('unavailable');
    final target = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(tr('Choose an installed app', 'اختر تطبيقًا مثبّتًا')),
        children: [
          for (final entry in apps.entries)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, entry.key),
              child: Text(entry.value),
            ),
        ],
      ),
    );
    if (mounted && target != null) {
      await _action(
        'apps.open',
        {'target': target},
        detail: '${apps[target]}\n$target',
        assistant: assistant,
      );
    }
  }

  Future<void> _reminder({
    ActionData? item,
    String initial = '',
    bool assistant = false,
  }) async {
    final allowed = await engine.device
        .invoke('notifications.request', const {})
        .timeout(const Duration(minutes: 2));
    if (allowed != true) throw const ActionException('permission_denied');
    if (!mounted) return;
    final current = DateTime.now();
    final previous = item == null
        ? current.add(const Duration(days: 1))
        : DateTime.fromMillisecondsSinceEpoch(item['at'] as int);
    final date = await showDatePicker(
      context: context,
      initialDate: previous.isBefore(current) ? current : previous,
      firstDate: current,
      lastDate: current.add(const Duration(days: 365)),
    );
    if (!mounted || date == null) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(previous),
    );
    if (!mounted || time == null) return;
    final at = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    if (at.hour != time.hour || at.minute != time.minute) {
      throw const ActionException('invalid_action');
    }
    final label = await _input(
      tr('Reminder title', 'عنوان التذكير'),
      item?['label'] as String? ?? initial,
      limit: 120,
    );
    if (!mounted || label == null || label.isEmpty) return;
    await _action(
      'reminders.set',
      {
        'id': item?['id'] ?? generationId(),
        'at': at.millisecondsSinceEpoch,
        'label': label,
      },
      detail: '$label\n${_time(at)}',
      assistant: assistant,
    );
    if (mounted) await _refresh();
  }

  String _time(DateTime time) =>
      '${MaterialLocalizations.of(context).formatMediumDate(time)} · '
      '${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(time))} (${time.timeZoneName})';

  Future<void> _continueDraft(ActionDraft draft) async {
    switch (draft.intent) {
      case ActionIntent.apps:
        await _apps(assistant: true);
      case ActionIntent.website:
        await _website(initial: draft.value, assistant: true);
      case ActionIntent.note:
        await _note(initial: draft.value, assistant: true);
      case ActionIntent.notes:
        if (!engine.allowed(ActionPermission.notes)) {
          throw const ActionException('permission_denied');
        }
        await _refresh();
      case ActionIntent.reminder:
        await _reminder(initial: draft.value, assistant: true);
    }
    if (mounted) setState(() => _draft = null);
  }

  String _permission(ActionPermission permission) => switch (permission) {
    ActionPermission.apps => tr('Installed apps', 'التطبيقات المثبّتة'),
    ActionPermission.web => tr('HTTPS links', 'روابط HTTPS'),
    ActionPermission.notes => tr('Private notes', 'ملاحظات خاصة'),
    ActionPermission.reminders => tr(
      'Reminder notifications',
      'إشعارات التذكير',
    ),
  };

  String _permissionDetail(ActionPermission permission) => switch (permission) {
    ActionPermission.apps => tr(
      'Find and open launchable apps you select.',
      'ابحث عن التطبيقات القابلة للفتح واختر ما تريد فتحه.',
    ),
    ActionPermission.web => tr(
      'Open an HTTPS address you approve.',
      'افتح عنوان HTTPS توافق عليه.',
    ),
    ActionPermission.notes => tr(
      'Manage encrypted notes on this device.',
      'أدر ملاحظاتك المشفّرة على هذا الجهاز.',
    ),
    ActionPermission.reminders => tr(
      'Schedule notifications you approve.',
      'جدوِل الإشعارات التي توافق عليها.',
    ),
  };

  @override
  Widget build(BuildContext context) => PopScope<String>(
    canPop: !_busy,
    child: Scaffold(
      appBar: AppBar(
        title: Text(tr('Actions', 'الإجراءات')),
        actions: [
          if (_conversationResult case final result?)
            IconButton(
              tooltip: tr(
                'Return result to chat',
                'إعادة النتيجة إلى المحادثة',
              ),
              onPressed: _busy ? null : () => Navigator.pop(context, result),
              icon: const Icon(Icons.reply),
            ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_status case final value?)
              Semantics(liveRegion: true, child: Text(value)),
            if (_busy && (ModalRoute.isCurrentOf(context) ?? true))
              const LinearProgressIndicator(),
            if (_ready) ...[
              Text(
                tr('Action permissions', 'أذونات الإجراءات'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              for (final permission in ActionPermission.values)
                SwitchListTile(
                  title: Text(_permission(permission)),
                  subtitle: Text(_permissionDetail(permission)),
                  value: engine.allowed(permission),
                  onChanged: _busy
                      ? null
                      : (value) => _run(() async {
                          await engine.setPermission(permission, value);
                          await _refresh();
                        }),
                ),
              if (_draft case final draft?)
                ListTile(
                  title: Text(tr('Assistant proposal', 'اقتراح المساعد')),
                  subtitle: Text(
                    draft.value.isEmpty
                        ? tr(
                            'Review the action and choose its details.',
                            'راجع الإجراء واختر تفاصيله.',
                          )
                        : draft.value,
                  ),
                  trailing: IconButton(
                    tooltip: tr('Review proposal', 'مراجعة الاقتراح'),
                    onPressed: _busy
                        ? null
                        : () => _run(() => _continueDraft(draft)),
                    icon: const Icon(Icons.fact_check_outlined),
                  ),
                ),
              Wrap(
                spacing: 8,
                children: [
                  if (engine.allowed(ActionPermission.apps))
                    OutlinedButton(
                      onPressed: _busy ? null : () => _run(_apps),
                      child: Text(name(capabilities['apps.open']!)),
                    ),
                  if (engine.allowed(ActionPermission.web))
                    OutlinedButton(
                      onPressed: _busy ? null : () => _run(_website),
                      child: Text(name(capabilities['web.open']!)),
                    ),
                  if (engine.allowed(ActionPermission.notes))
                    OutlinedButton(
                      onPressed: _busy ? null : () => _run(_note),
                      child: Text(name(capabilities['notes.create']!)),
                    ),
                  if (engine.allowed(ActionPermission.reminders))
                    OutlinedButton(
                      onPressed: _busy ? null : () => _run(_reminder),
                      child: Text(name(capabilities['reminders.set']!)),
                    ),
                ],
              ),
              if (engine.allowed(ActionPermission.notes)) ...[
                TextFormField(
                  enabled: !_busy,
                  maxLength: 100,
                  keyboardType: TextInputType.text,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    labelText: tr('Search notes', 'البحث في الملاحظات'),
                  ),
                  onFieldSubmitted: (value) => _run(() async {
                    _search = value;
                    await _refresh();
                  }),
                ),
                for (final note in _notes.entries)
                  ListTile(
                    title: Text(note.value),
                    onTap: _busy
                        ? null
                        : () => _run(
                            () => _note(id: note.key, initial: note.value),
                          ),
                    trailing: IconButton(
                      tooltip: tr('Delete note', 'حذف الملاحظة'),
                      icon: const Icon(Icons.delete_outline),
                      onPressed: _busy
                          ? null
                          : () => _run(() async {
                              await _action('notes.delete', {
                                'id': note.key,
                              }, detail: note.value);
                              if (mounted) await _refresh();
                            }),
                    ),
                  ),
              ],
              if (engine.allowed(ActionPermission.reminders)) ...[
                for (final item in _reminders)
                  ListTile(
                    title: Text(
                      item['label'] as String? ?? tr('Reminder', 'تذكير'),
                    ),
                    subtitle: Text(
                      '${_time(DateTime.fromMillisecondsSinceEpoch(item['at'] as int))}\n${_label(item['status'] as String)}',
                    ),
                    onTap: _busy
                        ? null
                        : () => _run(() => _reminder(item: item)),
                    trailing: IconButton(
                      tooltip: tr('Cancel reminder', 'إلغاء التذكير'),
                      icon: const Icon(Icons.cancel_outlined),
                      onPressed: _busy
                          ? null
                          : () => _run(() async {
                              await _action(
                                'reminders.cancel',
                                {'id': item['id']},
                                detail: _time(
                                  DateTime.fromMillisecondsSinceEpoch(
                                    item['at'] as int,
                                  ),
                                ),
                              );
                              if (mounted) await _refresh();
                            }),
                    ),
                  ),
              ],
              const Divider(),
              Text(
                tr('Action history', 'سجل الإجراءات'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              for (final event in engine.history)
                ListTile(
                  title: Text(name(capabilities[event['operation']]!)),
                  subtitle: Text(
                    '${_time(DateTime.parse(event['at'] as String).toLocal())}\n'
                    '${_label(event['approval'] as String)} · ${_label(event['status'] as String)}'
                    '${event['result'] == null ? '' : '\n${_label(event['result'] as String)}'}'
                    '${event['reason'] == null ? '' : '\n${_label(event['reason'] as String)}'}',
                  ),
                ),
            ],
          ],
        ),
      ),
    ),
  );
}
