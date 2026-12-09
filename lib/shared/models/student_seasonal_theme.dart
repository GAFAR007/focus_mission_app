/**
 * WHAT: The small catalog of available student decoration themes and months.
 * WHY: Staff need an honest list of finished themes without twelve new designs.
 * HOW: Filter suggested months locally; the backend owns each saved selection.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments

class StudentSeasonalTheme {
  const StudentSeasonalTheme(
    this.id,
    this.name,
    this.months, {
    this.helperAccent = 0x31b5ba,
    this.helperGround = 0xe1f0f6,
    this.helperStyle = 'calm',
  });
  final String id;
  final String name;
  final List<int> months;
  // WHY: The existing catalog also owns helper styling. New themes inherit a
  // calm scene unless their catalog entry selects another seasonal asset set.
  final int helperAccent, helperGround;
  final String helperStyle;

  static const monthNames = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  static const available = [
    StudentSeasonalTheme(
      'winter',
      'Winter sparkle',
      [1],
      helperAccent: 0x7994c9,
      helperGround: 0xdce9fa,
      helperStyle: 'winter',
    ),
    StudentSeasonalTheme(
      'kindness',
      'Kindness & friendship',
      [2],
      helperAccent: 0xc879a3,
      helperGround: 0xf2e7f6,
      helperStyle: 'kindness',
    ),
    // WHY: Easter moves between March and April; staff choose the appropriate
    // lesson date rather than an invented fixed annual holiday date.
    StudentSeasonalTheme(
      'easter',
      'Easter garden',
      [3, 4],
      helperAccent: 0x7ea877,
      helperGround: 0xe6f5ee,
      helperStyle: 'easter',
    ),
    StudentSeasonalTheme(
      'christmas',
      'Christmas surprises',
      [12],
      helperAccent: 0x31b5ba,
      helperGround: 0xe1edf5,
      helperStyle: 'christmas',
    ),
    StudentSeasonalTheme('calm', 'Calm stars', []),
  ];
  static StudentSeasonalTheme? find(String id) {
    for (final theme in available) {
      if (theme.id == id) return theme;
    }
    return null;
  }

  static List<StudentSeasonalTheme> forMonth(int? month) => available
      .where(
        (theme) =>
            month == null ||
            theme.months.isEmpty ||
            theme.months.contains(month),
      )
      .toList(growable: false);
  String get monthLabel => months.isEmpty
      ? 'Any month'
      : months.map((m) => monthNames[m - 1]).join(' / ');
}

/// Staff-owned presentation preference. It never changes learning or rewards.
class StudentSeasonalPreference {
  const StudentSeasonalPreference({
    this.theme = 'off',
    this.animationLevel = 'calm',
    this.voicePack = 'off',
  });
  final String theme;
  final String animationLevel;
  final String voicePack;
  factory StudentSeasonalPreference.fromJson(
    Map<String, dynamic> json,
  ) => StudentSeasonalPreference(
    theme: (json['theme'] ?? 'off').toString(),
    voicePack: json['voicePack'] == 'kokoro-free-v1' ? 'kokoro-free-v1' : 'off',
    animationLevel:
        const ['off', 'calm', 'interactive'].contains(json['animationLevel'])
        ? json['animationLevel'].toString()
        : 'calm',
  );
}
