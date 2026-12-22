import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import 'chat_api.dart';
import 'memory_repository.dart';
import 'strings.dart';
import 'text_direction.dart';

class MemoryScreen extends StatefulWidget {
  const MemoryScreen({
    super.key,
    required this.repository,
    required this.arabic,
    this.conversation,
  });
  final MemoryRepository repository;
  final bool arabic;
  final String? conversation;

  @override
  State<MemoryScreen> createState() => _MemoryScreenState();
}

class _MemoryScreenState extends State<MemoryScreen> {
  MemoryRepository get repository => widget.repository;
  bool _busy = false;
  bool? _conversationEnabled;
  String? _error;
  String _query = '';
  String _category = '';

  String tr(String key) => label(key, widget.arabic);

  @override
  void initState() {
    super.initState();
    _run(() async {
      await repository.open();
      if (widget.conversation case final id? when repository.syncEnabled) {
        _conversationEnabled = await repository.conversationEnabled(id);
      }
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on ApiFailure catch (error) {
      _error = switch (error.code) {
        'busy' => 'memoryConflict',
        'server' => 'memoryStorage',
        _ => error.code,
      };
    } on Object {
      _error = 'memoryStorage';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit({MemoryItem? item, bool proposal = false}) async {
    var content = item?.content ?? '';
    var category = item?.category ?? 'communication';
    var send = item?.cloud ?? false;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(
            tr(
              proposal
                  ? 'memoryApprove'
                  : item == null
                  ? 'memoryAdd'
                  : 'memoryEdit',
            ),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  initialValue: content,
                  maxLength: 300,
                  maxLines: 4,
                  decoration: InputDecoration(labelText: tr('memoryContent')),
                  onChanged: (value) => content = value,
                ),
                if (!proposal)
                  DropdownButtonFormField<String>(
                    initialValue: category,
                    decoration: InputDecoration(
                      labelText: tr('memoryCategory'),
                    ),
                    items: [
                      for (final value in memoryCategories)
                        DropdownMenuItem(
                          value: value,
                          child: Text(tr('memoryCategory_$value')),
                        ),
                    ],
                    onChanged: (value) =>
                        update(() => category = value ?? category),
                  ),
                if (!proposal && repository.syncEnabled)
                  CheckboxListTile(
                    title: Text(tr('memorySync')),
                    value: send,
                    onChanged: item?.cloud == true
                        ? null
                        : (value) => update(() => send = value ?? false),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: Text(tr('memoryClose')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(tr('memorySubmit')),
            ),
          ],
        ),
      ),
    );
    if (accepted != true || !mounted) return;
    await _run(
      () => proposal
          ? repository.review(item!, true, edited: content)
          : repository.save(content, category, send, item: item),
    );
  }

  Future<void> _confirm(
    String title,
    String description,
    Future<void> Function() action,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(tr(title)),
        content: Text(tr(description)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: Text(tr('memoryClose')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(tr('memoryDelete')),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) await _run(action);
  }

  Future<void> _export(bool cloud) => _run(() async {
    final value = cloud
        ? await repository.exportCloud()
        : repository.exportLocal();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(tr(cloud ? 'memoryExportCloud' : 'memoryExportLocal')),
        content: SingleChildScrollView(
          child: SelectableText(
            const JsonEncoder.withIndent('  ').convert(value),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: Text(tr('memoryClose')),
          ),
        ],
      ),
    );
  });

