import 'package:intl/intl.dart';

/// Arabic-only app — no toggle, no second language. Every UI string funnels
/// through this class so there's one place to fix wording instead of
/// scattered literals per screen. Mirrors app/.../i18n/Strings.kt.
class Strings {
  Strings._();

  static const appTitle = 'توزيع الخبز';
  static const phoneLabel = 'رقم جوال باي';
  static const pinLabel = 'الرمز السري المكون من 4 أرقام';
  static const loginButton = 'تسجيل الدخول';
  static const loginError = 'رقم الهاتف أو الرمز السري غير صحيح';
  static const loginAccountDisabled =
      'تم تعطيل هذا الحساب. تواصل مع الدعم لمعرفة السبب.';
  static const loginStoreArchived =
      'نقطة التوزيع هذه غير متاحة حاليًا. تواصل مع الدعم.';
  static const loginOffline =
      'تعذّر الاتصال بالخادم. تحقق من الاتصال وحاول مرة أخرى.';
  static const loginIdTitle = 'تسجيل الدخول';
  static const loginPinTitle = 'أدخل رمزك السري';
  static const loginOtpTitle = 'أدخل رمز التحقق';
  static const continueButton = 'متابعة';
  static const forgotPin = 'نسيت الرمز السري؟';
  static const privacyTitle = 'سياسة الخصوصية';
  static const termsTitle = 'شروط الاستخدام';
  static const phoneChangeViaSupport =
      'لتغيير رقم الجوال راسل الدعم على واتساب: $supportWhatsapp';
  static const deleteAccountTitle = 'حذف الحساب';
  static const deleteAccountConfirmBody =
      'سيُحذف حسابك وحجوزاتك وإشعاراتك نهائيًا، ولا يمكن التراجع عن ذلك. نحتفظ بسجلات الدفع فقط المدة التي يفرضها القانون.';
  static const deleteAccountConfirm = 'حذف الحساب نهائيًا';
  static const deleteAccountDone = 'تم حذف حسابك';
  static const deleteAccountActiveBooking =
      'لديك حجز لم تستلمه بعد. يمكنك حذف حسابك بعد انتهاء يوم الحجز.';
  static const deleteAccountFailed =
      'تعذّر حذف الحساب. تأكد من الاتصال بالإنترنت وحاول مرة أخرى.';
  static const deleteAccountBody =
      'حسابات أصحاب نقاط التوزيع يحذفها الدعم. راسلنا على واتساب: $supportWhatsapp من رقم جوالك المسجّل مع ذكر اسمك، وسنتحقق منك ثم ننفّذ الطلب.';
  static const ownerViaSupport =
      'هل أنت صاحب نقطة توزيع؟ راسل الدعم على واتساب: $supportWhatsapp لإضافة نقطة التوزيع الخاصة بك.';
  static const contactSupportWhatsapp = 'تواصل مع الدعم على واتساب';
  static const ownerQuestion = 'صاحب نقطة توزيع؟';
  static const ownerContactLink = 'تواصل معنا';
  static const ownerRequestMessage =
      'مرحبًا، أنا صاحب نقطة توزيع وأرغب بإضافتها إلى تطبيق رغيف.';
  static const supportMessage = 'مرحبًا، أحتاج مساعدة في تطبيق رغيف.';
  static const forgotPinTitle = 'استعادة الرمز السري';

  /// Support's WhatsApp number (the only support channel for now).
  static const supportWhatsapp = '+972599060214';
  static const forgotPinBody =
      'لا يمكن استعادة الرمز تلقائيًا حاليًا. راسل الدعم على واتساب: $supportWhatsapp وسيعيدون تعيينه لك بعد التحقق من هويتك.';
  static const ok = 'حسنًا';
  static const loginLocked =
      'تم إيقاف الدخول مؤقتًا بسبب محاولات خاطئة كثيرة. حاول بعد 15 دقيقة أو راسل الدعم على واتساب: $supportWhatsapp';
  static const tooManyRequests =
      'محاولات كثيرة من هذه الشبكة. حاول مرة أخرى بعد قليل.';
  static const pinTooWeak =
      'الرمز سهل التخمين. تجنب الأرقام المتكررة أو المتسلسلة.';
  static String loginForId(String id) => 'لحساب رقم $id';
  static const otpLabel = 'رمز التحقق';
  static const verifyOtpButton = 'تأكيد الرمز والدخول';
  static const resendOtp = 'إعادة إرسال الرمز';
  static const otpError = 'رمز التحقق غير صحيح';
  static String demoOtpBanner(String code) =>
      'رمز تجريبي (لم يتم إرسال رسالة نصية): $code';
  static const demoAccountsTitle = 'حسابات تجريبية';
  static const demoBuyerLabel = 'مشتري';
  static const demoOwnerLabel = 'صاحب نقطة التوزيع';

