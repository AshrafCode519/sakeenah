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
      shortDesc: 'حروف (ق ط ب ج د) الساكنة نحو: يَخْلُقْ، قَدْ، تَجْرِى',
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
      shortDesc: 'النون والميم المشددتان (نّ، مّ) وأحكام النون الساكنة والتنوين',
      lightColor: Color(0xFF059669),
      darkColor: Color(0xFF34D399),
    ),
    TajweedRuleMeta(
      rule: TajweedRule.iqlab,
      titleArabic: 'الإقلاب',
      shortDesc: 'قلب النون الساكنة أو التنوين ميماً (ۢ) قبل الباء',
      lightColor: Color(0xFF2563EB),
      darkColor: Color(0xFF60A5FA),
    ),
  ];

  static final RegExp _maddRegex = RegExp(r'\u0653');
  static final RegExp _iqlabMarkRegex = RegExp(r'[\u06E2\u06ED]');
  static final RegExp _inWordIqlabRegex = RegExp(r'ن\u0652?ب');
  static final RegExp _qalqalahRegex = RegExp(r'[قطبجد]\u0652');
  static final RegExp _shaddahNoonMeemRegex = RegExp(r'[نم][\u064E\u064F\u0650\u0670]*\u0651|[نم]\u0651');
  static final RegExp _inWordNoonIkhfaRegex = RegExp(
    r'ن\u0652[تثجدذزسشصضطظفقك]',
  );
  static final RegExp _tanweenOrNoonEndRegex = RegExp(r'[\u064B\u064C\u064D]$|ن\u0652$');
  static final RegExp _diacriticsRegex = RegExp(
    r'[\u064B-\u065F\u0670\u06D6-\u06ED\u200F]',
  );

  static const Set<String> _idghamIkhfaStarts = {
    'ت', 'ث', 'ج', 'د', 'ذ', 'ز', 'س', 'ش', 'ص', 'ض', 'ط', 'ظ',
    'ف', 'ق', 'ك', 'ي', 'م', 'ن', 'و',
  };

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

  static TajweedRule classifyWord(String word, {String? nextWord}) {
    if (word.isEmpty) return TajweedRule.none;

    // 1. Iqlab (small high/low meem marker or noon+ba)
    if (_iqlabMarkRegex.hasMatch(word) || _inWordIqlabRegex.hasMatch(word)) {
      return TajweedRule.iqlab;
    }
    if (nextWord != null &&
        _tanweenOrNoonEndRegex.hasMatch(word) &&
        _firstBaseLetter(nextWord) == 'ب') {
      return TajweedRule.iqlab;
    }

    // 2. Ghunnah / Shaddah on Noon/Meem / Noon Sakinah & Tanween before Idgham/Ikhfa
    if (_shaddahNoonMeemRegex.hasMatch(word) ||
        _inWordNoonIkhfaRegex.hasMatch(word)) {
      return TajweedRule.ghunnah;
    }
    if (nextWord != null && _tanweenOrNoonEndRegex.hasMatch(word)) {
      final nextLetter = _firstBaseLetter(nextWord);
      if (_idghamIkhfaStarts.contains(nextLetter)) {
        return TajweedRule.ghunnah;
      }
    }

    // 3. Madd with Uthmani Maddah mark (~)
    if (_maddRegex.hasMatch(word)) {
      return TajweedRule.madd;
    }

    // 4. Qalqalah (qaf, ta, ba, jim, dal with sukun)
    if (_qalqalahRegex.hasMatch(word)) {
      return TajweedRule.qalqalah;
    }

    return TajweedRule.none;
  }

  static List<TajweedWordToken> tokenizeSegment(String text) {
    final words = text.trim().split(RegExp(r'\s+'));
    final tokens = <TajweedWordToken>[];
    for (int i = 0; i < words.length; i++) {
      final w = words[i];
      if (w.isEmpty) continue;
      final next = i + 1 < words.length ? words[i + 1] : null;
      tokens.add(TajweedWordToken(
        text: w,
        rule: classifyWord(w, nextWord: next),
      ));
    }
    return tokens;
  }
}
