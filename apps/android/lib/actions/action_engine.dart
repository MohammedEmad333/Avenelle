import 'dart:convert';

import 'package:flutter/services.dart';

import '../chat_api.dart';

typedef ActionData = Map<String, Object?>;
typedef HandoffValidator = Future<void> Function(String action, String target);

enum ActionRisk { read, reversible, sensitive }

enum ActionPermission { apps, web, notes, reminders }

enum ActionStatus {
  proposed,
  rejected,
  approved,
  executing,
  completed,
  failed,
  expired,
  uncertain,
}

class Capability {
  const Capability(
    this.id,
    this.english,
    this.arabic,
    this.description,
    this.input,
    this.output,
    this.permission,
    this.risk, {
    this.confirmation = true,
    this.platform = 'android',
    this.available = true,
    this.timeout = const Duration(seconds: 8),
  });

  final String id, english, arabic, description, output, platform;
  final Map<String, Type> input;
  final ActionPermission permission;
  final ActionRisk risk;
  final bool confirmation, available;
  final Duration timeout;
}

const capabilities = <String, Capability>{
  'apps.list': Capability(
    'apps.list',
    'Find apps',
    'عرض التطبيقات',
    'List launchable apps',
    {},
    'apps',
    ActionPermission.apps,
    ActionRisk.read,
    confirmation: false,
  ),
  'apps.open': Capability(
    'apps.open',
    'Open app',
    'فتح تطبيق',
    'Hand off to an installed launcher',
    {'target': String},
    'handoff',
    ActionPermission.apps,
    ActionRisk.reversible,
  ),
  'web.open': Capability(
    'web.open',
    'Open website',
    'فتح موقع',
    'Hand off an explicit HTTPS destination',
    {'target': String},
    'handoff',
    ActionPermission.web,
    ActionRisk.reversible,
  ),
  'notes.list': Capability(
    'notes.list',
    'Find notes',
    'البحث في الملاحظات',
    'Read notes owned by this account',
    {'query': String},
    'notes',
    ActionPermission.notes,
    ActionRisk.read,
    confirmation: false,
  ),
  'notes.create': Capability(
    'notes.create',
    'Create note',
    'إضافة ملاحظة',
    'Save a private note',
    {'text': String},
    'saved',
    ActionPermission.notes,
    ActionRisk.reversible,
  ),
  'notes.edit': Capability(
    'notes.edit',
    'Edit note',
    'تعديل ملاحظة',
    'Edit a private note',
    {'id': String, 'text': String},
    'saved',
    ActionPermission.notes,
    ActionRisk.reversible,
  ),
  'notes.delete': Capability(
    'notes.delete',
    'Delete note',
    'حذف ملاحظة',
    'Remove a private note',
    {'id': String},
    'deleted',
    ActionPermission.notes,
    ActionRisk.sensitive,
  ),
  'reminders.list': Capability(
    'reminders.list',
    'List reminders',
    'عرض التذكيرات',
    'Read this account’s scheduled reminders',
    {},
    'reminders',
    ActionPermission.reminders,
    ActionRisk.read,
    confirmation: false,
  ),
  'reminders.set': Capability(
    'reminders.set',
    'Save reminder',
    'حفظ تذكير',
    'Create or edit an inexact Android notification',
    {'id': String, 'at': int, 'label': String},
    'scheduled',
    ActionPermission.reminders,
    ActionRisk.reversible,
  ),
  'reminders.cancel': Capability(
    'reminders.cancel',
    'Cancel reminder',
    'إلغاء التذكير',
    'Cancel an account-owned notification',
    {'id': String},
    'cancelled',
    ActionPermission.reminders,
    ActionRisk.reversible,
  ),
};

final _uuid = RegExp(r'^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$');

bool validHttps(String value) {
  if (value.length > 2048 ||
      !value.startsWith('https://') ||
      RegExp(r'[\x00-\x20\x7f-\uffff\\]').hasMatch(value)) {
    return false;
  }
  final uri = Uri.tryParse(value);
  return uri != null &&
      uri.isScheme('https') &&
      uri.userInfo.isEmpty &&
      !value.split(RegExp(r'[/#?]'))[2].contains('@') &&
      !value.split(RegExp(r'[/#?]'))[2].contains('%') &&
      RegExp(r'^[A-Za-z0-9](?:[A-Za-z0-9.-]*[A-Za-z0-9])?$')
          .hasMatch(uri.host) &&
      (!uri.hasPort || uri.port == 443);
}