  static const nameLabel = 'الاسم';
  static const registerButton = 'تسجيل حساب جديد';
  static const registerError = 'يرجى تعبئة جميع الحقول';
  static const phoneNotFound = 'رقم الجوال غير مسجل، يرجى إنشاء حساب جديد';
  static const phoneAlreadyRegistered = 'رقم الهاتف مسجل مسبقاً';
  static const logout = 'تسجيل الخروج';
  static const back = 'رجوع';
  static const createAccountLink = 'إنشاء حساب جديد';

  // Onboarding
  static const onboardingSkip = 'تخطي';
  static const onboardingNext = 'التالي';
  static const onboardingGetStarted = 'إنشاء حساب';
  static const onboardingHaveAccount = 'لدي حساب بالفعل';
  static const onboardingTitle1 = 'خبزك أقرب إلك';
  static const onboardingBody1 = 'اعرف نقاط توزيع الخبز القريبة منك.';
  static const onboardingTitle2 = 'احجز ربطتك';
  static const onboardingBody2 = 'اختار نقطة التوزيع واحجز بسهولة.';
  static const onboardingTitle3 = 'استلم بوقتك';
  static const onboardingBody3 = 'بنبلغك أول ما ييجي دورك.';

  /// "الصفحة 2 من 3" — the counter above the intro, so how many steps are left
  /// is readable without counting dots. Western digits, like the rest of the
  /// app.
  static String onboardingPageOf(int page, int total) =>
      'الصفحة $page من $total';

  // Login — the old screen reused `registerError` ("يرجى تعبئة جميع الحقول")
  // for an empty National ID: it names the wrong problem, and it appeared under
  // the button instead of on the field that was empty.
  static const pinRequired = 'أدخل الرمز السري';
  static const pinLengthError = 'الرمز السري 4 أرقام';
  static const showPin = 'إظهار الرمز';
  static const hidePin = 'إخفاء الرمز';
  static const otpRequired = 'أدخل رمز التحقق';
  static const otpLengthError = 'رمز التحقق 4 أرقام';

  /// Countdown while "resend" is on cooldown: the wait is visible instead of a
  /// dead-looking button, and the code can't be requested repeatedly.
  static String resendOtpIn(int seconds) => 'إعادة الإرسال بعد $seconds ثانية';
  static const demoOtpTapToFill = 'اضغط لتعبئة الرمز';
  static String fillDemoAccount(String label) => 'تعبئة بيانات $label';

  // Registration — per-field messages, so a blank form names the field that is
  // missing instead of printing one blanket sentence.
  static const registrationAccountSection = 'بيانات الحساب';
  static const registrationPaymentSection = 'الدخول والدفع';
  static const nameRequired = 'أدخل الاسم';
  static const phoneRequired = 'أدخل رقم الهاتف';
  static const phoneInvalid = 'أدخل رقم جوال باي: 10 أرقام يبدأ بـ 059 أو 056';
  static const confirmPinLabel = 'تأكيد الرمز السري';
  static const pinMismatch = 'الرمزان السريان غير متطابقين';
  static const pinHelper = 'ستحتاجه للدخول في كل مرة — لا يمكن استعادته';
  static const jawwalPayRequired = 'أدخل رقم جوال باي';

