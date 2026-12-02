# BROKER WALLET — TASK 01 COMPLETE REFERENCE & DEVELOPMENT ROADMAP
**تاريخ إعداد المرجع:** 28 نوفمبر 2026  
**الوثيقة:** `docs/TASK_01_COMPLETE_REFERENCE_AND_TASK_02_PLAN.md`  
**الغرض:** مرجع دائم لأعمال تنظيم المشروع، جميع الفروع والـCommits، التغييرات والاختبارات والمخاطر، وخطة تطوير المهام 02–07.

> **حدود التحقق:** يستند هذا السجل إلى تقارير Claude Code التفصيلية التي أرسلها مالك المشروع أثناء TASK 01، وليس إلى فحص مباشر للمستودع الحالي على جهاز Windows أو حساب GitHub. جميع نتائج الفحوص أدناه «بحسب التقرير». البيانات الأقدم (أكتوبر وأوائل نوفمبر) تاريخية، وعند التعارض تُقدّم بيانات Git الفعلية بتاريخ 27–28 نوفمبر 2026. لا تحتوي هذه الوثيقة على كلمات مرور أو مفاتيح أو محتوى بيانات عملاء.

---

## 0. خلاصة القرار — أين يبدأ العمل القادم؟

- **آخر أساس موحد مع التوثيق:** `chore/task01-final-handoff` عند `f01bcc9` (محلي وفق آخر تقرير، ولم يُرفع بسبب خطأ GitHub 403).
- **الأساس الموحد الذي اجتاز الاختبارات والبناء:** `integration/broker-wallet-consolidated` عند `2cf3602`.
- **توثيق Android اللاحق بلا تغيير في كود التطبيق:** `fix/android-build-readiness` عند `8feca38`، ثم `chore/task01-final-handoff` عند `f01bcc9`.
- **الأساس التاريخي لـ Phone Authentication:** `phone-auth-implementation` عند `ceb488d`. **لا تبدأ منه مهام 02–07** لأن ذلك سيُسقط الأعمال المجمعة والحديثة.
- **بداية TASK 02:** أنشئ فرعًا جديدًا من `f01bcc9` بعد التأكد من وجوده، وليكن أولًا `feature/auth-google-signin` للمصادقة بحساب Google فقط. إذا كان هناك اعتماد فعلي على تكامل آخر، يوثق ويُبنى عليه بدل إعادة تنفيذ العمل.
- **حالة TASK 01:** تنظيم الكود والفروع والتوثيق والتكامل والبناء المحلي **مكتمل تقنيًا**. النشر إلى GitHub للفرع النهائي **غير مكتمل**؛ لا تعدّ GitHub branch published دون `git ls-remote` أو ظهوره في GitHub Desktop.
- **الملفات الخارجية الحساسة المكتشفة:** متابعة أمنية منفصلة؛ لا تدخل ضمن معيار إغلاق أعمال Git. التعامل معها بموافقة المالك، دون نقل محتواها إلى Git.

### تعريفات الحالات
`CODE_PRESENT`: كود موجود؛ `LOCAL_TESTED`: فحوص محلية مثبتة؛ `DEVICE_VERIFIED`: تم التحقق على جهاز؛ `HOSTED_VERIFIED`: تم التحقق على خدمة مستضافة؛ `PRODUCTION_READY`: استوفيت متطلبات الإصدار. لا يعني النجاح المحلي تلقائيًا أن الميزة جاهزة للإنتاج.

---

## 1. المبادئ التي اعتمدها المالك — التزام دائم

1. **مهمة واحدة ضيقة لكل Prompt.**
2. **فرع Git مستقل لكل مهمة فعلية**، مع الاعتماد على أحدث أساس موحد *مناسب* بدل الفرع التاريخي القديم.
3. **محادثة Claude Code Agent جديدة لكل مهمة** وسياق قصير يحدد المرجع، الهدف والقيود.
4. **لا فقدان عمل:** المحافظة على الفروع التاريخية، جميع الـCommits، الـ4 Stashes، وWIP غير المنظف. لا `reset --hard` ولا `clean` ولا force push ولا حذف تلقائي.
5. **التغيير في نطاق المهمة فقط**؛ لا إعادة تصميم أو تعديلات غير مطلوبة.
6. **اختبارات ذات صلة** ثم تقرير عربي منظم: `DONE / NOW / NEXT / STOP`.
7. **لا نشر، ولا Supabase migration، ولا تغيير إنتاج، ولا حذف بيانات أو أسرار، ولا push/merge إلا بتفويض واضح لتلك العملية**. إرسال التغييرات إلى GitHub لا يعني نشر التطبيق.
8. الحفاظ على واجهات العربية والإنجليزية، RTL/LTR، Dark/Light، قاعدة Supabase، Cloudflare R2/Workers، أمان RLS والـAuth والجلسات، أصول PDF العربية، والتوافق بين Android وiOS وWeb.
9. توفير credits: لا قراءة ملفات تاريخية طويلة ولا suite كاملة مكررة لكل تغيير صغير؛ الاختبارات الكاملة وبناء المتاجر عند نقاط دمج أو إطلاق حقيقية.
10. عند تعارض التقارير مع الكود الفعلي، **Git والشيفرة والإعدادات الحالية هي مصدر الحقيقة**. لا اختراع نجاح Hosted/Device.

---

## 2. الحالة التي بدأنا منها ولماذا أطلقنا TASK 01

كانت شجرة العمل تحتوي على **56 ملفًا معدّلًا** و**58 مدخلًا غير متتبع في `git status` تمثّل فعليًا 92 ملفًا جديدًا**، أي **148 ملفًا مختلفًا أو جديدًا** عند احتساب `macos/Flutter/GeneratedPluginRegistrant.swift` المولّد الذي لم يُضم إلى أي Commit. كان الكود المتداخل يشمل الاشتراكات والحصص، Tap، Google Play، التوجيه في Web، Android/iOS compliance، Supabase/Workers، واختبارات وتوثيق.

- الفرع النشط قبل الإنقاذ: `feature/subscriptions-profile-ui` عند `ceb488d` مع تغييرات غير ملتزم بها.
- آخر Phone Auth: `phone-auth-implementation`، `ceb488d`، بعنوان تقريبي متعلق بحقل OTP، والسابق `5d15ddb` لأعمال Phone Model X.
- Phone Auth 당시: **CODE_PROVEN**؛ `PHONE_AUTH_ENABLED=false`، وثلاث migrations للهاتف (`20261122*`) لم تكن مطبقة على الإنتاج حسب التقرير.
- فرع `main` كان متأخرًا تاريخيًا بشكل كبير عن آخر أعمال الميزات، وليس أساسًا صالحًا مباشرة.
- 4 Stashes محفوظة، أقدمها يتضمن تغييرات UI قديمة وقد يحذف جزءًا كبيرًا من `CURRENT_CHECKPOINT` إذا طُبق دون مراجعة.
- نسخة Supabase Production المشفرة على `F:` موجودة من عمل سابق؛ اختبار Restore الكامل لم يكن مثبتًا.
- الأصل الذي طلب المالك الحفاظ عليه هو **جميع تغييرات المشروع دون إسقاط وظيفة واحدة** قبل بدء تطوير المصادقة والاشتراكات والدفع.

---

