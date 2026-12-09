const _translations = <String, (String, String)>{
  'tagline': ('Your AI. Your world. Your companion.', 'ذكاؤك. عالمك. رفيقتك.'),
  'signIn': ('Sign in', 'تسجيل الدخول'),
  'register': ('Create account', 'إنشاء حساب'),
  'email': ('Email', 'البريد الإلكتروني'),
  'password': ('Password', 'كلمة المرور'),
  'passwordHint': ('Use 15–128 characters', 'استخدم من ١٥ إلى ١٢٨ حرفًا'),
  'registered': (
    'Registration received. Sign in to continue.',
    'استلمنا طلب التسجيل. سجّل الدخول للمتابعة.',
  ),
  'new': ('New conversation', 'محادثة جديدة'),
  'history': ('Conversations', 'المحادثات'),
  'emptyHistory': (
    'Your conversations will appear here.',
    'ستظهر محادثاتك هنا.',
  ),
  'mock': ('Mock provider active', 'المزوّد التجريبي نشط'),
  'mockDetail': (
    'Avenelle is an AI assistant. This demo generates simulated replies.',
    'أفينيل مساعدة بالذكاء الاصطناعي. الردود في هذه النسخة تجريبية.',
  ),
  'welcome': ('What’s on your mind?', 'بماذا تفكّر؟'),
  'welcomeDetail': (
    'Write a message to start a conversation.',
    'اكتب رسالة لبدء محادثة.',
  ),
  'message': ('Message Avenelle', 'راسل أفينيل'),
  'you': ('You', 'أنت'),
  'send': ('Send message', 'إرسال الرسالة'),
  'stop': ('Stop generation', 'إيقاف الرد'),
  'stopped': ('Generation stopped.', 'توقّف إنشاء الرد.'),
  'thinking': ('Preparing a response…', 'جارٍ إعداد الرد…'),
  'settings': ('Settings', 'الإعدادات'),
  'language': ('Language', 'اللغة'),
  'tone': ('Assistant tone', 'أسلوب المساعدة'),
  'balanced': ('Balanced', 'متوازن'),
  'warm': ('Warm', 'ودّي'),
  'concise': ('Concise', 'موجز'),
  'signOut': ('Sign out', 'تسجيل الخروج'),
  'localSignOut': (
    'Signed out on this device. The server session will expire shortly.',
    'تم تسجيل الخروج من هذا الجهاز. ستنتهي جلسة الخادم قريبًا.',
  ),
  'retry': ('Retry', 'إعادة المحاولة'),
  'more': ('Load more', 'تحميل المزيد'),
  'offline': (
    'Connection unavailable. Check your connection and try again.',
    'الاتصال غير متاح. تحقّق من الشبكة وحاول مجددًا.',
  ),
  'timeout': (
    'The response took too long. Try again.',
    'استغرق الرد وقتًا طويلًا. حاول مجددًا.',
  ),
  'registrationDisabled': (
    'Registration is currently closed.',
    'التسجيل مغلق حاليًا.',
  ),
  'credentials': (
    'The email or password is incorrect.',
    'البريد الإلكتروني أو كلمة المرور غير صحيحة.',
  ),
  'invalid': (
    'Check the information you entered and try again.',
    'تحقّق من البيانات المدخلة وحاول مجددًا.',
  ),
  'session': (
    'Your session ended. Sign in again.',
    'انتهت الجلسة. سجّل الدخول مرة أخرى.',
  ),
  'limited': (
    'The request limit was reached. Try again later.',
    'بلغت الحد الأقصى للطلبات. حاول لاحقًا.',
  ),
  'busy': (
    'A response is already in progress. Try again shortly.',
    'هناك رد قيد الإنشاء. حاول بعد قليل.',
  ),
  'configuration': (
    'The Avenelle server address is missing or invalid.',
    'عنوان خادم أفينيل مفقود أو غير صالح.',
  ),
  'generation_failed': (
    'Avenelle couldn’t finish that response. Try again.',
    'تعذّر إكمال الرد. حاول مجددًا.',
  ),
  'server': ('Something went wrong. Try again.', 'حدث خطأ. حاول مجددًا.'),
};

String label(String key, bool arabic) {
  final text = _translations[key] ?? _translations['server']!;
  return arabic ? text.$2 : text.$1;
}
