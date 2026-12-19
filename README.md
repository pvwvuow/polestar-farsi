# Polestar Farsi — فارسی برای پول‌استار

افزونهٔ همراه (companion) برای [Polestar](https://github.com/Polestar-Guides/polestar)،
راهنمای لول‌آپ World of Warcraft: Forever. رابط کاربری و متن راهنماها را فارسی
(faIR) می‌کند، با فونت وزیرمتن (و فونت چت WoWFAChat برای خط‌های فارسی
چت) و شکل‌دهی درست حروف فارسی. فایل‌های خودِ Polestar دست نمی‌خورند.

A companion addon for [Polestar](https://github.com/Polestar-Guides/polestar),
the World of Warcraft: Forever leveling guide. It adds Persian (faIR) as a
language Polestar can show — interface and guide texts, the Vazirmatn font
(plus the merged WoWFAChat face for Persian chat lines), and Arabic-script
shaping — without modifying Polestar's own files.

**Supported version:** built and tested against **Polestar 0.5.0.3**
(Interface 16001, World of Warcraft: Forever). Other Polestar versions
are untested; because this pack patches Polestar's language/theme tables
at runtime, update it together with Polestar. The `Polestar_faIR` folder
shows version `dev` in its TOC on purpose — that is upstream's own
"unknown version" value, so Polestar's install check does not mistake
this independently versioned community pack for a mixed install; the
real version is in `X-PolestarFarsi-Version` and matches `PolestarFarsi`.

## دانلود / Download

- CurseForge: https://www.curseforge.com/wow/addons/polestar-farsi
  (Project ID 1886083؛ Polestar پیش‌نیاز است و با اپ CurseForge خودکار
  همراهش نصب می‌شود، WoWFA اختیاری است)
- سایت wowfarsi: https://wowfarsi.ir/addon.html#polestar-farsi
  (آخرین نسخه آنجا خودش از ریلیزهای همین ریپو خوانده می‌شود)

## نصب / Install

1. اول خودِ **Polestar** را نصب کن (با همهٔ پوشه‌هایش، از جمله
   `Polestar_Language` و `Polestar_Guides`).
   Install **Polestar** first, with all of its folders (including
   `Polestar_Language` and `Polestar_Guides`).
2. زیپ Polestar Farsi را باز کن و این دو پوشه را مستقیم کنار پوشه‌های
   Polestar در `Interface/AddOns` بگذار (نه داخل یک پوشهٔ اضافه) و در
   لیست AddOns هر دو را فعال کن. `README.md` و `LICENSE` و
   `THIRD_PARTY.md` داخل پوشهٔ `PolestarFarsi` هستند.
   Extract the Polestar Farsi zip and put these two folders directly
   beside Polestar's folders in `Interface/AddOns` (not nested inside
   another folder), then enable both in the AddOns list. `README.md`,
   `LICENSE` and `THIRD_PARTY.md` ship inside the `PolestarFarsi` folder:
   - `PolestarFarsi` — بوت‌استرپ: ثبت زبان، فونت‌ها، شکل‌دهی حروف
   - `Polestar_faIR` — بستهٔ دادهٔ فارسی (متن‌ها و نام‌ها)؛ خودِ Polestar
     آن را هنگام نیاز بار می‌کند، ولی باید فعال باشد.
3. وارد بازی شو. اگر زبان Polestar روی «دنبال کردن بازی» بود، فارسی خودش
   انتخاب می‌شود؛ یک بار `/reload` بزن تا همه‌جا اعمال شود.
   Log in. If Polestar's language was set to follow the game, Persian is
   selected for you; type `/reload` once to apply it everywhere.
   - اگر زبان دیگری انتخاب شده بود، دست نمی‌خورد: `/pfa fa` و بعد `/reload`.
     If another language was chosen it is left alone: `/pfa fa`, then `/reload`.
   - برگشت به انگلیسی: `/pfa en` و `/reload`. دنبال کردن زبان بازی: `/pfa game`.
     Back to English: `/pfa en`, then `/reload`. Follow the game: `/pfa game`.

## دستورها / Commands

`/pfa` یا `/polestarfarsi`:

| دستور | کار |
|---|---|
| `/pfa` یا `/pfa status` | وضعیت: حالت، زبان، بار شدن بستهٔ داده |
| `/pfa manual` | حالت پیش‌فرض (حالت ۳ WoWFA): متن اول در عرض رشته شکسته می‌شود، بعد حروف شکل می‌گیرند و ترتیب راست‌به‌چپ دستی چیده می‌شود |
| `/pfa shape` | حالت قدیمی: فقط شکل‌دهی حروف بدون چیدمان؛ در کلاینت فعلی متن برعکس دیده می‌شود و فقط برای مقایسه نگه داشته شده |
| `/pfa off` | خاموش کردن شکل‌دهی |
| `/pfa fa` / `/pfa en` / `/pfa game` | انتخاب زبان (با `/reload` اعمال می‌شود) |
| `/pfa guide` | راهنمای نصب و تنظیمات در چت |

## تنظیمات فارسی / Farsi settings

داخل خود Polestar: تنظیمات > راه‌اندازی > عمومی > بخش «فارسی —
Polestar Farsi» (زیر انتخاب زبان). اسم NPCها (فارسی / فارسی +
انگلیسی / انگلیسی)، اسم مناطق و اسم منطقه روی نقشهٔ بزرگ، اسم
کوئست‌ها و متن و هدف آن‌ها، اسم آبجکت‌ها، اسم و عنوان اسپل‌ها، اسم
کلاس‌ها و اصطلاح‌ها و مهارت‌ها همان‌جا تنظیم می‌شود. با WoWFA هر
انتخاب دقیقاً مثل پنل خود WoWFA نوشته می‌شود و دوطرفه یکی است؛ بدون
WoWFA انتخاب‌ها محلی ذخیره می‌شود. اسم آیتم‌ها همیشه انگلیسی است.

In Polestar itself: Settings > Setup > General > «فارسی — Polestar
Farsi», under Language. NPC names (Persian / Persian + English /
English), zone names and the world-map zone label, quest names and
quest text/objectives, object names, spell names and title, class
names, terms and skills. With WoWFA every choice is written exactly
as WoWFA's own panel writes it, in sync both ways; without WoWFA the
choices are kept locally. Item names always stay English.

پیش‌نیاز قطعی خود Polestar است (`Dependencies: Polestar` در TOC
بوت‌استرپ و `Dependencies: Polestar` در TOC بستهٔ
داده، تا بسته بدون بوت‌استرپ هم بار نشود؛ روی CurseForge رابطهٔ
Required Dependency ثبت می‌شود تا اپ خودکار همراهش نصبش کند).
نصب دستی بدون Polestar را خود بازی در فهرست AddOns با
«Dependency missing» نشان می‌دهد و بار نمی‌کند. WoWFA اختیاری
است. جزئیات انتشار: `CURSEFORGE.md` در مخزن.

## چطور کار می‌کند / How it works

- Polestar زبان را با پوشهٔ `Polestar_<locale>` می‌خواند؛ برای فارسی این
  پوشه `Polestar_faIR` است (LoadOnDemand) و مثل `Polestar_trTR` کار می‌کند:
  `Interface.lua` جدول `Polestar.L` را پر می‌کند، `Texts.lua` با
  `Polestar.RegisterGuideTexts("faIR", "guides", …)` متن راهنماها را ثبت
  می‌کند و `Names.lua` نام‌های بازی را با `Polestar.Names.AddChunk` می‌دهد.
  کلیدِ بی‌ترجمه انگلیسی می‌ماند.
- `PolestarFarsi` زبان faIR را به تنظیمات زبان Polestar اضافه می‌کند
  (`Language.Get/Set/CHOICES`)، فونت وزیرمتن را برای متن عربی‌خط در
  `Theme.LANGUAGE_FONTS` و `Theme.ScriptFont` ثبت می‌کند (فونت چت
  WoWFAChat فقط وقتی اولین خط فارسی در چت دیده شود اعمال می‌شود تا
  چت انگلیسی دست‌نخورده بماند) و روی
  `FontString:SetText/SetFormattedText` یک هوک امن (hooksecurefunc) می‌گذارد
  که متن فارسیِ منطقی را به فرم‌های نمایشی (presentation forms) تبدیل
  می‌کند؛ متنِ از قبل شکل‌داده‌شده (مثلاً از WoWFA) دست نمی‌خورد، کدهای
  رنگ و لینک سالم می‌مانند، متن فارسی راست‌چین می‌شود (وسط‌چین دست
  نمی‌خورد) و EditBoxها کنار گذاشته می‌شوند.
- نکتهٔ ترتیب بارگذاری: Polestar در `ADDON_LOADED` خودش زبان ناشناختهٔ
  faIR را به زبان کلاینت برمی‌گرداند و دادهٔ فارسی را پاک می‌کند؛ بستهٔ
  داده یک نسخهٔ موقت (stash) نگه می‌دارد و بوت‌استرپ — که بعد از Polestar
  بار می‌شود — آن را دوباره اعمال می‌کند. جزئیات در سربرگ `Bootstrap.lua`.

## ساخت و ترجمه / Building and translating

فایل‌های `addon/Polestar_faIR/*.lua` ساخته‌شده‌اند؛ دستی ویرایششان نکن.
ترجمه‌ها در `translations/` هستند (JSON با `en` و `fa`؛ `fa` خالی یا
فایل گمشده ساخت را متوقف می‌کند، جز شش رشتهٔ چت گروهی که عمداً
انگلیسی می‌مانند) و با این دستور ساخته می‌شوند:

```sh
sh tools/fetch-font.sh          # pinned Vazirmatn.ttf + WoWFAChat.ttf (not in git)
python3 tools/build.py          # generate Interface/Texts/Names.lua
python3 tools/build.py --zip    # + dist/PolestarFarsi-<version>.zip (needs lupa)
python3 tools/run_tests.py      # headless tests (needs: pip install lupa)
```

قالب فایل‌های ترجمه و قانون توکن‌های `{kind:id}` و `%s`/`%d` (با ترتیب
آرگومان؛ جابه‌جایی فقط با `%2$s` و مانند آن) در سربرگ `tools/build.py`
نوشته شده است. هر هشداری (توکن/مشخصهٔ ناهماهنگ، کلید تکراری با ترجمهٔ
متفاوت) ساخت را متوقف می‌کند و زیپی ساخته نمی‌شود؛ نبودن یا
ناهماهنگی هش/اندازهٔ هر دو فونت، نبودن `LICENSE`، `README.md`،
`THIRD_PARTY.md` یا مجوز فونت‌ها، ناهماهنگی نسخهٔ TOCها و
`Bootstrap.lua`، ناهماهنگی فهرست فایل TOC با فهرست زیپ و خطای
نحوی Lua هم همین‌طور. زیپ نهایی فقط دو پوشهٔ `PolestarFarsi` و
`Polestar_faIR` را دارد (سندها داخل `PolestarFarsi`) و از روی
فهرست صریح فایل‌ها با زمان و دسترسی ثابت و به‌صورت اتمیک ساخته
می‌شود، پس یک درخت یکسان همیشه زیپ یکسان می‌دهد و ساخت ناموفق
زیپ قبلی را خراب نمی‌کند.

## پوشش ترجمه / Translation coverage

آنچه واقعاً داخل بسته است (هرچه نیست، انگلیسی دیده می‌شود):

- رابط کاربری: ۵٬۸۲۰ رشتهٔ فارسی (شش رشتهٔ چت گروهی که برای بقیهٔ
  بازیکن‌ها فرستاده می‌شود عمداً انگلیسی است).
- متن راهنما: ۱۳٬۳۲۷ متن در ۲۶۰ راهنما + بستهٔ مشترک راهنماها
  (لول‌آپ و حرفه‌ها کامل؛ شهرت/کلاس/کلکسیونی ناقص و متن‌های بلند
  باقی‌مانده انگلیسی دیده می‌شود).
- نام‌های بازی: ۲۶٬۹۹۶ نام — کوئست ۵٬۷۶۷، NPC ‏۱۳٬۳۲۶، آبجکت
  ۳٬۰۰۴، اسپل ۳۵۹، encounter ‏۳۴۲، جناح ۷۴، objective ‏۴۱ و
  منطقه/ناحیه/زیرناحیه و مانند آن بقیه. پوشش نسبت به بسته‌های
  زبان آپ‌استریم کامل است؛ شناسه‌ای که هیچ بستهٔ زبانی ترجمه‌اش
  نکرده انگلیسی می‌ماند. جزئیات: `translations/names-coverage.md`
  در مخزن.
- **نام آیتم‌ها همیشه انگلیسی است** و اصلاً در بسته نیست، تا خط‌هایی مثل
  «جمع کن X» همان نامی را بگویند که بازی نشان می‌دهد.

What actually ships (anything else shows in English): 5,820 interface
strings (the six party-chat wire strings stay English on purpose);
13,327 guide texts across 260 guides plus the shared guide
pack (leveling and professions complete; reputation/class/collectibles
partial, remaining long prose shows in English); 26,996 game names
(quest 5,767, NPC 13,326, object 3,004, encounter 342, objective 41,
faction 74, spell 359, zone/area/subzone and friends the rest).
Name coverage is
complete against upstream locale packs; ids no locale localizes stay
English. **Item names always stay English** and are not shipped
at all, so "collect X" lines name the item as the game does.

## مجوز / License

GPL-3.0-only (see `LICENSE`), like Polestar. Copyright (c) 2026 the
Polestar Farsi contributors for this pack's own code and translations,
except the third-party components credited in `THIRD_PARTY.md`
(Polestar, WoWFA code and name data, Vazirmatn, WoWFAChat). This is a community
companion, not part of Polestar, and not affiliated with or endorsed
by Blizzard Entertainment.

## هماهنگی با تنظیمات WoWFA / WoWFA settings parity

اگر WoWFA نصب باشد، نام‌های فارسی در Polestar از تنظیمات WoWFA پیروی
می‌کنند: خاموش بودن کلی WoWFA، ماژول، یا دستهٔ نام (NPC و جناح، منطقه و
ناحیه و زیرناحیه و نقشه و تاکسی، کوئست، اسپل، آبجکت) یعنی آن نام در
Polestar انگلیسی می‌ماند؛ روشن بودنش یعنی فارسی. نمایش سه‌حالتهٔ اسم
NPCها و عنوان اسپل (فقط فارسی / فارسی + انگلیسی / انگلیسی) هم اعمال
می‌شود. دو استثنا: **نام آیتم همیشه انگلیسی است**، هرچه تنظیم WoWFA
بگوید؛ و تنظیم سه‌حالتهٔ اسم منطقه روی نقشهٔ بزرگ (`zoneMap`) فقط برچسب
نقشهٔ WoWFA است — در Polestar اسم منطقه هر وقت دستهٔ منطقه روشن باشد
فارسی است. تغییر تنظیم در WoWFA بدون ریلود روی راهنماها اعمال می‌شود.
بدون WoWFA، همهٔ نام‌ها فارسی‌اند جز آیتم‌ها. وضعیت فعلی: `/pfa status`.

With WoWFA installed, Persian names in Polestar follow WoWFA's switches
(master, module, and name family: NPC/faction, zone/area/subzone/map/
taxi, quest, spell, object), including the NPC and spell-title three-way
display (Persian / Persian + English / English), live without a reload.
Two exceptions: **item names always stay English**, whatever WoWFA's
item-name switch says; and WoWFA's `zoneMap` three-way choice is only
its world-map label — in Polestar zone names are Persian whenever the
zone family is on. Without WoWFA every name is Persian except items.
See `/pfa status`.