## 3. سجل التنفيذ الزمني الكامل — TASK 01

### TASK 01A — Git & Files Audit (تدقيق فقط)
**النتيجة:** ثبت أن `ceb488d` هو رأس Phone Auth والقاعدة التاريخية الصحيحة لتقسيم WIP. جرد 56 معدّلًا و92 ملفًا جديدًا فعليًا و4 Stashes؛ التحقق من أن الفروع الأخرى أقدم، عدا فرع أيقونة منفصل `origin/update-app-icon`. فُحصت المراجع والاعتماديات والتداخل داخل `main.dart` و`app.dart`. شمل التدقيق الخطوط، السجلات، Flutter/React، الحزم القديمة، وثائق Git وDart import casing.  
**لم يُعدّل الكود.**  
**أبرز اكتشاف:** نحو 499 استيراد Dart بحروف غير مطابقة للملفات الفعلية على الأنظمة الحساسة لحالة الأحرف.

### TASK 01B — إنقاذ WIP الحالي في Git
- محاولة أولى لإعداد أرشيف GPG مشفر على F:؛ **أُوقفت قبل إدخال كلمة المرور، ولم يُكتب الملف على F:**.
- الحل المعتمد: فرع `backup/subscriptions-payments-web-wip` من `ceb488d`.
- Commit `2118fea719d392dbb6114bcb36fac48430822ff9` (`2118fea`).
- **147 ملفًا في Commit واحد:** 55 معدلًا + 92 جديدًا. ملف macOS المولّد الـ56 بقي معدلًا خارج Git Commit عمدًا.
- يشمل كل WIP الأصلي: Flutter subscription/payment/web، migrations/backend، Worker، أدوات النسخ، اختبارات وتوثيق، Android/iOS compliance.
- Scanner مبدئي للأسرار لم يجد أسرارًا جديدة؛ تطابق مفتاح خرائط داخل Manifest كان موجودًا سابقًا في HEAD.
- حافظ على الـ4 Stashes والفروع الأصلية؛ ذُكر لاحقًا أن فرع WIP موجود على `origin` بعد رفع من المالك.
- **ملاحظة:** النسخ في Git المحلية ليست بديلًا عن نسخة خارج الجهاز.

### TASK 01C.1 — فصل Store Compliance
- الفرع: `chore/store-compliance-targetsdk36`
- Commit: `950bb2b65c29f6e0bb204b55fab859345255b857` (`950bb2b`).
- 4 ملفات فقط:
  - `android/app/build.gradle`: `targetSdk 35 → 36` (`compileSdk` كان 36).
  - `android/app/src/main/AndroidManifest.xml`: تعطيل predictive back صراحة وتعليق معدّل؛ لم تُضاف أذونات.
  - `ios/Runner/PrivacyInfo.xcprivacy`: ملف الخصوصية.
  - `ios/Runner.xcodeproj/project.pbxproj`: ربط ملف الخصوصية.
- الملفات مطابقة لإصداراتها في WIP؛ تحقق XML وScope، **لا Android/iOS Build في هذه المهمة**.

### TASK 01C.2 — فصل أدوات النسخ الاحتياطي لقاعدة البيانات
- الفرع: `ops/production-backup-tooling`
- Commit: `b8917a8ee0b9073470baf25192ff315d6b085bc4` (`b8917a8`).
- 5 ملفات جديدة مطابقة لـ WIP:
  - `docs/PRODUCTION_DATABASE_BACKUP_RUNBOOK.md`
  - `supabase/backup/backup_production.sh`
  - `supabase/backup/baseline.sql`
  - `supabase/backup/cron_jobs.sql`
  - `supabase/backup/verify_backup.mjs`
- لا ملفات dump أو `.gpg` أو مفاتيح أو بيانات عملاء داخل Git. لم تُلمس Production أو F:.

### TASK 01C.3 — فصل Flutter Web Foundation
- الفرع: `feature/flutter-web-foundation`
- Commit: `53c313b4e6e8fc13b5184251b878d0265692594d` (`53c313b`).
- 19 ملفًا/مسارًا متأثرًا: HTTP transport الشرطي للمتصفح، Web Maps loader، حمايات `kIsWeb` لخدمات الموقع/التعليقات/Offline/Scanner، ضبط `profile_text_field.dart`، شعار PWA/favicon، وأجزاء فقط من `lib/main.dart`.
- **لم تُنسخ** مراجع الاشتراكات أو الدفع في هذه المرحلة. `WebStartRoute` بقي مؤقتًا في WIP لأنه متداخل مع `PaymentReturnStore`.
- تحليل مركز: **0 errors و0 warnings**، و**396 اختبارًا ناجحًا**.
- لم يتم بناء Web في هذه الخطوة (جاء لاحقًا في 01F).

### TASK 01C.4 — فصل Backend الاشتراكات والحصص
- الفرع: `feature/subscriptions-backend-quotas`
- Commit: `02ec76be971886d738c609aeab4889bc92127030` (`02ec76b`)، من `ceb488d`.
- 16 ملفًا: Migration `20261123100000_subscription_entitlements_quotas.sql`، اختبارات RLS/Schema/Quota، rollback/preflight، أربع ملفات staging، Edge Function `subscription-test-control`، تغييرات Worker وToolkit، واختبار Worker quota.
- الحصص Server-authoritative في التصميم. وجود Migration additive وحده لا يشغّل cutover؛ **ممنوع تشغيل `subscription_cutover` قبل دمج عميل Flutter والتحقق على Staging**.
- فحوص محلية PGlite/PostgreSQL simulated pgTAP: **17/17**؛ اختبارات Deno **10 ناجحة**.
- نتائج الأمان المحلية لا تمثل Hosted Supabase أو GoTrue أو PostgREST.

### TASK 01C.5 — فصل Backend الدفع
- الفرع: `feature/payment-backend-tap-play`
- Commit: `5a6c956`؛ الأب المباشر `02ec76b`.
- 22 ملفًا متأثرًا: 
  - `20261123120000_subscription_billing.sql`
  - `20261124100000_subscription_payment_channels.sql`
  - اختبارات Billing/Channels، ملفات rollback.
  - `subscription_ops_report.sql` و`subscription_production_verify.sql`.
  - وظائف `subscription-billing/` و`subscription-webhooks/` مع وحدات Tap/Play/Events/Vault.
- تحقق محلي: Deno **49/49**، ملفات SQL **14/14**، فحوص Rollback/Ops **16/16**؛ فحص RLS وSECURITY DEFINER.
- اعتماد هذه التغييرات على Migration الحصص صريح. لا Tap sandbox، لا Play Console، ولا استضافة حقيقية.

### TASK 01C.6 — Flutter Subscriptions & Payments (قرار هندسي مهم)
- محاولة فصل Flutter Subscription Client *عن* الدفع توقفت **بلا تغيير**؛ لأن الـState/Controller/Router/UI اختلطت فعليًا مع Tap/Play، وفصلها كان سيستدعي إعادة تصميم وظيفي غير مصرح به.
- القرار الصحيح: **فرع واحد متماسك يجمع Flutter للاشتراكات والدفع**.
- الفرع: `feature/subscriptions-payments-flutter`.
- Commit الدمج `42bd6e5`: أُضيف Web Foundation `53c313b` إلى سلسلة Backend الدفع `5a6c956` مع المحافظة على التاريخ.
- Commit `f7d2ffa`: أضاف **79 ملفًا** من خدمات/حالة/شاشات/checkout/translation/tests/`pubspec`/routing من WIP؛ شجرتا `lib/`, `test/`, `web/`, `pubspec.*` طابقتا WIP.
- فحوص موجهة: 2,032 اختبارًا ناجحًا، 13 skipped، وفشل Hive/Windows file-lock متقطع واحد ثم نجح اختبار الملف منفردًا **27/27**؛ Analyzer بلا errors/warnings. لم يتضمن هذا اختبار Sandbox/Hosted.

