import 'dart:convert';

import 'package:avenelle/chat_api.dart';
import 'package:avenelle/memory_repository.dart';
import 'package:avenelle/memory_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class TestStorage implements MemoryStorage {
  final data = <String, String>{};

  @override
  Future<String?> read(String owner) async => data[owner];

  @override
  Future<void> write(String owner, String value) async => data[owner] = value;

  @override
  Future<void> clear(String owner) async => data.remove(owner);
}

class TestMemoryCloud implements MemoryCloud {
  String epoch = 'first';
  int cursor = 0;
  bool enabled = false;
  bool syncEnabled = false;
  bool loseReply = false;
  bool loseSettingsReply = false;
  final seen = <String>{};
  final records = <String, MemoryJson>{};
  final sent = <MemoryJson>[];

  @override
  Future<String> memoryAccount() async => 'alice';

  @override
  void setMemoryConsent(String owner, bool allowed) {}

  MemoryJson get config => {
    'epoch': epoch,
    'cursor': cursor,
    'enabled': enabled,
    'sync_enabled': syncEnabled,
  };

  @override
  Future<Object?> memoryRequest(
    String owner,
    String method,
    String path, {
    Map<String, Object?>? body,
  }) async {
    expect(owner, 'alice');
    if (path == '/settings') {
      if (method == 'PUT') {
        enabled = body!['enabled'] as bool;
        syncEnabled = body['sync_enabled'] as bool;
        if (loseSettingsReply) {
          loseSettingsReply = false;
          throw const ApiFailure('offline');
        }
      }
      return config;
    }
    if (path == '' && method == 'DELETE') {
      epoch = 'next';
      cursor = 0;
      seen.clear();
      records.clear();
      return config;
    }
    if (path != '/sync') fail('Unexpected call $method $path');
    final request = body!;
    if (request['epoch'] != epoch) throw const ApiFailure('busy');
    if (request['operation'] case final MemoryJson operation) {
      sent.add(operation);
      final id = operation['memory_id'] as String;
      if (!seen.contains(operation['id'])) {
        final existing = records[id];
        if ((existing?['revision'] ?? 0) != operation['revision'] ||
            existing?['state'] == 'deleted') {
          throw const ApiFailure('busy');
        }
        seen.add(operation['id'] as String);
        final data = operation['value'] as MemoryJson?;
        records[id] = {
          'id': id,
          'content': data?['content'],
          'state': data == null ? 'deleted' : 'approved',
          'revision': ++cursor,
          'category': data?['category'] ?? 'learning',
          'source': 'user',
          'expires_at': '2099-01-01T00:00:00Z',
          'created_at': '2025-01-01T00:00:00Z',
          'updated_at': '2025-01-01T00:00:00Z',
        };
      }
      if (loseReply) {
        loseReply = false;
        throw const ApiFailure('offline');
      }
    }
    return {
      'cursor': cursor,
      'changes': records.values
          .where((row) => (row['revision'] as int) > (request['after'] as int))
          .toList(),
    };
  }
}

