import 'dart:convert';

import 'package:avenelle/actions/action_engine.dart';
import 'package:avenelle/actions/action_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const owner = 'a0000000-0000-4000-8000-000000000001';
const other = 'a0000000-0000-4000-8000-000000000002';

class TestStore implements ActionStore {
  final data = <String, String>{};

  @override
  Future<String?> read(String owner) async => data[owner];

  @override
  Future<void> write(String owner, String value) async => data[owner] = value;
}

class TestDevice implements DeviceActions {
  final calls = <String>[];
  Object? result = 'handoff';

  @override
  Future<Object?> invoke(String operation, ActionData args) async {
    calls.add(operation);
    return result;
  }
}

void main() {
  late TestStore store;
  late TestDevice device;
  late ActionEngine engine;
  late DateTime now;

  setUp(() async {
    store = TestStore();
    device = TestDevice();
    now = DateTime.utc(2026, 12, 10);
    engine = ActionEngine(owner, store, device, clock: () => now);
    await engine.open();
  });

  test(
    'registry rejects unknown, disabled, malformed and untyped requests',
    () async {
      expect(
        () => engine.propose('unknown', {}),
        throwsA(isA<ActionException>()),
      );
      expect(
        () => engine.propose('web.open', {'target': 'https://example.org'}),
        throwsA(isA<ActionException>()),
      );
      await engine.setPermission(ActionPermission.web, true);
      for (final target in [
        'intent://a',
        'https://user@example.org',
        'https://example.org:80',
        4,
      ]) {
        expect(
          () => engine.propose('web.open', {'target': target}),
          throwsA(isA<ActionException>()),
        );
      }
    },
  );

  test('an immutable proposal executes once after exact approval', () async {
    await engine.setPermission(ActionPermission.web, true);
    final data = {'target': 'https://example.org'};
    final proposal = engine.propose('web.open', data);
    data['target'] = 'https://example.com';
    expect(proposal.input['target'], 'https://example.org');
    await expectLater(
      engine.execute(proposal, arabic: false),
      throwsA(isA<ActionException>()),
    );
    engine.approve(proposal);
    expect(await engine.execute(proposal, arabic: false), 'handoff');
    await expectLater(
      engine.execute(proposal, arabic: false),
      throwsA(isA<ActionException>()),
    );
    expect(device.calls, ['web.open']);
    expect(store.data[owner], isNot(contains('example.org')));
  });

  test('expiry, another account and revocation invalidate grants', () async {
    await engine.setPermission(ActionPermission.web, true);
    final proposal = engine.propose('web.open', {
      'target': 'https://example.org',
    });
    engine.approve(proposal);
    final another = ActionEngine(other, store, device);
    await another.open();
    await expectLater(
      another.execute(proposal, arabic: false),
      throwsA(isA<ActionException>()),
    );
    now = now.add(const Duration(minutes: 2));
    await expectLater(
      engine.execute(proposal, arabic: false),
      throwsA(isA<ActionException>()),
    );
    final next = engine.propose('web.open', {'target': 'https://example.org'});
    engine.approve(next);
    await engine.setPermission(ActionPermission.web, false);
    await expectLater(
      engine.execute(next, arabic: false),
      throwsA(isA<ActionException>()),
    );
    expect(device.calls, isEmpty);
  });

  test(
    'assistant handoffs require matching server validation before approval',
    () async {
      var validations = 0;
      engine = ActionEngine(
        owner,
        store,
        device,
        validateHandoff: (action, target) async {
          expect(action, 'web.open');
          expect(target, 'https://example.org');
          validations++;
        },
      );
      await engine.open();
      await engine.setPermission(ActionPermission.web, true);
      ActionProposal propose() => engine.propose('web.open', {
        'target': 'https://example.org',
      }, fromAssistant: true);
      expect(() => engine.approve(propose()), throwsA(isA<ActionException>()));
      final proposal = propose();
      await engine.validateProposal(proposal);
      engine.approve(proposal);
      expect(await engine.execute(proposal, arabic: false), 'handoff');
      expect(validations, 1);
    },
  );

  test(
    'notes support offline create, search, edit and confirmed deletion',
    () async {
      await engine.setPermission(ActionPermission.notes, true);
      final create = engine.propose('notes.create', {'text': 'ملاحظتي الأولى'});
      engine.approve(create);
      expect(await engine.execute(create, arabic: true), 'saved');
      final restored = ActionEngine(owner, store, device);
      await restored.open();
      final notes = await restored.execute(
        restored.propose('notes.list', {'query': 'الأولى'}),
        arabic: true,
      ) as Map;
      expect(notes[create.id], 'ملاحظتي الأولى');
      final edit = restored.propose('notes.edit', {
        'id': create.id,
        'text': 'Updated',
      });
      restored.approve(edit);
      expect(await restored.execute(edit, arabic: false), 'saved');
      final deletion = restored.propose('notes.delete', {'id': create.id});
      await restored.reject(deletion);
      expect((jsonDecode(store.data[owner]!) as Map)['notes'], {
        create.id: 'Updated',
      });
      final approvedDelete = restored.propose('notes.delete', {
        'id': create.id,
      });
      restored.approve(approvedDelete);
      await restored.execute(approvedDelete, arabic: false);
      expect((jsonDecode(store.data[owner]!) as Map)['notes'], isEmpty);
      expect(store.data[other], isNull);
      expect(device.calls, isEmpty);
    },
  );

  test(
    'native outcomes must match and uncertain outcomes cannot be replayed',
    () async {
      await engine.setPermission(ActionPermission.apps, true);
      final proposal = engine.propose('apps.open', {
        'target': 'com.example/.Main',
      });
      engine.approve(proposal);
      device.result = null;
      await expectLater(
        engine.execute(proposal, arabic: false),
        throwsA(isA<ActionException>()),
      );
      expect(engine.history.first['status'], 'uncertain');
      await expectLater(
        engine.execute(proposal, arabic: false),
        throwsA(isA<ActionException>()),
      );
      expect(device.calls, hasLength(1));
    },
  );

  test(
    'reminders bind the instant and remain account-local on cancellation',
    () async {
      await engine.setPermission(ActionPermission.reminders, true);
      final instant = DateTime.parse('2026-12-11T15:00:00+02:00')
          .millisecondsSinceEpoch;
      final proposal = engine.propose('reminders.set', {
        'id': other,
        'at': instant,
        'label': 'Study',
      });
      engine.approve(proposal);
      device.result = 'scheduled';
      expect(await engine.execute(proposal, arabic: false), 'scheduled');
      final cancel = engine.propose('reminders.cancel', {'id': other});
      engine.approve(cancel);
      device.result = 'cancelled';
      expect(await engine.execute(cancel, arabic: false), 'cancelled');
      expect(device.calls, ['reminders.set', 'reminders.cancel']);
    },
  );

  test(
    'predictable English and Arabic proposals leave ordinary chat alone',
    () {
      expect(
        ActionDraft.fromChat('Open https://example.org')?.value,
        'https://example.org',
      );
      expect(ActionDraft.fromChat('اعرض ملاحظاتي')?.intent, ActionIntent.notes);
      expect(ActionDraft.fromChat('ordinary chat'), isNull);
    },
  );
  test(
    'interrupted persisted executions are recovered without calling Android',
    () async {
      store.data[owner] = jsonEncode({
        'enabled': ['apps'],
        'notes': {},
        'labels': {},
        'history': [
          {
            'operation': 'apps.open',
            'at': now.toIso8601String(),
            'status': 'executing',
            'approval': 'approved',
          },
        ],
      });
      final recovered = ActionEngine(owner, store, device);
      await recovered.open();
      expect(recovered.history.single['status'], 'uncertain');
      expect(device.calls, isEmpty);
    },
  );

  testWidgets(
    'Arabic proposal review respects RTL and rejection does not launch',
    (tester) async {
      await engine.setPermission(ActionPermission.web, true);
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: ActionScreen(
              engine: ActionEngine(
                owner,
                store,
                device,
                validateHandoff: (_, _) async {},
              ),
              arabic: true,
              draft: const ActionDraft(
                ActionIntent.website,
                'https://example.org',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final review = find.byTooltip('مراجعة الاقتراح');
      await tester.ensureVisible(review);
      expect(Directionality.of(tester.element(review)), TextDirection.rtl);
      await tester.tap(review);
      await tester.pumpAndSettle();
      expect(find.byType(SelectableText), findsOneWidget);
      await tester.tap(find.text('رفض'));
      await tester.pumpAndSettle();
      expect(device.calls, isEmpty);
      expect(store.data[owner], contains('rejected'));
    },
  );
}
