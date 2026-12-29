import 'package:flutter/widgets.dart';

/// Two languages, both written by hand. Arabic is the app; English is a real
/// translation, not a fallback.
class L {
  final bool ar;
  const L(this.ar);

  String get code => ar ? 'ar' : 'en';

  String t(String k) => (ar ? _ar[k] : _en[k]) ?? _en[k] ?? k;

  /// Proper Arabic & English pluralization for photo counts.
  String photosCount(int n) {
    if (!ar) return n == 1 ? '1 photo' : '$n photos';
    if (n == 0) return '0 صور';
    if (n == 1) return 'صورة واحدة';
    if (n == 2) return 'صورتين';
    if (n >= 3 && n <= 10) return '$n صور';
    return '$n صورة';
  }

  /// Proper Arabic & English pluralization for voice story counts.
  String storiesCount(int n) {
    if (!ar) return n == 1 ? '1 story' : '$n stories';
    if (n == 0) return '0 حكايات';
    if (n == 1) return 'حكاية واحدة';
    if (n == 2) return 'حكايتين';
    if (n >= 3 && n <= 10) return '$n حكايات';
    return '$n حكاية';
  }

  /// Pluralized summary when adding photos to an album.
  String photosAddedLabel(int n) {
    if (!ar) return n == 1 ? '1 photo added' : '$n photos added';
    if (n == 1) return 'صورة واحدة اتضافت';
    if (n == 2) return 'صورتين اتضافوا';
    if (n >= 3 && n <= 10) return '$n صور اتضافت';
    return '$n صورة اتضافت';
  }

  /// Human-readable summary after importing a `.hky` box.
  String importedSummary(int photos, int stories) {
    if (photos == 0 && stories == 0) return t('alreadyHave');
    if (stories == 0) return '${t('imported')}: ${photosCount(photos)}';
    if (photos == 0) return '${t('imported')}: ${storiesCount(stories)}';
    return '${t('imported')}: ${photosCount(photos)} · ${storiesCount(stories)}';
  }

