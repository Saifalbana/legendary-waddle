# LUMORA

تطبيق اجتماعي عربي قيد التطوير باستخدام Vite وCapacitor وSupabase، مع تجهيز تكامل الغرف الصوتية عبر LiveKit.

## الحالة الحالية

المستودع يحتوي على نموذج واجهات أولي، وأضيف إليه أساس قاعدة البيانات وسياسات صلاحيات أولية ودالة إصدار رمز LiveKit. هذا لا يعني أن التطبيق أصبح منتجاً مكتملاً أو جاهزاً للإطلاق؛ ما زالت هناك خدمات يجب إعدادها واختبارها وربطها.

## التقنية
- واجهة الويب: Vite.
- تطبيق Android: Capacitor.
- الهوية والبيانات: Supabase Auth وPostgres وRLS.
- الصوت: LiveKit عبر Supabase Edge Function.
- الوظائف الحساسة (الدفع، منح العملات، الهدايا، صلاحيات الإدارة): يجب أن تنفذ في الخادم فقط.

## قاعدة البيانات

ملفات قاعدة البيانات بالترتيب:
1. `supabase/migrations/202612120001_lumora_platform_foundation.sql` — الجداول الأساسية والمحافظ والأدوار وسياسات RLS.
2. `supabase/migrations/202612120002_lumora_room_security.sql` — عضوية مالك الغرفة ودوال إدارة الغرف والمقاعد والوكالات.
3. `supabase/migrations/202612120003_lumora_transactions_chat_games.sql` — المحادثات الخاصة وإرسال الهدايا بخصم ذري من الكونزات المدفوعة وإنشاء/الانضمام لجلسات الألعاب.
4. `supabase/migrations/202612120004_lumora_access_hardening.sql` — تشديد الصلاحيات وتسجيل المستخدمين وطلبات الصداقة.
5. `supabase/migrations/202612120005_seed_gift_catalog.sql` — هدايا البداية وأسعارها بالكونزات.

طبّق المايغريشن 001–017 بالترتيب الرقمي على مشروع Supabase تجريبي أولاً. لم تُطبّق هذه الملفات تلقائياً ولم يُثبت نجاحها على مشروع Supabase فعلي.

طبّق المايغريشن على مشروع Supabase تجريبي أولاً بعد مراجعة السياسات، ثم اختبرها بحسابات منفصلة قبل أي بيانات حقيقية.

## إعداد LiveKit

انشر الدالة: supabase/functions/livekit-token/index.ts

اضبط الأسرار في Supabase Functions: `LIVEKIT_API_KEY` و`LIVEKIT_API_SECRET` و`LIVEKIT_URL` و`APP_ORIGIN` (إلزامي، ويجب أن يطابق أصل التطبيق).

أضيفت واجهة عميل LiveKit في `src/platform.js` مع تحكم الميكروفون ومغادرة الغرفة؛ يلزم نشر الدالة وضبط الأسرار والتحقق من أذونات الميكروفون في Android قبل أن يعمل الاتصال.

يجب أن يرسل العميل معرف غرفة UUID موجودة بحالة live، وأن يكون المستخدم عضواً فيها قبل طلب الرمز. لا تضع مفتاح LiveKit السري أو Supabase service-role key في تطبيق الهاتف أو الواجهة.

## أنواع الأرصدة
- paid_coins: كونزات مدفوعة، لا تُمنح إلا بعد تحقق خادمي موثوق من الدفع.
- ludo_coins: رصيد مجاني مستقل للودو.
- domino_coins: رصيد مجاني مستقل للدومينو.

لا توجد تحويلات تلقائية بين هذه الأرصدة. دالة تعديل الرصيد مقيدة بدور service_role ولا ينبغي استدعاؤها من العميل.

