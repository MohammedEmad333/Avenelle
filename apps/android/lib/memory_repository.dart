import 'dart:convert';

import 'package:flutter/services.dart';

import 'chat_api.dart';

typedef MemoryJson = Map<String, dynamic>;

abstract interface class MemoryStorage {
  Future<String?> read(String owner);
  Future<void> write(String owner, String data);
  Future<void> clear(String owner);
}

class AndroidMemoryStorage implements MemoryStorage {
  static const _channel = MethodChannel('avenelle/memory');

  @override
  Future<String?> read(String owner) =>
      _channel.invokeMethod<String>('read', {'owner': owner});

  @override
  Future<void> write(String owner, String data) =>
      _channel.invokeMethod<void>('write', {'owner': owner, 'data': data});

  @override
  Future<void> clear(String owner) =>
      _channel.invokeMethod<void>('clear', {'owner': owner});
}

const memoryCategories = [
  'communication',
  'interest',
  'project',
  'learning',
  'fact',
  'task',
];

class MemoryItem {
  const MemoryItem(
    this.id,
    this.content,
    this.category,
    this.source,
    this.state,
    this.revision,
    this.cloud,
    this.expiresAt,
    this.createdAt,
    this.updatedAt,
  );

  final String id, content, category, source, state;
  final int revision;
  final bool cloud;
  final DateTime expiresAt, createdAt, updatedAt;
  bool get expired => !expiresAt.isAfter(DateTime.now());

  factory MemoryItem.fromJson(MemoryJson data, {bool? cloud}) => MemoryItem(
    data['id'] as String,
    data['content'] as String? ?? '',
    data['category'] as String,
    data['source'] as String,
    data['state'] as String,
    data['revision'] as int,
    cloud ?? data['cloud'] as bool,
    DateTime.parse(data['expires_at'] as String),
    DateTime.parse(data['created_at'] as String),
    DateTime.parse(data['updated_at'] as String),
  );

  MemoryJson json() => {
    'id': id,
    'content': content,
    'category': category,
    'source': source,
    'state': state,
    'revision': revision,
    'cloud': cloud,
    'expires_at': expiresAt.toIso8601String(),
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };
}

/// Serialized by the screen. Each change atomically persists records and its outbox.
class MemoryRepository {
  MemoryRepository(this.owner, this.storage, this.cloud);
  final String owner;
  final MemoryStorage storage;
  final MemoryCloud cloud;

  bool enabled = false;
  bool syncEnabled = false;
  bool conflict = false;
  bool _settingsPending = false;
  String? _epoch;
  int _cursor = 0;
  final _items = <String, MemoryItem>{};
  final _pending = <String, MemoryJson>{};
  bool _closed = false;

  List<MemoryItem> get visible =>
      _items.values.where((item) => !item.expired).toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  bool pending(String id) => _pending.containsKey(id);
  int get pendingCount => _pending.length;

  Future<void> open() async {
    final text = await storage.read(owner);
    if (_closed || text == null) return;
    final data = jsonDecode(text) as MemoryJson;
    enabled = data['enabled'] as bool;
    syncEnabled = data['sync'] as bool;
    _settingsPending = data['settings_pending'] as bool? ?? false;
    _epoch = data['epoch'] as String?;
    _cursor = data['cursor'] as int;
    for (final value in data['items'] as List) {
      final item = MemoryItem.fromJson(value as MemoryJson);
      if (!item.expired) _items[item.id] = item;
    }
    final queue = data['pending'] as MemoryJson;
    for (final entry in queue.entries) {
      final operation = entry.value as MemoryJson;
      final expires = operation['local_expires'] as String?;
      if (expires == null || DateTime.parse(expires).isAfter(DateTime.now())) {
        _pending[entry.key] = operation;
      }
    }
    await _persist();
  }