  static const _ar = <String, String>{
    'appName': 'حكايات',
    'tagline': 'أرشيف العيلة',
    'box': 'الكرتونة',
    'newBox': 'ألبوم جديد',
    'newBoxTitle': 'ألبوم جديد',
    'titleField': 'اسم الألبوم',
    'titleHint': 'مثال: صور جدّي',
    'side': 'ناحية العيلة',
    'sidePaternal': 'عيلة أبي',
    'sideMaternal': 'عيلة أمي',
    'sideFamily': 'العيلة كلها',
    'create': 'اعمله',
    'cancel': 'إلغاء',
    'save': 'حفظ',
    'done': 'تم',
    'delete': 'مسح',
    'back': 'رجوع',
    'photos': 'صور',
    'stories': 'حكايات',
    'noAlbums': 'لسه الكرتونة فاضية',
    'noAlbumsHint':
        'اعمل أول ألبوم، وحط فيه صور العيلة. تقدر تعمل ألبوم لعيلة أبوك وألبوم لعيلة أمك.',
    'emptyAlbum': 'لسه مفيش صور هنا',
    'emptyAlbumHint':
        'ابدأ بصورة قديمة من الموبايل، ولو تقدر تسأل حد عن حكايتها.',
    'emptyStories': 'لسه مفيش حكايات',
    'emptyStoriesHint': 'دوس على الزرار الأحمر واحكي الحكاية بصوتك.',
    'addPhotos': 'ضيف صور',
    'tellStory': 'احكيلنا',
    'albumStory': 'حكاية عن الألبوم',
    'photoStory': 'حكاية عن الصورة',
    'record': 'سجّل',
    'stop': 'خلاص',
    'recording': 'بيسجّل…',
    'saving': 'بيحفظ…',
    'storyTitle': 'اسم الحكاية (اختياري)',
    'storyTitleHint': 'مثال: يوم ما جدّي بنى البيت',
    'photoCaption': 'اكتب تحت الصورة',
    'captionHint': 'مين في الصورة؟ فين؟ إمتى؟',
    'deletePhoto': 'تمسح الصورة دي؟',
    'deleteStory': 'تمسح الحكاية دي؟',
    'deleteAlbum': 'تمسح الألبوم ده وكل اللي فيه؟',
    'play': 'شغّل',
    'pause': 'وقف',
    'about': 'عن التطبيق',
    'licenses': 'التراخيص',
    'language': 'اللغة',
    'arabic': 'العربي',
    'english': 'English',
    'version': 'الإصدار',
    'build': 'البناء',
    'myName': 'اسمك',
    'myNameHint': 'اكتب اسمك زي ما العيلة تعرفه',
    'nameTitle': 'اسمك إيه؟',
    'nameWhy': 'الاسم ده هو اللي هيظهر على الصور والحكايات اللي تبعتها.',
    'exportBox': 'ابعت الألبوم',
    'exportHint': 'هيتعمل ملف واحد فيه الصور والحكايات، تبعته على واتساب.',
    'exportFailed': 'معرفناش نجهّز ملف الألبوم',
    'importBox': 'استقبل ألبوم',
    'importHint': 'اختار ملف حكايات وصلّك على واتساب.',
    'imported': 'اتضاف للكرتونة',
    'importFailed': 'الملف مش مقروء',
    'micDenied': 'التطبيق مش مسموح له يسجّل',
    'micDeniedHint': 'افتح إعدادات الموبايل واسمح للمايك، وبعدين جرّب تاني.',
    'recordFailed': 'معرفناش نبدأ التسجيل. جرّب تاني.',
    'recordingTooShort': 'التسجيل قصير أوي. اتكلم شوية وجرّب تاني.',
    'recordAgain': 'سجّل تاني',
    'reviewStory': 'اسمع التسجيل واحفظه',
    'audioMissing': 'ملف الصوت مش موجود',
    'share': 'ابعت',
    'addedBy': 'من',
    'takenOn': 'تاريخ الصورة',
    'noDate': 'تاريخ غير معروف',
    'settings': 'إعدادات',
    'members': 'الناس',
    'justMe': 'انت بس دلوقتي',
    'sharedHint': 'تقدر تنضم لألبوم مشترك أو تعمل واحد وتبعت الكود للعيلة، أو تبعت أي ألبوم كملف على واتساب.',
    'albumMenu': 'خيارات',
    'exporting': 'بيجهّز الملف…',
    'tapToRecord': 'دوس وسجّل',
    'tapToStop': 'دوس توقف',
    'retry': 'جرّب تاني',
    'photoSaved': 'الصورة اتضافت',
    'photosAdded': 'صور اتضافت',
    'storySaved': 'الحكاية اتحفظت',
    'needMicTitle': 'محتاجين المايك',
    'cancelRecording': 'امسح التسجيل',
    'albumNameEmpty': 'اكتب اسم للألبوم',
    'storiesOn': 'حكايات الصورة',
    'storiesInAlbum': 'حكايات الألبوم',
    'recordForAlbum': 'احكي حكاية عن الألبوم كله',
    'startHere': 'ابدأ من هنا',
    'step1': '١. افتح ألبوم «عيلة أبي» أو «عيلة أمي».',
    'step2': '٢. دوس «ضيف صور» واختار صور من موبايلك.',
    'step3': '٣. دوس على أي صورة، واضغط «احكي الحكاية» واتكلم عادي.',
    'openFirstBox': 'افتح عيلة أبي',
    'addFromPhone': 'ضيف صور من الموبايل',
    'firstPhotoHint': 'تمام. دوس على الصورة عشان تحكيلنا حكايتها.',
    'gotIt': 'فهمت',
    'emptyAlbumShort':
        'الصور بتيجي من موبايلك. اختار اللي تحبه، وهيتحفظ هنا لوحده.',
    'shareOnWhatsapp': 'ابعت الألبوم على واتساب',
    'receiveBox': 'استقبل ألبوم',
    'nameAfter': 'بعد كده هتلاقي ألبومين جاهزين: عيلة أبي وعيلة أمي.',
    'nameNext': 'يلا بينا',
    'tellStoryBtn': 'احكي الحكاية',
    'noStoryOnPhoto':
        'الصورة دي لسه من غير حكاية. دوس «احكي الحكاية» واحكيلنا عنها.',
    'storiesHere': 'الحكايات اللي على الصورة',
    'fromSender': 'من',
    'sharedAlbum': 'ألبوم مشترك',
    'joinTitle': 'انضم لألبوم العيلة',
    'joinWhy':
        'صاحب الألبوم بيبعتلك كود من ٨ حروف. تكتبه هنا مرة واحدة، وبعدها كل صور وحكايات العيلة تظهر عندك.',
    'inviteCode': 'الكود',
    'inviteCodeTitle': 'كود الألبوم المشترك',
    'joinButton': 'انضم',
    'joinNeedsBoth': 'اكتب اسمك والكود.',
    'joinNeedsName': 'اكتب اسمك الأول.',
    'joinBadCode': 'الكود مش صح. راجع الحروف وجرّب تاني.',
    'joinExpired': 'الكود ده انتهت صلاحيته. اطلب كود جديد من صاحب الألبوم.',
    'joinRemoved': 'الجهاز ده اتشال من الألبوم.',
    'joinAlreadyMember': 'الجهاز ده منضم للألبوم ده بالفعل.',
    'joinFailed': 'مش قادر أوصل. اتأكد من النت.',
    'cloudNotConfigured':
        'المشاركة أونلاين مش مفعّلة في النسخة دي. تقدر تبعت الألبوم كملف على واتساب.',
    'createSharedTitle': 'أو اعمل ألبوم مشترك جديد',
    'createSharedWhy':
        'هيديك كود تبعته للعيلة على واتساب، وكل واحد يدخل بيه مرة واحدة.',
    'createSharedButton': 'اعمل ألبوم وخد الكود',
    'yourCode': 'الكود بتاعك',
    'codeShareHint':
        'ابعت الكود ده لأي حد في العيلة. هو بيدخل بيه مرة واحدة وبس.',
    'copyCode': 'انسخ الكود',
    'shareCode': 'ابعت الكود',
    'shareAlbum': 'خلّي الألبوم مشترك',
    'shareAlbumBody':
        'ده هيرفع الألبوم على السيرفر، وأي حد معاه الكود يقدر يشوف الصور ويضيف صور وحكايات. الصور الأصلية بتفضل على تليفونك.',
    'shareAlbumConfirm': 'ارفع الألبوم',
    'shareNeedsServer': 'المشاركة محتاجة السيرفر، ولسه مش متظبط على التليفون ده.',
    'shareFailed': 'مقدرناش نرفع الألبوم دلوقتي. جرّب تاني.',
    'ownerBadge': 'صاحب الألبوم',
    'youBadge': 'انت',
    'membersHint': 'الناس اللي في الألبوم ده. اللي معاه الكود يقدر يشوف الصور ويضيف.',
    'membersLoadFailed': 'مقدرناش نجيب قايمة الناس دلوقتي.',
    'removeMember': 'شيله',
    'removeMemberConfirm': 'نشيله من الألبوم؟ مش هيشوف الصور الجديدة تاني.',
    'memberRemoved': 'اتشال من الألبوم',
    'editDate': 'غيّر التاريخ',
    'clearDate': 'امسح التاريخ',
    'dateSaved': 'التاريخ اتغيّر',
    'dateHint': 'التاريخ اللي الصورة اتاخدت فيه',
    'day': 'يوم',
    'month': 'شهر',
    'year': 'سنة',
    'codeCopied': 'الكود اتنسخ',
    'rotateCode': 'جدّد الكود',
    'rotateCodeHint':
        'الكود القديم مش هيشتغل تاني، لكن الناس اللي دخلوا قبل كده هيفضلوا في الألبوم.',
    'codeRotated': 'اتعمل كود جديد',
    'syncing': 'بيحدّث…',
    'synced': 'متحدّث',
    'syncOffline': 'شغّال أوفلاين',
    'syncFailed': 'مش قادر يحدّث دلوقتي',
    'photoHasStories': 'فيها حكاية بصوت العيلة',
    'alreadyHave': 'كل الصور والحكايات دي عندك خلاص',
    'familyServer': 'سيرفر العيلة (المشاركة أونلاين)',
    'familyServerHint': 'رابط Worker الخاص بعيلتك للمشاركة التلقائية بكود الدعوة. تقدر تسيبه فاضي وتستخدم المشاركة أوفلاين على واتساب.',
    'familyServerConnected': 'متصل بسيرفر العيلة',
    'familyServerOffline': 'الوضع الأوفلاين (واتساب)',
    'familyServerBuiltIn': 'مُعدّ داخل النسخة',
    'testConnection': 'اختبار الاتصال',
    'testingConnection': 'بيختبر…',
    'serverReachable': 'السيرفر شغّال ومتاح ✓',
    'serverUnreachable': 'السيرفر مش بيرد — راجع الرابط أو النت',
    'clearServer': 'مسح (وضع أوفلاين)',
    'changeServer': 'تعديل الرابط',
    'invalidHttpsUrl': 'اكتب رابط HTTPS صحيح (مثال: https://hikayat-api.workers.dev)',
    'addPhotoSourceTitle': 'تضيف صور إزاي؟',
    'takePhoto': 'تصوير بالكاميرا',
    'takePhotoHint': 'صوّر صور قديمة مطبوعة أو لحظة دلوقتي',
    'chooseFromGallery': 'اختيار من المعرض',
    'chooseFromGalleryHint': 'اختار صورة أو مجموعة صور من الموبايل',
    'cameraFailed': 'معرفناش نفتح الكاميرا. اتأكد من الإذن وجرّب تاني.',
  };

