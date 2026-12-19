# Polestar Farsi — انتشار روی CurseForge / CurseForge release guide

وضعیت: پروژهٔ CurseForge ساخته شد (Project ID 1886083، https://www.curseforge.com/wow/addons/polestar-farsi) با لوگو، توضیح دوزبانه و رابطه‌های Required → Polestar و Optional → WoWFA؛ هنوز فایلی آپلود/منتشر نشده و انتشار فقط با دستور صریح محمد. ریپوی گیت‌هاب `pvwvuow/polestar-farsi` هنوز ساخته نشده: ساختش با GitHub App دو بار 403 «Resource not accessible by integration» داد (آخرین بار 2026-12-19)؛ محمد باید ریپوی خالی عمومی `polestar-farsi` بسازد و Muse GitHub App را رویش فعال کند، بعد درخت آماده در یک اسنپ‌شات پوش می‌شود.

## وابستگی‌ها چطور کار می‌کند

- **Polestar پیش‌نیاز قطعی است.** پوشهٔ `PolestarFarsi` در TOC خود
  `Dependencies: Polestar` و پوشهٔ `Polestar_faIR`
  `Dependencies: Polestar` دارد (بستهٔ داده بدون
  بوت‌استرپ هم بار نمی‌شود).
  - روی CurseForge هنگام ساخت پروژه و آپلود فایل، رابطهٔ
    **Required Dependency → Polestar** را ثبت کن. با این کار اپ
    CurseForge هنگام نصب Polestar Farsi خودِ Polestar را هم خودکار
    نصب می‌کند و کاربر تک‌دانلود نمی‌ماند.
  - نصب دستی بدون Polestar: بازی در فهرست AddOns روی هر دو پوشه
    «Dependency missing» نشان می‌دهد و اصلاً بارشان نمی‌کند؛ پس هشدار
    داخل بازی ممکن نیست و همان پیام بازی هشدار است. این را در توضیح
    پروژه هم بنویس.
  - پوشه‌های ناقص Polestar (`Polestar_Language`، `Polestar_Guides`،
    `Polestar_Options`) هنگام ورود در چت هشدار داده می‌شوند.
- **WoWFA اختیاری است** (`OptionalDeps: WoWFA` در TOC بوت‌استرپ).
  روی CurseForge رابطهٔ **Optional Dependency → WoWFA** ثبت کن
  (اگر پروژه‌اش آنجاست)؛ آپلود خودکار اسلاگ `wowfarsi` را می‌فرستد،
  مگر اینکه variable ‏`CURSEFORGE_OPTIONAL_SLUGS` در ریپو اسلاگ
  دیگری بگوید. بدون WoWFA فارسی مستقل کار می‌کند و یک بار هنگام
  ورود گفته می‌شود؛ با WoWFA تنظیم اسم‌ها دوطرفه یکی است.
- `Polestar_faIR` نسخهٔ `dev` دارد (عمدی، برای هشدار mixed-install
  آپ‌استریم)؛ نسخهٔ واقعی در `X-PolestarFarsi-Version` و TOC پوشهٔ
  `PolestarFarsi` است و نسخهٔ فایل CurseForge همان است.

## تنظیمات فارسی داخل خود Polestar

تنظیمات Polestar > راه‌اندازی (Setup) > عمومی (General) > بخش
«فارسی — Polestar Farsi»، زیر انتخاب زبان:

- اسم NPCها: فارسی / فارسی + انگلیسی / انگلیسی
- اسم مناطق: فارسی / انگلیسی؛ اسم منطقه روی نقشهٔ بزرگ: سه‌حالته
- اسم کوئست‌ها، متن و هدف کوئست‌ها، اسم آبجکت‌ها، اسم اسپل‌ها،
  عنوان اسپل (سه‌حالته)، اسم کلاس‌ها، اصطلاح‌ها و مهارت‌ها
- دکمهٔ «راهنمای فارسی» و دستور `/pfa guide`

با WoWFA هر انتخاب دقیقاً مثل پنل خود WoWFA نوشته می‌شود
(`Room.Set`/`SetModule`/فیلدهای db + `F:Fire`)، پس تغییر اینجا در
WoWFA و تغییر در WoWFA اینجا دیده می‌شود و بدون ریلود روی Polestar
اعمال می‌شود. بدون WoWFA انتخاب‌ها در `PolestarFarsiDB.names`
ذخیره می‌شود. اسم آیتم‌ها همیشه انگلیسی است و عمداً در تنظیمات نیست.

## متن پیشنهادی توضیح پروژه (کپی نکن از Polestar؛ این متن خودمان است)

Polestar Farsi فارسی را به Polestar اضافه می‌کند: رابط کاربری و متن
راهنماهای لول‌آپ به فارسی، با فونت وزیرمتن و نمایش درست راست‌به‌چپ.
این یک افزونهٔ همراهِ جامعه است، نه بخشی از Polestar و وابسته به
Blizzard نیست.

پیش‌نیاز: خود Polestar (با همهٔ پوشه‌هایش) — با نصب از CurseForge
خودکار همراهش نصب می‌شود. WoWFA اختیاری است؛ اگر باشد، تنظیم اسم‌ها
(NPC، منطقه، کوئست، اسپل…) با WoWFA یکی می‌شود. تنظیمات فارسی داخل
خود Polestar است: Settings > Setup > General > فارسی. اسم آیتم‌ها
همیشه انگلیسی می‌ماند تا با اسم داخل بازی یکی باشد.

Polestar Farsi adds Persian (faIR) to Polestar: interface and leveling
guide texts in Persian, with the Vazirmatn font and correct RTL
display. A community companion, not part of Polestar and not affiliated
with Blizzard. Requires Polestar (installed automatically as a required
dependency on CurseForge). WoWFA is optional; with it, name settings
(NPC, zone, quest, spell…) stay in sync both ways. Farsi settings live
inside Polestar: Settings > Setup > General > فارسی. Item names always
stay English, matching the game.

## چک‌لیست انتشار

1. مخزن عمومی `pvwvuow/polestar-farsi` با GPL-3.0-only و لینکش در
   صفحهٔ CurseForge؛ اعتبار و لینک Polestar و نویسنده‌هایش و
   `THIRD_PARTY.md` سر جایش بماند.
2. نام/توضیح/آواتار متمایز و صریحاً غیررسمی (unofficial).
3. رابطه‌ها: Required → Polestar؛ Optional → WoWFA.
4. آپلود زیپ ساخته‌شده با `tools/build.py --zip` (فقط دو پوشهٔ
   `PolestarFarsi` و `Polestar_faIR` در ریشهٔ زیپ)؛ تست‌ها پاس.
5. بعد از انتشار، نصب تمیز با اپ CurseForge تست شود: فقط Polestar
   Farsi را نصب کن و ببین Polestar همراهش می‌آید و بخش فارسی در
   تنظیمات دیده می‌شود.

## انتشار خودکار / Automated release

- CI (`.github/workflows/ci.yml`): هر push روی main بیلد + تست + زیپ
  آزمایشی به‌عنوان artifact؛ هیچ ریلیزی منتشر نمی‌شود.
- ریلیز فقط با تگ `v<version>` هم‌نسخه با TOC
  (`.github/workflows/release.yml`): تست، ساخت زیپ، GitHub Release و
  آپلود CurseForge. بدون تگ هیچ انتشار عمومی نیست.
- برای فعال شدن آپلود CurseForge در ریپو این‌ها را ست کن:
  secret `CURSEFORGE_TOKEN` (توکن API از تنظیمات CurseForge)،
  variable `CURSEFORGE_PROJECT_ID=1886083` و
  variable `CURSEFORGE_GAME_VERSION_IDS` (آیدی‌های نسخه بازی Forever
  از API). اختیاری: variable `CURSEFORGE_RELEASE_TYPE`
  (`release`/`beta`/`alpha`؛ پیش‌فرض `beta`) و
  `CURSEFORGE_OPTIONAL_SLUGS` (پیش‌فرض `wowfarsi`). تا وقتی ست
  نشده‌اند آن مرحله با پیام واضح skip می‌شود؛ مقدار خراب
  (آیدی غیرعددی، releaseType ناشناخته) آپلود را با خطای واضح
  متوقف می‌کند. متن ریلیز گیت‌هاب و changelog کرس‌فورج فقط بخش
  همان نسخه از `RELEASE_NOTES.md` است، نه کل تاریخچه. قدم‌های
  شبکه‌ای (گرفتن فونت‌ها، نصب lupa، آپلود کرس‌فورج) روی خطای
  گذرا چند بار با فاصله تلاش دوباره می‌کنند.
- پروژهٔ CurseForge ساخته شده (1886083)؛ قدم‌های دستی باقی‌مانده:
  ساخت ریپوی گیت‌هاب + فعال‌کردن App، ست‌کردن secret/variableهای بالا
  (توکن را فقط محمد در تنظیمات ریپو می‌گذارد، هرگز در چت).
