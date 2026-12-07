# سَكِينة • بيان (Sakeenah)
### تطبيق القرآن الكريم والأذكار الذكي متعدد المنصات (Linux, Web, Windows, Android, iOS)

<p align="center">
  <img src="web/icons/Icon-512.png" alt="Sakeenah Logo" width="128" height="128" />
</p>

<p align="center">
  <a href="https://github.com/AshrafCode519/sakeenah/actions/workflows/build_linux.yml">
    <img src="https://github.com/AshrafCode519/sakeenah/actions/workflows/build_linux.yml/badge.svg" alt="Build Linux Desktop App" />
  </a>
  <a href="https://github.com/AshrafCode519/sakeenah/actions/workflows/build_windows.yml">
    <img src="https://github.com/AshrafCode519/sakeenah/actions/workflows/build_windows.yml/badge.svg" alt="Build Windows Desktop App" />
  </a>
  <img src="https://img.shields.io/badge/Flutter-3.x-02569B?logo=flutter" alt="Flutter" />
  <img src="https://img.shields.io/badge/Platform-Linux%20%7C%20Windows%20%7C%20Web%20%7C%20Android-brightgreen" alt="Platforms" />
  <img src="https://img.shields.io/badge/License-MIT-blue.svg" alt="License" />
</p>

تطبيق إسلامي شامل صُمم بعناية فائقة ليدمج أفضل مزايا تطبيقي **"آية" (Ayah)** و**"أذكار المسلم" (Athkar)** بهوية بصرية إسلامية فاخرة وراقية، مع دعم كامل لسطح المكتب (ويندوز ولينكس) وإشعارات النظام ونظام تحديثات تلقائي.

---

## 📥 التحميل والتثبيت (Windows & Linux)

