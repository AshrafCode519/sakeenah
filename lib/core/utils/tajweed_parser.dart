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
  // In Tanzil/KFGQPC Uthmani text:
  // - True Iqlab uses نۢ, ًۢ, ٌۢ, or ٍۭ (NOT ًۭ / ٌۭ which mark Idgham/Ikhfa).
  static final RegExp _iqlabExplicitRegex = RegExp(
    r'ن\u0640?\u06E2|[\u064B\u064C]\u06E2|\u064D\u06ED',
  );
  static final RegExp _inWordIqlabRegex = RegExp(r'ن[\u0652\u06E1]?\u0640?ب');
  static final RegExp _qalqalahSukunRegex = RegExp(r'[قطبجد][\u0652\u06E1]');
  static final RegExp _qalqalahKubraRegex = RegExp(
    r'[قطبجد][\u064E\u064F\u0650\u064C\u064D\u0651\u06E2\u06ED]*$',
  );
  static final RegExp _shaddahNoonMeemRegex = RegExp(
    r'[نم][\u064E\u064F\u0650\u0670]*\u0651|[نم]\u0651|\u06E8',
  );
  // Uthmani script omits Sukun on hidden/assimilated Noon inside words (يُنفِقُونَ, أُنزِلَ).
  static final RegExp _inWordNoonIkhfaRegex = RegExp(
    r'ن(?=[تثجدذزسشصضطظفقك])',
  );
  // Word ending with bare (unvoweled) Noon or sequential/standard Tanween.
  static final RegExp _noonOrTanweenEndRegex = RegExp(
    r'(?<![\u064B-\u065F\u0670\u06E2])ن$|[\u064B\u064C]\u06ED[\u0627\u0649]?$|\u064D\u06E2$|[\u064B\u064C\u064D]$|ن[\u0652\u06E1]$',
  );
  // Bare Meem at end of word (e.g. هُم بِمُؤْمِنِينَ, قُلُوبِهِم مَّرَضٌ) indicates Ikhfa/Idgham Shafawi.
  static final RegExp _bareMeemEndRegex = RegExp(r'(?<![\u064B-\u065F\u0670])م$');
  static final RegExp _diacriticsRegex = RegExp(
    r'[\u0640\u064B-\u065F\u0670\u06D6-\u06ED\u200F]',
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
