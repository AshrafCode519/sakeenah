import 'package:flutter/material.dart';

enum TajweedRule {
  none,
  qalqalah,
  madd,
  ghunnah,
  iqlab,
}

class TajweedWordToken {
  final String text;
  final TajweedRule rule;

  const TajweedWordToken({
    required this.text,
    required this.rule,
  });
}

class TajweedRuleMeta {
  final TajweedRule rule;
  final String titleArabic;
  final String shortDesc;
  final Color lightColor;
  final Color darkColor;

  const TajweedRuleMeta({
    required this.rule,
    required this.titleArabic,
    required this.shortDesc,
    required this.lightColor,
    required this.darkColor,
  });

  Color colorForBrightness(bool isDark) => isDark ? darkColor : lightColor;
}

/// Word-level Uthmani Tajweed classifier designed to preserve connected Arabic
/// cursive glyph shaping while highlighting core Tajweed rules cleanly.
class TajweedParser {
  TajweedParser._();

  static const List<TajweedRuleMeta> legend = [
    TajweedRuleMeta(
      rule: TajweedRule.qalqalah,
      titleArabic: 'القَلْقَلَة',
      shortDesc: 'حروف (ق ط ب ج د) الساكنة أو الموقوف عليها نحو: يَخْلُقْ، قَدْ، أَحَدٌ',
      lightColor: Color(0xFFDC2626),
      darkColor: Color(0xFFF87171),
    ),
    TajweedRuleMeta(
      rule: TajweedRule.madd,
      titleArabic: 'المَدّ اللازم والواجب والجائز',
      shortDesc: 'حروف المد التي فوقها علامة المد (ٓ) نحو: ٱلسَّمَآءِ، جَآءَ',
      lightColor: Color(0xFFB45309),
      darkColor: Color(0xFFFBBF24),
    ),
    TajweedRuleMeta(
      rule: TajweedRule.ghunnah,
      titleArabic: 'الغُنّة والإدغام والإخفاء',
      shortDesc: 'النون والميم المشددتان وأحكام النون والميم الساكنتين والتنوين',
      lightColor: Color(0xFF059669),
      darkColor: Color(0xFF34D399),
    ),
    TajweedRuleMeta(
      rule: TajweedRule.iqlab,
      titleArabic: 'الإقلاب',
      shortDesc: 'قلب النون الساكنة أو التنوين ميماً (ۢ) عند الباء نحو: سَمِيعٌۢ بَصِيرٌ',
      lightColor: Color(0xFF2563EB),
      darkColor: Color(0xFF60A5FA),
    ),
  ];

  static final RegExp _maddRegex = RegExp(r'\u0653');
  // Both encodings of the Uthmani text are understood:
  // - King Fahd Complex (the bundled Mushaf): sukun is U+06E1; tanween with
  //   idgham/ikhfa is the open tanween U+08F0-U+08F2; iqlab is a single vowel
  //   plus a small meem, U+06E2 above (fatha, damma) or U+06ED below (kasra).
  // - Tanzil: iqlab is noon or fathatan/dammatan + U+06E2, or kasratan +
  //   U+06ED, while fathatan/dammatan + U+06ED mark idgham/ikhfa.
  static final RegExp _iqlabExplicitRegex = RegExp(
    r'نـ?ۢ|[ًٌَُ]ۢ|[ٍِ]ۭ',
  );
  static final RegExp _inWordIqlabRegex = RegExp(r'ن[ْۡ]?ـ?ب');
  static final RegExp _qalqalahSukunRegex = RegExp(r'[قطبجد][ْۡ]');
  static final RegExp _qalqalahKubraRegex = RegExp(
    r'[قطبجد][ً-ࣰّۭۢ-ࣲ]*$',
  );
  // The King Fahd text attaches pause signs to the word before them.
  static final RegExp _trailingWaqfRegex = RegExp(r'[ۖ-ۜ]+$');
  static final RegExp _shaddahNoonMeemRegex = RegExp(
    r'[نم][\u064E\u064F\u0650\u0670]*\u0651|[نم]\u0651|\u06E8',
  );
  // Uthmani script omits Sukun on hidden/assimilated Noon inside words (يُنفِقُونَ, أُنزِلَ).
  static final RegExp _inWordNoonIkhfaRegex = RegExp(
    r'ن(?=[تثجدذزسشصضطظفقك])',
  );
  // Word ending with bare/sakin Noon or a tanween (standard, open, iqlab,
  // or the Tanzil sequential form), maybe followed by its seat alef / alef
  // maqsura, with a shadda or hamza between (e.g. kathiran, ghaniyyan,
  // shay'an in the King Fahd spelling).
  static final RegExp _noonOrTanweenEndRegex = RegExp(
    r'ن[ْۡ]?$'
    r'|[ً-ࣰٍ-ࣲ][ّٔ]*[اى]?$'
    r'|[ًٌ]ۭ[اى]?$|ٍۢ$'
    r'|[َُ]ۢ[اى]?$|ِۭ$',
  );
  // Bare or sakin Meem at end of word (e.g. hum bi-mu'minin) indicates Ikhfa/Idgham Shafawi.
  static final RegExp _bareMeemEndRegex = RegExp(r'م[ْۡ]?$');
  static final RegExp _diacriticsRegex = RegExp(
    r'[ـً-ٰٟۖ-ࣰۭ-ࣲ‏]',
  );