## تدفقات موصولة حالياً
- إنشاء الغرف العامة وعرضها والانضمام إليها مع التحقق من عضوية الغرفة.
- اتصال LiveKit وتشغيل/إيقاف الميكروفون وفق صلاحية الرمز.
- إنشاء محادثة خاصة بين مستخدمين وإرسال رسائل نصية.
- تحميل كتالوج الهدايا وإرسال هدية بخصم خادمي من `paid_coins` فقط.
- إنشاء جلسات Ludo وDomino والانضمام إلى جلسة عبر RPC. هذه الجلسات ليست بعد محركات لعب كاملة أو مزامنة لحظية لحالة اللوحة.

## الاختبارات والبناء

`npm test` يشغّل اختبارات عقود أساسية. GitHub Actions مُعد لتشغيل الاختبارات وبناء الويب وAPK تجريبي عند دفع تغييرات فرع التطوير أو فتح طلب دمج. آخر تشغيل موثق رقم `49015531545` نجح في اختبارات العقود وبناء الويب ومزامنة Capacitor وبناء Android debug APK ورفع ملف APK. هذا لا يغني عن اختبارات قاعدة البيانات والأجهزة الحقيقية.

## إعداد Supabase وتشغيل الواجهة
1. انسخ `.env.example` إلى `.env.local`.
2. ضع `VITE_SUPABASE_URL` و`VITE_SUPABASE_PUBLISHABLE_KEY` من إعدادات مشروع Supabase. لا تستخدم service-role key في تطبيق العميل.
3. طبّق migrations 001–019 بالترتيب على مشروع Supabase تجريبي واختبر الصلاحيات قبل الإنتاج.

```sh
npm install
npm run dev
```

## ما لم يكتمل بعد
- بث LiveKit يحتاج إعداد الأسرار ونشر Edge Function واختبار أذونات الميكروفون والأجهزة الحقيقية.
- ألعاب Ludo وDomino وDice وRPS وSlot وMatch-3 وUno وChess تحتاج محركات لعب واختبارات مزامنة وحماية من الغش.
- الدردشة تحتاج رفع ملفات آمن، سياسات تخزين، إشعارات، ومزامنة لحظية.
- الهدايا والمتجر وVIP والمحافظ تحتاج معاملات خادمية ذرية، سجل تدقيق، وإجراءات استرداد.
- الدفع يحتاج مزوداً متاحاً في بلد التشغيل، webhook موثقاً، ومراجعة قانونية وتجارية.
- الوكالات وPK والبث والتقارير ومركز الإدارة تحتاج واجهات وخدمات واختبارات صلاحيات إضافية.
- لا توجد حتى الآن اختبارات شاملة أو مراجعة أمنية مستقلة أو APK إنتاجي موثق.

راجع docs/PRODUCTION_CHECKLIST.md قبل الإطلاق.

## Additional backend migrations

Apply these migrations after migration 005, in numeric order:

- `202612120006_lumora_gift_transaction_repair.sql`: replaces the initial gift-transfer function with valid PL/pgSQL and keeps gift debits atomic and limited to paid coins.
- `202612120007_lumora_social_graph.sql`: adds follows, blocks, follower counts, and authenticated social RPCs.
- `202612120008_lumora_ludo_engine.sql`: adds server-authoritative Ludo session start, dice rolls, token movement, captures, and win detection.
- `202612120009_lumora_block_enforcement_fix.sql`: applies block checks through a security-definer helper so message policies do not depend on another member's row visibility, and rejects blocked direct conversations.

The Ludo engine is an initial playable rules core; it still needs live multiplayer UI state rendering, complete edge-case validation, and real Supabase integration testing before production.

- `202612120010_lumora_domino_engine.sql`: adds a double-six Domino engine with private player hands, server-side tile placement, drawing, turn rotation, and blocked-game detection.
- `202612120011_lumora_reports_agencies_admin.sql`: adds reporting, agency workflows and moderation foundations.
- `202612120012_lumora_media_storage.sql`: adds avatar and private conversation media storage policies.
- `202612120013_lumora_pk_progression_payments.sql`: adds PK battle, XP and membership grant, and server-side payment-order primitives.
- `202612120014_lumora_domino_draw_validation.sql`: prevents drawing when a player can legally open the board with any tile.
- `202612120015_lumora_pk_settlement.sql`: adds service-role-only PK winner settlement based on server-recorded scores.