  static const _en = <String, String>{
    'appName': 'Hekayat',
    'tagline': 'The family archive',
    'box': 'The album',
    'newBox': 'New album',
    'newBoxTitle': 'New album',
    'titleField': 'Album name',
    'titleHint': 'e.g. Grandpa\'s photos',
    'side': 'Side of the family',
    'sidePaternal': 'Father\'s family',
    'sideMaternal': 'Mother\'s family',
    'sideFamily': 'The whole family',
    'create': 'Create',
    'cancel': 'Cancel',
    'save': 'Save',
    'done': 'Done',
    'delete': 'Delete',
    'back': 'Back',
    'photos': 'photos',
    'stories': 'stories',
    'noAlbums': 'The album is empty',
    'noAlbumsHint':
        'Make the first album and put the family photos in it. One for your father\'s family, one for your mother\'s.',
    'emptyAlbum': 'No photos here yet',
    'emptyAlbumHint':
        'Start with an old photo from this phone, and ask someone for its story.',
    'emptyStories': 'No stories yet',
    'emptyStoriesHint': 'Press the red button and tell it in your own voice.',
    'addPhotos': 'Add photos',
    'tellStory': 'Tell a story',
    'albumStory': 'Story about the album',
    'photoStory': 'Story about this photo',
    'record': 'Record',
    'stop': 'Stop',
    'recording': 'Recording…',
    'saving': 'Saving…',
    'storyTitle': 'Story name (optional)',
    'storyTitleHint': 'e.g. The day grandpa built the house',
    'photoCaption': 'Caption under the photo',
    'captionHint': 'Who is in it? Where? When?',
    'deletePhoto': 'Delete this photo?',
    'deleteStory': 'Delete this story?',
    'deleteAlbum': 'Delete this album and everything in it?',
    'play': 'Play',
    'pause': 'Pause',
    'about': 'About',
    'licenses': 'Open-source licenses',
    'language': 'Language',
    'arabic': 'العربي',
    'english': 'English',
    'version': 'Version',
    'build': 'Build',
    'myName': 'Your name',
    'myNameHint': 'The name your family knows you by',
    'nameTitle': 'What is your name?',
    'nameWhy': 'This is the name that shows on the photos and stories you send.',
    'exportBox': 'Send the album',
    'exportHint':
        'Makes one file with the photos and the stories, to send on WhatsApp.',
    'exportFailed': 'Could not prepare the album file',
    'importBox': 'Receive an album',
    'importHint': 'Pick a Hekayat file someone sent you.',
    'imported': 'Added to the album',
    'importFailed': 'That file cannot be read',
    'micDenied': 'The app is not allowed to record',
    'micDeniedHint':
        'Allow the microphone in the phone settings, then try again.',
    'recordFailed': 'Could not start recording. Please try again.',
    'recordingTooShort':
        'Recording is too short. Speak a little longer and try again.',
    'recordAgain': 'Record again',
    'reviewStory': 'Review and save',
    'audioMissing': 'Audio file missing',
    'share': 'Send',
    'addedBy': 'by',
    'takenOn': 'Photo date',
    'noDate': 'Date unknown',
    'settings': 'Settings',
    'members': 'People',
    'justMe': 'Just you so far',
    'sharedHint':
        'Join a shared family album by invite code, or export any album as a single file to send on WhatsApp.',
    'albumMenu': 'Options',
    'exporting': 'Preparing the file…',
    'tapToRecord': 'Tap to record',
    'tapToStop': 'Tap to stop',
    'retry': 'Try again',
    'photoSaved': 'Photo added',
    'photosAdded': 'photos added',
    'storySaved': 'Story saved',
    'needMicTitle': 'Microphone needed',
    'cancelRecording': 'Discard recording',
    'albumNameEmpty': 'Give the album a name',
    'storiesOn': 'Stories on this photo',
    'storiesInAlbum': 'Stories in this album',
    'recordForAlbum': 'Tell a story about the whole album',
    'startHere': 'Start here',
    'step1': '1. Open the album «Father\'s family» or «Mother\'s family».',
    'step2': '2. Tap «Add photos» and pick photos from your phone.',
    'step3': '3. Tap a photo, press «Tell the story» and just talk.',
    'openFirstBox': 'Open Father\'s family',
    'addFromPhone': 'Add photos from the phone',
    'firstPhotoHint': 'Done. Tap the photo to tell us its story.',
    'gotIt': 'Got it',
    'emptyAlbumShort':
        'Photos come from your phone. Pick the ones you want and they are saved here on their own.',
    'shareOnWhatsapp': 'Send the album on WhatsApp',
    'receiveBox': 'Receive an album',
    'nameAfter':
        'After this you will find two albums ready: Father\'s family and Mother\'s family.',
    'nameNext': 'Let\'s go',
    'tellStoryBtn': 'Tell the story',
    'noStoryOnPhoto':
        'This photo has no story yet. Press «Tell the story» and tell us about it.',
    'storiesHere': 'Stories on this photo',
    'fromSender': 'From',
    'sharedAlbum': 'Shared album',
    'joinTitle': 'Join the family album',
    'joinWhy':
        'Whoever owns the album sends you a code of eight characters. Type it here once, and everything the family adds shows up on your phone.',
    'inviteCode': 'Code',
    'inviteCodeTitle': 'Shared album code',
    'joinButton': 'Join',
    'joinNeedsBoth': 'Write your name and the code.',
    'joinNeedsName': 'Write your name first.',
    'joinBadCode': 'That code is not right. Check the letters and try again.',
    'joinExpired': 'This invite code has expired. Ask the owner for a new one.',
    'joinRemoved': 'This device was removed from the album.',
    'joinAlreadyMember': 'This device is already a member of this album.',
    'joinFailed': 'Cannot reach the album. Check the connection.',
    'cloudNotConfigured':
        'Online sharing is not enabled in this build. You can still send any album as a file on WhatsApp.',
    'createSharedTitle': 'Or start a new shared album',
    'createSharedWhy':
        'You get a code to send the family on WhatsApp. Each person enters it once.',
    'createSharedButton': 'Create the album and get the code',
    'yourCode': 'Your code',
    'codeShareHint':
        'Send this code to anyone in the family. They enter it once and they are in.',
    'copyCode': 'Copy code',
    'shareCode': 'Share code',
    'shareAlbum': 'Share this album',
    'shareAlbumBody':
        'This uploads the album to the server so anyone with the code can see the photos and add their own. The originals stay on your phone.',
    'shareAlbumConfirm': 'Share it',
    'shareNeedsServer': 'Sharing needs the server, and it is not set up on this phone yet.',
    'shareFailed': "Couldn't share the album right now. Try again.",
    'ownerBadge': 'Owner',
    'youBadge': 'You',
    'membersHint': 'The people in this album. Anyone with the code can see the photos and add more.',
    'membersLoadFailed': "Couldn't load the people list right now.",
    'removeMember': 'Remove',
    'removeMemberConfirm': "Remove them from the album? They won't see new photos after this.",
    'memberRemoved': 'Removed from the album',
    'editDate': 'Change the date',
    'clearDate': 'Clear the date',
    'dateSaved': 'Date updated',
    'dateHint': 'The date the photo was taken',
    'day': 'Day',
    'month': 'Month',
    'year': 'Year',
    'codeCopied': 'Code copied',
    'rotateCode': 'Generate new code',
    'rotateCodeHint':
        'The old code will stop working, while existing members stay in the album.',
    'codeRotated': 'New invite code generated',
    'syncing': 'Syncing…',
    'synced': 'Up to date',
    'syncOffline': 'Offline mode',
    'syncFailed': 'Could not sync right now',
    'photoHasStories': 'Has voice story',
    'alreadyHave': 'You already have everything in this box',
    'familyServer': 'Family server (online sharing)',
    'familyServerHint': 'Your family\'s Worker URL for live invite-code sync. Leave empty to use offline WhatsApp album sharing.',
    'familyServerConnected': 'Connected to family server',
    'familyServerOffline': 'Offline mode (WhatsApp)',
    'familyServerBuiltIn': 'Configured in this build',
    'testConnection': 'Test connection',
    'testingConnection': 'Testing…',
    'serverReachable': 'Server is reachable ✓',
    'serverUnreachable': 'Server did not respond — check URL or network',
    'clearServer': 'Clear (offline mode)',
    'changeServer': 'Change URL',
    'invalidHttpsUrl': 'Enter a valid HTTPS URL (e.g. https://hikayat-api.workers.dev)',
    'addPhotoSourceTitle': 'How would you like to add photos?',
    'takePhoto': 'Take a photo',
    'takePhotoHint': 'Photograph printed family photos or a moment right now',
    'chooseFromGallery': 'Choose from gallery',
    'chooseFromGalleryHint': 'Pick one or more photos from your phone',
    'cameraFailed': 'Could not open the camera. Check permissions and try again.',
  };
}

class LocaleScope extends InheritedWidget {
  final L l;
  const LocaleScope({super.key, required this.l, required super.child});

  static L of(BuildContext context) {
    final s = context.dependOnInheritedWidgetOfExactType<LocaleScope>();
    return s?.l ?? const L(true);
  }

  static L read(BuildContext context) {
    final s = context.getInheritedWidgetOfExactType<LocaleScope>();
    return s?.l ?? const L(true);
  }

  @override
  bool updateShouldNotify(LocaleScope old) => old.l.ar != l.ar;
}
