class QuranBookmark {
  final String id;
  final int surahNumber;
  final int ayahNumber;
  final int pageNumber;
  final String label;
  final int colorValue;
  final DateTime createdAt;

  const QuranBookmark({
    required this.id,
    required this.surahNumber,
    required this.ayahNumber,
    required this.pageNumber,
    required this.label,
    required this.colorValue,
    required this.createdAt,
  });

  factory QuranBookmark.fromJson(Map<String, dynamic> json) {
    return QuranBookmark(
      id: json['id'] as String? ?? '${json['surah']}_${json['ayah']}',
      surahNumber: (json['surah'] as num?)?.toInt() ?? 1,
      ayahNumber: (json['ayah'] as num?)?.toInt() ?? 1,
      pageNumber: (json['page'] as num?)?.toInt() ?? 1,
      label: json['label'] as String? ?? 'فاصلة قراءة',
      colorValue: (json['color'] as num?)?.toInt() ?? 0xFFD4AF37,
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'surah': surahNumber,
      'ayah': ayahNumber,
      'page': pageNumber,
      'label': label,
      'color': colorValue,
      'createdAt': createdAt.toIso8601String(),
    };
  }
}
