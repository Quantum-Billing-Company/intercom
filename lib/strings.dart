import 'dart:ui';

import 'prefs.dart';

/// UI text in English and Arabic. Each key maps to its translations in the
/// order of [S.langs]; a missing entry falls back to English.
class S {
  static const langs = ['en', 'ar'];
  static const names = {'en': 'English', 'ar': 'العربية'};
  static const rtl = {'ar'};

  static String t(String lang, String key) {
    final row = _t[key];
    if (row == null) return key;
    final i = langs.indexOf(lang);
    return (i >= 0 && i < row.length && row[i].isNotEmpty) ? row[i] : row[0];
  }

  /// Every key, for tests.
  static Iterable<String> get keys => _t.keys;
  static List<String> row(String key) => _t[key] ?? const [];

  static const _t = <String, List<String>>{
    //            en, ar
    'app': ['Quantum Intercom', 'كوانتم إنتركم'],
    'tagline': [
      'Walkie-talkie and video intercom over Wi-Fi, no internet needed',
      'لاسلكي وإنتركم بالفيديو عبر الواي فاي بدون إنترنت'
    ],
    'welcome': ['Welcome to Quantum Intercom', 'أهلاً بك في كوانتم إنتركم'],
    'welcome_sub': [
      'Talk to phones and PCs on the same Wi-Fi or hotspot. No internet, account or server needed.',
      'تحدّث مع الجوالات والحواسيب على نفس شبكة الواي فاي أو نقطة الاتصال، بدون إنترنت أو حساب أو خادم.'
    ],
    'your_name': ['Your name', 'اسمك'],
    'name_hint': ['How others see you', 'كما يراك الآخرون'],
    'name_needed': ['Enter your name', 'اكتب اسمك'],
    'photo': ['Profile picture', 'صورة الملف الشخصي'],
    'add_photo': ['Add a photo', 'أضف صورة'],
    'take_photo': ['Take a photo', 'التقط صورة'],
    'choose_photo': ['Choose a photo', 'اختر صورة'],
    'remove_photo': ['Remove the photo', 'احذف الصورة'],
    'start': ['Start', 'ابدأ'],
    'language': ['Language', 'اللغة'],
    'settings': ['Settings', 'الإعدادات'],

    // Home
    'channel': ['Channel', 'القناة'],
    'channel_n': ['Channel {n}', 'القناة {n}'],
    'channel_hint': ['Everyone on the same channel hears you', 'يسمعك كل من على نفس القناة'],
    'hold_to_talk': ['Hold to talk', 'اضغط مطولاً للتحدث'],
    'talking': ['Talking…', 'يتحدث…'],
    'talking_now': ['You are talking', 'أنت تتحدث الآن'],
    'is_talking': ['{name} is talking', '{name} يتحدث'],
    'are_talking': ['{names} are talking', '{names} يتحدثون'],
    'open_mic': ['Open mic', 'ميكروفون مفتوح'],
    'open_mic_hint': ['Talk hands-free without holding the button', 'تحدّث دون الضغط على الزر'],
    'open_mic_on': ['Your mic is open on this channel', 'الميكروفون مفتوح على هذه القناة'],
    'alone_on_channel': ['No one else is on this channel yet', 'لا يوجد أحد آخر على هذه القناة بعد'],
    'on_channel': ['{n} on this channel', '{n} على هذه القناة'],
    'nearby': ['Nearby', 'القريبون'],
    'nearby_n': ['Nearby ({n})', 'القريبون ({n})'],
    'looking': ['Looking for devices on this Wi-Fi…', 'جارٍ البحث عن أجهزة على هذه الشبكة…'],
    'looking_hint': [
      'Open Quantum Intercom on another phone or PC on the same Wi-Fi or hotspot and it shows up here by itself.',
      'افتح كوانتم إنتركم على جوال أو حاسوب آخر على نفس الواي فاي أو نقطة الاتصال وسيظهر هنا تلقائياً.'
    ],
    'add_by_address': ['Add by address', 'إضافة بالعنوان'],
    'add_by_address_hint': [
      'For networks that hide devices from each other, or devices on another subnet. Type the address shown on the other device, such as 192.168.1.20, or a whole range, such as 192.168.2.0/24.',
      'للشبكات التي تخفي الأجهزة عن بعضها، أو لأجهزة على شبكة فرعية أخرى. اكتب العنوان الظاهر على الجهاز الآخر، مثل 192.168.1.20، أو نطاقاً كاملاً مثل 192.168.2.0/24.'
    ],
    'range_added': [
      'Searching {a} ({n} addresses). Devices there will show up in a few seconds.',
      'جارٍ البحث في {a} ({n} عنوان). ستظهر الأجهزة هناك خلال ثوانٍ.'
    ],
    'extra_hosts': ['Other subnets', 'شبكات فرعية أخرى'],
    'extra_hosts_hint': [
      'Searched along with this network. Add more with Add by address.',
      'يتم البحث فيها مع هذه الشبكة. أضف المزيد من «إضافة بالعنوان».'
    ],
    'remove': ['Remove', 'إزالة'],
    'address': ['Address', 'العنوان'],
    'add': ['Add', 'إضافة'],
    'added': ['{name} added', 'تمت إضافة {name}'],
    'add_no_answer': [
      'Nothing answered at {a}. Check that both devices are on the same Wi-Fi or hotspot, and that a PC lets Quantum Intercom through Windows Firewall.',
      'لم يُجب أي جهاز على {a}. تأكد أن الجهازين على نفس الواي فاي أو نقطة الاتصال، وأن جدار حماية ويندوز يسمح لكوانتم إنتركم على الحاسوب.'
    ],
    'add_refused': [
      '{a} is there, but Quantum Intercom isn\'t open on it. Open the app there and try again.',
      'الجهاز {a} موجود، لكن كوانتم إنتركم غير مفتوح عليه. افتح التطبيق هناك وحاول مرة أخرى.'
    ],
    'add_not_app': ['{a} answered, but it isn\'t Quantum Intercom', 'أجاب {a}، لكنه ليس كوانتم إنتركم'],
    'add_bad': ['{a} isn\'t an address. Type it like 192.168.1.20', '{a} ليس عنواناً. اكتبه هكذا 192.168.1.20'],
    'firewall': ['Allow through Windows Firewall', 'السماح عبر جدار حماية ويندوز'],
    'firewall_hint': [
      'Lets phones and PCs on your network reach this PC. Windows asks you to allow it.',
      'يتيح للجوالات والحواسيب على شبكتك الوصول إلى هذا الحاسوب. سيطلب ويندوز إذنك.'
    ],
    'firewall_done': [
      'Quantum Intercom is allowed through Windows Firewall',
      'تم السماح لكوانتم إنتركم عبر جدار حماية ويندوز'
    ],
    'firewall_failed': [
      'Windows did not allow it. Choose Yes in the Windows prompt.',
      'لم يسمح ويندوز بذلك. اختر نعم في نافذة ويندوز.'
    ],
    'cancel': ['Cancel', 'إلغاء'],
    'save': ['Save', 'حفظ'],
    'close': ['Close', 'إغلاق'],
    'my_address': ['This device: {a}', 'هذا الجهاز: {a}'],
    'no_wifi': ['Not connected to Wi-Fi', 'غير متصل بالواي فاي'],
    'in_call': ['In a call', 'في مكالمة'],
    'audio_call': ['Voice call', 'مكالمة صوتية'],
    'video_call': ['Video call', 'مكالمة فيديو'],
    'connected': ['Connected', 'متصل'],
    'connecting_audio': ['Connecting…', 'جارٍ الاتصال…'],
    'mic_error': [
      'The microphone could not be opened. Allow it in the phone settings.',
      'تعذر فتح الميكروفون. اسمح به من إعدادات الجهاز.'
    ],
    'mic_needed': ['Quantum Intercom needs the microphone to talk.', 'يحتاج كوانتم إنتركم إلى الميكروفون للتحدث.'],
    'open_settings': ['Open settings', 'فتح الإعدادات'],
    'channel_paused': ['The channel is paused during the call', 'القناة متوقفة أثناء المكالمة'],
    'keys_hint_android': ['Tip: hold a volume key to talk', 'نصيحة: اضغط مطولاً على زر الصوت للتحدث'],
    'keys_hint_desktop': ['Tip: hold the space bar to talk', 'نصيحة: اضغط مطولاً على مسافة للتحدث'],

    // Calls
    'calling': ['Calling…', 'جارٍ الاتصال…'],
    'ringing_you': ['is calling you', 'يتصل بك'],
    'incoming_audio': ['Incoming voice call', 'مكالمة صوتية واردة'],
    'incoming_video': ['Incoming video call', 'مكالمة فيديو واردة'],
    'connecting': ['Connecting…', 'جارٍ الاتصال…'],
    'answer': ['Answer', 'رد'],
    'decline': ['Decline', 'رفض'],
    'end_call': ['End', 'إنهاء'],
    'mute': ['Mute', 'كتم'],
    'unmute': ['Unmute', 'إلغاء الكتم'],
    'speaker': ['Speaker', 'مكبر الصوت'],
    'camera': ['Camera', 'الكاميرا'],
    'flip': ['Flip', 'تبديل'],
    'camera_off': ['Camera off', 'الكاميرا مغلقة'],
    'end_busy': ['{name} is in another call', '{name} في مكالمة أخرى'],
    'end_declined': ['Call declined', 'تم رفض المكالمة'],
    'end_no_answer': ['No answer', 'لا يوجد رد'],
    'end_unreachable': ['{name} could not be reached', 'تعذر الوصول إلى {name}'],
    'end_failed': ['The call could not connect', 'تعذر إتمام الاتصال'],
    'end_missed': ['Missed call', 'مكالمة فائتة'],
    'end_ended': ['Call ended', 'انتهت المكالمة'],

    // Settings
    'profile': ['Profile', 'الملف الشخصي'],
    'edit_profile': ['Edit name and picture', 'تعديل الاسم والصورة'],
    'sound': ['Sound', 'الصوت'],
    'aec': ['Echo cancellation', 'إلغاء الصدى'],
    'aec_hint': [
      'Stops the other side hearing themselves through your speaker',
      'يمنع الطرف الآخر من سماع صوته من مكبر صوتك'
    ],
    'ns': ['Noise suppression', 'تقليل الضوضاء'],
    'ns_hint': ['Cuts wind, traffic and machine noise', 'يخفف صوت الرياح والسيارات والآلات'],
    'agc': ['Automatic volume', 'ضبط الصوت تلقائياً'],
    'agc_hint': ['Keeps quiet and loud voices at the same level', 'يجعل الأصوات المنخفضة والعالية بنفس المستوى'],
    'speaker_default': ['Use the loudspeaker', 'استخدام مكبر الصوت'],
    'speaker_default_hint': [
      'Off: the channel and voice calls play on the earpiece',
      'عند الإيقاف تُسمع القناة والمكالمات الصوتية من سماعة الأذن'
    ],
    'beeps': ['Talk beeps', 'نغمة بدء وانتهاء الكلام'],
    'beeps_hint': ['A short beep when someone starts and stops talking', 'نغمة قصيرة عند بدء التحدث وانتهائه'],
    'talk': ['Talk', 'التحدث'],
    'keys_talk_android': ['Talk with the volume keys', 'التحدث بأزرار الصوت'],
    'keys_talk_desktop': ['Talk with the space bar', 'التحدث بزر المسافة'],
    'keys_talk_hint': ['Hold the key to talk while the app is open', 'اضغط مطولاً للتحدث والتطبيق مفتوح'],
    'calls': ['Calls', 'المكالمات'],
    'auto_answer': ['Answer voice calls automatically', 'الرد على المكالمات الصوتية تلقائياً'],
    'auto_answer_hint': [
      'Like an intercom on the wall. Video calls always ask first.',
      'مثل الإنتركم على الحائط. مكالمات الفيديو تسألك دائماً.'
    ],
    'video_quality': ['Video quality', 'جودة الفيديو'],
    'video_sd': ['Standard (640 × 480), for a weak or busy Wi-Fi', 'عادية (640 × 480)، لشبكة ضعيفة أو مزدحمة'],
    'video_hd': [
      'HD (1280 × 720, 30 frames a second), sharp on any home or office Wi-Fi',
      'عالية (1280 × 720، 30 إطاراً في الثانية)، واضحة على أي شبكة منزل أو مكتب'
    ],
    'video_fhd': [
      'Full HD (1920 × 1080, 30 frames a second), for a strong Wi-Fi and newer phones',
      'فائقة (1920 × 1080، 30 إطاراً في الثانية)، لشبكة قوية وجوالات حديثة'
    ],
    'video_sd_short': ['SD', 'عادية'],
    'video_hd_short': ['HD', 'HD'],
    'video_fhd_short': ['Full HD', 'Full HD'],
    'background': ['Running in the background', 'العمل في الخلفية'],
    'bg_switch': ['Keep running in the background', 'الاستمرار في العمل في الخلفية'],
    'bg_hint': [
      'Hear your channel and get calls with the screen off or another app open. Android shows a notification while this is on.',
      'اسمع قناتك واستقبل المكالمات والشاشة مغلقة أو أثناء استخدام تطبيق آخر. يعرض أندرويد إشعاراً طوال تشغيله.'
    ],
    'bg_desktop': [
      'On Windows the app keeps working while its window is minimized.',
      'في ويندوز يستمر التطبيق في العمل وهو مصغّر.'
    ],
    'bg_battery': ['Let it run without battery limits', 'السماح بالعمل دون قيود البطارية'],
    'bg_battery_hint': [
      'Some phones stop background apps to save battery. Choose "Unrestricted" for Quantum Intercom.',
      'بعض الجوالات توقف التطبيقات في الخلفية لتوفير البطارية. اختر "غير مقيد" لكوانتم إنتركم.'
    ],
    'bg_title': ['Quantum Intercom is on', 'كوانتم إنتركم يعمل'],
    'bg_text': ['Listening on channel {ch}', 'يستمع على القناة {ch}'],
    'notify_needed': [
      'Allow notifications so the background service can run.',
      'اسمح بالإشعارات حتى تعمل الخدمة في الخلفية.'
    ],
    'network': ['Network', 'الشبكة'],
    'this_device': ['This device', 'هذا الجهاز'],
    'network_hint': [
      'Devices find each other on the same Wi-Fi or phone hotspot. Calls go straight between the devices and never leave your network.',
      'تجد الأجهزة بعضها على نفس الواي فاي أو نقطة اتصال الجوال. المكالمات تمر مباشرة بين الأجهزة ولا تخرج من شبكتك.'
    ],
    'about': ['About', 'حول التطبيق'],
    'license': ['Free to use. PolyForm Shield license.', 'مجاني للاستخدام. رخصة PolyForm Shield.'],
    'made_by': ['Made by Quantum Billing', 'من تطوير كوانتم بيلنج'],
    'source': ['Source code', 'الشيفرة المصدرية'],
    'more_need': ['Need billing, accounting or a POS?', 'تحتاج فوترة أو محاسبة أو نقطة بيع؟'],
    'more_from_us': [
      'See Quantum Billing and our other free apps',
      'اطّلع على كوانتم بيلنج وتطبيقاتنا المجانية الأخرى'
    ],
    'privacy': ['Privacy policy', 'سياسة الخصوصية'],
    'check_updates': ['Check for updates', 'البحث عن تحديثات'],
    'update_offline': ['Could not reach GitHub to check for updates', 'تعذر الوصول إلى GitHub للبحث عن تحديثات'],
    'up_to_date': ['You have the latest version', 'لديك أحدث إصدار'],
    'update_available': ['Version {v} is available', 'الإصدار {v} متاح'],
    'update_hint': [
      'The app closes, updates and opens again. Your settings are kept.',
      'سيُغلق التطبيق ويتحدث ثم يفتح مجدداً. تبقى إعداداتك كما هي.'
    ],
    'update_skip': ['Skip this version', 'تخطي هذا الإصدار'],
    'update_later': ['Later', 'لاحقاً'],
    'update_now': ['Update now', 'تحديث الآن'],
    'update_no_write': [
      'This folder can\'t be updated from the app. Download the new version from GitHub.',
      'لا يمكن تحديث هذا المجلد من التطبيق. نزّل الإصدار الجديد من GitHub.'
    ],
    'updating': ['Downloading the update…', 'جارٍ تنزيل التحديث…'],
    'update_failed': ['The update failed. Try again later.', 'فشل التحديث. حاول لاحقاً.'],
    'saved': ['Saved', 'تم الحفظ'],
    'version': ['Version {v}', 'الإصدار {v}'],
  };
}

/// The language in use: the one chosen in the app, or the phone's own when
/// it is Arabic, otherwise English.
String get appLang {
  final l = prefs.lang;
  if (S.langs.contains(l)) return l;
  return PlatformDispatcher.instance.locale.languageCode == 'ar' ? 'ar' : 'en';
}

bool get appRtl => S.rtl.contains(appLang);

String tr(String key) => S.t(appLang, key);