void main() {
  test(
    'revokes server sync after a lost first opt-in acknowledgement',
    () async {
      final storage = TestStorage();
      final cloud = TestMemoryCloud()..loseSettingsReply = true;
      final first = MemoryRepository('alice', storage, cloud);
      await expectLater(
        first.configure(true, true),
        throwsA(isA<ApiFailure>()),
      );
      expect(cloud.syncEnabled, isTrue);
      expect(first.syncEnabled, isFalse);
      first.close();

      final restored = MemoryRepository('alice', storage, cloud);
      await restored.open();
      await restored.configure(false, false);
      expect(cloud.enabled, isFalse);
      expect(cloud.syncEnabled, isFalse);
    },
  );

  test('local persistence and export stay scoped to the account', () async {
    final storage = TestStorage();
    final cloud = TestMemoryCloud();
    final first = MemoryRepository('alice', storage, cloud);
    expect(first.enabled, isFalse);
    expect(first.syncEnabled, isFalse);
    await first.configure(true, false);
    await first.save('Private project note', 'project', false);
    first.close();
    expect(first.visible, isEmpty);
    final other = MemoryRepository('bob', storage, cloud);
    await other.open();
    expect(other.visible, isEmpty);
    final restored = MemoryRepository('alice', storage, cloud);
    await restored.open();
    expect(restored.visible.single.content, 'Private project note');
    expect(restored.exportLocal().single['cloud'], isFalse);
    expect(cloud.sent, isEmpty);
    await restored.clearLocal();
    expect(storage.data, isEmpty);
  });

  test('an interrupted sync retries the same operation without sending local notes', () async {
    final storage = TestStorage();
    final cloud = TestMemoryCloud();
    final first = MemoryRepository('alice', storage, cloud);
    await first.configure(true, true);
    await first.save('Local only', 'fact', false);
    await first.save('Sync this', 'learning', true);
    cloud.loseReply = true;
    await expectLater(first.synchronize(), throwsA(isA<ApiFailure>()));
    final restored = MemoryRepository('alice', storage, cloud);
    await restored.open();
    await restored.synchronize();
    expect(cloud.seen, hasLength(1));
    expect(cloud.sent.first['id'], cloud.sent.last['id']);
    expect(jsonEncode(cloud.sent), isNot(contains('Local only')));
    expect(restored.pendingCount, 0);
    final remote = restored.visible.singleWhere((item) => item.cloud);
    await restored.remove(remote);
    await restored.synchronize();
    expect(cloud.records[remote.id]!['state'], 'deleted');
    expect(restored.visible.single.content, 'Local only');
  });

  test('a stale update preserves a local conflict and a clear invalidates the old queue', () async {
    final storage = TestStorage();
    final cloud = TestMemoryCloud();
    final repo = MemoryRepository('alice', storage, cloud);
    await repo.configure(true, true);
    await repo.save('Old cloud copy', 'learning', true);
    await repo.synchronize();
    final item = repo.visible.single;
    cloud.records[item.id]!['content'] = 'Newer remote copy';
    cloud.records[item.id]!['revision'] = ++cloud.cursor;
    await repo.save('My offline edit', 'learning', true, item: item);
    await repo.synchronize();
    expect(repo.conflict, isTrue);
    expect(
      repo.visible.where((value) => value.cloud).single.content,
      'Newer remote copy',
    );
    expect(
      repo.visible.where((value) => !value.cloud).single.content,
      'My offline edit',
    );
    await repo.save('Unsynced record', 'learning', true);
    await cloud.memoryRequest('alice', 'DELETE', '');
    await repo.synchronize();
    expect(repo.pendingCount, 0);
    expect(cloud.records, isEmpty);
    expect(repo.visible.single.content, 'My offline edit');
  });

  testWidgets('Arabic RTL screen allows adding a device-only memory', (
    tester,
  ) async {
    final storage = TestStorage();
    final repo = MemoryRepository('alice', storage, TestMemoryCloud());
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: MemoryScreen(repository: repo, arabic: true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final toggle = find.text('تفعيل الذاكرة');
    expect(Directionality.of(tester.element(toggle)), TextDirection.rtl);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    final search = tester.getRect(find.byType(TextField).first);
    final filter = tester.getRect(
      find.byKey(const Key('memoryCategoryFilter')),
    );
    expect(filter.top - search.bottom, greaterThanOrEqualTo(12));
    await tester.tap(find.text('إضافة ذكرى'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'معلومة خاصة');
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    expect(find.text('معلومة خاصة'), findsOneWidget);
    expect(repo.visible.single.cloud, isFalse);
  });
  testWidgets(
    'English settings leave cloud sync off after enabling device memory',
    (tester) async {
      final repository = MemoryRepository(
        'alice',
        TestStorage(),
        TestMemoryCloud(),
      );
      await tester.pumpWidget(
        MaterialApp(home: MemoryScreen(repository: repository, arabic: false)),
      );
      await tester.pumpAndSettle();
      final local = find.widgetWithText(SwitchListTile, 'Enable memory');
      final cloud = find.widgetWithText(
        SwitchListTile,
        'Sync selected memories',
      );
      expect(tester.widget<SwitchListTile>(local).value, isFalse);
      expect(tester.widget<SwitchListTile>(cloud).value, isFalse);
      await tester.tap(local);
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(local).value, isTrue);
      expect(tester.widget<SwitchListTile>(cloud).value, isFalse);
    },
  );
}
