/// Something the user asked Avenelle to do, read from their own message on the
/// phone. Nothing here is sent to a model or a server.
sealed class ActionRequest {
  const ActionRequest();
}

class ReminderRequest extends ActionRequest {
  const ReminderRequest(this.label, {this.at, this.day, this.repeats = false});
  final String label;

  /// When to remind; null when the message did not say clearly.
  final DateTime? at;

  /// The day, when the message named one without a time.
  final DateTime? day;

  /// The message asked for a repeating reminder, which is not supported.
  final bool repeats;
}

class NoteRequest extends ActionRequest {
  const NoteRequest(this.text);
  final String text;
}

class ShowItemsRequest extends ActionRequest {
  const ShowItemsRequest();
}

class WebsiteRequest extends ActionRequest {
  const WebsiteRequest(this.url);
  final String url;
}

class AppRequest extends ActionRequest {
  const AppRequest(this.name, {this.explicit = false, this.browser = false});
  final String name;

  /// The message said "app", so it is never ordinary chat.
  final bool explicit;
  final bool browser;
}

/// Reads [message] as a request, or returns null for ordinary chat.
ActionRequest? parseAction(String message, DateTime now) {
  final text = _Text(message.trim());
  final start = _polite.matchAsPrefix(text.norm)?.end ?? 0;
  return _reminder(text, start, now) ??
      _note(text, start) ??
      (_show.matchAsPrefix(text.norm, start) != null
          ? const ShowItemsRequest()
          : _open(text, start));
}

/// The installed apps that [name] means, as component → label.
Map<String, String> matchApps(
  Map<String, String> apps,
  String name, {
  bool browser = false,
}) {
  final wanted = browser
      ? _browsers
      : {_words(name), ?_appAliases[_words(name)]};
  final labels = apps.map((id, label) => MapEntry(id, _words(label)));
  Iterable<String> pick(bool Function(String label, String want) test) =>
      labels.keys.where(
        (id) =>
            wanted.any((want) => want.isNotEmpty && test(labels[id]!, want)),
      );
  var found = pick(
    (label, want) => label.replaceAll(' ', '') == want.replaceAll(' ', ''),
  ).toList();
  if (found.isEmpty) {
    found = pick(
      (label, want) => want.length > 2 && ' $label '.contains(' $want '),
    ).toList()..sort((a, b) => labels[a]!.length.compareTo(labels[b]!.length));
  }
  return {for (final id in found.take(4)) id: apps[id]!};
}

const _browsers = {
  'chrome',
  'firefox',
  'samsung internet',
  'edge',
  'brave',
  'opera',
  'duckduckgo',
  'mi browser',
  'browser',
};

const _appAliases = {
  'يوتيوب': 'youtube',
  'واتساب': 'whatsapp',
  'واتس اب': 'whatsapp',
  'واتس': 'whatsapp',
  'فيسبوك': 'facebook',
  'فيس بوك': 'facebook',
  'انستغرام': 'instagram',
  'انستجرام': 'instagram',
  'انستقرام': 'instagram',
  'انستا': 'instagram',
  'تلغرام': 'telegram',
  'تيليجرام': 'telegram',
  'تليجرام': 'telegram',
  'تيليغرام': 'telegram',
  'تيك توك': 'tiktok',
  'سناب شات': 'snapchat',
  'سناب': 'snapchat',
  'كروم': 'chrome',
  'سبوتيفاي': 'spotify',
  'جيميل': 'gmail',
  'خرائط': 'maps',
  'الخرائط': 'maps',
  'الكاميرا': 'camera',
  'كاميرا': 'camera',
  'الاعدادات': 'settings',
  'twitter': 'x',
  'تويتر': 'x',
};