يمكنك تحميل النسخ الجاهزة مباشرة من صفحة [**Releases**](https://github.com/AshrafCode519/sakeenah/releases) أو من أحدث عملية بناء في [**GitHub Actions**](https://github.com/AshrafCode519/sakeenah/actions).

### 1. تثبيت نسخة ويندوز (`Setup.exe` أو النسخة المحمولة `.zip`):
- حمّل ملف **`sakeenah-4.0.0-windows-setup.exe`** وشغّله للتثبيت المباشر مع شريط النافذة الزمردي المخصّص، اختصار سطح المكتب، التشغيل التلقائي لإشعارات الأذكار والصلوات، العدّاد المباشر للصلاة القادمة في الـ System Tray، ودعم أزرار الوسائط.
- أو حمّل النسخة المحمولة **`sakeenah-windows-x64.zip`** وفك الضغط وشغّل `sakeenah.exe`.

### 2. تطبيق أندرويد (`.apk`):
- حمّل **`sakeenah-4.0.0-android.apk`** مباشرةً من صفحة Releases وثبّته على هاتفك الأندرويد.

### 3. تثبيت حزمة دبيان / أوبونتو (`.deb`):
مناسب لتوزيعات **Ubuntu**, **Debian**, **Linux Mint**, **Pop!_OS**:
```bash
sudo dpkg -i sakeenah_4.0.0_amd64.deb
# في حال نقص أي مكتبات:
sudo apt-get install -f
```
ستجد التطبيق مباشرة في قائمة البرامج باسم **"سَكِينة - Sakeenah"** مع الأيقونة الرسمية.

### 4. النسخة المحمولة الشاملة للينكس (`.tar.gz`):
تعمل على كافة توزيعات لينكس (Arch, Fedora, Manjaro, openSUSE) دون الحاجة لتثبيت:
```bash
tar -xzf sakeenah-linux-x64.tar.gz
./sakeenah
```

---

## ✨ المميزات الرئيسية

### 1. المصحف الشريف والتصفح النبوي (15 سطر مطابق للمدني)
- **تقسيم صفحات المصحف النبوي المدني بدقة:** 604 صفحة مقسمة إلى 15 سطراً متناسقاً تحاكي مصحف المدينة المنورة.
- **نمطان للعرض:**
  - **عرض المصحف الحقيقي (Mushaf View):** مع إطارات ذهبية وزخارف رأس السور والبسملة.
  - **عرض البطاقات التفاعلي (Card View):** بطاقات قراءة مريحة مع أزرار تشغيل التلاوة الصوتية ونسخ الآية.
- **فهرس متكامل لـ 114 سورة:** تصنيف مكي ومدني، عدد الآيات، رقم صفحة البداية، وبحث فوري سريع.
- **المختصر في التفسير:** نافذة تفسير منبثقة بمجرد النقر على أي آية.
- **التلاوات الصوتية:** استماع فوري لأصوات كبار القراء مع تظليل الآية المقروءة.
- **صانع بطاقات الآيات والتدبر:** تحويل أي آية وتفسيرها إلى بطاقة دعوية مصممة بأربعة أنماط لونية فاخرة (الزمرد، الليل، المخطوطة الورقية، والذهب النوراني) للمشاركة.

### 2. حصن المسلم والظهور الذكي (بروح "أذكار المسلم")
- **أذكار مقسمة:** أذكار الصباح، أذكار المساء، أذكار بعد الصلاة، أذكار النوم والاستيقاظ.
- **عداد تفاعلي ذكي:** ينبض عند النقر مع اهتزاز تفاعلي (Haptic feedback) وبيان فضل كل ذكر وسنده الصحيح.
- **شريط الأذكار الطافي:** ظهور تلقائي لأذكار دورية خفيفة على الشاشة قابلة للنسخ والتبديل دون مقاطعة العمل.

### 3. السبحة الرقمية الذكية (Smart Masbaha)
- قرص تسبيح مركزي نابض مع إطار إسلامي ذهبي.
- قائمة أذكار سريعة ومختارة + إمكانية كتابة ذكر مخصص.
- خيارات لتحديد الهدف (٣٣، ٩٩، ١٠٠، أو حر مفتوح).
- عداد للدورات المكتملة وإحصائيات تسبيح اليوم والمجموع الإجمالي.

### 4. حلقات الأوراد ومواقيت الصلاة
- **حلقات الورد اليومي (Daily Rings):** 4 دوائر تفاعلية لحساب نسبة الإنجاز اليومي للعبادات (أذكار الصباح، أذكار المساء، ورد القرآن، هدف التسبيح).
- **مواقيت الصلاة والقبلة:** حساب دقيق لمواقيت الصلوات الخمس والشروق مع تنبيه الصلاة القادمة وبوصلة اتجاه الكعبة المشرفة.
- **الأذان كاملاً:** اختيار المؤذن (وأذان خاص للفجر أو ملف من جهازك)، وأذان أو اهتزاز أو صمت أو إيقاف لكل صلاة على حدة، وتذكير قبل الأذان بدقائق تختارها.

---

## 🎨 الهوية والتصميم الإسلامي
- **الألوان:** الأخضر الزمردي الملكي (`#0F382C`)، الذهب الخالص (`#D4AF37`)، وخلفيات الورق العتيق (`#F9F6F0`).
- **الوضع الليلي:** أسود هادئ مع أخضر داكن يحمي العين أثناء القراءة ليلاً.
- **الزخارف:** رسام متجهي هندسي (`CustomPainter`) للنجمة الثمانية الإسلامية ونقوش الأرابيسك وأقواس المحراب.

---

## 🚀 طريقة البناء والتشغيل المحلي

### المتطلبات:
- تثبيت [Flutter SDK](https://flutter.dev) (الإصدار المستقر Stable).

### التشغيل والمعاينة على المتصفح (Web):
```bash
flutter run -d chrome
```

### التشغيل على سطح المكتب (Linux):
```bash
flutter run -d linux
```

### التشغيل على سطح المكتب (Windows):
```bash
flutter run -d windows
```

### بناء ملف التثبيت Setup لويندوز (`setup.exe` + `.zip`):
يتطلب وجود [Flutter SDK](https://flutter.dev) و[Inno Setup 6](https://jrsoftware.org/isinfo.php):
```powershell
powershell -ExecutionPolicy Bypass -File scripts/build_windows_setup.ps1
```
ينتج عن السكريبت ملف التثبيت `build/sakeenah-<version>-windows-setup.exe` والنسخة المحمولة `build/sakeenah-windows-x64.zip`.

### بناء حزمة لينكس `.deb` محلياً:
```bash
chmod +x scripts/build_linux_deb.sh
./scripts/build_linux_deb.sh
```

---

## 📄 الترخيص
هذا المشروع مفتوح المصدر ومتاح تحت رخصة [MIT License](LICENSE). صدقة جارية لكل من ساهم فيه وقرأ به.

### تسجيلات الأذان
تسجيلات الأذان المدمجة تسجيلات ميدانية منشورة برخص مفتوحة على Freesound: «Mosque Call for Prayer» من The_Sound_Side (CC BY 4.0)، وأذان الظهر في هامترامك من RJStefanski (CC BY 3.0)، وأذان الفجر في ماردين من emrahddd (CC0). قُصّت ودُمجت في قناة واحدة وضُبط مستوى صوتها. لا تشملها رخصة MIT؛ التفاصيل والروابط في [assets/audio/adhan/CREDITS.txt](assets/audio/adhan/CREDITS.txt).

### نص المصحف وخطه
نص المصحف (رواية حفص عن عاصم) وخط «KFGQPC HAFS Uthmanic Script» الإصدار 3.0 من [مجمع الملك فهد لطباعة المصحف الشريف](https://qurancomplex.gov.sa/fonts)، من حزمته الرسمية `hafs-3.0.zip` دون أي تعديل على الخط. لا تشملهما رخصة MIT؛ شروط استخدام الخط في [assets/fonts/KFGQPC_Hafs_LICENSE.txt](assets/fonts/KFGQPC_Hafs_LICENSE.txt): مجاني للاستخدام والنسخ والتوزيع، ولا يجوز بيعه ولا تعديله.