  Future<void> _persist() {
    if (_closed) return Future<void>.value();
    cloud.setMemoryConsent(owner, enabled && syncEnabled);
    return storage.write(
      owner,
      jsonEncode({
        'enabled': enabled,
        'sync': syncEnabled,
        'epoch': _epoch,
        'cursor': _cursor,
        'settings_pending': _settingsPending,
        'items': _items.values.map((item) => item.json()).toList(),
        'pending': _pending,
      }),
    );
  }

  Future<Object?> _remote(String method, String path, {MemoryJson? body}) {
    if (_closed) throw const ApiFailure('session');
    return cloud.memoryRequest(owner, method, path, body: body);
  }

  Future<void> configure(bool allowMemory, bool allowSync) async {
    enabled = allowMemory;
    if (!allowSync) syncEnabled = false;
    if (!allowSync && _epoch == null && !_settingsPending) {
      await _persist();
      return;
    }
    _settingsPending = true;
    await _persist();
    final config = await _remote(
      'PUT',
      '/settings',
      body: {'enabled': enabled, 'sync_enabled': allowSync},
    ) as MemoryJson;
    if (_closed) return;
    _settingsPending = false;
    syncEnabled = allowSync;
    await _applyEpoch(config);
  }

  Future<void> _applyEpoch(MemoryJson config) async {
    final epoch = config['epoch'] as String?;
    if (_epoch != epoch) {
      if (_epoch != null) {
        conflict = true;
        _pending.clear();
        _items.removeWhere((_, item) => item.cloud);
      }
      _epoch = epoch;
      _cursor = 0;
    }
    await _persist();
  }

  Future<void> save(
    String content,
    String category,
    bool synchronize, {
    MemoryItem? item,
  }) async {
    if (!enabled || !memoryCategories.contains(category)) {
      throw const ApiFailure('memoryDisabled');
    }
    content = content.trim();
    if (content.isEmpty || content.runes.length > 300) {
      throw const ApiFailure('memoryLimit');
    }
    if (synchronize && (!syncEnabled || _epoch == null)) {
      throw const ApiFailure('memoryDisabled');
    }
    if (item?.cloud == true && !synchronize) throw const ApiFailure('invalid');
    if (item == null &&
        _items.values.where((entry) => entry.cloud == synchronize).length >=
            100) {
      throw const ApiFailure('memoryLimit');
    }
    if (synchronize && _pending.length >= 100) {
      throw const ApiFailure('memoryLimit');
    }
    final id = item?.id ?? generationId();
    if (pending(id)) throw const ApiFailure('memoryQueued');
    final normalized = content.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    if (visible.any(
      (other) =>
          other.id != id &&
          other.content.toLowerCase().replaceAll(RegExp(r'\s+'), ' ') ==
              normalized,
    )) {
      throw const ApiFailure('memoryConflict');
    }
    final now = DateTime.now().toUtc();
    final expires = now.add(const Duration(days: 90));
    _items[id] = MemoryItem(
      id,
      content,
      category,
      item?.source ?? 'user',
      'approved',
      item?.revision ?? 0,
      synchronize,
      expires,
      item?.createdAt ?? now,
      now,
    );
    if (synchronize) {
      _pending[id] = {
        'id': generationId(),
        'memory_id': id,
        'revision': item?.revision ?? 0,
        'value': {'content': content, 'category': category},
        'local_expires': expires.toIso8601String(),
      };
    }
    await _persist();
  }

  Future<void> remove(MemoryItem item) async {
    if (pending(item.id)) throw const ApiFailure('memoryQueued');
    if (item.cloud) {
      if (!syncEnabled) throw const ApiFailure('memoryDisabled');
      if (_pending.length >= 100) throw const ApiFailure('memoryLimit');
      _pending[item.id] = {
        'id': generationId(),
        'memory_id': item.id,
        'revision': item.revision,
      };
    }
    _items.remove(item.id);
    await _persist();
  }