  static const Set<String> _waqfSymbols = {
    'ۖ', 'ۗ', 'ۚ', 'ۛ', 'ۙ', 'ۘ', '۞', '۩',
  };

  static const Set<String> _idghamIkhfaGhunnahStarts = {
    'ت', 'ث', 'ج', 'د', 'ذ', 'ز', 'س', 'ش', 'ص', 'ض', 'ط', 'ظ',
    'ف', 'ق', 'ك', 'ي', 'م', 'ن', 'و',
  };

  static bool isWaqfSymbol(String token) =>
      token.isNotEmpty && _waqfSymbols.contains(token.trim());

  static Color? colorForRule(TajweedRule rule, bool isDark) {
    for (final meta in legend) {
      if (meta.rule == rule) return meta.colorForBrightness(isDark);
    }
    return null;
  }

  static String _firstBaseLetter(String word) {
    final cleaned = word.replaceAll(_diacriticsRegex, '');
    if (cleaned.isEmpty) return '';
    return cleaned[0];
  }

  static TajweedRule classifyWord(
    String word, {
    String? nextWord,
    bool isAyahEnd = false,
  }) {
    if (word.isEmpty || isWaqfSymbol(word)) return TajweedRule.none;
    word = word.replaceAll(_trailingWaqfRegex, '');
    if (word.isEmpty) return TajweedRule.none;

    final nextFirst =
        (nextWord != null && !isWaqfSymbol(nextWord)) ? _firstBaseLetter(nextWord) : '';

    // 1. Iqlab (explicit small meem on noon/tanween, in-word ن+ب, or cross-word before ب)
    if (_iqlabExplicitRegex.hasMatch(word) || _inWordIqlabRegex.hasMatch(word)) {
      return TajweedRule.iqlab;
    }
    if (nextFirst == 'ب' && _noonOrTanweenEndRegex.hasMatch(word)) {
      return TajweedRule.iqlab;
    }

    // 2. Ghunnah (Noon/Meem Mushaddadah, small high noon, in-word Noon Ikhfa,
    //    cross-word Noon/Tanween Idgham+Ikhfa with Ghunnah, Meem Sakinah before ب/م)
    if (_shaddahNoonMeemRegex.hasMatch(word) ||
        _inWordNoonIkhfaRegex.hasMatch(word)) {
      return TajweedRule.ghunnah;
    }
    if (nextFirst.isNotEmpty) {
      if (_noonOrTanweenEndRegex.hasMatch(word) &&
          _idghamIkhfaGhunnahStarts.contains(nextFirst)) {
        return TajweedRule.ghunnah;
      }
      if ((nextFirst == 'ب' || nextFirst == 'م') &&
          _bareMeemEndRegex.hasMatch(word)) {
        return TajweedRule.ghunnah;
      }
    }

    // 3. Madd with Uthmani Maddah mark (~)
    if (_maddRegex.hasMatch(word)) {
      return TajweedRule.madd;
    }

    // 4. Qalqalah (Sughra on sukun, or Kubra at ayah waqf stop)
    if (_qalqalahSukunRegex.hasMatch(word) ||
        (isAyahEnd && _qalqalahKubraRegex.hasMatch(word))) {
      return TajweedRule.qalqalah;
    }

    return TajweedRule.none;
  }

  static List<TajweedWordToken> tokenizeSegment(
    String text, {
    String? nextSegmentFirstWord,
    bool endsAtAyahEnd = false,
  }) {
    final words =
        text.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final tokens = <TajweedWordToken>[];
    for (int i = 0; i < words.length; i++) {
      final w = words[i];
      if (isWaqfSymbol(w)) {
        tokens.add(TajweedWordToken(text: w, rule: TajweedRule.none));
        continue;
      }

      String? nextReal;
      for (int j = i + 1; j < words.length; j++) {
        if (!isWaqfSymbol(words[j])) {
          nextReal = words[j];
          break;
        }
      }
      final isLastNonWaqf = nextReal == null;
      nextReal ??= nextSegmentFirstWord;

      tokens.add(TajweedWordToken(
        text: w,
        rule: classifyWord(
          w,
          nextWord: nextReal,
          isAyahEnd: endsAtAyahEnd && isLastNonWaqf,
        ),
      ));
    }
    return tokens;
  }
}