  // Registration
  static const registrationTitle = 'إنشاء حساب جديد';
  static const registrationSubtitle =
      'المعلومات التالية مطلوبة للتحقق من هويتك وحجز الخبز';
  static const jawwalPayNumberLabel = 'رقم جوال باي';
  static const jawwalPayNumberHint = 'سيُستخدم للدفع عند الشراء';
  static const stepsNext = 'التالي';
  static String stepOf(int step, int total) => 'الخطوة $step من $total';
  static const stepNameTitle = 'ما اسمك؟';
  static const stepNameHint = 'الاسم كما في بطاقة الهوية';
  static const stepPhoneTitle = 'ما رقم جوال باي؟';
  static const stepPhoneHint = 'رقمك للدخول وللدفع ولتأكيد الحساب برسالة';
  static const stepPinTitle = 'اختر رمزًا سريًا';
  static String registrationFor(String store) => 'لحجز رغيف من $store';
  static const guestTagline = 'احجز رغيفك من البيت بدل الازدحام';
  static const guestSignUp = 'ليس لديك حساب؟ أنشئ حسابًا';
  static const guestLogin = 'تسجيل الدخول';
  static const guestBook = 'احجز رغيفك';
  static const guestStoresTitle = 'الأكثر طلبًا هذا الأسبوع';
  static const guestLoadError =
      'تعذّر تحميل نقاط التوزيع. تحقق من الاتصال وحاول مرة أخرى.';
  static const guestRetry = 'إعادة المحاولة';
  static const guestNoStores = 'لا توجد نقاط توزيع معروضة الآن';
  static String guestSummary(int stores, int bags) =>
      '${_count(stores, 'نقطة توزيع متاحة', 'نقطتا توزيع متاحتان', 'نقاط توزيع متاحة', 'نقطة توزيع متاحة', 'نقطة توزيع متاحة')}'
      ' · '
      '${_count(bags, 'رغيف متبقٍ', 'رغيفان متبقيان', 'أرغفة متبقية', 'رغيفًا متبقيًا', 'رغيفٍ متبقٍ')}';

  /// Arabic count forms by CLDR rule (intl's `Intl.plural`): the dual drops the
  /// digit, n % 100 in 3–10 takes the plural, 11–99 the singular accusative,
  /// and the rest (100, 101, 200, 1000…) the singular genitive.
  static String _count(
    int n,
    String one,
    String two,
    String few,
    String many,
    String other,
  ) {
    final digits = ltr('$n');
    return Intl.plural(
      n,
      locale: 'ar',
      one: '$digits $one',
      two: two,
      few: '$digits $few',
      many: '$digits $many',
      other: '$digits $other',
    );
  }

  static const guestSummaryNone = 'لا توجد أرغفة متاحة الآن';
  static const guestHowTitle = 'كيف يعمل رغيف؟';
  static const guestHow1 = 'اختر نقطة التوزيع الأقرب لك';
  static const guestHow2 = 'احجز دورك من البيت';
  static const guestHow3 = 'استلم رغيفك عند إشعارك، بلا ازدحام';

  /// Wraps an id or `YYYY-MM-DD` date in a left-to-right isolate, so the Arabic
  /// line around it does not reorder its digits ("2026-11-22", not "22-11-2026").
  static String ltr(String value) => '\u2066$value\u2069';

  static String postponedFrom(String date) => 'تم تأجيله من يوم ${ltr(date)}';
  static String postponeCurrentDate(String date) =>
      'الموعد الحالي: ${ltr(date)}';
  static String postponeNewDate(String date) => 'الموعد الجديد: ${ltr(date)}';
  static String upcomingBookingOn(String date) =>
      'حجزك القادم بتاريخ ${ltr(date)}. انتظر إشعار نقطة التوزيع في موعد الحجز.';

  // Wallet verification (the buyer's proof of account)
  static const walletVerifyTitle = 'تحقق من رقم جوال باي';
  static const walletVerifyBody =
      'سنرسل رمز تحقق إلى رقم محفظتك للتأكد من أنه رقمك، ثم تبدأ الحجز.';
  static String walletVerifySent(String number) =>
      'أرسلنا رمز التحقق إلى \u2066$number\u2069. أدخله لإكمال التحقق.';
  static const walletVerifySend = 'إرسال رمز التحقق';
  static const walletVerifyCodeLabel = 'رمز التحقق';
  static const walletVerifyConfirm = 'تأكيد والمتابعة';
  static const walletVerifyChangeNumber = 'تغيير الرقم';
  static const walletVerifyFailed =
      'تعذر التحقق. تأكد من الاتصال وحاول مجدداً.';

  // Store list
  static const storeListTitle = 'نقاط التوزيع المتاحة';
  static const todayLabel = 'اليوم';
  static const noStores = 'لا توجد نقاط توزيع متاحة حالياً';
  static const available = 'متوفر';
  static const soldOut = 'نفدت الكمية';

  /// Owner account with no store attached to it server-side.
  static const noStoreForOwner =
      'لا توجد نقطة توزيع مرتبطة بهذا الحساب. تواصل مع المشرف لربط حسابك بنقطة توزيع.';