class ActionException implements Exception {
  const ActionException(this.code);
  final String code;
}

class ActionProposal {
  ActionProposal(
    this.capability,
    ActionData input,
    this.expiresAt, {
    required this.fromAssistant,
  }) : id = generationId(),
       input = Map.unmodifiable(input);

  final Capability capability;
  final ActionData input;
  final String id;
  final DateTime expiresAt;
  final bool fromAssistant;
  final Stopwatch _age = Stopwatch()..start();
}

abstract interface class ActionStore {
  Future<String?> read(String owner);
  Future<void> write(String owner, String data);
}

abstract interface class DeviceActions {
  Future<Object?> invoke(String operation, ActionData arguments);
}

class AndroidActionStore implements ActionStore {
  static const _channel = MethodChannel('avenelle/action-store');

  @override
  Future<String?> read(String owner) =>
      _channel.invokeMethod<String>('read', {'owner': owner});

  @override
  Future<void> write(String owner, String data) =>
      _channel.invokeMethod<void>('write', {'owner': owner, 'data': data});
}

class AndroidDeviceActions implements DeviceActions {
  static const _channel = MethodChannel('avenelle/actions');

  @override
  Future<Object?> invoke(String operation, ActionData arguments) =>
      _channel.invokeMethod<Object?>(operation, arguments);
}

class ActionEngine {
  ActionEngine(
    this.owner,
    this.store,
    this.device, {
    this.validateHandoff,
    DateTime Function()? clock,
  }) : now = clock ?? DateTime.now {
    if (!_uuid.hasMatch(owner)) throw const ActionException('session');
  }

  final String owner;
  final ActionStore store;
  final DeviceActions device;
  final HandoffValidator? validateHandoff;
  final DateTime Function() now;
  final _enabled = <ActionPermission>{};
  final _notes = <String, String>{};
  final _labels = <String, String>{};
  final _history = <ActionData>[];
  final _pending = <String, ActionProposal>{};
  final _approved = <String, ActionProposal>{};
  bool _closed = false;
  bool _loaded = false;
  bool _running = false;
  int _approvalEpoch = 0;
  final _validated = <String>{};

  bool allowed(ActionPermission permission) => _enabled.contains(permission);
  List<ActionData> get history => List.unmodifiable(
    _history.map((row) => Map<String, Object?>.unmodifiable(row)),
  );

  Future<void> open() async {
    final raw = await store.read(owner);
    if (_closed) throw const ActionException('session');
    if (raw != null) {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      _enabled.addAll(
        (data['enabled'] as List).cast<String>().map(
          ActionPermission.values.byName,
        ),
      );
      _notes.addAll(Map<String, String>.from(data['notes'] as Map));
      _labels.addAll(Map<String, String>.from(data['labels'] as Map));
      _history.addAll(
        (data['history'] as List).map((row) {
          final entry = Map<String, Object?>.from(row as Map);
          if (entry['status'] == ActionStatus.executing.name) {
            entry['status'] = ActionStatus.uncertain.name;
          }
          return entry;
        }),
      );
    }
    _loaded = true;
  }

  void _ready() {
    if (_closed || !_loaded) throw const ActionException('session');
    if (_running) throw const ActionException('busy');
  }

  void close() {
    _closed = true;
    invalidateApprovals();
  }

  void invalidateApprovals() {
    _approvalEpoch++;
    _validated.clear();
    _pending.clear();
    _approved.clear();
  }

  Future<void> _save() => store.write(
    owner,
    jsonEncode({
      'enabled': _enabled.map((value) => value.name).toList(),
      'notes': _notes,
      'labels': _labels,
      'history': _history,
    }),
  );

  Future<void> setPermission(ActionPermission permission, bool value) async {
    _ready();
    _running = true;
    final before = allowed(permission);
    try {
      if (value) {
        _enabled.add(permission);
      } else {
        _enabled.remove(permission);
        invalidateApprovals();
      }
      await _save();
      if (!value && permission == ActionPermission.reminders) {
        final result = await device
            .invoke('reminders.revoke', {'owner': owner})
            .timeout(const Duration(seconds: 8));
        if (result != 'cancelled') {
          throw const ActionException('unverified');
        }
      }
    } on Object {
      if (value && !before) _enabled.remove(permission);
      rethrow;
    } finally {
      _running = false;
    }
  }