/// A message with a normalized copy for matching. Case, Arabic vowel marks,
/// alef and taa marbuta forms, and digits vary by writer; [slice] still
/// returns exactly what was typed.
class _Text {
  _Text(this.original) {
    final buffer = StringBuffer();
    for (var i = 0; i < original.length; i++) {
      final code = original.codeUnitAt(i);
      if (code >= 0x64B && code <= 0x652 || code == 0x670 || code == 0x640) {
        continue;
      }
      final char = switch (code) {
        >= 0x660 && <= 0x669 => String.fromCharCode(code - 0x660 + 48),
        >= 0x6F0 && <= 0x6F9 => String.fromCharCode(code - 0x6F0 + 48),
        0x622 || 0x623 || 0x625 || 0x671 => 'ا',
        0x649 => 'ي',
        0x629 => 'ه',
        0x60C => ',',
        0x2019 => "'",
        _ => original[i].toLowerCase(),
      };
      buffer.write(char.length == 1 ? char : original[i]);
      _at.add(i);
    }
    _at.add(original.length);
    norm = buffer.toString();
  }

  final String original;
  final _at = <int>[];
  late String norm;

  String slice(int start, [int? end]) =>
      original.substring(_at[start], _at[end ?? norm.length]);

  /// Blanks a matched phrase, keeping every other position.
  void cut(Match match) => norm = norm.replaceRange(
    match.start,
    match.end,
    ' ' * (match.end - match.start),
  );

  /// The original words from [start] that were not cut.
  String rest(int start) {
    final buffer = StringBuffer();
    for (var i = start; i < norm.length; i++) {
      buffer.write(norm[i] == ' ' ? ' ' : slice(i, i + 1));
    }
    return buffer.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }
}

String _words(String value) =>
    _Text(value).norm
        .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
        .trim();

// Word edges that also work for Arabic letters.
const _b = r'(?<![\p{L}\p{N}])';
const _e = r'(?![\p{L}\p{N}])';

RegExp _re(String source) => RegExp(source, unicode: true);

final _polite = _re(
  r'(?:(?:hey\s+|hi\s+|يا\s+)?(?:avenelle|افينيل)[,:!]?\s+)?'
  r'(?:(?:please|pls|(?:can|could|would|will)\s+you(?:\s+please)?'
  r'|من\s+فضلك|لو\s+سمحتي?|ممكن)[,]?\s+)*',
);

// ---------------------------------------------------------------- Reminders

final _remind = _re(
  r'(?:remind\s+me|(?:set|add|create|make)\s+(?:a\s+|me\s+a\s+)?reminder'
  r'|ت?ذكرني|ت?ذكريني|فكرني|فكريني|نبهني|نبهيني'
  '|(?:اضف|اضيفي|ضع|ضعي|اعمل|اعملي|انشئ|انشئي)\\s+(?:لي\\s+)?تذكيرا?)$_e',
);

// "Remind me what we said" is a question for Avenelle, not a reminder.
final _question = _re(
  '\\s*[,:]?\\s*(?:what|who|whom|whose|why|how|which|where|when|if|whether'
  '|ب?ما|ب?ماذا|ب?من|كيف|لماذا|ليش|ليه|متي|اين|وين|شو|ايش|مين|كم|هل|اذا'
  '|عندما|لما)$_e',
);

final _repeats = _re(
  '$_b(?:(?:every|each)\\s+(?:(?:single|other|\\d+)\\s+)?'
  '(?:minute|hour|day|night|morning|afternoon|evening|week|weekday|weekend'
  '|month|year|$_weekdayNames)s?'
  '|(?:daily|weekly|monthly|yearly)(?=\\s*\$|\\s+at\\s)'
  '|كل\\s+(?:يوم|ليله|صباح|مساء|ساعه|اسبوع|شهر|سنه|$_arabicWeekdays)'
  '|يوميا|اسبوعيا|شهريا)$_e',
);

const _weekdayNames =
    'monday|tuesday|wednesday|thursday|friday|saturday|sunday';
const _arabicWeekdays =
    'الاثنين|الاتنين|الثلاثاء|التلات|الاربعاء|الاربعا|الخميس|الجمعه|السبت'
    '|الاحد';
