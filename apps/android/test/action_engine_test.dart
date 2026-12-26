import 'dart:convert';

import 'package:avenelle/actions/action_engine.dart';
import 'package:flutter_test/flutter_test.dart';

import 'action_fakes.dart';

const id = 'b0000000-0000-4000-8000-000000000001';
final throwsAction = throwsA(isA<ActionException>());
Matcher throwsCode(String code) =>
    throwsA(isA<ActionException>().having((e) => e.code, 'code', code));

void main() {
  late TestStore store;
  late TestDevice device;
  late ActionEngine engine;
  final now = DateTime(2027, 1, 6, 14);
  final at = now.add(const Duration(hours: 3));

  setUp(() async {
    store = TestStore();
    device = TestDevice();
    engine = ActionEngine(owner, store, device, clock: () => now);
    await engine.open();
  });

  test('keeps notes and titles saved by the previous version', () async {
    store.data[owner] = jsonEncode({
      'enabled': ['notes'],
      'notes': {id: 'Kept'},
      'labels': {id: 'Study'},
      'history': [
        {'operation': 'notes.create', 'status': 'completed'},
      ],
    });
    device.rows['$owner.$id'] = {
      'id': id,
      'at': at.millisecondsSinceEpoch,
      'status': 'pending',
    };
    final next = ActionEngine(owner, store, device, clock: () => now);
    await next.open();
    expect(next.notes, {id: 'Kept'});
    final reminder = (await next.reminders()).single;
    expect((reminder.label, reminder.at), ('Study', at));
  });

  test('notes save, change and delete for one account only', () async {
    await engine.saveNote(id, ' ملاحظتي ');
    expect(engine.notes, {id: 'ملاحظتي'});
    final restored = ActionEngine(owner, store, device);
    await restored.open();
    expect(restored.notes, engine.notes);
    final another = ActionEngine(other, store, device);
    await another.open();
    expect(another.notes, isEmpty);
    await engine.deleteNote(id);
    expect(engine.notes, isEmpty);
    expect(device.calls, isEmpty);
  });

  test('a note that cannot be stored is not shown as saved', () async {
    store.fail = true;
    await expectLater(engine.saveNote(id, 'Lost'), throwsA(anything));
    expect(engine.notes, isEmpty);
    await expectLater(engine.saveNote(id, 'x' * 1501), throwsCode('too_long'));
    store.fail = false;
    await engine.saveNote(id, 'Works again');
    expect(engine.notes.values, ['Works again']);
  });

  test('changes made together are all kept', () async {
    await Future.wait([
      engine.saveNote(id, 'One'),
      engine.saveNote(other, 'Two'),
      engine.setReminder(id, 'Three', at, arabic: false),
    ]);
    final saved = jsonDecode(store.data[owner]!) as Map;
    expect((saved['notes'] as Map).values, ['One', 'Two']);
    expect((saved['labels'] as Map).values, ['Three']);
  });

  test('reminders schedule, move and cancel', () async {
    await engine.setReminder(id, 'Study', at, arabic: false);
    final later = at.add(const Duration(hours: 1));
    await engine.setReminder(id, 'Study more', later, arabic: false);
    // Android needs the title for the notification.
    expect(device.rows.values.single['label'], 'Study more');
    final item = (await engine.reminders()).single;
    expect((item.label, item.at), ('Study more', later));
    await engine.cancelReminder(id);
    expect(await engine.reminders(), isEmpty);
    // Cancelling one that is already gone is not a failure.
    await engine.cancelReminder(other);
  });

  test('a reminder is never reported without Android accepting it', () async {
    device.notifications = false;
    await expectLater(
      engine.setReminder(id, 'Study', at, arabic: false),
      throwsCode('notifications_off'),
    );
    expect(device.calls, ['notifications.request']);
    device
      ..notifications = true
      ..answer = 'something else';
    await expectLater(
      engine.setReminder(id, 'Study', at, arabic: false),
      throwsCode('uncertain'),
    );
    device
      ..answer = null
      ..failure = 'reminder_failed';
    await expectLater(
      engine.setReminder(other, 'Other', at, arabic: false),
      throwsCode('reminder_failed'),
    );
    expect(store.data[owner], isNot(contains('Other')));
    await expectLater(
      engine.setReminder(id, 'Late', now, arabic: false),
      throwsCode('past'),
    );
  });

  test('waits for the app to return after the permission prompt', () async {
    device.inactive = 2;
    await engine.setReminder(id, 'Study', at, arabic: false);
    expect(device.rows, hasLength(1));
  });

  test('opens only checked destinations', () async {
    await engine.openWebsite('https://example.org/a?b=c');
    await engine.openApp('com.video/.Main');
    for (final target in [
      'intent://a',
      'http://example.org',
      'https://user@example.org',
      'https://example.org:80',
    ]) {
      await expectLater(engine.openWebsite(target), throwsAction);
    }
    await expectLater(engine.openApp('com.video/../x'), throwsAction);
    expect(device.calls, ['web.open', 'apps.open']);
  });

  test('a closed session changes nothing', () async {
    engine.close();
    await expectLater(engine.reminders(), throwsAction);
    await expectLater(() => engine.saveNote(id, 'Late'), throwsAction);
    await expectLater(engine.openWebsite('https://example.org'), throwsAction);
    expect(store.data, isEmpty);
    expect(device.calls, isEmpty);
  });
}