  Widget _record(MemoryItem item) {
    final canChange =
        !_busy &&
        repository.enabled &&
        !repository.pending(item.id) &&
        (!item.cloud || repository.syncEnabled);
    return Card(
      child: ListTile(
        title: Text(
          item.content,
          textDirection: contentDirection(item.content),
        ),
        subtitle: Text(
          "${tr('memoryCategory_${item.category}')} · "
          "${tr(repository.pending(item.id)
              ? 'memoryQueue'
              : item.cloud
              ? 'memoryCloud'
              : 'memoryLocal')} · "
          "${tr(item.state == 'proposed' ? 'memoryProposal' : 'memoryApproved')}",
        ),
        onTap: () => showDialog<void>(
          context: context,
          builder: (dialog) => AlertDialog(
            title: Text(tr('memoryTitle')),
            content: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  SelectableText(
                    item.content,
                    textDirection: contentDirection(item.content),
                  ),
                  Text(
                    "${tr('memoryProvenance')} · ${tr(item.source == 'mock_proposal' ? 'memorySourceProposal' : 'memoryApproved')}",
                  ),
                  Text(
                    "${tr('memoryExpires')} · ${item.expiresAt.toLocal().toString().split(' ').first}",
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: Text(tr('memoryClose')),
              ),
            ],
          ),
        ),
        trailing: Wrap(
          children: item.state == 'proposed'
              ? [
                  IconButton(
                    tooltip: tr('memoryApprove'),
                    onPressed: canChange
                        ? () => _edit(item: item, proposal: true)
                        : null,
                    icon: const Icon(Icons.check),
                  ),
                  IconButton(
                    tooltip: tr('memoryReject'),
                    onPressed: canChange
                        ? () => _run(() => repository.review(item, false))
                        : null,
                    icon: const Icon(Icons.close),
                  ),
                ]
              : [
                  IconButton(
                    tooltip: tr('memoryEdit'),
                    onPressed: canChange ? () => _edit(item: item) : null,
                    icon: const Icon(Icons.edit_outlined),
                  ),
                  IconButton(
                    tooltip: tr('memoryDelete'),
                    onPressed: canChange
                        ? () => _run(() => repository.remove(item))
                        : null,
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final matches = repository.visible
        .where(
          (item) =>
              (_category.isEmpty || _category == item.category) &&
              item.content.toLowerCase().contains(_query.toLowerCase()),
        )
        .toList();
    final canSync = !_busy && repository.enabled && repository.syncEnabled;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('memoryTitle')),
        actions: [
          PopupMenuButton<String>(
            enabled: !_busy,
            onSelected: (action) {
              switch (action) {
                case 'memoryExportLocal':
                  _export(false);
                case 'memoryExportCloud':
                  _export(true);
                case 'memoryRemoveLocal':
                  _confirm(
                    action,
                    'memoryClearLocalNote',
                    repository.clearLocal,
                  );
                case 'memoryRemoveCloud':
                  _confirm(
                    action,
                    'memoryClearCloudNote',
                    repository.clearCloud,
                  );
                case 'memoryRemoveBoth':
                  _confirm(action, 'memoryClearBothNote', () async {
                    await repository.clearCloud();
                    await repository.clearLocal();
                  });
              }
            },
            itemBuilder: (_) => [
              for (final key in [
                'memoryExportLocal',
                'memoryExportCloud',
                'memoryRemoveLocal',
                'memoryRemoveCloud',
                'memoryRemoveBoth',
              ])
                PopupMenuItem(value: key, child: Text(tr(key))),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.all(18),
              children: [
                Text(tr('memoryPrivacy')),
                if (_busy) const LinearProgressIndicator(),
                if (_error case final error?) Text(tr(error)),
                if (repository.conflict) Text(tr('memoryRecovered')),
                SwitchListTile(
                  title: Text(tr('memoryEnable')),
                  value: repository.enabled,
                  onChanged: _busy
                      ? null
                      : (value) => _run(
                          () => repository.configure(
                            value,
                            repository.syncEnabled,
                          ),
                        ),
                ),
                SwitchListTile(
                  title: Text(tr('memorySync')),
                  value: repository.syncEnabled,
                  onChanged: _busy
                      ? null
                      : (value) => _run(() async {
                          await repository.configure(repository.enabled, value);
                          if (widget.conversation case final id? when value) {
                            _conversationEnabled = await repository
                                .conversationEnabled(id);
                          }
                        }),
                ),
                if (widget.conversation case final id?)
                  if (repository.syncEnabled)
                    SwitchListTile(
                      title: Text(tr('memoryConversation')),
                      value: _conversationEnabled ?? false,
                      onChanged: canSync && _conversationEnabled != null
                          ? (value) => _run(() async {
                              await repository.setConversationEnabled(
                                id,
                                value,
                              );
                              _conversationEnabled = value;
                            })
                          : null,
                    ),
                Wrap(
                  spacing: 8,
                  children: [
                    FilledButton(
                      onPressed: _busy || !repository.enabled ? null : _edit,
                      child: Text(tr('memoryAdd')),
                    ),
                    OutlinedButton(
                      onPressed: canSync
                          ? () => _run(repository.synchronize)
                          : null,
                      child: Text(
                        "${tr('memorySyncNow')} (${repository.pendingCount})",
                      ),
                    ),
                    TextButton(
                      onPressed: canSync
                          ? () => _run(() => repository.propose('concise'))
                          : null,
                      child: Text(tr('memorySuggest')),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                TextField(
                  decoration: InputDecoration(labelText: tr('memorySearch')),
                  onChanged: (value) => setState(() => _query = value),
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  key: const Key('memoryCategoryFilter'),
                  initialValue: '',
                  decoration: InputDecoration(labelText: tr('memoryCategory')),
                  items: [
                    DropdownMenuItem(
                      value: '',
                      child: Text(tr('memoryAllCategories')),
                    ),
                    for (final value in memoryCategories)
                      DropdownMenuItem(
                        value: value,
                        child: Text(tr('memoryCategory_$value')),
                      ),
                  ],
                  onChanged: (value) => setState(() => _category = value ?? ''),
                ),
                const SizedBox(height: 12),
                if (matches.isEmpty && !_busy) Text(tr('memoryEmpty')),
                for (final item in matches) _record(item),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