### TASK 01C.7 — Final Reconciliation (قراءة فقط)
- تم فحص **147 مسارًا** مقارنةً بفرع WIP. **144** مسارًا محفوظة بايتًا ببايت في الفروع المتخصصة، ولم يفقد أي كود؛ بقي مؤقتًا:
  1. `deno.lock` — مُولّد/شاذ، رُشِّح للاستبعاد.
  2. `docs/CURRENT_CHECKPOINT.md` — أقسام تاريخية زائدة.
  3. `docs/SUBSCRIPTION_PRODUCTION_RUNBOOK.md` — للتوثيق.
- لم تُفقد الأجزاء الجزئية من `main.dart`؛ تم حفظ كل Web/subscription/payment hunks.
- الفرق بين التغييرات الأصلية والفروع المتخصصة كان متوقعًا ولم يستدْعِ نقل كود إضافي.
- تقرير آخر يُظهر 4 Stashes سليمة، وتعديل macOS المولّد غير ملتزم به.

### TASK 01D.1 — تنظيف سجلات/IDE
- الفرع: `chore/repo-cleanup`
- Commit: `57d0c5e` من `ceb488d`.
- إزالة 6 ملفات متتبعة من فرع التنظيف فقط:
  - `pubget-verbose.txt`
  - `pubget-verbose2.txt`
  - `supabase-start-debug.txt`
  - `test.dart` (الجذر، فارغ)
  - `broker_wallet.iml`
  - `android/realtig_android.iml`
- تحديث `.gitignore`: `*.iml` و`/pubget-verbose*.txt` و`/supabase-start-debug*.txt`. لم تُمس وظائف التطبيق.
- السجلات القديمة تبقى قابلة للاسترجاع من تاريخ Git.

### TASK 01D.2 — إزالة اعتماديات Node غير المستخدمة
- الفرع: `chore/repo-cleanup-node-deps`
- Commit: `27869bb` فوق `57d0c5e`.
- إزالة `next` و`react` و`react-dom` من `package.json` الجذر وتحديث `package-lock.json` المتوافق؛ **892 سطرًا محذوفًا** بحسب التقرير.
- إبقاء `supabase` CLI devDependency **^2.115.0**.
- اختبارات npm Offline (`npm ls`, `npm ci --dry-run --offline`) ناجحة؛ لم تُمس حزم Cloudflare Worker المستقلة.
- بقي `.next/` في `.gitignore` دون أثر وظيفي؛ لم يُفتح عمل إضافي لحذف سطر واحد.

### TASK 01D.3 — ملفات Dart ميتة وأيقونات مشاركة مكررة
- الفرع: `chore/repo-cleanup-dead-code-assets`
- Commit: `8012e84` فوق `27869bb`.
- حذف 5 ملفات Dart فارغة أو معلقة بالكامل:
  - `lib/src/repositories/favorites_repository.dart`
  - `lib/src/viewmodels/DetailScreens/offers_details_viewmodel.dart`
  - `lib/src/viewmodels/toolkit_list_viewmodel.dart`
  - `lib/src/common/widgets/fast_network_image.dart`
  - `lib/src/common/widgets/optimized_video_player.dart`
- حذف 7 SVG مكررة byte-identical:
  `AirDrop-Share.svg`, `Facebook-Share.svg`, `Gmail-Share.svg`, `Instagram-Share.svg`, `Linkedin-Share.svg`, `Messenger-Share.svg`, `WhatsApp-Share.svg` من `assets/icons/`.
- إبقاء ملفات `assets/images/*-Share.png` المستخدمة في المشاركة.
- 1,245 اختبارًا ناجحًا، Analyzer مماثل للأساس (85 infos، بلا errors/warnings).

### TASK 01D.4 — الخطوط والأصول المكررة
- الفرع: `chore/repo-cleanup-assets`
- Commit: `29cfa57` فوق `8012e84`.
- إزالة 83 ملف خط متطابقًا بايتًا في مجلدي:
  - `assets/fonts/Noto_Sans_Bold/`
  - `assets/fonts/Noto_Naskh_Arabic_Bold/`
- تحديث مسارات عائلتي `NotoSansBold` و`NotoNaskhArabicBold` في `pubspec.yaml` لتشير إلى نفس ملفات الخطوط الأصلية المتبقية، **دون تغيير أسماء العائلات أو الأوزان أو أشكال الحروف**.
- حذف `assets/icons/whatsapp1.svg` الزائد؛ إبقاء `WhatsApp-chat.svg`.
- وفر حسب التقرير **49.09 MiB** من ملفات المصدر في نسخة العمل، وليس بالضرورة من تاريخ Git. تقدير تخفيض الحزمة ~2.37 MB للخطوط زائد ما يتعلق بالأيقونة، **وليس مقارنة build مثبتة**.
- 3,615 اختبارًا ناجحًا، Analyzer بلا أخطاء وتحذيرات جديدة.
- **مُستبعد عمدًا:** خطوط static غير متطابقة، تراخيص OFL، أيقونات الميزات المستقبلية، `X-Share.svg`، وFirebase.

### TASK 01D.5 — معالجة اختلاف حالة الأحرف في Dart Imports
- الفرع: `fix/import-path-casing`
- Commit: `6951b29` فوق `29cfa57`.
- إصلاح **499 Import** في **162 ملفًا** (498 `src/Views/`→`src/views/` وImport نسبي واحد)، وتحديث اختبارات guard وتعليقات مرتبطة فقط.
- فحص على NTFS حساس لحالة الأحرف:
  - **قبل الإصلاح:** 499 `uri_does_not_exist` و2,683 خطأ إجمالي متسلسل.
  - **بعد الإصلاح:** 0 errors، 0 warnings، 85 infos.
  - **3,241 اختبارًا ناجحًا** على 92 ملف اختبار.
- بُني إصلاح المسارات الستة الجديدة في SubscriptionPlan ومسارات `File()` في اختبارَي Auth لاحقًا في 01F.
- لم تحدث إعادة تسمية مجلدات أو تعديل منطق وظيفي.

### TASK 01E — تنظيم مستندات المشروع وتعليمات AI
- الفرع: `docs/project-context-refresh`
- Commit: `46e931f` فوق `6951b29`.
- ملف الحالة النشط `docs/CURRENT_CHECKPOINT.md` صار **131 سطرًا** بعد أن كان يزيد على 18 ألفًا.
- حفظ نسخة التاريخ الكاملة (بما فيها إضافات WIP) **مطابقة بايتًا** داخل:
  `docs/archive/CURRENT_CHECKPOINT_HISTORY_TO_2026-11-27.md` (18,323 سطرًا).
