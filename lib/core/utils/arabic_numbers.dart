class ArabicUtils {
  static const List<String> _arabicDigits = [
    '٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'
  ];

  /// Converts Eastern Arabic numerals (١، ٢، ٣...) to standard integer.
  static int fromArabicDigits(String input, {int fallback = 1}) {
    const map = {
      '٠': '0', '١': '1', '٢': '2', '٣': '3', '٤': '4',
      '٥': '5', '٦': '6', '٧': '7', '٨': '8', '٩': '9',
      '۰': '0', '۱': '1', '۲': '2', '۳': '3', '۴': '4',
      '۵': '5', '۶': '6', '۷': '7', '۸': '8', '۹': '9',
    };
    final buffer = StringBuffer();
    final trimmed = input.trim();
    for (int i = 0; i < trimmed.length; i++) {
      final ch = trimmed[i];
      buffer.write(map[ch] ?? ch);
    }
    return int.tryParse(buffer.toString()) ?? fallback;
  }

  /// Converts standard digits to Eastern Arabic numerals (١، ٢، ٣...).
  static String toArabicDigits(dynamic number) {
    final str = number.toString();
    final buffer = StringBuffer();
    for (int i = 0; i < str.length; i++) {
      final char = str[i];
      final digit = int.tryParse(char);
      if (digit != null) {
        buffer.write(_arabicDigits[digit]);
      } else {
        buffer.write(char);
      }
    }
    return buffer.toString();
  }

  /// Replaces Arabic-Indic (\u0660-\u0669) and Persian (\u06F0-\u06F9) digits with 0-9.
  static String toLatinDigits(String input) {
    final buffer = StringBuffer();
    for (final unit in input.codeUnits) {
      if (unit >= 0x0660 && unit <= 0x0669) {
        buffer.writeCharCode(0x30 + unit - 0x0660);
      } else if (unit >= 0x06F0 && unit <= 0x06F9) {
        buffer.writeCharCode(0x30 + unit - 0x06F0);
      } else {
        buffer.writeCharCode(unit);
      }
    }
    return buffer.toString();
  }

  /// Strips Arabic diacritics/tashkeel and normalizes Alef, Ta Marbuta, and Alef Maksura for search.
  /// Digits come back as 0-9, so "\u0661\u0668" and "18" find the same thing.
  static String normalizeArabic(String input) {
    // \u08F0-\u08F2: the open (sequential) tanween of the King Fahd text.
    final stripped = toLatinDigits(input).replaceAll(
      RegExp(r'[\u0640\u064B-\u065F\u0670\u06D6-\u06ED\u08F0-\u08F2\u200F]'),
      '',
    );
    return stripped
        .replaceAll(RegExp(r'[أإآٱ]'), 'ا')
        .replaceAll('ة', 'ه')
        .replaceAll('ى', 'ي')
        .replaceAll('ؤ', 'و')
        .replaceAll('ئ', 'ي')
        .trim()
        .toLowerCase();
  }

  /// Normalizes Uthmani orthography (dagger alef, silent waw/yeh, small letters, hamza carriers)
  /// so standard Imlaei Arabic queries match Uthmani Mushaf text reliably.
  static String normalizeForQuranSearch(String input) {
    // A hamza seat drawn on a tatweel (سَيِّـَٔاتِ): the vowel may sit
    // between the tatweel and the hamza.
    input = input.replaceAll(
      RegExp(r'ـ[ً-ࣰْ-ࣲ]+ٔ'),
      'ء',
    );
    // The King Fahd text writes some hamzas as yeh or waw with a hamza
    // below (تِلۡقَآيِٕ، ٱللُّؤۡلُوِٕ، ٱمۡرِيࣲٕ) where imlaei spelling has ئ / ؤ.
    input = input.replaceAll(
      RegExp(r'[يو][ً-ࣰْ-ࣲ]*ٕ'),
      'ء',
    );
    var s = input
        .replaceAll('\u0640\u0654', 'ء')
        .replaceAll('\u0640', '')
        .replaceAll(RegExp(r'[\u06DE\u06E9\u200F]'), '');
    s = s.replaceAll('و\u0670', 'ا');
    s = s.replaceAll('و\u064e\u0670', 'وا');
    s = s.replaceAll(RegExp(r'ى\u064e?\u0670'), 'ى');
    s = s.replaceAll('\u0670', 'ا');
    s = s.replaceAll('\u06E7', 'ي');
    s = s.replaceAllMapped(
      RegExp(r'([\u064A\u0649])[\u064B-\u065F]*\u06E6'),
      (m) => m.group(1)!,
    );
    s = s.replaceAll('\u06E6', 'ي');
    s = s.replaceAllMapped(
      RegExp(r'([\u0647\u0648])[\u064B-\u065F]*\u06E5'),
      (m) => m.group(1)!,
    );
    s = s.replaceAll('\u06E5', 'و');
    s = s.replaceAll('\u06E8', 'ن');
    s = s.replaceAll(RegExp(r'ء[\u064E\u0653]?ا'), 'ا');
    s = s.replaceAll(RegExp(r'[\u064B-\u065F\u06D6-\u06ED\u08F0-\u08F2]'), '');
    s = s.replaceAll(RegExp(r'[أإآٱ]'), 'ا');
    s = s.replaceAll('ة', 'ه');
    s = s.replaceAll('ى', 'ي');
    s = s.replaceAll(RegExp(r'[ؤئ]'), 'ء');
    s = s.replaceAll('وو', 'و');
    return s.replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase();
  }

  /// Formats Ayah number inside decorative Islamic brackets ﴿ ١ ﴾
  static String formatAyahNumber(int number) {
    return '﴿${toArabicDigits(number)}﴾';
  }

  static const List<String> _juzNames = [
    'الأول', 'الثاني', 'الثالث', 'الرابع', 'الخامس', 'السادس', 'السابع', 'الثامن', 'التاسع', 'العاشر',
    'الحادي عشر', 'الثاني عشر', 'الثالث عشر', 'الرابع عشر', 'الخامس عشر', 'السادس عشر', 'السابع عشر', 'الثامن عشر', 'التاسع عشر', 'العشرون',
    'الحادي والعشرون', 'الثاني والعشرون', 'الثالث والعشرون', 'الرابع والعشرون', 'الخامس والعشرون', 'السادس والعشرون', 'السابع والعشرون', 'الثامن والعشرون', 'التاسع والعشرون', 'الثلاثون',
  ];

  /// Returns Arabic Juz Title e.g. "الجُزْءُ الأَوَّل"
  static String getJuzName(int juz) {
    if (juz >= 1 && juz <= _juzNames.length) {
      return 'الجُزْءُ ${_juzNames[juz - 1]}';
    }
    return 'الجُزْءُ ${toArabicDigits(juz)}';
  }
}
