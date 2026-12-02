class KhatmahPlan {
  static const int totalMushafPages = 604;

  final bool isActive;
  final bool isCompleted;
  final String title;
  final DateTime startDate;
  final int targetDays;
  final int startPage;
  final int currentPage;

  const KhatmahPlan({
    required this.isActive,
    this.isCompleted = false,
    required this.title,
    required this.startDate,
    required this.targetDays,
    this.startPage = 1,
    this.currentPage = 1,
  });

  int get totalPagesToRead =>
      (totalMushafPages - startPage + 1).clamp(1, totalMushafPages);

  int get completedPages => isCompleted
      ? totalPagesToRead
      : (currentPage - startPage).clamp(0, totalPagesToRead);

  int get remainingPages => isCompleted
      ? 0
      : (totalMushafPages - currentPage + 1).clamp(0, totalPagesToRead);

  double get progressRatio =>
      (completedPages / totalPagesToRead).clamp(0.0, 1.0);

  DateTime get targetEndDate =>
      startDate.add(Duration(days: targetDays.clamp(1, 365)));

  int elapsedDays({DateTime? now}) {
    final ref = now ?? DateTime.now();
    final startOnly = DateTime(startDate.year, startDate.month, startDate.day);
    final refOnly = DateTime(ref.year, ref.month, ref.day);
    return refOnly.difference(startOnly).inDays.clamp(0, 3650);
  }

  int remainingDays({DateTime? now}) {
    final rem = targetDays - elapsedDays(now: now);
    return rem < 1 ? 1 : rem;
  }

  /// Dynamically recalculates daily pages needed to still finish on schedule.
  int dailyPagesRequired({DateTime? now}) {
    if (remainingPages <= 0) return 0;
    final remDays = remainingDays(now: now);
    return (remainingPages / remDays).ceil();
  }

  /// Expected page index for the given day if following the original pace.
  int expectedPageForToday({DateTime? now}) {
    final plannedPerDay = totalPagesToRead / targetDays.clamp(1, 365);
    final dayNumber = (elapsedDays(now: now) + 1).clamp(1, targetDays);
    return (startPage + (plannedPerDay * dayNumber).round() - 1)
        .clamp(startPage, totalMushafPages);
  }

  int pageDeltaFromSchedule({DateTime? now}) {
    return currentPage - expectedPageForToday(now: now);
  }

  KhatmahPlan copyWith({
    bool? isActive,
    bool? isCompleted,
    String? title,
    DateTime? startDate,
    int? targetDays,
    int? startPage,
    int? currentPage,
  }) {
    return KhatmahPlan(
      isActive: isActive ?? this.isActive,
      isCompleted: isCompleted ?? this.isCompleted,
      title: title ?? this.title,
      startDate: startDate ?? this.startDate,
      targetDays: targetDays ?? this.targetDays,
      startPage: startPage ?? this.startPage,
      currentPage: currentPage ?? this.currentPage,
    );
  }

  factory KhatmahPlan.fromJson(Map<String, dynamic> json) {
    final start = ((json['startPage'] as num?)?.toInt() ?? 1).clamp(1, totalMushafPages);
    final curr = ((json['currentPage'] as num?)?.toInt() ?? start).clamp(1, totalMushafPages);
    return KhatmahPlan(
      isActive: json['isActive'] as bool? ?? false,
      isCompleted: json['isCompleted'] as bool? ?? false,
      title: json['title'] as String? ?? 'ختمة ٣٠ يوماً',
      startDate: DateTime.tryParse(json['startDate'] as String? ?? '') ??
          DateTime.now(),
      targetDays: ((json['targetDays'] as num?)?.toInt() ?? 30).clamp(1, 365),
      startPage: start,
      currentPage: curr,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'isActive': isActive,
      'isCompleted': isCompleted,
      'title': title,
      'startDate': startDate.toIso8601String(),
      'targetDays': targetDays,
      'startPage': startPage,
      'currentPage': currentPage,
    };
  }
}

class DailyWirdHistoryEntry {
  final String dateKey; // yyyy-MM-dd
  final int quranPages;
  final int tasbihCount;
  final bool morningDone;
  final bool eveningDone;

  const DailyWirdHistoryEntry({
    required this.dateKey,
    this.quranPages = 0,
    this.tasbihCount = 0,
    this.morningDone = false,
    this.eveningDone = false,
  });

  bool get hasAnyActivity =>
      quranPages > 0 || tasbihCount > 0 || morningDone || eveningDone;

  int get scorePercent {
    double s = 0;
    if (morningDone) s += 25;
    if (eveningDone) s += 25;
    s += (quranPages / 4).clamp(0.0, 1.0) * 25;
    s += (tasbihCount / 100).clamp(0.0, 1.0) * 25;
    return s.round();
  }

  factory DailyWirdHistoryEntry.fromJson(
    String dateKey,
    Map<String, dynamic> json,
  ) {
    return DailyWirdHistoryEntry(
      dateKey: dateKey,
      quranPages: (json['quranPages'] as num?)?.toInt() ?? 0,
      tasbihCount: (json['tasbihCount'] as num?)?.toInt() ?? 0,
      morningDone: json['morningDone'] as bool? ?? false,
      eveningDone: json['eveningDone'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'quranPages': quranPages,
      'tasbihCount': tasbihCount,
      'morningDone': morningDone,
      'eveningDone': eveningDone,
    };
  }
}