  /// Shown when a write couldn't reach the backend. Deliberately says the
  /// action did NOT happen: the server owns the bag count, so a failed
  /// write is a non-event, not something queued for later.
  static const offlineWriteFailed =
      'تعذّر الاتصال بالخادم. لم يتم تنفيذ العملية، حاول مرة أخرى.';

  /// A read that could not reach the server. There is no local copy to fall
  /// back on (constitution I), so the screen says so instead of looking empty.
  static const offlineRead = loginOffline;
  static const retryButton = 'إعادة المحاولة';

  /// The bar across the top of the app (see ConnectivityBanner).
  static const connectionOffline = 'لا يوجد اتصال بالإنترنت';
  static const connectionRestored = 'عاد الاتصال بالإنترنت';

  /// Short badge form of [storeClosedLabel], for chips beside a store name.
  static const storeClosedBadge = 'مغلق';

  /// Set by the administrator (not the owner's own open/closed switch).
  static const storePausedBadge = 'متوقف مؤقتًا';
  static const storePausedLabel = 'نقطة التوزيع متوقفة مؤقتًا، حاول لاحقًا';
  static const storeArchivedBadge = 'غير متاح';
  static String bagsRemaining(int remaining, int total) =>
      'المتبقي: $remaining من $total';
  // One left-to-right isolate around the whole range: without it the dash and
  // the two clock times reorder under RTL and "06:00 - 14:00" reads as
  // "14:00 - 06:00".
  static String purchaseWindowRange(String openTime, String closeTime) =>
      'وقت الشراء: ${ltr('$openTime – $closeTime')}';

  // Store list — search, area filter, pinning, buyer context
  static const storeSearchHint = 'ابحث باسم نقطة التوزيع أو المنطقة';
  static const areaAllLabel = 'كل المناطق';
  static const noMatchingStores = 'لا توجد نقطة توزيع مطابقة';
  static const pinStore = 'تثبيت في الأعلى';
  static const unpinStore = 'إلغاء التثبيت';
  static const myStoreBadge = 'نقطتي';
  static const orderWaiting = 'بانتظار دورك';
  static const orderReady = 'جاهز للاستلام';
  static const orderCollected = 'تم الاستلام';
  static const paidBadge = 'مدفوع';
  static String lastPurchaseFrom(String when) => 'آخر شراء: $when';

  // Store details
  static const storeDetailsTitle = 'تفاصيل نقطة التوزيع';
  static const myOrderTodayTitle = 'طلبي اليوم';
  static const showReceiptButton = 'اعرض وصل الاستلام';
  static const reserveBagButton = 'احجز ربطة';
  static const storeClosedLabel = 'نقطة التوزيع مغلقة حالياً';

  // Purchase
  static const purchaseTitle = 'الشراء';
  static const priceLabel = 'السعر';
  static const priceValue = '3 شيكل';
  static const dailyLimitReached = 'لقد قمت بالحجز من نقطة التوزيع هذه اليوم';
  static String dailyLimitReachedOtherStore(String storeName) {
    final name = storeName.trim();
    if (name.isEmpty) {
      return 'لقد قمت بالحجز من نقطة توزيع أخرى اليوم بالفعل';
    }
    return 'لقد قمت بالحجز من $name اليوم بالفعل';
  }

  static const viewOrder = 'عرض الطلب';
  static String payWalletButton(double price) => 'ادفع ${shekels(price)} شيكل';
  static const walletPaymentTitle = 'الدفع عبر جوال باي';
  static const walletPaymentBody =
      'ستؤكد رقم المحفظة ورمز الدفع في الخطوة التالية. الدفع تجريبي حاليًا ولا يُخصم أي مبلغ.';
  static const paidAlready = 'تم الدفع عبر جوال باي';
  static const ownerPaidBadge = 'مدفوع مسبقًا';
  static const ownerCashBadge = 'يدفع نقدًا';
  static const scanPaidAlready = 'مدفوع مسبقًا عبر المحفظة: لا تأخذ نقدًا';
  static const scanTakeCash = 'غير مدفوع: خذ ثمن الرغيف نقدًا';
  static const cashOnPickupTitle = 'الدفع عند الاستلام';