- إضافة `docs/README.md` لفهرس الوثائق و`docs/archive/README.md` لفهرس الأرشيف.
- استعادة/حفظ `docs/SUBSCRIPTION_PRODUCTION_RUNBOOK.md` و`docs/PRODUCTION_DATABASE_BACKUP_RUNBOOK.md` من WIP.
- تحديث `AGENTS.md`, `CLAUDE.md`, `docs/PROJECT_STATE.md`, `docs/DECISIONS.md` لتصحيح القرارات القديمة مثل RevenueCat/Firebase وحالة Phone Auth، مع **تعليم** التاريخ القديم بدل حذفه.
- تحديث رابط مرجعي واحد في Performance Tracker. التحقق من روابط الأرشيف والـblob hashes ناجح.
- مستندات المصدر تميز CODE/LOCAL_TESTED/HOSTED_VERIFIED/DEVICE_VERIFIED/PRODUCTION_READY.

### TASK 01F — دمج جميع الأعمال على فرع موحد
- الفرع: `integration/broker-wallet-consolidated`.
- **الأساس:** `46e931f`، ثم:
  1. `a3f96b3`: Merge فرع Flutter `f7d2ffa` (ويحمل Backend الحصص والدفع وأساس Web).
  2. `a2e182f`: تصحيح 6 imports إضافية و3 مسارات `File()` في اختبارَي Auth.
  3. `8e37a90`: Merge فرع Store Compliance `950bb2b`.
  4. `1875d91`: Merge فرع Backup Tooling `b8917a8`.
  5. `1ca452d`: إصلاح اختبار guard توثيق Signature S4 كي يقرأ القسم المنقول إلى `docs/archive`.
  6. `2cf3602`: سجل التكامل `docs/INTEGRATION_01F_2026-11-28.md` وتحديث checkpoint والفهرس.
- التعارضات في 4 ملفات كانت Imports فقط؛ تم الحفاظ على حالة الأحرف الصحيحة، دون إسقاط كود checkout أو Web.
- مقارنة النتيجة مع WIP لم تجد كودًا مفقودًا؛ **الفروق مقصودة** بسبب التنظيف و`deno.lock` المستبعد والأرشفة وتصحيح Imports.
- فحص Git references وStashes نجح. لم تُطبّق أي Migrations مستضافة.

### TASK 01F.1 — إثبات بناء Android على النسخة المدمجة
- الفرع: `fix/android-build-readiness` من `2cf3602`.
- لم يتطلب الكود تعديلًا، لذلك **لم يُنشأ Commit وظيفي**.
- جرى بناء `flutter build apk --release` في export معزول للكود المدمج داخل مسار يتعرف عليه Compliance Hook، دون تجاوز الحارس. **نجح**.
- APK بحجم **139.4 MB**، موقّع **بتوقيع DEBUG فقط** (ليس للنشر)، Package `com.nmodigital.brokerwallet`، `targetSdk=36`، `minSdk=24`.
- تحققت خصائص Google Play Billing **9.1.0**، `com.android.vending.BILLING`، عدم وجود إذن `MANAGE_EXTERNAL_STORAGE`، ومحاذاة 16 KB.
- مشكلة Compliance Hook السابقة كانت تفحص checkout قديمًا، مع false positives من ملفات gitignored. فحص Android على export المدمج: **0 critical**؛ ظلت **7 high و3 medium** غير مصنفة تفصيليًا في هذه المهمة.
- Commit توثيق النتيجة: `8feca38` فوق `2cf3602`؛ الملفان:
  `docs/CURRENT_CHECKPOINT.md`, `docs/INTEGRATION_01F_2026-11-28.md`.
- **لا يثبت:** إنتاج AAB بتوقيع رفع رسمي، شراء Play حقيقي، نجاح iOS build، real device، أو public-release flags.

### TASK 01G — إغلاق المستودع والتسليم
- الفرع: `chore/task01-final-handoff`.
- Commit: `f01bcc9` فوق `8feca38`؛ **توثيق فقط**:
  - `docs/TASK_01_FINAL_HANDOFF.md`
  - `docs/CURRENT_CHECKPOINT.md`
  - `docs/README.md`
- `git fsck` نجح بحسب Claude. WIP محفوظ والفروع والمراجع والـ4 Stashes محفوظة.
- **رفع الفرع النهائي إلى GitHub فشل بـ HTTP 403**: بيانات Windows Git تستخدم الحساب `nmodigital` الذي لم يكن يملك write على `marko-xr/broker-wallet-main`. لم يُرفع `f01bcc9` حتى آخر تقرير.
- `main` لم يُدمج أو يُعدّل ولم يحدث Deploy.
- كشف ملف كلمة مرور نصي خارجي ونسخة scratch repository غير مشفرة؛ **لم يُحذف أي منهما لأن الموافقة لم تصدر**. هذه متابعة أمنية منفصلة عن اكتمال Git تنظيميًا.

---

## 4. خريطة الفروع والـCommits — المرجع النهائي

| الفرع / الدور | HEAD المعروف | أصل الفرع / الاعتماد | محتوى الفرع |
|---|---|---|---|
| `phone-auth-implementation` | `ceb488d` | الأساس التاريخي | Phone Model X/OTP كود، غير مفعّل مستضافًا |
| `feature/subscriptions-profile-ui` | `ceb488d` | نفس الأساس | فرع WIP الأصلي قبل الحفظ؛ ليس مرجعًا للمهام الجديدة |
| `backup/subscriptions-payments-web-wip` | `2118fea` | `ceb488d` | جميع التغييرات قبل التنظيف (147 ملفًا)؛ محفوظ للرجوع |
| `chore/store-compliance-targetsdk36` | `950bb2b` | `ceb488d` | 4 ملفات Android/iOS |
| `ops/production-backup-tooling` | `b8917a8` | `ceb488d` | 5 ملفات backup/scripts/runbook |
| `feature/flutter-web-foundation` | `53c313b` | `ceb488d` | أساس Web/Maps/HTTP/PWA |
| `feature/subscriptions-backend-quotas` | `02ec76b` | `ceb488d` | DB entitlements/quota/Worker |
| `feature/payment-backend-tap-play` | `5a6c956` | `02ec76b` | Billing DB/Edge Functions/Tests |
| `feature/subscriptions-payments-flutter` | `f7d2ffa` | `5a6c956` + Merge `53c313b` | Flutter Subscription+Payment+Web Foundation |
| `chore/repo-cleanup` | `57d0c5e` | `ceb488d` | Logs/IDE files/.gitignore |
| `chore/repo-cleanup-node-deps` | `27869bb` | `57d0c5e` | إزالة React/Next |
| `chore/repo-cleanup-dead-code-assets` | `8012e84` | `27869bb` | 5 Dart + 7 SVG |
| `chore/repo-cleanup-assets` | `29cfa57` | `8012e84` | 83 font duplicate + icon |
| `fix/import-path-casing` | `6951b29` | `29cfa57` | 499 import fix |
| `docs/project-context-refresh` | `46e931f` | `6951b29` | Docs/AI refresh، ثم أساس الدمج |
| `integration/broker-wallet-consolidated` | `2cf3602` | `46e931f` + Merge جميع الأعمال | كود موحد محليًا اجتاز Web/Flutter/SQL/Worker |
| `fix/android-build-readiness` | `8feca38` | `2cf3602` | الكود نفسه + توثيق Android local build |
| `chore/task01-final-handoff` | `f01bcc9` | `8feca38` | **آخر مرجع موحد للتطوير المقبل** + وثيقة التسليم |