  ActionProposal propose(
    String id,
    ActionData input, {
    bool fromAssistant = false,
  }) {
    _ready();
    final capability = capabilities[id];
    if (capability == null ||
        !capability.available ||
        capability.platform != 'android') {
      throw const ActionException('unavailable');
    }
    if (!allowed(capability.permission)) {
      throw const ActionException('permission_denied');
    }
    if (input.length != capability.input.length ||
        capability.input.entries.any(
          (rule) => rule.value == String
              ? input[rule.key] is! String
              : input[rule.key] is! int,
        )) {
      throw const ActionException('invalid_action');
    }
    if (input['target'] case final String target) {
      final valid = id == 'web.open'
          ? validHttps(target)
          : target.length <= 256 &&
                !target.contains('..') &&
                RegExp(r'^[A-Za-z0-9_.]+/[A-Za-z0-9_.$]+$').hasMatch(target);
      if (!valid) throw const ActionException('invalid_action');
    }
    if (input['id'] case final String value when !_uuid.hasMatch(value)) {
      throw const ActionException('invalid_action');
    }
    if (input['text'] case final String value
        when value.trim().isEmpty || value.runes.length > 1500) {
      throw const ActionException('invalid_action');
    }
    if (input['label'] case final String value
        when value.trim().isEmpty || value.runes.length > 120) {
      throw const ActionException('invalid_action');
    }
    if (input['query'] case final String value when value.runes.length > 100) {
      throw const ActionException('invalid_action');
    }
    if (input['at'] case final int value) {
      final nowMs = now().millisecondsSinceEpoch;
      if (value <= nowMs ||
          value > nowMs + const Duration(days: 365).inMilliseconds) {
        throw const ActionException('invalid_action');
      }
    }
    final current = now();
    _pending.removeWhere(
      (_, candidate) => !current.isBefore(candidate.expiresAt),
    );
    if (_pending.length >= 20) throw const ActionException('busy');
    final proposal = ActionProposal(
      capability,
      input,
      current.add(const Duration(minutes: 1)),
      fromAssistant: fromAssistant,
    );
    _pending[proposal.id] = proposal;
    return proposal;
  }

  Future<void> validateProposal(ActionProposal proposal) async {
    _ready();
    if (proposal.input['target'] case final String target
        when proposal.fromAssistant) {
      final validate = validateHandoff;
      if (validate == null) throw const ActionException('unavailable');
      await validate(
        proposal.capability.id,
        target,
      ).timeout(proposal.capability.timeout);
      if (!identical(_pending[proposal.id], proposal) || !_fresh(proposal)) {
        throw const ActionException('expired');
      }
      _validated.add(proposal.id);
    }
  }

  void approve(ActionProposal proposal) {
    _ready();
    final validated = _validated.remove(proposal.id);
    if (!_take(proposal) ||
        !proposal.capability.confirmation ||
        (proposal.fromAssistant &&
            proposal.input.containsKey('target') &&
            !validated)) {
      throw const ActionException('approval_required');
    }
    _approved[proposal.id] = proposal;
  }

  bool _fresh(ActionProposal proposal) =>
      now().isBefore(proposal.expiresAt) &&
      proposal._age.elapsed < const Duration(minutes: 1);

  bool _take(ActionProposal proposal) =>
      identical(_pending[proposal.id], proposal) &&
      identical(_pending.remove(proposal.id), proposal) &&
      _fresh(proposal) &&
      allowed(proposal.capability.permission);

  Future<void> reject(ActionProposal proposal) async {
    _ready();
    _validated.remove(proposal.id);
    if (!_take(proposal)) return;
    _running = true;
    try {
      _record(proposal, ActionStatus.rejected);
      await _save();
    } finally {
      _running = false;
    }
  }

  ActionData _record(ActionProposal proposal, ActionStatus status) {
    final event = <String, Object?>{
      'operation': proposal.capability.id,
      'at': now().toUtc().toIso8601String(),
      'status': status.name,
      'approval': proposal.capability.confirmation ? 'required' : 'direct',
    };
    _history.insert(0, event);
    if (_history.length > 120) _history.removeLast();
    return event;
  }