  /// A whole price reads "3", not "3.00".
  static String shekels(double amount) => amount == amount.roundToDouble()
      ? amount.toInt().toString()
      : amount.toStringAsFixed(2);
  static String cashOnPickupBody(double price) =>
      'ادفع ${shekels(price)} شيكل نقدًا لنقطة التوزيع عند استلام رغيفك. لا يُطلب منك أي دفع الآن.';
  static String cashCollected(double amount) =>
      'المحصَّل نقدًا: ${shekels(amount)} شيكل';
  static String cashDueChip(double price) =>
      'نقدًا عند الاستلام: ${shekels(price)} شيكل';
  static String amountDueAtPickup(double price) =>
      'المطلوب عند الاستلام: ${shekels(price)} شيكل نقدًا';

  // Confirmation
  static const confirmationTitle = 'تأكيد الحجز';
  static const queuePosition = 'الترتيب في الطابور';
  static String batchLabel(int batch) => 'الدفعة رقم $batch';
  static const statusWaiting = 'بانتظار الدور';
  static const waitingReassurance = 'سيتم إشعارك عندما يحين دورك';
  static const estimatedTime = 'الوقت التقديري للجاهزية';
  static const statusNotified = 'خبزك جاهز!';
  static const batchReadyNotificationBody =
      'حان دورك، توجه إلى نقطة التوزيع لاستلام طلبك';
  static const returnToStores = 'الرئيسية';
  static const receiptQrTitle = 'رمز استلام الطلب';
  static const receiptQrSubtitle =
      'أظهر هذا الرمز لصاحب نقطة التوزيع لتأكيد الاستلام';
  static const shareQrButton = 'مشاركة';
  static const saveQrButton = 'حفظ';
  static const shareQrText = 'رمز استلام الخبز';
  static const qrSavedSuccess = 'تم حفظ رمز الاستلام في المعرض';
  static const qrSaveFailed = 'تعذر حفظ رمز الاستلام في المعرض';
  static const receiptPurchaseIdLabel = 'رقم الطلب';
  static const receiptDateLabel = 'التاريخ';
  static const receiptBatchLabel = 'الدفعة';
  static const receiptNameLabel = 'الاسم';

  // Owner history
  static const historyTitle = 'سجل المبيعات';
  static const historyButton = 'سجل المبيعات';
  static const historyEmpty = 'لا يوجد سجل بعد';
  static const historyNoMatch = 'لا توجد مبيعات في هذه الفترة';
  static const historyFilterMonth = 'الشهر';
  static const historyAllMonths = 'كل الأشهر';
  static const historyFilterDay = 'اختيار يوم';
  static const historyClearFilter = 'إزالة الفلتر';
  static const historyColDate = 'اليوم';
  static const historyColSold = 'المبيعات';
  static const historyColCollected = 'مستلم';
  static const historyColLeft = 'لم يستلم';
  static String historyDayTitle(String date) => 'مبيعات $date';
  static String historySold(int count) => 'المبيعات: $count';
  static String historyCollected(int count) => 'مستلم: $count';
  static String historyNotCollected(int count) => 'لم يستلم: $count';

  // Owner dashboard
  static const ownerDashboardTitle = 'لوحة صاحب نقطة التوزيع';
  static const remainingLabel = 'المتبقي';
  static const purchaseWindowTimesLabel = 'أوقات الشراء';
  static const openTimeLabel = 'وقت البدء';
  static const closeTimeLabel = 'وقت الانتهاء';
  static const notSetLabel = 'غير محدد';
  static const allocationLabel = 'الكمية اليومية';
  static const batchSizeLabel = 'حجم الدفعة';
  static const decreaseValue = 'إنقاص';
  static const increaseValue = 'زيادة';
  static const saveBatchSize = 'حفظ حجم الدفعة';
  static const goToQueue = 'عرض طابور المشترين';

  // Owner dashboard — settings card, open/close gate, hero status line
  static const todaySettingsTitle = 'إعدادات اليوم';

  /// Saves the daily allocation *and* the purchase window together, so the
  /// label names both instead of only the quantity.
  static const saveTodaySettings = 'حفظ إعدادات اليوم';
  static const unsavedSettingsNote = 'لديك تغييرات غير محفوظة.';
  static const savedSettingsNote = 'الكمية والأوقات محفوظة.';
  static const savedSettingsSnack = 'تم حفظ إعدادات اليوم';
  static const purchaseWindowHint = 'وقت الشراء المعلن للزبائن:';
  static const windowOrderError = 'وقت الانتهاء يجب أن يكون بعد وقت البدء.';
  static const storeOpenSwitchLabel = 'نقطة التوزيع مفتوحة للبيع الآن';
  static const storeOpenOnHelper = 'الزبائن يستطيعون حجز كيس واحد اليوم.';
  static const storeOpenOffHelper =
      'الحجز متوقف — لن يتمكن الزبائن من الحجز حتى تعيد التشغيل.';