**فروع تاريخية مستقلة تستلزم المحافظة:** `notifications-implementation`, `ios-notifications-implementation`, `perf/phase-1-startup-baseline`, `iOS-branch`, `backend-implementation`, `update-some-issues`, `main`, `origin/update-app-icon` وغيرها. لم تُحذف أو تُعدّل في TASK 01 بحسب تقارير Claude. لا تفترض أن `update-app-icon` مُدمج: ذكر التقرير أنه commit منفصل غير مدموج.

### شجرة الاعتمادية المختصرة

```text
ceb488d  phone-auth-implementation
├── 2118fea  backup/subscriptions-payments-web-wip [preserve]
├── 950bb2b  store compliance ---------------┐
├── b8917a8  backup tooling -----------------┤
├── 53c313b  web foundation -----------┐     │
├── 02ec76b  subscription backend     │     │
│   └── 5a6c956 payment backend       │     │
│       └── 42bd6e5 [merges web] <----┘     │
│           └── f7d2ffa flutter client ----┤
└── 57d0c5e repo cleanup                    │
    └── 27869bb node deps                   │
        └── 8012e84 dead code               │
            └── 29cfa57 assets              │
                └── 6951b29 casing          │
                    └── 46e931f docs        │
                        └── 01F merges <----┘
                            └── 2cf3602 integrated
                                └── 8feca38 Android build docs
                                    └── f01bcc9 final handoff
```

**سؤال أساسي: هل كل فرع يحتوي كل التغييرات؟** **لا.** كل فرع متخصص يحتوي فقط ما أُنشئ فيه وما يرثه من آبائه. فرع `feature/subscriptions-payments-flutter` يرث Backend الحصص والدفع وWeb، لكنه لا يرث تنظيف المستودع ولا Store Compliance ولا توثيق 01E. **فقط سلسلة الدمج المنتهية بـ `f01bcc9` تحتوي الكود الموحد + التنظيف + التوثيق** حسب نتائج المصالحة. فرع WIP يحفظ النسخة القديمة الخام قبل التنظيف وليس أساس عمل جديد.

---

## 5. جدول التحقق النهائي — ما اختُبر وما لم يُختبر

| الفحص | الدليل المُبلّغ عنه | الحالة الدقيقة |
|---|---|---|
| Flutter analyze على التكامل (lib/test/integration_test) | 0 errors، 0 warnings، 82 infos | LOCAL_TESTED |
| Flutter suite كاملة في 01F | 8,489 pass، 13 skipped، فشل واحد لحارس Docs القديم | **ليست نتيجة Pass كاملة في التشغيل الأول** |
| إعادة حارس Docs مع اختبارَي Auth | 60/60 pass بعد إصلاح `1ca452d` | LOCAL_TESTED؛ **لم تُعَد suite كاملة بعد الإصلاح** |
| Deno | 67/67 | LOCAL_TESTED |
| Cloudflare Worker | 372/372 | LOCAL_TESTED |
| PostgreSQL SQL محلي | 14/14 ملفًا، 312 فحصًا، و36/36 mutants | LOCAL_TESTED؛ ليس Supabase hosted |
| `flutter build web --release` | Build PASS | LOCAL_TESTED؛ لا يعني أن الويب المنشور يعمل |
| `flutter build apk --release` | Build PASS، 139.4 MB، debug-signed | LOCAL_TESTED؛ ليس AAB متجر |
| Android 16 KB alignment | PASS | LOCAL_TESTED |
| Google Play Billing native integration | Billing 9.1.0 وإذن BILLING وأصناف SDK داخل APK | PACKAGE VERIFIED ONLY؛ لا شراء حقيقي |
| Android release public flags | لم تُختبر | PENDING |
| Android device | لم يُختبر | PENDING |
| iOS build/real-device | لم يُختبر | PENDING |
| Google/Apple sign-in real provider login | غير مثبت | PENDING |
| Phone OTP real SMS/UAE + hosted config | غير مثبت | PENDING |
| Push APNs/FCM iPhone | غير مكتمل | PENDING |
| Tap/Play sandbox payments | غير مختبر | PENDING |
| Supabase subscription migrations/Edge Functions/Worker hosted | غير منشورة حسب التقرير | PENDING |
| Database full restore | Encrypted dump validated؛ full isolated restore not verified | PARTIALLY VERIFIED |
| Remote `f01bcc9` published | 403 عند push | PENDING |

### ملاحظات حول أرقام الاختبارات
لا يجوز جمع النتائج المرحلية (396، 1,245، 3,241، 3,615...) واعتبارها اختبارات مستقلة كلها؛ هناك تداخل كبير بين مجموعات الاختبار. أحدث تحقق أشمل هو 01F، مع إعادة مركزة للاختبار الوحيد الفاشل.

---

## 6. تغييرات التنفيذ الموجودة الآن في الكود الموحد

### Authentication (موجود من Phone Auth السابق)
- Supabase canonical identity وملف `profiles`، Email Sign-up/Sign-in، نظام Phone Model X/OTP على مستوى الكود حسب تقارير Phone Auth.
- `PHONE_AUTH_ENABLED=false` وقت التدقيق؛ migrations الهاتف الثلاث من 2026-11-22 لم تكن مطبقة على production. لا تفعّلها ضمن TASK 02 دون خطة بيئة مستقلة واعتماد مالك.
- Google وApple login/sign-up **ليس لهما دليل تحقق حقيقي في التقارير الحديثة**؛ هذا هدف TASK 02، لا تُصنّفهما Done.

### Notifications
- فروع وتوثيق FCM/Edge Function موجودة، Firebase Messaging يجب إبقاؤه. APNs/Apple credentials/تجارب iPhone لم تكتمل.
- عدم إزالة Firebase Core/FCM لمجرد وجود ملفات Firebase Legacy.

### Subscriptions & quotas
- Backend: Entitlements، limits، RLS، quotas، migration، staging test mode وCloudflare Worker enforcement.
- Flutter: state/controller، اشتراك Free/Plus وProfile وplan screens، checkout/restore/manage/billing، quota bridge والرسائل والترجمات.
- إغلاق cutover والـhosted acceptance غير مثبت؛ لا تعوّل على الواجهة أو نجاح SQL المحلي لإثبات الحق بالاشتراك.

### Payments
- Tap web checkout/card host، provider event/webhooks، Google Play purchase SDK، billing routes، sync وops/rollback.
- Model الدفع والحصص متداخلان في عميل Flutter عمدًا؛ **لا تقسّمهما في Git قسرًا**.
- سياسات Apple App Store وGoogle Play (طرق الدفع البديلة في الإمارات)، Tap credentials/Save Card/recurring، ومراجعة TRN/VAT والـwebhooks: لم يُثبت استيفاؤها.

### Flutter Web
- Web-safe HTTP، conditional IO، Maps loader، route handling وpayment return، PWA icons.
- بناء Web release ناجح محليًا؛ النسخة المستضافة `app.brokerwallet.ae` لا تزال لها مشكلات تشغيل فعلية، وتحتاج TASK 06.