const _weekdays = {
  'monday': 1, 'tuesday': 2, 'wednesday': 3, 'thursday': 4, //
  'friday': 5, 'saturday': 6, 'sunday': 7,
  'الاثنين': 1, 'الاتنين': 1, 'الثلاثاء': 2, 'التلات': 2, //
  'الاربعاء': 3, 'الاربعا': 3, 'الخميس': 4, 'الجمعه': 5, //
  'السبت': 6, 'الاحد': 7,
};

const _months = {
  'january': 1, 'jan': 1, 'february': 2, 'feb': 2, 'march': 3, 'mar': 3, //
  'april': 4, 'apr': 4, 'may': 5, 'june': 6, 'jun': 6, 'july': 7, 'jul': 7, //
  'august': 8, 'aug': 8, 'september': 9, 'sept': 9, 'sep': 9, //
  'october': 10, 'oct': 10, 'november': 11, 'nov': 11, //
  'december': 12, 'dec': 12,
  'يناير': 1, 'فبراير': 2, 'مارس': 3, 'ابريل': 4, 'مايو': 5, 'يونيو': 6, //
  'يوليو': 7, 'اغسطس': 8, 'سبتمبر': 9, 'اكتوبر': 10, 'نوفمبر': 11, //
  'ديسمبر': 12,
  'كانون الثاني': 1, 'شباط': 2, 'اذار': 3, 'نيسان': 4, 'ايار': 5, //
  'حزيران': 6, 'تموز': 7, 'اب': 8, 'ايلول': 9, 'تشرين الاول': 10, //
  'تشرين الثاني': 11, 'كانون الاول': 12,
};

const _numbers = <String, double>{
  'half an': .5, 'half a': .5, 'half': .5, 'a couple of': 2, //
  'a': 1, 'an': 1, 'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5, //
  'six': 6, 'seven': 7, 'eight': 8, 'nine': 9, 'ten': 10, 'eleven': 11, //
  'twelve': 12, 'fifteen': 15, 'twenty': 20, 'thirty': 30, 'forty': 40, //
  'fifty': 50,
  'نصف': .5, 'نص': .5, 'ربع': .25, 'ثلث': 1 / 3, //
  'ثلاث': 3, 'ثلاثه': 3, 'تلات': 3, 'اربع': 4, 'اربعه': 4, 'خمس': 5, //
  'خمسه': 5, 'ست': 6, 'سته': 6, 'سبع': 7, 'سبعه': 7, 'ثمان': 8, //
  'ثماني': 8, 'ثمانيه': 8, 'تسع': 9, 'تسعه': 9, 'عشر': 10, 'عشره': 10,
};

const _hours = {
  'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5, 'six': 6, //
  'seven': 7, 'eight': 8, 'nine': 9, 'ten': 10, 'eleven': 11, 'twelve': 12, //
  'الواحده': 1, 'الثانيه': 2, 'الثالثه': 3, 'الرابعه': 4, 'الخامسه': 5, //
  'السادسه': 6, 'السابعه': 7, 'الثامنه': 8, 'التاسعه': 9, 'العاشره': 10, //
  'الحاديه عشره': 11, 'الحاديه عشر': 11, 'الثانيه عشره': 12, //
  'الثانيه عشر': 12,
  'واحده': 1, 'ثنتين': 2, 'تنتين': 2, 'ثلاثه': 3, 'تلاته': 3, 'اربعه': 4, //
  'خمسه': 5, 'سته': 6, 'سبعه': 7, 'ثمانيه': 8, 'تمانيه': 8, 'تسعه': 9, //
  'عشره': 10,
};

String _any(Iterable<String> words) =>
    (words.toList()..sort((a, b) => b.length.compareTo(a.length))).join('|');

// "by 5pm" is a deadline and "before Friday" a limit, not when to remind.
const _notLimit =
    r'(?<!(?<![\p{L}\p{N}])(?:by|before|until|till|after|from|since|than'
    r'|قبل|حتي|لحد|بعد|من)\s)';

enum _Part { morning, noon, afternoon, evening, night, am, pm }