  Future<void> synchronize() async {
    if (!enabled || !syncEnabled) throw const ApiFailure('memoryDisabled');
    await _persist();
    if (_settingsPending) await configure(enabled, syncEnabled);
    final config = await _remote('GET', '/settings') as MemoryJson;
    await _applyEpoch(config);
    if (config['enabled'] != true || config['sync_enabled'] != true) {
      syncEnabled = false;
      await _persist();
      throw const ApiFailure('memoryDisabled');
    }
    for (final entry in _pending.entries.toList()) {
      if (_closed) return;
      final operation = Map<String, dynamic>.of(entry.value)
        ..remove('local_expires');
      try {
        final page = await _page(operation: operation);
        if (_closed) return;
        _pending.remove(entry.key);
        await _savePage(page);
      } on ApiFailure catch (error) {
        if (error.code != 'busy' && error.code != 'not_found') rethrow;
        if (_closed) return;
        final current = await _remote('GET', '/settings') as MemoryJson;
        if (current['epoch'] != _epoch) {
          await _applyEpoch(current);
          break;
        }
        final item = _items.remove(entry.key);
        if (item != null &&
            _items.values.where((entry) => !entry.cloud).length < 100) {
          final id = generationId();
          _items[id] = MemoryItem(
            id,
            item.content,
            item.category,
            'user',
            'approved',
            0,
            false,
            item.expiresAt,
            item.createdAt,
            item.updatedAt,
          );
        }
        _pending.remove(entry.key);
        _cursor = 0;
        conflict = true;
        await _persist();
      }
    }
    for (var count = 0; count < 11; count++) {
      final page = await _page();
      if (_closed) return;
      await _savePage(page);
      if ((page['changes'] as List).length < 100) return;
    }
    throw const ApiFailure('memoryLimit');
  }

  Future<MemoryJson> _page({MemoryJson? operation}) async => await _remote(
    'POST',
    '/sync',
    body: {'epoch': _epoch, 'after': _cursor, 'operation': ?operation},
  ) as MemoryJson;

  Future<void> _savePage(MemoryJson page) async {
    for (final value in page['changes'] as List) {
      final item = MemoryItem.fromJson(value as MemoryJson, cloud: true);
      if (_pending.containsKey(item.id)) continue;
      if (item.state == 'deleted' || item.state == 'rejected' || item.expired) {
        _items.remove(item.id);
      } else {
        _items[item.id] = item;
      }
    }
    _cursor = page['cursor'] as int;
    await _persist();
  }

  Future<void> propose(String cue) async {
    if (!enabled || !syncEnabled) throw const ApiFailure('memoryDisabled');
    await _remote('POST', '/proposals', body: {'cue': cue});
    await synchronize();
  }

  Future<void> review(MemoryItem item, bool approve, {String? edited}) async {
    if (!enabled || !syncEnabled) throw const ApiFailure('memoryDisabled');
    await _remote(
      'POST',
      '/proposals/${item.id}/review',
      body: {
        'approve': approve,
        'revision': item.revision,
        if (edited != null)
          'value': {'content': edited, 'category': item.category},
      },
    );
    await synchronize();
  }

  Future<void> clearLocal() async {
    await storage.clear(owner);
    _items.clear();
    _pending.clear();
    _cursor = 0;
    _epoch = null;
    enabled = syncEnabled = _settingsPending = false;
    cloud.setMemoryConsent(owner, false);
  }

  Future<void> clearCloud() async {
    final config = await _remote('DELETE', '') as MemoryJson;
    await _applyEpoch(config);
  }

  List<MemoryJson> exportLocal() => visible.map((item) => item.json()).toList();

  Future<Object?> exportCloud() => _remote('GET', '/export');

  Future<bool> conversationEnabled(String id) async {
    final value = await _remote('GET', '/conversations/$id') as MemoryJson;
    return value['enabled'] == true;
  }

  Future<void> setConversationEnabled(String id, bool value) async {
    await _remote('PUT', '/conversations/$id', body: {'enabled': value});
  }

  void close() {
    _closed = true;
    _items.clear();
    _pending.clear();
  }
}