### Store Compliance
- targetSdk 36، PrivacyInfo.xcprivacy، native billing، Android 16 KB ELF alignment.
- R8 غير مفعّل، App Links/Universal Links، R8/Gradle/Kotlin updates، signing/AAB، iOS privacy/encryption/App Review لا تزال ضمن TASK 07 أو المهمات المرتبطة.

### Documentation
- `docs/CURRENT_CHECKPOINT.md` مختصر؛ التاريخ القديم في `docs/archive/`.
- `docs/SUBSCRIPTION_PRODUCTION_RUNBOOK.md` و`docs/PRODUCTION_DATABASE_BACKUP_RUNBOOK.md` محفوظان.
- `docs/INTEGRATION_01F_2026-11-28.md` يسجل التكامل؛ `docs/TASK_01_FINAL_HANDOFF.md` يسجل الإغلاق.
- `AGENTS.md`, `CLAUDE.md` محدثان لسياسة الوكلاء واللغتين والاحتفاظ بالتاريخ.

---

## 7. المخاطر المفتوحة والتبعات — لا تعالج ضمن TASK 02A بغير تصريح

### Git والاسترجاع المحلي
- الفرع النهائي `chore/task01-final-handoff` عند `f01bcc9` **محلي عند آخر تقرير**. فشل push بسبب `403` لحساب `nmodigital` دون write على `marko-xr/broker-wallet-main`. إذا رفع المالك الفرع عبر حساب مخوّل، أثبت نجاحه بـ `git ls-remote --heads origin chore/task01-final-handoff` أو GitHub Desktop.
- الـcheckout الرئيسي بقي `docs/project-context-refresh` `46e931f` في آخر تقرير؛ لا تفترض أن checkout يطابق الفرع النهائي.
- ملف `macos/Flutter/GeneratedPluginRegistrant.swift` ما زال معدلًا خارج Commit (أسطر Flutter/Firebase Messaging مولّدة). **لا تستعمل discard/clean/reset** عليه تلقائيًا.
- أربعة Stashes تاريخية محفوظة. لا تطبق `stash@{2}` بلا مراجعة لأنه يحمل حذفًا واسعًا لCheckpoint قديم.
- `update-app-icon` خارج سلسلة الدمج، وقد يحتاج قرارًا مستقلًا عند تحسين App Store listing/الأيقونات.

### أمان الملفات المحلية — متابعة منفصلة
- يوجد **ملف نصي قد يحتوي عبارة مرور النسخة الاحتياطية** ضمن Downloads. لا تنشر اسمه/مساره الكامل، ولا تفتح أو تطبع محتواه. تحقّق من وجود كلمة المرور الصحيحة في مدير كلمات المرور قبل إزالته بموافقة المالك.
- نسخة قديمة غير مشفّرة من Git/scratch تحت `%TEMP%\claude\...` (ذكر سابقًا ~225 MB ثم ~76 MB في الفحص الأخير). فُحصت وتبيّن أنها غير مطلوبة بعد الحفظ، لكن **لم تُحذف** دون الموافقة. قد تحتوي ملفات Supabase/Cloudflare المحلية.
- مجلد Build مؤقت `build/_01f1/` حوالي 2.3 GB داخل `.gitignore`، يتضمن APK debug ونتائج export. يمكن تنظيفه لاحقًا بموافقة واضحة، ولا يعد نسخة احتياطية.
- النسخة الاحتياطية المشفرة لقاعدة Production على `F:` منفصلة ويجب الحفاظ عليها. لا توجد استعادة فعلية معزولة مؤكدة. ثلاث Triggers `auth.users` وثلاث pg_cron schedules غير مضمّنة في dump الأساسي؛ تعريفاتها ضمن repository migrations/deploy scripts، وتحتاج recovery runbook عند الاستعادة.

### Hosted/production
- لا يفترض أن Subscription migrations وEdge Functions وWorkers الجديدة منشورة في Production أو Staging.
- كان Staging وProduction يتشاركان مشروع Supabase بحسب السجلات السابقة؛ يحتاج فصلًا أو خطة عزل قبل اختبارات خطرة.
- لا تعمل `supabase db push` عشوائيًا؛ قد يدفع ثلاث migrations Phone Auth غير مطبقة قبل Migrations الاشتراكات.
- لا تخزّن service_role، Google OAuth client secrets، Apple keys أو SMS credentials في Git.

### التوافق والجودة
- على Android integrated: 0 critical في scanner الخاص بالبناء، مع 7 high و3 medium لم تُراجع كليًا. تحذير Apple مستقل يفحص `supabase/config.toml:101` وهو إعداد Studio محلي؛ لا تتجاوزه ولا تستنتج أنه يسرب للإصدار.
- ستة مسارات Assets ناقصة سابقًا منذ `ceb488d` (ليست ناتجة عن الدمج). أصل 12 مكتبة كانت مستوردة بتهجئتين وتم توحيدها؛ حافظ على case-correct paths.
- Android `armeabi-v7a` ظهر في APK رغم `abiFilters`؛ الحجم كبير؛ تحسين لاحق بعد إثبات الجودة لا ضمن Auth.
- Triggers وOTP وسياسة الحساب والجلسة الواحدة حساسة: أي تعديل Auth يجب أن يحترم Single Active Device (SAD) والتشفير والـRLS.

---

## 8. طريقة عمل Git من TASK 02 إلى TASK 07 — تعليمات تشغيل معتمدة

### 8.1 أساس كل مهمة
**لا نبدأ مجددًا من `ceb488d`** لمجرد أنه آخر Phone Auth commit؛ هذا كان أصل *فصل WIP* فقط. القاعدة الجديدة:

- نقطة البداية الحالية: **`chore/task01-final-handoff` / `f01bcc9`**، بشرط أن يتحقق Claude من موجوديتها وتطابقها قبل إنشاء الفرع.
- إن كانت المهمة الثانية **تعتمد** على الأولى (مثل Apple workflow على shared auth service عُدّل في Google)، فأساسها هو **آخر فرع Auth تم اعتماده ودمجه في integration**، لا commit أقدم يؤدي إلى تكرار العمل.
- إذا كانت الميزة مستقلة تمامًا، يمكن إنشاء الفرع من latest approved integration baseline، وليس من WIP.
- لا تُنشأ فروع متخصصة متفرقة تعتمد على نسخ قديمة بعد بدء TASK 02؛ مرجع integration يُحدّث بعد قبول كل مهمة دون العبث بتاريخ الفروع السابقة.

### 8.2 بداية كل محادثة Claude
1. افتح Chat جديدًا في نفس مجلد Git Repo.
2. ألصق Prompt الخاص بالمهمة + مرجع `docs/TASK_01_COMPLETE_REFERENCE_AND_TASK_02_PLAN.md` + `AGENTS.md`, `CLAUDE.md`, `docs/CURRENT_CHECKPOINT.md`، ثم المستند المتخصص فقط (مثلاً `PHONE_ACCOUNT_SECURITY_DESIGN.md`).
3. اطلب فحص read-only: `git status --short`, `git branch --show-current`, `git rev-parse <base>`, `git stash list`، والتحقق من `f01bcc9` ثم إنشاء فرع المهمة.
4. **لا تبدّل checkout إن كان ذلك سيؤدي إلى ضياع registrant**؛ استخدم أسلوبًا غير مدمر، ويمكن اختبار الشيفرة على Git archive. إذا كان التشغيل على جهاز يتطلب checkout، فليطلب إذنًا محددًا قبل تبديل الفرع مع خطر حقيقي. لا worktrees حسب قواعد المستخدم.
5. يقرأ Claude ملفات الميزة فقط، ويفحص الكود الموجود قبل التنفيذ؛ لا يعيد بناء ما تم.
6. يجري تعديلًا وظيفيًا واحدًا، اختبارات مركّزة ذات صلة، وCommit محلي بعد التحقق وموافقة المستخدم وفق قواعد المشروع.