const _parts = {
  'morning': _Part.morning, 'afternoon': _Part.afternoon, //
  'evening': _Part.evening, 'night': _Part.night, //
  'صباحا': _Part.morning, 'الصباح': _Part.morning, 'الصبح': _Part.morning, //
  'ص': _Part.am, 'فجرا': _Part.am, 'الفجر': _Part.am, //
  'ظهرا': _Part.noon, 'الظهر': _Part.noon, 'بعد الظهر': _Part.afternoon, //
  'عصرا': _Part.afternoon, 'العصر': _Part.afternoon, //
  'مساء': _Part.evening, 'المساء': _Part.evening, 'المسا': _Part.evening, //
  'م': _Part.pm, 'ليلا': _Part.night, 'الليل': _Part.night, //
};
final _arabicPart =
    '(?:في\\s+|ب)?(${_any(_parts.keys.where((k) => k.codeUnitAt(0) > 127))})';

final _relative = _re(
  '$_b(?:in|after)\\s+(\\d{1,4}(?:\\.\\d)?'
  '|${_any(_numbers.keys.where((k) => k.codeUnitAt(0) < 128))})\\s*'
  '(minutes?|mins?|m|hours?|hrs?|h|days?|weeks?)'
  '(?:\\s+and\\s+(?:a\\s+)?(half|quarter|\\d{1,2}(?=\\s*min)))?'
  '(?:\\s*min(?:ute)?s?)?(?:\\s+time|\\s+from\\s+now)?$_e',
);
final _arabicRelative = _re(
  '$_bبعد\\s+(?:(\\d{1,4}'
  '|${_any(_numbers.keys.where((k) => k.codeUnitAt(0) > 127))})\\s+)?'
  '(دقيقه|دقيقتين|دقائق|دقايق|ساعه|ساعتين|ساعات|يوم|يومين|ايام|اسبوع'
  '|اسبوعين|اسابيع)(?:\\s+((?:و\\s*|الا\\s+)(?:نصف|نص|ربع|ثلث|\\d{1,2}(?=\\s*دق))))?'
  '(?:\\s*(?:دقيقه|دقائق|دقايق))?$_e',
);

// A bare "at 5" counts only when the sentence allows a time there, so
// "look at 3 houses" does not.
final _clocks = [
  _re(
    '$_notLimit$_b(?:at\\s+|around\\s+)?(half\\s+past|quarter\\s+past'
    '|quarter\\s+to)\\s+(\\d{1,2}|$_hourWords)()'
    '(?:\\s*(a\\.?m\\.?|p\\.?m\\.?))?$_e',
  ),
  _re(
    '$_notLimit$_b(?:at\\s+|around\\s+)?()(\\d{1,2})(?:[:.](\\d{2}))?\\s*'
    '(a\\.?m\\.?|p\\.?m\\.?)$_e',
  ),
  _re('$_notLimit$_b(?:at\\s+)?()(12)\\s*()(noon|midnight)$_e'),
  _re('$_notLimit$_b(?:at\\s+)?()()()(noon|midday|midnight)$_e'),
  _re(
    '$_notLimit$_b(?:(?:علي\\s+|ع\\s*|في\\s+|عند\\s+)?الساعه\\s+)()'
    '(\\d{1,2}|${_any(_hours.keys.where((k) => k.codeUnitAt(0) > 127))})'
    '(?::(\\d{2}))?'
    '(?:\\s+(و\\s*(?:ال)?(?:نصف|نص|ربع|ثلث)|الا\\s+(?:ربع|ثلث)))?'
    '(?:\\s*$_arabicPart)?$_e',
  ),
  _re('$_notLimit$_b()(\\d{1,2})(?::(\\d{2}))?()\\s*$_arabicPart$_e'),
  _re('$_notLimit$_b(?:at\\s+|around\\s+)?()(\\d{1,2}):(\\d{2})()$_e'),
  _re(
    "${_b}at\\s+()(\\d{1,2}|$_hourWords)()(?:\\s+o'?clock)?()$_e"
    r'(?=\s*(?:$|[,;.!?؟]|(?:on|to|that|about|for|in\s+the|tomorrow|today'
    '|tonight|this|next|every|each|please|daily|or|and\\s+at|$_weekdayNames)$_e))',
  ),
];
final _hourWords = _any(_hours.keys.where((k) => k.codeUnitAt(0) < 128));

