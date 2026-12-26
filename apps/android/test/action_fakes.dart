import 'package:avenelle/actions/action_engine.dart';
import 'package:flutter/services.dart';

const owner = 'a0000000-0000-4000-8000-000000000001';
const other = 'a0000000-0000-4000-8000-000000000002';

class TestStore implements ActionStore {
  final data = <String, String>{};
  bool fail = false;

  @override
  Future<String?> read(String owner) async => data[owner];

  @override
  Future<void> write(String owner, String value) async {
    if (fail) throw PlatformException(code: 'storage');
    data[owner] = value;
  }
}

/// Keeps reminders the way the Android side does.
class TestDevice implements DeviceActions {
  final calls = <String>[];
  final rows = <String, ActionData>{};
  Map<String, String> apps = {'com.video/.Main': 'YouTube'};
  bool notifications = true;
  bool exact = true;
  int inactive = 0;
  String? failure;

  /// Overrides the answer to anything but the permission prompt.
  Object? answer;

  @override
  Future<Object?> invoke(String operation, ActionData args) async {
    calls.add(operation);
    if (operation == 'notifications.request') return notifications;
    if (inactive > 0) {
      inactive--;
      throw PlatformException(code: 'inactive');
    }
    if (failure case final code?) throw PlatformException(code: code);
    if (answer != null) return answer;
    final key = '${args['owner']}.${args['id']}';
    switch (operation) {
      case 'reminders.set':
        rows[key] = {
          'id': args['id'],
          'at': args['at'],
          'label': args['label'],
          'status': 'pending',
        };
        return 'scheduled';
      case 'reminders.cancel':
        if (!rows.containsKey(key)) {
          throw PlatformException(code: 'unavailable');
        }
        rows[key]!['status'] = 'cancelled';
        return 'cancelled';
      case 'reminders.list':
        return [
          for (final row in rows.entries)
            if (row.key.startsWith('${args['owner']}.')) row.value,
        ];
      case 'reminders.exact':
        return exact;
      case 'apps.list':
        return apps;
      default:
        return 'handoff';
    }
  }
}
