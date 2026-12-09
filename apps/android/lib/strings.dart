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
  'providerHeading': ('AI providers', 'مزوّدو الذكاء الاصطناعي'),
  'providerModel': ('Active model', 'النموذج النشط'),
  'providerText': ('Streaming text', 'بثّ النص'),
  'providerDisabled': (
    'Cloud inference disabled. Free eligibility is unverified.',
    'المعالجة السحابية معطّلة. لم تُتحقّق أهلية الاستخدام المجاني.',
  ),
  'providerPrivacy': (
    'Android speech uses installed on-device services. Cloud inference would send chat text to the selected service.',
    'تستخدم ميزة الصوت خدمات مثبتة على جهاز أندرويد. المعالجة السحابية ترسل نص المحادثة إلى الخدمة المحدّدة.',
  ),
  'providerKeyStored': ('Credential stored', 'مفتاح الوصول محفوظ'),
  'providerKeyMissing': ('Credential absent', 'مفتاح الوصول غير محفوظ'),
  'providerDailyLimit': ('Daily app limit', 'الحدّ اليومي في التطبيق'),
  'providerUnavailable': (
    'Provider status unavailable.',
    'تعذّر جلب حالة المزوّدين.',
  ),
  'dialogueTitle': ('Voice conversation', 'محادثة صوتية'),
  'dialogueProcessing': (
    'Speech stays on this device. Text is sent automatically to the Avenelle server using the mock provider. Listening and speaking take turns.',
    'تتم معالجة الصوت على هذا الجهاز. يُرسل النص تلقائيًا إلى خادم أفينيل عبر المزوّد التجريبي. الاستماع والرد الصوتي بالتناوب.',
  ),
  'dialogueReady': ('Ready to start', 'جاهز للبدء'),
  'dialogueConnecting': ('Opening session…', 'جارٍ فتح الجلسة…'),
  'dialoguePaused': ('Paused', 'متوقف مؤقتًا'),
  'dialogueMicOn': ('Microphone active', 'الميكروفون نشط'),
  'dialogueMicOff': ('Microphone off', 'الميكروفون مغلق'),
  'dialogueStart': ('Start voice session', 'ابدأ الجلسة الصوتية'),
  'dialogueResume': ('Resume listening', 'استئناف الاستماع'),
  'dialogueMute': ('Mute microphone', 'كتم الميكروفون'),
  'dialogueUnmute': ('Unmute microphone', 'إلغاء كتم الميكروفون'),
  'dialogueInterrupt': ('Interrupt response', 'مقاطعة الرد'),
  'dialogueStop': ('Stop session', 'إنهاء الجلسة'),
  'dialogueExpired': (
    'Voice session ended. Start a new session to continue.',
    'انتهت الجلسة الصوتية. ابدأ جلسة جديدة للمتابعة.',
  ),
  'dialogueTranscript': ('Transcript', 'النص المستخرج'),
  'voiceStart': ('Start microphone', 'تشغيل الميكروفون'),
  'voiceFinish': ('Finish recording', 'إنهاء التسجيل'),
  'voiceCancel': ('Cancel voice session', 'إلغاء الجلسة الصوتية'),
  'voicePlay': ('Play assistant message', 'تشغيل رسالة المساعدة'),
  'voiceStopSpeech': ('Stop speech', 'إيقاف القراءة الصوتية'),
  'voicePermission': ('Microphone permission needed', 'يلزم إذن الميكروفون'),
  'voiceStarting': (
    'Starting on-device microphone…',
    'جارٍ تشغيل الميكروفون على الجهاز…',
  ),
  'voiceListening': ('Listening on this device', 'جارٍ الاستماع على الجهاز'),
  'voiceTranscribing': (
    'Transcribing on this device…',
    'جارٍ تحويل الكلام إلى نص على الجهاز…',
  ),
  'voiceSpeaking': ('Speaking', 'جارٍ تشغيل الصوت'),
  'voiceStopped': ('Voice stopped', 'توقّف الصوت'),
  'voiceDenied': (
    'Microphone permission was denied. You can keep typing.',
    'لم يُمنح إذن الميكروفون. يمكنك متابعة الكتابة.',
  ),
  'voiceOffline': (
    'The Android speech service reported a network error. You can keep typing.',
    'أبلغت خدمة الصوت في أندرويد عن خطأ في الشبكة. يمكنك متابعة الكتابة.',
  ),
  'voiceUnsupported': (
    'On-device speech is unavailable on this device.',
    'خدمة الصوت على الجهاز غير متاحة على هذا الهاتف.',
  ),
  'voiceLanguage': (
    'This language or voice is unavailable. Check Android speech settings.',
    'اللغة أو الصوت غير متاح. تحقّق من إعدادات الصوت في أندرويد.',
  ),
  'voiceNoMatch': (
    'No speech was recognized. Try again or type your message.',
    'لم يتم التعرّف على الكلام. حاول مجددًا أو اكتب رسالتك.',
  ),
  'voiceInterrupted': ('Voice was interrupted.', 'انقطع الصوت.'),
  'voiceBusy': ('Another voice session is active.', 'توجد جلسة صوتية نشطة.'),
  'voiceTimeout': (
    'The voice session took too long.',
    'استغرقت الجلسة الصوتية وقتًا طويلًا.',
  ),
  'voiceError': (
    'The Android speech service could not complete this request.',
    'تعذّر على خدمة الصوت في أندرويد إكمال الطلب.',
  ),
  'voiceSettings': ('Voice', 'الصوت'),
  'voicePrivacy': (
    'Recognition stays on this device. Review the draft before sending it to Avenelle.',
    'يتم التعرّف على الكلام على الجهاز. راجع المسوّدة قبل إرسالها إلى أفينيل.',
  ),
  'voiceLanguageLabel': ('Speech language', 'لغة الصوت'),
  'voiceAuto': (
    'Speak completed replies automatically',
    'قراءة الردود المكتملة تلقائيًا',
  ),
  'voiceNoVoices': (
    'No installed offline voice for this language.',
    'لا يوجد صوت مثبّت يعمل دون اتصال لهذه اللغة.',
  ),
  'voiceChoice': ('Installed voice', 'الصوت المثبّت'),
  'voiceDefault': ('Default installed voice', 'الصوت المثبّت الافتراضي'),
  'voiceRate': ('Speech rate', 'سرعة القراءة'),
  'voicePitch': ('Pitch', 'طبقة الصوت'),
};

String label(String key, bool arabic) {
  final text = _translations[key] ?? _translations['server']!;
  return arabic ? text.$2 : text.$1;
}