final _month = _any(_months.keys);
final _dates = [
  _re(
    '$_notLimit$_b(?:on\\s+|في\\s+|يوم\\s+)?(?:the\\s+)?(\\d{1,2})'
    '(?:st|nd|rd|th)?\\s+(?:of\\s+)?($_month)(?:,?\\s+(20\\d\\d))?$_e',
  ),
  _re(
    '$_notLimit$_b(?:on\\s+)?($_month)\\s+(\\d{1,2})(?:st|nd|rd|th)?'
    '(?:,?\\s+(20\\d\\d))?$_e',
  ),
];
final _day = _re(
  '$_notLimit$_b(?:'
  '(?:on\\s+|for\\s+)?((?:the\\s+)?day\\s+after\\s+tomorrow|today|tonight'
  "|tomorrow)(?!'s)"
  '|(?:on\\s+|this\\s+|next\\s+)($_weekdayNames)(?!\'s)'
  '|($_weekdayNames)(?=\\s*\$|\\s+(?:at|to|morning|afternoon|evening|night)$_e)'
  '|(?:في\\s+)?(بعد\\s+(?:غد|بكره|بكرا)|غدا|بكره|بكرا|اليوم|الليله)'
  '|(?:في\\s+)?(?:يوم\\s+)?($_arabicWeekdays)(?:\\s+(?:القادم|الجاي))?'
  ')(?:\\s+(?:in\\s+the\\s+|at\\s+)?(morning|afternoon|evening|night))?$_e',
);
final _part = _re(
  '$_notLimit$_b(?:(?:in\\s+the|(this))\\s+(morning|afternoon|evening)|at\\s+(night)'
  '|$_arabicPart)$_e',
);

const _defaultHour = {
  _Part.morning: 9,
  _Part.noon: 12,
  _Part.afternoon: 15,
  _Part.evening: 18,
  _Part.night: 20,
};

ActionRequest? _reminder(_Text text, int from, DateTime now) {
  final match = _remind.matchAsPrefix(text.norm, from);
  // "Will you remind me" counts; a bare "do you remember me" does not.
  if (match == null || from == 0 && match[0]!.startsWith('ت')) return null;
  final start = match.end;
  if (_question.matchAsPrefix(text.norm, start) != null) return null;
  final aboutFact = _re('\\s+of$_e').matchAsPrefix(text.norm, start) != null;
  // Only the words after the command can hold the time.
  text.norm = text.norm.replaceRange(0, start, ' ' * start);

  final repeats = _repeats.firstMatch(text.norm);
  if (repeats != null) text.cut(repeats);
  final (at, day) = _when(text, now);
  if (aboutFact && at == null && day == null) return null;

  var label = text.rest(start);
  for (var i = 0; i < 2; i++) {
    label = label
        .replaceFirst(RegExp(r'^[\s,:;.\-–]+'), '')
        .replaceFirst(
          RegExp(
            r'^(?:(?:to|that|about|of|for)\s+'
            r'|(?:ب?[أإا]ن+ي?|عن|حول)\s+|ب(?=ال))',
            caseSensitive: false,
          ),
          '',
        );
  }
  label = label
      .replaceFirst(
        RegExp(
          r'[\s,:;.!?؟،\-–]*(?:(?:please|من فضلك|لو سمحتي?)[\s.!?؟]*)?$',
          caseSensitive: false,
        ),
        '',
      )
      .trim();
  if (label.isNotEmpty) label = label[0].toUpperCase() + label.substring(1);
  return ReminderRequest(label, at: at, day: day, repeats: repeats != null);
}

