import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';

typedef ActionData = Map<String, Object?>;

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

abstract interface class ActionStore {
  Future<String?> read(String owner);
  Future<void> write(String owner, String data);
}

abstract interface class DeviceActions {
  Future<Object?> invoke(String operation, ActionData arguments);
}

typedef ActionPorts = ({ActionStore store, DeviceActions device});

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

class Reminder {
  const Reminder(this.id, this.label, this.at, this.status);
  final String id;
  final String? label;
  final DateTime at;
  final String status;

  bool get pending => status == 'pending';
}

/// One account's notes and reminders, and the few things Avenelle can ask
/// Android to do. Only the user's own message or tap reaches it; model output
/// never does.
class ActionEngine {
  ActionEngine(
    this.owner,
    this.store,
    this.device, {
    DateTime Function()? clock,
  }) : now = clock ?? DateTime.now {
    if (!_uuid.hasMatch(owner)) throw const ActionException('session');
  }

  static final _uuid = RegExp(r'^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$');
  static final _component = RegExp(r'^[A-Za-z0-9_.]+/[A-Za-z0-9_.$]+$');
  static const maxNotes = 60;
  static const maxNote = 1500;
  static const maxLabel = 120;

  final String owner;
  final ActionStore store;
  final DeviceActions device;
  final DateTime Function() now;
  final _notes = <String, String>{};
  final _labels = <String, String>{};
  Future<void> _queue = Future.value();
  bool _closed = false;
  bool _loaded = false;

  Map<String, String> get notes => Map.unmodifiable(_notes);

  Future<void> open() async {
    final raw = await store.read(owner);
    if (_closed) throw const ActionException('session');
    if (raw != null) {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      _notes.addAll(Map<String, String>.from(data['notes'] as Map));
      _labels.addAll(Map<String, String>.from(data['labels'] as Map));
    }
    _loaded = true;
  }

  void close() => _closed = true;

  void _ready() {
    if (_closed || !_loaded) throw const ActionException('session');
  }

  /// Runs changes one at a time, so a snapshot never misses another change.
  Future<T> _inTurn<T>(Future<T> Function() task) async {
    _ready();
    final result = _queue.then((_) {
      _ready();
      return task();
    });
    _queue = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  Future<void> _save() =>
      store.write(owner, jsonEncode({'notes': _notes, 'labels': _labels}));

  /// Applies [change] to [map] and restores it if it cannot be saved.
  Future<void> _change(
    Map<String, String> map,
    String id,
    String? value,
  ) async {
    final before = Map.of(map);
    if (value == null) {
      map.remove(id);
    } else {
      map[id] = value;
    }
    try {
      await _save();
    } on Object {
      map
        ..clear()
        ..addAll(before);
      rethrow;
    }
  }

  Future<Object?> _ask(String operation, ActionData arguments) async {
    for (var attempt = 0; ; attempt++) {
      _ready();
      try {
        return await device
            .invoke(operation, arguments)
            .timeout(const Duration(seconds: 8));
      } on TimeoutException {
        throw const ActionException('uncertain');
      } on PlatformException catch (failure) {
        // Android answers a permission prompt just before the app is back in
        // the foreground; nothing has run yet, so ask again.
        if (failure.code != 'inactive' || attempt >= 12) {
          throw ActionException(failure.code);
        }
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    }
  }

  Future<void> saveNote(String id, String text) => _inTurn(() async {
    final value = text.trim();
    if (!_uuid.hasMatch(id) || value.isEmpty) {
      throw const ActionException('invalid_action');
    }
    if (value.runes.length > maxNote) throw const ActionException('too_long');
    if (!_notes.containsKey(id) && _notes.length >= maxNotes) {
      throw const ActionException('note_limit');
    }
    await _change(_notes, id, value);
  });

  Future<void> deleteNote(String id) =>
      _inTurn(() => _change(_notes, id, null));

  Future<List<Reminder>> reminders() => _inTurn(() async {
    final rows = await _ask('reminders.list', {'owner': owner}) as List;
    final result = [
      for (final row in rows.cast<Map<Object?, Object?>>())
        if (row['status'] != 'cancelled')
          Reminder(
            row['id'] as String,
            _labels[row['id']],
            DateTime.fromMillisecondsSinceEpoch(row['at'] as int),
            row['status'] as String,
          ),
    ];
    return result..sort((a, b) => a.at.compareTo(b.at));
  });

  /// Schedules a reminder, or moves the one with the same [id]. Repeating the
  /// call after an uncertain result is safe: Android keeps one alarm per ID.
  Future<void> setReminder(
    String id,
    String label,
    DateTime at, {
    required bool arabic,
  }) async {
    _ready();
    final value = label.trim();
    if (!_uuid.hasMatch(id) || value.isEmpty) {
      throw const ActionException('invalid_action');
    }
    if (value.runes.length > maxLabel) throw const ActionException('too_long');
    if (!at.isAfter(now()) ||
        at.isAfter(now().add(const Duration(days: 366)))) {
      throw const ActionException('past');
    }
    final allowed = await device
        .invoke('notifications.request', const {})
        .timeout(const Duration(minutes: 2));
    if (allowed != true) throw const ActionException('notifications_off');
    await _inTurn(() async {
      final before = _labels[id];
      // Saved first, so a reminder never fires without its title in the list.
      await _change(_labels, id, value);
      try {
        final result = await _ask('reminders.set', {
          'owner': owner,
          'id': id,
          'at': at.millisecondsSinceEpoch,
          'label': value,
          'arabic': arabic,
        });
        if (result != 'scheduled') throw const ActionException('uncertain');
      } on ActionException catch (failure) {
        if (failure.code != 'uncertain' && !_closed) {
          await _change(_labels, id, before);
        }
        rethrow;
      }
    });
  }

  /// Whether Android lets reminders arrive on time, not a few minutes late.
  Future<bool> exactTiming() async =>
      await _ask('reminders.exact', const {}) == true;

  /// Opens the Android setting that allows exact timing.
  Future<void> allowExactTiming() => _handOff('reminders.allowExact', '');

  Future<void> cancelReminder(String id) => _inTurn(() async {
    try {
      final result = await _ask('reminders.cancel', {'owner': owner, 'id': id});
      if (result != 'cancelled') throw const ActionException('uncertain');
    } on ActionException catch (failure) {
      // Already gone is what was asked for.
      if (failure.code != 'unavailable') rethrow;
    }
    await _change(_labels, id, null);
  });

  /// Installed apps as launcher component → name.
  Future<Map<String, String>> apps() async =>
      Map<String, String>.from(await _ask('apps.list', const {}) as Map);

  Future<void> openApp(String target) async {
    if (target.length > 256 ||
        target.contains('..') ||
        !_component.hasMatch(target)) {
      throw const ActionException('invalid_action');
    }
    await _handOff('apps.open', target);
  }

  Future<void> openWebsite(String url) async {
    if (!validHttps(url)) throw const ActionException('invalid_action');
    await _handOff('web.open', url);
  }

  Future<void> _handOff(String operation, String target) async {
    if (await _ask(operation, {'target': target}) != 'handoff') {
      throw const ActionException('uncertain');
    }
  }
}