  /// Replaces the low-stock warning once the last bag is gone: selling is
  /// stopped, and the fix is a different one (raise today's allocation).
  static const outOfStockNotice = 'نفدت الكمية — حدّث الكمية اليومية بالأسفل.';

  /// The hero counter's value. Deliberately the Arabic word, not "X / Y": a
  /// slash between two numbers is resolved by the bidi algorithm against the
  /// RTL paragraph and renders as "300 / 14" (the limit first), which reads as
  /// the opposite of what it means. "14 من 300" is unambiguous in both
  /// directions.
  static String remainingValue(int remaining, int total) =>
      '$remaining من $total';

  // Owner queue
  static const buyerQueueTitle = 'طابور المشترين';
  static const queueEmpty = 'لا يوجد مشترون بعد اليوم';
  static String notifyNextBatch(int batch) => 'إشعار الدفعة رقم $batch';
  static String suggestBatchTitle(int batch) => 'حان وقت الدفعة رقم $batch';
  static String suggestBatchBody(int count) =>
      'الزبائن السابقون استلموا تقريبًا، وبانتظارك $count زبون. افتح الطابور لدعوتهم.';
  static const suggestBatchAction = 'افتح الطابور';
  static const weeklyTitle = 'آخر 7 أيام';
  static const weeklyEmpty = 'لا مبيعات خلال آخر أسبوع بعد.';
  static String weeklySold(int n) => 'مبيعات: $n ربطة';
  static String weeklyCollected(int percent) => 'تم استلام $percent%';
  static String weeklyAverage(int n) => 'المعدل اليومي: $n';
  static String weeklyCash(String amount) => 'المقبوض: $amount ₪';
  static String weeklyBest(String day, int n) => 'أفضل يوم: $day ($n)';
  static const statusWaitingShort = 'قيد الانتظار';
  static const statusNotifiedShort = 'تم الإشعار';
  static const statusCollectedShort = 'تم الاستلام';
  static const markReceived = 'تأكيد الاستلام';
  static const undoReceived = 'تراجع عن الاستلام';

  // Owner queue — pickup (search + QR redemption)
  static const phoneShortLabel = 'الهاتف';
  static const searchBuyerHint = 'ابحث بالاسم أو رقم الهاتف';
  static const buyerSearchNoResults = 'لا يوجد مشترٍ مطابق';
  static const scanQrTitle = 'مسح رمز الاستلام';
  static const scanCameraHint =
      'وجّه الكاميرا نحو رمز الاستلام على هاتف الزبون';
  static const scanCameraError =
      'تعذر تشغيل الكاميرا — تأكد من منح إذن الكاميرا للتطبيق ثم أعد المحاولة';
  static const scanInvalidCode = 'الرمز غير صالح، حاول مرة أخرى';
  static const scanNotFoundTitle = 'الطلب غير موجود على هذا الجهاز';
  static const scanNotFoundBody =
      'قد يكون هذا الرمز صادراً من جهاز آخر — لا توجد مزامنة بين الأجهزة في النسخة التجريبية';
  static const scanWrongStoreTitle = 'هذا الرمز من نقطة توزيع أخرى';
  static String scanWrongStoreBody(String storeName) =>
      'هذا الرمز صادر من $storeName وليس من نقطتك';
  static const scanCheckedInTitle = 'تم تأكيد الاستلام';
  static const scanCheckedInBody = 'تم تسليم الكيس وتسجيل وصول الزبون';
  static const scanAlreadyCollected = 'تم استلام هذا الطلب مسبقاً';
  static String scanBatchNotCalledYet(int batch) =>
      'لم يحن دور الدفعة رقم $batch بعد';
  static const scanAgain = 'مسح رمز آخر';
  static const scanTorchOn = 'تشغيل الإضاءة';
  static const scanTorchOff = 'إطفاء الإضاءة';