- `202612120011_lumora_reports_agencies_admin.sql`: adds user reports, staff-only report review, agency applications, staff approval, audit records, and a staff-only open-report queue.

The admin panel also exposes a staff-only pending-agency queue with approve/reject actions. Agency managers receive the agency-scoped manager role only after staff approval.

The Ludo panel now retrieves and displays the authoritative server state (seat, token positions, turn, dice and session status) through an authenticated player-only RPC.


## حالة البناء التجريبي

نجح GitHub Actions run `49026493587` على commit `4c168af`، بما في ذلك اختبارات العقود وبناء الويب وبناء Android debug APK ورفع artifact باسم `LUMORA-APK` على فرع `feature/lumora-platform-foundation`، وتم تنزيل artifact باسم `LUMORA-APK` والتحقق من احتوائه على `app-debug.apk`. هذه نسخة debug للتجربة وليست إصداراً إنتاجياً موقعاً. راجع `docs/PRODUCTION_CHECKLIST.md` لمعرفة ما تبقى قبل الإطلاق.


Migration 012 adds Supabase Storage buckets and policies for public avatars and private conversation media. Client helpers support validated image/audio uploads and expiring signed URLs. These changes still require applying and testing the migration in a staging Supabase project.


Migration 016 adds a staff-only wallet adjustment RPC and an admin panel to grant or deduct paid, Ludo, or Domino coins for any account (including hosts). Adjustments use the existing wallet ledger, require a reason, enforce idempotency, and write an audit-log entry. The target is selected by account UUID. This requires applying the migration to Supabase before the control becomes usable.

Migration 017 adds a staff-only account search by username or display name (up to 20 matches) so administrators can select the target account before adjusting its wallet.\n\nMigration 018 hardens new-user profile and wallet provisioning, sanitizing generated usernames and creating the three default wallet rows safely.\n\nMigration 019 restricts the block-check helper to the authenticated caller's own identity, preventing it from being used to probe another user's block relationships.


## إدارة أرصدة المستخدمين والمضيفين
تتضمن لوحة الإدارة بحثاً بالاسم أو اسم المستخدم، ثم منح أو خصم paid_coins أو ludo_coins أو domino_coins لأي حساب. يتطلب ذلك migrations 016 و017 ودور owner أو super_admin أو admin. كل تعديل يمر عبر دفتر المحفظة ويُسجل في audit_logs مع سبب العملية.


### Local database integration tests

The GitHub Actions workflow includes a separate local Supabase database job. It starts an isolated local stack, applies every SQL migration to a clean database, runs pgTAP schema/security assertions, and prints the local migration history. This validates migration compatibility against the Supabase local Postgres stack; it does not deploy or modify a hosted Supabase project. To run the same checks locally, install Docker and the Supabase CLI, then run `supabase init`, `supabase start`, `supabase db reset --local --no-seed`, and `supabase test db`.


## Hosted Supabase and LiveKit deployment

A manual-only GitHub Actions workflow is provided at `.github/workflows/deploy-livekit.yml`. It links only the Supabase project selected through repository secrets, configures the LiveKit secrets in Supabase Edge Functions, and deploys only `livekit-token`. It does not apply database migrations or deploy automatically on pushes.

Before running it, add these GitHub Actions repository secrets:

- `SUPABASE_ACCESS_TOKEN`: a Supabase personal access token with permission to manage the target project.
- `SUPABASE_PROJECT_REF`: the target Supabase project reference (use a staging project first).
- `LIVEKIT_API_KEY`, `LIVEKIT_API_SECRET`, `LIVEKIT_URL`: credentials from the LiveKit Cloud project; the URL must use `wss://`.
- `APP_ORIGIN`: the exact HTTPS origin serving the LUMORA app, without a trailing slash.

Never put these values in source code, chat messages, or a committed env file. The workflow deploys the Edge Function only. Database migrations must first be reviewed and tested against the selected hosted staging project with a backup and a deliberate database-change approval.