/// Finds one clear time, cutting its words from [text].
(DateTime? at, DateTime? day) _when(_Text text, DateTime now) {
  DateTime dayAt(int offset, [int hour = 0, int minute = 0]) =>
      DateTime(now.year, now.month, now.day + offset, hour, minute);
  (DateTime?, DateTime?) checked(DateTime at) =>
      at.isAfter(now) && at.isBefore(now.add(const Duration(days: 365)))
      ? (at, null)
      : (null, null);

  DateTime? date;
  DateTime? sameTime;
  final relative =
      _relative.firstMatch(text.norm) ?? _arabicRelative.firstMatch(text.norm);
  if (relative != null) {
    final unit = relative[2]!;
    final dual = unit.endsWith('تين') || unit == 'يومين' || unit == 'اسبوعين';
    final raw = relative[1]?.replaceAll(RegExp(r'\s+'), ' ');
    var count = raw == null
        ? (dual ? 2.0 : 1.0)
        : _numbers[raw] ?? double.parse(raw);
    final minutes = unit.startsWith('m') || unit.startsWith('دق');
    final hours = unit.startsWith('h') || unit.startsWith('ساع');
    var extra = 0.0;
    if (relative[3] case final more?) {
      final amount = more.replaceFirst(RegExp(r'^(?:و|الا)\s*'), '');
      extra = switch (amount) {
        'half' || 'نصف' || 'نص' => .5,
        'quarter' || 'ربع' => .25,
        'ثلث' => 1 / 3,
        _ => double.parse(amount) / 60,
      };
      if (more.startsWith('الا')) extra = -extra;
    }
    text.cut(relative);
    if (minutes || hours) {
      count += hours ? extra : 0;
      return checked(
        now.add(Duration(seconds: (count * (hours ? 3600 : 60)).round())),
      );
    }
    final weeks = unit.startsWith('w') || unit.startsWith('اس');
    date = dayAt((count * (weeks ? 7 : 1)).round());
    sameTime = DateTime(date.year, date.month, date.day, now.hour, now.minute);
  }

  int? hour;
  var minute = 0;
  var exact = false;
  _Part? part;
  for (final pattern in _clocks) {
    final match = pattern.firstMatch(text.norm);
    if (match == null) continue;
    final arabic = match.groupCount == 5;
    final word = match[2]!.replaceAll(RegExp(r'\s+'), ' ');
    final suffix = (match[4] ?? '').replaceAll(RegExp(r'\s+'), ' ');
    minute = int.tryParse(match[3] ?? '') ?? 0;
    hour = word.isEmpty ? 12 : _hours[word] ?? int.parse(word);
    exact = hour > 12 || hour == 0 || (word.startsWith('0') && match[3] != '');
    if (arabic) {
      part = _parts[match[5]];
      if (suffix.isNotEmpty) {
        final amount = suffix.endsWith('ربع')
            ? 15
            : suffix.endsWith('ثلث')
            ? 20
            : 30;
        minute = suffix.startsWith('الا') ? -amount : amount;
      }
    } else {
      minute += switch (match[1]!.split(RegExp(r'\s+'))) {
        ['half', _] => 30,
        ['quarter', 'past'] => 15,
        ['quarter', 'to'] => -15,
        _ => 0,
      };
      part = switch (suffix) {
        'noon' || 'midday' => _Part.noon,
        'midnight' => _Part.am,
        '' => null,
        _ => suffix.startsWith('a') ? _Part.am : _Part.pm,
      };
    }
    final whole = text.norm;
    text.cut(match);
    // Two times ("at 5 or at 6") are for the user to settle.
    if (hour > 23 ||
        minute > 59 ||
        _clocks.any((other) => other.hasMatch(text.norm))) {
      text.norm = whole;
      return (null, null);
    }
    break;
  }

  int? weekday;
  int? annualYear;
  var today = false;
  for (final (index, pattern) in _dates.indexed) {
    final match = pattern.firstMatch(text.norm);
    if (match == null) continue;
    final month = _months[match[index == 0 ? 2 : 1]]!;
    final number = int.parse(match[index == 0 ? 1 : 2]!);
    final year = int.tryParse(match[3] ?? '');
    final value = DateTime(year ?? now.year, month, number);
    if (value.day != number) return (null, null);
    date = value;
    if (year == null) annualYear = now.year + 1;
    text.cut(match);
    break;
  }
  if (date == null) {
    if (_day.firstMatch(text.norm) case final match?) {
      final word = (match[1] ?? match[4])?.replaceAll(RegExp(r'\s+'), ' ');
      weekday = _weekdays[match[2] ?? match[3] ?? match[5]];
      if (weekday != null) {
        date = dayAt((weekday - now.weekday) % 7);
      } else {
        final offset = word!.contains('after') || word.startsWith('بعد')
            ? 2
            : {'tomorrow', 'غدا', 'بكره', 'بكرا'}.contains(word)
            ? 1
            : 0;
        today = offset == 0;
        date = dayAt(offset);
        if (word == 'tonight' || word == 'الليله') part ??= _Part.night;
      }
      if (_parts[match[6]] case final named?) part ??= named;
      text.cut(match);
    }
  }
  if (_part.firstMatch(text.norm) case final match?) {
    part ??= _parts[match[2] ?? match[3] ?? match[4]];
    if (match[1] != null && date == null) {
      today = true;
      date = dayAt(0);
    }
    text.cut(match);
  }

  if (hour == null) {
    final usual = _defaultHour[part];
    if (usual == null) {
      return sameTime != null ? checked(sameTime) : (null, _future(date, now));
    }
    hour = usual;
    exact = true;
  }

  var ambiguous = false;
  if (!exact) {
    switch (part) {
      case _Part.am:
        hour %= 12;
      case _Part.morning:
        if (hour == 12) hour = 0;
      case _Part.pm || _Part.afternoon || _Part.evening:
        if (hour < 12) hour += 12;
      case _Part.noon:
        if (hour < 10) hour += 12;
      case _Part.night:
        if (hour == 12 || hour < 5) {
          // Past midnight belongs to the next date, which "Friday night at 1"
          // does not settle.
          if (date != null) return (null, null);
          hour %= 12;
        } else {
          hour += 12;
        }
      case null:
        ambiguous = hour >= 7 && hour < 12;
        if (hour < 7) hour += 12;
    }
  }

  DateTime build(DateTime day, int hour) =>
      DateTime(day.year, day.month, day.day, hour, minute);
  final base = date ?? dayAt(0);
  var at = build(base, hour);
  if (ambiguous && !at.isAfter(now)) {
    final later = build(base, hour + 12);
    if (later.isAfter(now) && base == dayAt(0)) at = later;
  }
  if (!at.isAfter(now)) {
    if (weekday != null) {
      at = DateTime(at.year, at.month, at.day + 7, at.hour, at.minute);
    } else if (annualYear != null) {
      at = DateTime(annualYear, at.month, at.day, at.hour, at.minute);
    } else if (date == null && !today) {
      at = DateTime(at.year, at.month, at.day + 1, at.hour, at.minute);
    }
  }
  // A clock change can skip the asked time.
  if ((at.hour * 60 + at.minute - hour * 60 - minute) % 720 != 0) {
    return (null, null);
  }
  return checked(at);
}