  Future<Object?> execute(
    ActionProposal proposal, {
    required bool arabic,
  }) async {
    _ready();
    final capability = proposal.capability;
    final authorized = capability.confirmation
        ? identical(_approved[proposal.id], proposal) &&
              identical(_approved.remove(proposal.id), proposal)
        : _take(proposal);
    if (!authorized || !allowed(capability.permission)) {
      throw const ActionException('approval_required');
    }
    if (!_fresh(proposal)) {
      throw const ActionException('expired');
    }

    final notes = Map<String, String>.of(_notes);
    final labels = Map<String, String>.of(_labels);
    _running = true;
    final event = _record(proposal, ActionStatus.executing);
    event['approval'] = capability.confirmation ? 'approved' : 'direct';
    final epoch = _approvalEpoch;
    var started = false;
    var confirmed = false;
    try {
      if (capability.confirmation) await _save();
      if (_closed || epoch != _approvalEpoch || !_fresh(proposal)) {
        throw const ActionException('expired');
      }
      started = true;
      final result = await _perform(
        proposal,
        arabic,
      ).timeout(capability.timeout);
      final valid = switch (capability.output) {
        'notes' || 'apps' => result is Map<String, String>,
        'reminders' => result is List<ActionData>,
        _ => result == capability.output,
      };
      if (!valid) throw const ActionException('unverified');
      confirmed = true;
      event['status'] = ActionStatus.completed.name;
      event['result'] = capability.output;
      await _save();
      return result;
    } on Object catch (failure) {
      _notes
        ..clear()
        ..addAll(notes);
      _labels
        ..clear()
        ..addAll(labels);
      final native = capability.permission != ActionPermission.notes;
      final code = switch (failure) {
        ActionException(:final code) => code,
        PlatformException(:final code)
            when {
              'unavailable',
              'permission_denied',
              'inactive',
              'invalid_action',
            }.contains(code) =>
          code,
        _ => started && native ? 'uncertain' : 'failed',
      };
      event['status'] =
          (started &&
                      native &&
                      (confirmed || code == 'uncertain' || code == 'unverified')
                  ? ActionStatus.uncertain
                  : code == 'expired'
                  ? ActionStatus.expired
                  : ActionStatus.failed)
              .name;
      event.remove('result');
      event['reason'] = code;
      try {
        await _save();
      } on Object {
        // A durable executing record is recovered as uncertain on reopen.
      }
      throw ActionException(
        event['status'] == ActionStatus.uncertain.name ? 'uncertain' : code,
      );
    } finally {
      _running = false;
    }
  }

  Future<Object?> _perform(ActionProposal proposal, bool arabic) async {
    final input = proposal.input;
    final id = input['id'] as String? ?? proposal.id;
    switch (proposal.capability.id) {
      case 'notes.list':
        final q = (input['query'] as String).toLowerCase();
        return Map<String, String>.fromEntries(
          _notes.entries.where((item) => item.value.toLowerCase().contains(q)),
        );
      case 'notes.create':
        if (_notes.length >= 60) throw const ActionException('limit');
        _notes[id] = (input['text'] as String).trim();
        return 'saved';
      case 'notes.edit':
        if (!_notes.containsKey(id)) throw const ActionException('unavailable');
        _notes[id] = (input['text'] as String).trim();
        return 'saved';
      case 'notes.delete':
        if (_notes.remove(id) == null) {
          throw const ActionException('unavailable');
        }
        return 'deleted';
      case 'apps.list':
        return Map<String, String>.from(
          await device.invoke('apps.list', const {}) as Map,
        );
      case 'reminders.list':
        final rows =
            await device.invoke('reminders.list', {'owner': owner}) as List;
        return rows.map((row) {
          final item = Map<String, Object?>.from(row as Map);
          if (item['id'] is! String ||
              item['at'] is! int ||
              !{
                'pending',
                'cancelled',
                'posted',
                'permission_denied',
                'failed',
                'delivering',
              }.contains(item['status'])) {
            throw const ActionException('unverified');
          }
          return item..['label'] = _labels[item['id']];
        }).toList();
      case 'reminders.set':
        final result = await device.invoke('reminders.set', {
          'owner': owner,
          'id': id,
          'at': input['at'],
          'arabic': arabic,
        });
        if (result == 'scheduled') _labels[id] = input['label'] as String;
        return result;
      case 'reminders.cancel':
        final result = await device.invoke('reminders.cancel', {
          'owner': owner,
          'id': id,
        });
        if (result == 'cancelled') _labels.remove(id);
        return result;
      default:
        return device.invoke(proposal.capability.id, {
          'target': input['target'],
        });
    }
  }
}