  // Payment (Jawwal Pay mock)
  static const paymentTitle = 'الدفع عبر جوال باي';
  static const confirmJawwalPayNumber = 'تأكيد رقم جوال باي';
  static const jawwalPayPrompt =
      'الدفع تجريبي حاليًا: لن يُخصم أي مبلغ من محفظتك، ويبقى ثمن الربطة مستحقًا نقدًا عند الاستلام.';
  static const proceedToOtp = 'إرسال رمز التأكيد';
  static const paymentOtpTitle = 'رمز تأكيد الدفع';
  static const paymentOtpInstructions =
      'أدخل رمز التأكيد المكون من 4 أرقام لتأكيد عملية الدفع.';
  static String demoOtpNotification(String code) =>
      'رمز التحقق (رسالة تجريبية): $code';
  static const paymentOtpLabel = 'رمز التأكيد (OTP)';
  static const confirmPaymentButton = 'تأكيد الدفع';
  static const resendCodeButton = 'إعادة إرسال الرمز';
  static const wrongOtpError = 'رمز التأكيد غير صحيح، يرجى المحاولة مرة أخرى';
  // Jawwal Pay is simulated: nothing here may say money moved.
  static const paymentSuccessTitle = 'تم تأكيد الدفع التجريبي';
  static const paymentSuccessMessage =
      'هذا دفع تجريبي ولم يُخصم أي مبلغ. ادفع ثمن الربطة نقدًا عند الاستلام.';
  static const completeReservationButton = 'عرض وصل الحجز';

  // Reserve first, then choose how to pay
  static const bagHeldTitle = 'تم حجز ربطتك';
  static const bagHeldBody = 'ربطتك محجوزة الآن. كيف ستدفع؟';
  static const payWithJawwalOption = 'ادفع الآن عبر جوال باي';
  static const payWithJawwalHint = 'تجريبي حاليًا: لا يُخصم أي مبلغ';
  static const payCashOption = 'ادفع نقدًا عند الاستلام';
  static const receiptPaymentLabel = 'الدفع';
  static const paymentMethodCash = 'نقدًا عند الاستلام';
  static const paymentMethodSimulated =
      'جوال باي (تجريبي): الدفع نقدًا عند الاستلام';

  // Owner customers
  static const customersTitle = 'سجل الزبائن';
  static const customersButton = 'عرض سجل الزبائن';
  static const customersEmpty = 'لا يوجد زبائن مسجلون بعد';
  static String totalPurchasesCount(int count) => 'إجمالي المشتريات: $count';
  static String lastPurchaseDate(String date) => 'آخر شراء: $date';

  // Buyer home ("my current order")
  static const buyerHomeTitle = 'طلبي';
  static const buyerHomeNoOrder = 'لا يوجد طلب اليوم';
  static const buyerHomeNoOrderHint =
      'احجز ربطة من نقاط التوزيع المتاحة، وسيظهر هنا حتى تستلمه.';
  static const browseStoresButton = 'تصفح نقاط التوزيع';
  static String buyerHomeBatch(int batch) => 'الدفعة رقم $batch';

  // Owner queue & dashboard polish (walkthrough P1)
  static String batchSummary(int picked, int awaiting, int waiting) =>
      'تم الاستلام: $picked · بانتظار الاستلام: $awaiting · لم يُنادَ: $waiting';
  static const notifyConfirmTitle = 'تأكيد إشعار الدفعة';
  static String notifyConfirmBody(int batch) =>
      'سيتم إشعار جميع المترقّبين في الدفعة رقم $batch بأن خبزهم جاهز.';
  static const notifyConfirmAction = 'إشعار الدفعة';
  static const cancelLabel = 'إلغاء';
  static const logoutConfirmTitle = 'تسجيل الخروج؟';
  static const logoutConfirmBody =
      'ستحتاج إلى رقم الهاتف والرمز السري للدخول مرة أخرى.';
  static const closeStoreConfirmTitle = 'إغلاق نقطة التوزيع؟';
  static const closeStoreConfirmBody =
      'لن يتمكن الزبائن من حجز أي كيس حتى تفتح نقطة التوزيع مرة أخرى.';
  static const closeStoreConfirmAction = 'إغلاق نقطة التوزيع';
  static String notifyOutstandingWarning(int count) =>
      'تنبيه: $count ممن نودي عليهم في دفعات سابقة لم يستلموا بعد.';
  static String lowStockWarning(int remaining) =>
      'الكمية على وشك النفاد — المتبقي $remaining كيس فقط.';
  static const pendingPickupLabel = 'بانتظار الاستلام';
}