DateTime? _future(DateTime? day, DateTime now) =>
    day == null || day.isBefore(DateTime(now.year, now.month, now.day))
    ? null
    : day;

// -------------------------------------------------------------------- Notes

final _noteCommand = _re(
  r'(?:(make|create|add|take|save|write)\s+(?:down\s+)?'
  '(?:a\\s+new\\s+|a\\s+|another\\s+|new\\s+)?note$_e'
  '|(انشئ|انشئي|اضف|اضيفي|ضيف|ضيفي|سجل|سجلي|احفظ|احفظي|دون|دوني|خذ|خذي'
  '|اعمل|اعملي|اكتب|اكتبي)\\s+(?:لي\\s+)?ملاحظه$_e'
  '|(?:note|ملاحظه)(?=\\s*:)|note(?=\\s+that\\s))',
);
final _noteLead = _re(
  r'\s*(?:[:,\-]\s*)?(?:(?:that|saying|to|about|ان|بان|عن)\s+)?',
);

NoteRequest? _note(_Text text, int from) {
  final match = _noteCommand.matchAsPrefix(text.norm, from);
  if (match == null) return null;
  final rest = text.norm.substring(match.end);
  final writing = {'write', 'اكتب', 'اكتبي'}.contains(match[1] ?? match[2]);
  // "Write a note to my teacher" asks Avenelle to compose something, and
  // "add a note to the document" is about something else.
  if (writing &&
          !_re('\\s*(?:\$|:|(?:that|saying|ان|بان)\\s)').matchesStart(rest) ||
      _re('\\s+(?:to|for|in|on)\\s+(?:my|the|this|our|his|her|their|your)$_e')
          .matchesStart(rest)) {
    return null;
  }
  final start = _noteLead.matchAsPrefix(text.norm, match.end)!.end;
  return NoteRequest(text.slice(start).trim());
}