### 8.3 نهاية كل مهمة
- Deliverables محددة؛ قائمة ملفات التعديل؛ evidence موجه؛ هل يحتاج خطوة مالك (لوحات Google/Apple/Supabase)؛ لا أسرار في report.
- `git diff --check`، targeted `flutter analyze` و`flutter test` حسب الضرورة. Full suite فقط عند milestone integration أو اعتماد release.
- تقرير `DONE / NOW / NEXT / STOP` بالعربية مع **مستوى تحقق حقيقي**.
- بعد قبول المالك، يُدمج الفرع في آخر integration baseline بعملية مقصودة مع مراجعة التعارضات. لا squash/fixup عشوائي يفقد تاريخ التغييرات.
- تحقّق من الناتج داخل integration، ثم حدّث `CURRENT_CHECKPOINT` بأقل تعديل. بعدها يُستخدم Commit integration الأحدث كأساس للمهمة التالية.
- Publish/push بعد موافقة صريحة ومعالجة صلاحيات GitHub، **لا PR merge إلى main أو Production تلقائيًا**.
- لكل مهمة جديدة Agent Chat جديدة، مع إشارة قصيرة إلى آخر Commit ومخاطر/اعتماديات فقط.

### 8.4 ماذا لو تعذر الرفع إلى GitHub؟
- لا تحاول force push أو تغيير حساب Git مخزّن بلا موافقة.
- حافظ على Commit محليًا واعرض أن `origin` لا يحتويه.
- يمكن استخدام GitHub Desktop بالحساب المخوّل لـ Publish branch؛ ثم فحص الـhash.
- يوصى بوجود نسخة احتياطية مستقلة مشفرة عند الحاجة، لأن local Git وحده ليس حماية من فشل القرص.

### 8.5 فرع integration بعد كل Feature Task
- البداية الحالية المرجعية `f01bcc9` (موحّد).
- **خيار عملي:** يُنشئ Claude فرع مهمة مثل `feature/auth-google-signin` من المرجع، ويختبر ثم يلتزم بالـCommit. عند قبول المالك يُدمج هذا الفرع في خط integration الذي سيعتمده المالك لاحقًا (يمكن إبقاء نفس `chore/task01-final-handoff` كتاريخ مرجعي مجمّد وعدم تعديله).
- لا تُعد كتابة Commit 01F أو WIP أو فروع التنظيف. فروع 01C المتخصصة للتاريخ والمراجعة، لا تبدأ عليها Auth.
- بعد دمج Google في integration المُعتمد، تبدأ Apple من رأس integration المحدث، ثم Phone من الأحدث، مع مراعاة الاعتماديات والاختبارات.

---

## 9. خطة المراحل التالية 02–07 — ترتيب التنفيذ وليس ادعاء جاهزية

| المرحلة | النطاق / حزم العمل | شرط الانتهاء |
|---|---|---|
| **02 — Authentication** | Google Sign-in/up؛ Apple Sign-in/up؛ Phone OTP UAE، حسابات/روابط provider/session، اختبارات الأمن | واجهات تعمل، flows موثقة، تفعيل مزودين بإذن المالك، اختبارات جهاز/بيئة مناسبة، لا كشف أسرار |
| **03 — Notifications** | APNs + FCM iOS، Apple developer config، token lifecycle، background/foreground، push dispatch | Push على iPhone حقيقي بإعدادات مؤمنة وإثبات الاستلام |
| **04 — Subscriptions** | Free/Plus 5 lifetime creations لكل فئة، editing rules، RLS/entitlements، pay-through, cancellations، staging | تحقق quota/entitlement على Hosted Staging وMobile/Web؛ لا client bypass |
| **05 — Payments** | Tap Web، Google Play، webhook idempotency، renewals، restore، reconciliation، platform compliance | تجارب sandbox ومراجعة سياسات المنصات وعمل التدفقات كاملة |
| **06 — Flutter Web** | مشاكل الموقع المنشور، routing/deep-link، Maps key، dart:io guards، checkout، responsive، browser tests | Web يعمل على الاستضافة الفعلية والـbrowser، ليس Build فقط |
| **07 — Production Release** | iOS/Android signing، Privacy، Store listings، AAB/Xcode، legal، security/RLS، backups/restores، final device verification | جميع release blockers مغلقة بإثبات؛ نشر بعد موافقة صريحة |

### ترتيب TASK 02 المقترح — كل جزء في Chat/Branch منفصل
- **02A — Google Authentication:** فحص implementation الموجود أولًا، ثم إكمال Google Sign-in / Sign-up ضمن Supabase canonical identity؛ Android أولًا مع الحفاظ على iOS/Web paths دون كسرها. لا تغيير hosted بدون إذن.
- **02B — Apple Authentication:** Sign in with Apple على iOS، credential handling، account linking، nonce/redirect/privacy؛ استخدم أحدث baseline بعد اعتماد 02A.
- **02C — Phone Authentication:** تحقق من Model X وmigrations غير المطبقة، مورد SMS حقيقي في الإمارات، rate limits/expiry/account lifecycle، جهاز فعلي؛ **لا إعادة كتابة** ما تم في `ceb488d`.
- **02D — Authentication End-to-End:** حزمة اختبارات cross-method sign-in/signup/logout, account merge/linking, recovery, SAD, delete account، Android/iOS/Web في بيئات آمنة؛ regression focused.
- **مراجعة القبول:** بعد كل جزء المالك يجرب UI/Device إن أمكن. لا توضع علامة `PRODUCTION_READY` لأي مزود دون اختباره الحقيقي.

**أهمية حماية الهوية:** يجب تجنب إنشاء ملف مستخدم جديد مكرر عند تحويل وسيلة الدخول، وتجنب دمج حسابات مختلفة تلقائيًا لمجرد تطابق البريد/الهاتف، واستخدام Supabase Auth والـbackend للتحقق من الهوية، مع الحفاظ على SAD والـRLS.

---

## 10. TASK 02A — مواصفات أول Prompt والنتيجة المطلوبة

**المهمة الواحدة التالية:** Google Sign-In / Sign-Up (تطبيق Flutter وتكامل Supabase Auth)، دون إدخال Apple أو Phone أو subscriptions/purchases في نطاق التعديل.

**Git branch:** `feature/auth-google-signin`  
**Base:** `chore/task01-final-handoff` at `f01bcc9`  
**Target platforms:** ابدأ بتدفق Android مع المحافظة على سلامة Web/iOS، ودوّن أي إعدادات منصات أخرى مطلوبة؛ لا تعد بإتمام hosted/device حتى تتوافر بيانات الاعتماد والموافقة.

