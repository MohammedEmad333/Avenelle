import 'package:avenelle/actions/action_request.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // A Wednesday, 14:00.
  final now = DateTime(2027, 1, 6, 14);
  DateTime day(int day, int hour, [int minute = 0]) =>
      DateTime(2027, 1, day, hour, minute);

  ReminderRequest reminder(String text, [DateTime? at]) {
    final request = parseAction(text, at ?? now);
    expect(request, isA<ReminderRequest>(), reason: text);
    return request! as ReminderRequest;
  }

  test('reads what and when from English reminders', () {
    for (final (text, label, at) in [
      ('Remind me to call Sara at 5', 'Call Sara', day(6, 17)),
      ('remind me at 5 to call Sara', 'Call Sara', day(6, 17)),
      ('Please remind me tomorrow at 8 to call Sara', 'Call Sara', day(7, 8)),
      ('Can you remind me to call Sara at 5pm?', 'Call Sara', day(6, 17)),
      ('Remind me in 10 minutes to stretch', 'Stretch', day(6, 14, 10)),
      ('Remind me to stretch in an hour and a half', 'Stretch', day(6, 15, 30)),
      ('Remind me in half an hour to eat', 'Eat', day(6, 14, 30)),
      ('Remind me in 3 days to pay rent', 'Pay rent', day(9, 14)),
      ('Remind me in 2 days at 9am to pay rent', 'Pay rent', day(8, 9)),
      ('Remind me to pray at 13:30', 'Pray', day(7, 13, 30)),
      ('Remind me to run at 9', 'Run', day(6, 21)),
      ('Remind me to run at half past five', 'Run', day(6, 17, 30)),
      ('Remind me tonight to take my medicine', 'Take my medicine', day(6, 20)),
      ('Remind me tomorrow morning to run', 'Run', day(7, 9)),
      ('Remind me on Friday at 5 to call Sara', 'Call Sara', day(8, 17)),
      ('Remind me on Wednesday at 1pm to rest', 'Rest', day(13, 13)),
      ('Remind me on January 20 at 10am to renew it', 'Renew it', day(20, 10)),
      ('Remind me to eat lunch at noon', 'Eat lunch', day(7, 12)),
      ('Set a reminder for tomorrow at 7:15 am to run', 'Run', day(7, 7, 15)),
      ("Remind me about tomorrow's exam at 6pm", "Tomorrow's exam", day(6, 18)),
      ('Remind me to look at 3 houses at 5', 'Look at 3 houses', day(6, 17)),
    ]) {
      final request = reminder(text);
      expect(request.label, label, reason: text);
      expect(request.at, at, reason: text);
      expect(request.repeats, isFalse, reason: text);
    }
  });

  test('reads what and when from Arabic reminders', () {
    for (final (text, label, at) in [
      ('ذكّرني أتصل بسارة الساعة 5', 'أتصل بسارة', day(6, 17)),
      ('ذكريني الساعة ٥ أتصل بسارة', 'أتصل بسارة', day(6, 17)),
      ('ذكرني بالاتصال بسارة غداً الساعة 8 صباحاً', 'الاتصال بسارة', day(7, 8)),
      ('ذكرني بعد 10 دقائق أن أشرب الماء', 'أشرب الماء', day(6, 14, 10)),
      ('ذكرني بعد ساعة ونصف أطفئ الفرن', 'أطفئ الفرن', day(6, 15, 30)),
      ('ذكرني بعد نص ساعة أطفئ الفرن', 'أطفئ الفرن', day(6, 14, 30)),
      ('ذكرني بعد ساعة إلا ربع أصلي', 'أصلي', day(6, 14, 45)),
      ('ممكن تذكرني الساعة 5 أدرس', 'أدرس', day(6, 17)),
      ('ذكرني بعد ساعتين أطفئ الفرن', 'أطفئ الفرن', day(6, 16)),
      ('ذكرني بكرة الصبح أدرس', 'أدرس', day(7, 9)),
      ('ذكرني يوم الجمعة الساعة الخامسة مساءً أدرس', 'أدرس', day(8, 17)),
      ('ذكرني الساعة 5 ونص أدرس', 'أدرس', day(6, 17, 30)),
      ('ذكرني الساعة 6 إلا ربع أدرس', 'أدرس', day(6, 17, 45)),
      ('ذكرني بعد بكرة الساعة 9 أدرس', 'أدرس', day(8, 9)),
      (
        'ذكرني 20 يناير الساعة 10 صباحا أجدد الهوية',
        'أجدد الهوية',
        day(20, 10),
      ),
    ]) {
      final request = reminder(text);
      expect(request.label, label, reason: text);
      expect(request.at, at, reason: text);
    }
  });

  test('asks instead of guessing an unclear time', () {
    for (final text in [
      'Remind me to call Sara',
      'Remind me to call Sara at 5 or at 6',
      'Remind me to submit the report by 5pm',
      'Remind me to submit it before Friday',
      'Remind me today at 9am to run',
      'Remind me to look at 3 houses',
      'Remind me on February 30 to run',
      'ذكرني أتصل بسارة',
      'ذكرني بعد العصر أمشي',
      'ذكرني أسلم التقرير قبل الساعة 5',
    ]) {
      expect(reminder(text).at, isNull, reason: text);
    }
    final tomorrow = reminder('Remind me tomorrow to call Sara');
    expect(tomorrow.at, isNull);
    expect(tomorrow.day, day(7, 0));
    expect(tomorrow.label, 'Call Sara');
    expect(reminder('Remind me').label, isEmpty);
    expect(reminder('Remind me at 5').label, isEmpty);
    expect(
      reminder('Remind me to submit the report by 5pm').label,
      'Submit the report by 5pm',
    );
  });

  test('notices repeating reminders', () {
    for (final text in [
      'Remind me every day at 8 to take my medicine',
      'Remind me to take my medicine daily at 8',
      'ذكرني كل يوم الساعة 8 آخذ الدواء',
    ]) {
      expect(reminder(text).repeats, isTrue, reason: text);
    }
    expect(reminder('Remind me about the daily report at 5').repeats, isFalse);
  });

  test('reads notes exactly as typed', () {
    for (final (text, note) in [
      ('Create a note: Buy Milk\nand eggs', 'Buy Milk\nand eggs'),
      ('make a note to buy milk', 'buy milk'),
      (
        'Add a note that the code is on the fridge',
        'the code is on the fridge',
      ),
      ('Note: x', 'x'),
      ('Write a note', ''),
      ('أنشئ ملاحظة: شراءُ الحليب', 'شراءُ الحليب'),
      ('سجلي ملاحظة شراء الحليب', 'شراء الحليب'),
    ]) {
      final request = parseAction(text, now);
      expect(request, isA<NoteRequest>(), reason: text);
      expect((request! as NoteRequest).text, note, reason: text);
    }
  });

  test('reads apps, websites and lists', () {
    for (final (text, url) in [
      ('Open https://example.org/A?q=B', 'https://example.org/A?q=B'),
      ('open example.org', 'https://example.org'),
      ('Open the website Example.org', 'https://Example.org'),
      ('open HTTP://example.org', 'http://example.org'),
      ('افتح الموقع example.org', 'https://example.org'),
    ]) {
      final request = parseAction(text, now);
      expect(request, isA<WebsiteRequest>(), reason: text);
      expect((request! as WebsiteRequest).url, url, reason: text);
    }
    for (final (text, name, explicit) in [
      ('Open YouTube', 'youtube', false),
      ('open the YouTube app', 'youtube', true),
      ('open app YouTube', 'youtube', true),
      ('open app', '', true),
      ('افتح تطبيق يوتيوب', 'يوتيوب', true),
      ('افتح يوتيوب', 'يوتيوب', false),
    ]) {
      final request = parseAction(text, now)! as AppRequest;
      expect(request.name, name, reason: text);
      expect(request.explicit, explicit, reason: text);
    }
    expect((parseAction('افتح المتصفح', now)! as AppRequest).browser, isTrue);
    for (final text in [
      'Show notes',
      'show my reminders',
      'اعرض ملاحظاتي',
      'اعرضي تذكيراتي',
    ]) {
      expect(parseAction(text, now), isA<ShowItemsRequest>(), reason: text);
    }
  });

  test('leaves ordinary chat alone', () {
    for (final text in [
      'ordinary chat',
      'Remind me what we talked about at 5',
      'Remind me of the capital of France',
      'ذكرني ماذا قلنا أمس',
      'تذكرني؟',
      'You always remind me of home',
      'Write a note to my teacher about the trip',
      'اكتب ملاحظة لأستاذي عن الرحلة',
      'Add a note to the document',
      'Open up about how you feel today my friend',
      'Show me notes about physics',
    ]) {
      expect(parseAction(text, now), isNull, reason: text);
    }
  });

  test('finds the app that was meant', () {
    const apps = {
      'a/.A': 'YouTube',
      'b/.B': 'YouTube Music',
      'c/.C': 'Google Chrome',
      'd/.D': 'X',
      'e/.E': 'Phone',
    };
    expect(matchApps(apps, 'youtube').keys, ['a/.A']);
    expect(matchApps(apps, 'you tube').keys, ['a/.A']);
    expect(matchApps(apps, 'يوتيوب').keys, ['a/.A']);
    expect(matchApps(apps, 'chrome').keys, ['c/.C']);
    expect(matchApps(apps, 'twitter').keys, ['d/.D']);
    expect(matchApps(apps, '', browser: true).keys, ['c/.C']);
    expect(matchApps(apps, 'the door'), isEmpty);
    expect(matchApps(apps, 'one'), isEmpty);
  });
}