extension on RegExp {
  bool matchesStart(String value) => matchAsPrefix(value) != null;
}

// ------------------------------------------------------- Lists, apps and web

final _show = _re(
  r'(?:(?:(?:show|list|see|view)\s+(?:me\s+)?(?:all\s+)?(?:my\s+|the\s+)?'
  r'|open\s+my\s+|what\s+are\s+my\s+)(?:saved\s+)?'
  r'(?:notes\s+and\s+reminders|notes|reminders)'
  r'|(?:اعرض|اعرضي|اظهر|اظهري|افتح|افتحي|وريني|ورجيني|شوف)\s+(?:لي\s+)?'
  r'(?:كل\s+)?(?:ملاحظاتي|تذكيراتي|الملاحظات|التذكيرات))[\s.!?؟]*$',
);
final _openCommand = _re(r'(?:open|launch|افتح|افتحي|شغل|شغلي)\s+(?:لي\s+)?');
final _site = _re(
  r'(?:(?:the\s+|this\s+)?(?:website|site|link)|موقع|الموقع|رابط|الرابط)?'
  r'\s*:?\s*((?:https?://)\S+|(?:[a-z0-9\-]+\.)+[a-z]{2,}(?:/\S*)?)\s*$',
);
final _app = _re(
  r'(?:(?:the\s+)?(?:app|application)(?:\s+(.+))?|(?:the\s+|my\s+)?(.+?)\s+app'
  r'|(?:تطبيق|التطبيق|برنامج)(?:\s+(.+))?)$',
);
final _browser = _re(r'(?:my\s+|the\s+|a\s+)?(?:web\s+)?browser$|المتصفح$');

ActionRequest? _open(_Text text, int from) {
  final match = _openCommand.matchAsPrefix(text.norm, from);
  if (match == null) return null;
  if (_site.matchAsPrefix(text.norm, match.end) case final site?) {
    final start = site.end - site[0]!.trimRight().length;
    final typed = text.slice(
      start + site[0]!.trimRight().length - site[1]!.length,
    );
    final scheme = RegExp(
      '^https?://',
      caseSensitive: false,
    ).stringMatch(typed);
    return WebsiteRequest(
      scheme == null
          ? 'https://$typed'
          : scheme.toLowerCase() + typed.substring(scheme.length),
    );
  }
  final rest = text.norm
      .substring(match.end)
      .replaceFirst(RegExp(r'[\s.!?؟]+$'), '');
  if (_browser.matchesStart(rest)) {
    return const AppRequest('', explicit: true, browser: true);
  }
  if (_app.matchAsPrefix(rest) case final app?) {
    return AppRequest(
      (app[1] ?? app[2] ?? app[3] ?? '').trim(),
      explicit: true,
    );
  }
  final name = rest.replaceFirst(RegExp(r'^(?:the|my)\s+'), '');
  return name.isEmpty || name.length > 40 || name.split(' ').length > 4
      ? null
      : AppRequest(name);
}