### Acceptance criteria
1. جرد موجز لحالة كود Google Auth الحالي ومصادقة Email/Phone، وتحديد ما ينقص فعلًا.
2. تنفيذ أو استكمال Sign-In وSign-Up بحساب Google عبر Supabase Auth وفق الـSDK المدعوم، مع معالجة أخطاء/إلغاء المستخدم/وقت الانتظار.
3. المحافظة على session/profile canonical identity، التحقق من منع account takeover والتكرار غير المقصود، وعدم كسر SAD أو logout/delete account.
4. الحفاظ على تصميم login/signup واللغتين وRTL/LTR دون تعديل UI غير مطلوب.
5. اختبارات مركزة ومسارات failure/logout/cancel، دون اختبارات كلية أو hosted calls تلقائية.
6. فحص إعدادات Google Cloud/Supabase/Android SHA/client IDs المطلوبة **دون طلب مفاتيح سرية داخل الشات**. قدم خطوات مالك لو كانت هناك إعدادات خارجية لازمة.
7. لا نشر أو db push أو Provider activation أو Push/Commit دون تفويض محدد؛ إن حالت الأسرار أو إعدادات المالك دون إثبات end-to-end، صنّف `CODE_READY / EXTERNAL_CONFIG_REQUIRED` بوضوح.
8. تقرير عربي `DONE / NOW / NEXT / STOP`.

---

## 11. ملفات مرجعية يُقرأ منها عند الحاجة — بدل قراءة الأرشيف كاملًا

| المرجع | متى يُقرأ |
|---|---|
| `AGENTS.md` / `CLAUDE.md` | قواعد Git والأمان والعمل مع Claude |
| `docs/CURRENT_CHECKPOINT.md` | الحالة الحالية المختصرة؛ تحديثها بعد المهمة |
| `docs/TASK_01_FINAL_HANDOFF.md` | ملخص إغلاق TASK 01 في الفرع الموحد |
| `docs/TASK_01_COMPLETE_REFERENCE_AND_TASK_02_PLAN.md` | هذا الملف، مرجع تكامل/folder/branch/تخطيط |
| `docs/INTEGRATION_01F_2026-11-28.md` | اختبارات وبناء التكامل وAPK |
| `docs/PHONE_ACCOUNT_SECURITY_DESIGN.md` أو المسار الفعلي بعد التحقق | نموذج Phone Model X وسلامة الحساب |
| `docs/NOTIFICATIONS_PRODUCTION_PLAN.md` | TASK 03 فقط |
| `docs/SUBSCRIPTION_PRODUCTION_RUNBOOK.md` | TASK 04 و05 |
| `docs/PRODUCTION_DATABASE_BACKUP_RUNBOOK.md` | النسخ/الاستعادة |
| `docs/DECISIONS.md` | القرارات المستمرة دون إعادة نقاش |
| `docs/archive/CURRENT_CHECKPOINT_HISTORY_TO_2026-11-27.md` | للمراجعة التاريخية عند الضرورة فقط |

لا يُعاد فتح ملفات marketing/pdf القديمة أثناء تحرير Auth دون سبب محدد.

---

## 12. حالة الإغلاق عند كتابة هذه الوثيقة

**DONE:** إنقاذ WIP في Git، فصل المزايا، تنظيف الملفات والأصول والاعتماديات، إصلاح imports، تنظيم الوثائق، دمج التطبيق، فحص Flutter/Deno/Worker/SQL المحلي، Web release build، Android debug-signed release APK build، وثيقة التسليم `f01bcc9`.

**NOW:** TASK 01 منجز من ناحية الكود والتنظيم **LOCAL_TESTED**؛ تأكيد نشر آخر فرع إلى GitHub ما زال مطلوبًا (403 حسب آخر تقرير). ملف المرجع هذا جاهز لوضعه في `docs/` ثم Commit مرجعي عند تفويض المالك، دون تغيير أي وظيفة.

**NEXT:** TASK 02A — Google Authentication، فرع `feature/auth-google-signin` من `f01bcc9` (أو أحدث baseline معتمد إذا وجد)، بمحادثة Claude جديدة.

**STOP:** لا نشر، ولا Supabase migrations، ولا Provider activation، ولا حذف نسخة احتياطية/ملف خارجي، ولا `main` merge، ولا تعديل Apple/Phone ضمن 02A دون موافقة صريحة. أي مفاتيح وكلمات مرور تبقى خارج Git وChat.


## 13. أوامر مرجعية آمنة للحصول على جرد Git الحرفي (READ-ONLY)

هذا السجل يضم **كل الأعمال والملفات المحددة في تقارير المهام**. لكنه ليس تفريغًا آليًا لكل واحد من المسارات الـ147، لأن المستودع الحالي على Windows لم يكن متصلًا بهذه المحادثة وقت إعداد الملف. للحصول على كشف مسار-بمسار غير قابل للالتباس من المصدر الأصلي، يمكن لـ Claude تشغيل الأوامر التالية **للقراءة فقط** في المشروع (ولا حاجة إلى إعادة التدقيق الكامل):

```bash
git status --short
git branch --show-current
git rev-parse f01bcc9
git diff --name-status ceb488d 2118fea
git diff --name-status ceb488d f01bcc9
git log --graph --decorate --oneline ceb488d..f01bcc9
git stash list
git ls-remote --heads origin chore/task01-final-handoff
```

- كشف WIP يبيّن الملفات الـ147 التي كانت محفوظة قبل التنظيف.
- كشف `f01bcc9` يبيّن بالضبط ما أُضيف أو حُذف أو عُدّل نهائيًا بالنسبة إلى Phone Auth baseline، ويشمل التوثيق.
- `ls-remote` يثبت حالة نشر الفرع النهائي؛ لا تعتبر خطأ 403 القديم دائمًا إذا نجح الرفع لاحقًا.
- **لا تغيّر أي ملف أو تاريخ Git عند تشغيل هذه الأوامر.** يمكن حفظ المخرجات في ملف أرشيف لاحقًا عند اعتماد المالك، مع تنقية أي مسارات محلية حساسة إن ظهرت.

## 14. ملحق — حالة الوثيقة (2 ديسمبر 2026)

- أُضيفت هذه الوثيقة إلى Git لأول مرة بتفويض المالك ضمن Commit المهمة **03A** على الفرع `feature/ui-ux-improvements` (المقطوع من أساس التطوير `9307f7b`). محتوى الأقسام 0–13 لم يتغير وبقي سجلًا تاريخيًا لـ TASK 01.
- الحالة الحية للمشروع (بما فيها 02A–02D و03A) تُقرأ من `docs/CURRENT_CHECKPOINT.md`، وتُقدَّم عليه عند أي تعارض مع ما ورد هنا.
- **TASK 03A باختصار:** إصلاح عدّاد «طلبات البيع» في شاشة الطلبات (كان دائمًا 0 لأن القيمة المخزنة `sell` والشاشة تبحث عن `sale`؛ الآن مفتاح الفلتر `sale` ويُحتسب `sell` و`sale` كبيع دون تغيير القيمة المخزنة)، وتوحيد نص زر Google إلى «Continue with Google» / «المتابعة باستخدام Google». المراجعة الأخيرة للبيع **لم تُشغَّل اختباراتها بعد** (يشغلها المالك)، و**لم يُتحقق منها على جهاز**.

---
**وثيقة مرجعية — نهاية TASK 01.**
