/**
 * WHAT:
 * ResultReportScreen shows one mission or paper-assessment Result Package, lets
 * teachers upload work evidence, apply teacher review scores, and send the
 * package onward.
 * WHY:
 * Teachers need one auditable review screen for mission outcomes and
 * paper-based classroom assessments, including uploaded work samples, manual
 * scoring, and delivery status visibility.
 * HOW:
 * Fetch the result package by id, render meta + evidence dynamically by source
 * and format, upload report screenshots or work files, save teacher review
 * scores, and call send endpoint with chosen channels. Use the downloaded
 * report visual tokens for compact white sections and responsive metadata, with
 * bold high-contrast questions and expected answers in each theory review.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments

import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../../core/constants/app_palette.dart';
import '../../../core/constants/app_spacing.dart';
import '../../../core/utils/focus_mission_api.dart';
import '../../../shared/models/focus_mission_models.dart';
import '../../../shared/widgets/gradient_button.dart';
import '../../../shared/widgets/question_evidence_panel.dart';
import '../../../shared/widgets/question_reference_panel.dart';
import '../../../shared/widgets/safe_link_text.dart';
import '../models/result_report_presentation.dart';

int _asIntValue(dynamic value) {
  if (value is int) {
    return value;
  }
  if (value is num) {
    return value.toInt();
  }
  return int.tryParse(value?.toString() ?? '') ?? 0;
}

String _formatReportDateTime(String? value) {
  if (value == null || value.trim().isEmpty) {
    return '-';
  }
  final parsed = DateTime.tryParse(value)?.toLocal();
  if (parsed == null) {
    return value;
  }
  final month = parsed.month.toString().padLeft(2, '0');
  final day = parsed.day.toString().padLeft(2, '0');
  final hour = parsed.hour.toString().padLeft(2, '0');
  final minute = parsed.minute.toString().padLeft(2, '0');
  return '${parsed.year}-$month-$day $hour:$minute';
}

double _asDoubleValue(dynamic value) {
  if (value is double) {
    return value;
  }
  if (value is int) {
    return value.toDouble();
  }
  if (value is num) {
    return value.toDouble();
  }
  return double.tryParse(value?.toString() ?? '') ?? 0;
}

List<QuestionEvidenceFileData> _questionEvidenceFiles(
  ResultPackageData resultPackage,
  int questionIndex,
) {
  return (resultPackage.evidence['questionEvidenceFiles'] as List<dynamic>? ??
          const [])
      .map(
        (item) => QuestionEvidenceFileData.fromJson(
          (item as Map<dynamic, dynamic>).cast<String, dynamic>(),
        ),
      )
      .where((item) => item.questionIndex == questionIndex)
      .toList(growable: false);
}

String _formatOneDecimal(double value) {
  final normalized = value % 1 == 0
      ? value.toInt().toString()
      : value.toStringAsFixed(1);
  return normalized;
}

Map<String, String> _extractBlankOptions(Map<String, dynamic> blank) {
  final normalized = <String, String>{'A': '', 'B': '', 'C': '', 'D': ''};
  final rawOptions = blank['options'];
  if (rawOptions is Map<dynamic, dynamic>) {
    for (final letter in normalized.keys) {
      normalized[letter] = (rawOptions[letter] ?? '').toString().trim();
    }
  }

  final selectedLetter = (blank['chosenOptionLetter'] ?? '')
      .toString()
      .trim()
      .toUpperCase();
  final selectedText = (blank['chosenOptionText'] ?? '').toString().trim();
  final correctLetter = (blank['correctOptionLetter'] ?? '')
      .toString()
      .trim()
      .toUpperCase();
  final correctText = (blank['correctOptionText'] ?? '').toString().trim();

  if (selectedLetter.isNotEmpty && normalized.containsKey(selectedLetter)) {
    normalized[selectedLetter] = normalized[selectedLetter]!.isNotEmpty
        ? normalized[selectedLetter]!
        : selectedText;
  }
  if (correctLetter.isNotEmpty && normalized.containsKey(correctLetter)) {
    normalized[correctLetter] = normalized[correctLetter]!.isNotEmpty
        ? normalized[correctLetter]!
        : correctText;
  }

  return normalized;
}

Map<String, dynamic>? _findEssayDraftBlank({
  required Map<String, dynamic>? missionDraftJson,
  required String sentenceId,
  required int sentenceIndex,
  required String blankId,
  required int blankIndex,
}) {
  final draftSentences =
      missionDraftJson?['sentences'] as List<dynamic>? ?? const [];
  Map<String, dynamic>? draftSentence;

  if (sentenceId.trim().isNotEmpty) {
    for (final item in draftSentences) {
      final sentence = (item as Map<dynamic, dynamic>).cast<String, dynamic>();
      if ((sentence['id'] ?? '').toString().trim() == sentenceId.trim()) {
        draftSentence = sentence;
        break;
      }
    }
  }
  if (draftSentence == null &&
      sentenceIndex >= 0 &&
      sentenceIndex < draftSentences.length) {
    draftSentence = (draftSentences[sentenceIndex] as Map<dynamic, dynamic>)
        .cast<String, dynamic>();
  }
  if (draftSentence == null) {
    return null;
  }

  final parts = draftSentence['parts'] as List<dynamic>? ?? const [];
  final blankParts = parts
      .where((item) => (item as Map<dynamic, dynamic>)['type'] == 'blank')
      .map((item) => (item as Map<dynamic, dynamic>).cast<String, dynamic>())
      .toList(growable: false);

  if (blankId.trim().isNotEmpty) {
    for (final blank in blankParts) {
      if ((blank['blankId'] ?? '').toString().trim() == blankId.trim()) {
        return blank;
      }
    }
  }
  if (blankIndex >= 0 && blankIndex < blankParts.length) {
    return blankParts[blankIndex];
  }
  return null;
}

class ResultReportScreen extends StatefulWidget {
  const ResultReportScreen({
    super.key,
    required this.session,
    required this.mission,
    required this.student,
    required this.resultPackageId,
    required this.api,
    this.readOnly = false,
    this.useManagementAccess = false,
    this.onSwitchStudentRequested,
  });

  final AuthSession session;
  final MissionPayload mission;
  final StudentSummary student;
  final String resultPackageId;
  final FocusMissionApi api;
  final bool readOnly;
  final bool useManagementAccess;
  final Future<void> Function()? onSwitchStudentRequested;

  @override
  State<ResultReportScreen> createState() => _ResultReportScreenState();
}

class _ResultReportScreenState extends State<ResultReportScreen> {
  final TextEditingController _recipientsController = TextEditingController();
  final GlobalKey _reportBoundaryKey = GlobalKey();
  final Map<int, TextEditingController> _theoryScoreControllers =
      <int, TextEditingController>{};
  final Map<int, TextEditingController> _theoryFeedbackControllers =
      <int, TextEditingController>{};
  final TextEditingController _manualFeedbackController =
      TextEditingController();

  late Future<ResultPackageData?> _future;
  late String _activeResultPackageId;
  bool _isSending = false;
  bool _isCapturing = false;
  bool _isSavingTheoryScore = false;
  bool _isSavingManualScore = false;
  bool _isCreatingManualResult = false;
  bool _sendInApp = true;
  bool _sendEmail = true;
  bool _attachScreenshot = true;
  String _screenshotUrl = '';
  String _uploadedWorkMimeType = '';
  String _uploadedWorkFileName = '';
  String _theoryControllerSeed = '';
  String _manualReviewSeed = '';
  int _manualScoreTotal = 10;
  int _manualScoreCorrect = 0;

  @override
  void initState() {
    super.initState();
    _activeResultPackageId = widget.resultPackageId.trim();
    _future = _loadResultPackage();
  }

  @override
  void dispose() {
    _recipientsController.dispose();
    _manualFeedbackController.dispose();
    for (final controller in _theoryScoreControllers.values) {
      controller.dispose();
    }
    for (final controller in _theoryFeedbackControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<ResultPackageData?> _loadResultPackage() async {
    if (_activeResultPackageId.trim().isEmpty) {
      return null;
    }

    if (widget.readOnly && widget.useManagementAccess) {
      try {
        return await widget.api.getManagementResultPackage(
          token: widget.session.token,
          resultPackageId: _activeResultPackageId,
        );
      } on FocusMissionApiException catch (error) {
        if (error.message.toLowerCase().contains('result package not found')) {
          return null;
        }
        rethrow;
      }
    }

    try {
      return await widget.api.getTeacherResultPackage(
        token: widget.session.token,
        resultPackageId: _activeResultPackageId,
      );
    } on FocusMissionApiException catch (error) {
      if (error.message.toLowerCase().contains('result package not found')) {
        return null;
      }
      rethrow;
    }
  }

  Future<void> _refreshResultPackage() async {
    setState(() {
      _future = _loadResultPackage();
    });
  }

  Future<void> _refreshNoResultState() async {
    if (widget.readOnly || widget.useManagementAccess) {
      await _refreshResultPackage();
      return;
    }

    if (widget.mission.id.trim().isEmpty) {
      await _refreshResultPackage();
      return;
    }

    setState(() {
      _future = () async {
        final recentMissions = await widget.api.fetchTeacherRecentMissions(
          token: widget.session.token,
          studentId: widget.student.id,
        );
        MissionPayload? latestMission;
        for (final mission in recentMissions) {
          if (mission.id == widget.mission.id) {
            latestMission = mission;
            break;
          }
        }
        final refreshedResultPackageId =
            latestMission?.latestResultPackageId.trim() ?? '';
        if (refreshedResultPackageId.isNotEmpty) {
          _activeResultPackageId = refreshedResultPackageId;
        }
        return _loadResultPackage();
      }();
    });
  }

  Future<void> _createManualResultFromUpload() async {
    if (_isCreatingManualResult ||
        widget.readOnly ||
        widget.useManagementAccess) {
      return;
    }

    try {
      final result = await FilePicker.platform.pickFiles(
        withData: true,
        type: FileType.custom,
        allowedExtensions: const ['pdf', 'png', 'jpg', 'jpeg', 'webp', 'bmp'],
      );

      if (result == null || result.files.isEmpty) {
        return;
      }

      final file = result.files.single;
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty) {
        throw const FocusMissionApiException(
          'The selected file could not be read. Try again.',
        );
      }
      if (widget.mission.id.trim().isEmpty) {
        final subjectId = (widget.mission.subject?.id ?? '').trim();
        final targetDate = (widget.mission.availableOnDate ?? '').trim();
        final sessionType = widget.mission.sessionType.trim();
        if (subjectId.isEmpty || targetDate.isEmpty || sessionType.isEmpty) {
          throw const FocusMissionApiException(
            'Pick a valid lesson subject and date before uploading a paper result.',
          );
        }
      }

      setState(() => _isCreatingManualResult = true);

      final resultPackage = widget.mission.id.trim().isNotEmpty
          ? await widget.api.createTeacherManualResultPackage(
              token: widget.session.token,
              missionId: widget.mission.id,
              fileBytes: bytes,
              fileName: file.name,
            )
          : await widget.api.createTeacherPaperResultPackage(
              token: widget.session.token,
              studentId: widget.student.id,
              subjectId: (widget.mission.subject?.id ?? '').trim(),
              sessionType: widget.mission.sessionType.trim(),
              targetDate: (widget.mission.availableOnDate ?? '').trim(),
              fileBytes: bytes,
              fileName: file.name,
            );

      if (!mounted) {
        return;
      }

      _activeResultPackageId = resultPackage.id;
      _theoryControllerSeed = '';
      _manualReviewSeed = '';
      _screenshotUrl = '';
      _uploadedWorkMimeType = '';
      _uploadedWorkFileName = '';
      setState(() {
        _future = Future<ResultPackageData?>.value(resultPackage);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.mission.id.trim().isEmpty
                ? 'Paper result created for this lesson. Review and score it below.'
                : 'Manual result created. Review and score it below.',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      if (mounted) {
        setState(() => _isCreatingManualResult = false);
      }
    }
  }

  List<Map<String, dynamic>> _theoryQuestions(ResultPackageData resultPackage) {
    final questions =
        resultPackage.evidence['questions'] as List<dynamic>? ?? const [];
    return questions
        .map((item) => (item as Map<dynamic, dynamic>).cast<String, dynamic>())
        .toList(growable: false);
  }

  void _syncTheoryReviewControllers(ResultPackageData resultPackage) {
    if (resultPackage.missionType != 'THEORY') {
      return;
    }

    final questions = _theoryQuestions(resultPackage);
    final nextSeed =
        '${resultPackage.id}:${resultPackage.updatedAt ?? ''}:${questions.length}';
    if (_theoryControllerSeed == nextSeed) {
      return;
    }

    for (final controller in _theoryScoreControllers.values) {
      controller.dispose();
    }
    for (final controller in _theoryFeedbackControllers.values) {
      controller.dispose();
    }
    _theoryScoreControllers.clear();
    _theoryFeedbackControllers.clear();

    for (var index = 0; index < questions.length; index += 1) {
      final question = questions[index];
      final scoreValue = question['teacherScorePercent'];
      _theoryScoreControllers[index] = TextEditingController(
        text: scoreValue == null ? '' : scoreValue.toString(),
      );
      _theoryFeedbackControllers[index] = TextEditingController(
        text: (question['teacherFeedback'] ?? '').toString(),
      );
    }

    _theoryControllerSeed = nextSeed;
  }

  Map<String, dynamic>? _latestTeacherUpload(ResultPackageData resultPackage) {
    final uploads =
        resultPackage.evidence['teacherUploads'] as List<dynamic>? ?? const [];
    for (final item in uploads) {
      if (item is Map<dynamic, dynamic>) {
        return item.cast<String, dynamic>();
      }
    }

    final latestUrl = (resultPackage.evidence['latestTeacherUploadUrl'] ?? '')
        .toString()
        .trim();
    if (latestUrl.isEmpty) {
      return null;
    }

    return <String, dynamic>{
      'url': latestUrl,
      'mimeType': (resultPackage.evidence['latestTeacherUploadMimeType'] ?? '')
          .toString(),
      'fileName': (resultPackage.evidence['latestTeacherUploadFileName'] ?? '')
          .toString(),
      'uploadedAt': (resultPackage.evidence['latestTeacherUploadAt'] ?? '')
          .toString(),
    };
  }

  void _syncManualReviewState(ResultPackageData resultPackage) {
    if (resultPackage.missionType == 'THEORY') {
      return;
    }

    final teacherReview =
        resultPackage.evidence['teacherReview'] is Map<dynamic, dynamic>
        ? (resultPackage.evidence['teacherReview'] as Map<dynamic, dynamic>)
              .cast<String, dynamic>()
        : const <String, dynamic>{};
    final nextSeed =
        '${resultPackage.id}:${resultPackage.updatedAt ?? ''}:${teacherReview['scoredAt'] ?? ''}:${teacherReview['scoreCorrect'] ?? ''}:${teacherReview['scoreTotal'] ?? ''}';
    if (_manualReviewSeed == nextSeed) {
      return;
    }

    final savedTotal = _asIntValue(teacherReview['scoreTotal']);
    final initialTotal = [10, 30, 50, 100].contains(savedTotal)
        ? savedTotal
        : ([10, 30, 50, 100].contains(resultPackage.meta.scoreTotal)
              ? resultPackage.meta.scoreTotal
              : 10);
    final savedCorrect = _asIntValue(teacherReview['scoreCorrect']);
    final derivedCorrect = savedCorrect > 0
        ? savedCorrect
        : ((resultPackage.meta.scorePercent / 100) * initialTotal).round();

    _manualScoreTotal = initialTotal;
    _manualScoreCorrect = derivedCorrect.clamp(0, initialTotal);
    _manualFeedbackController.text = (teacherReview['teacherFeedback'] ?? '')
        .toString();
    _manualReviewSeed = nextSeed;
  }

  int? _parseTheoryScore(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return null;
    }
    final parsed = int.tryParse(trimmed);
    if (parsed == null || parsed < 0 || parsed > 100) {
      return null;
    }
    return parsed;
  }

  void _setTheoryScoreValue(int questionIndex, int score) {
    final controller = _theoryScoreControllers[questionIndex];
    if (controller == null) {
      return;
    }

    final normalizedScore = score.clamp(0, 100);
    controller.text = normalizedScore.toString();
    setState(() {});
  }

  void _adjustTheoryScoreValue(int questionIndex, int delta) {
    final controller = _theoryScoreControllers[questionIndex];
    if (controller == null) {
      return;
    }

    final currentScore = _parseTheoryScore(controller.text) ?? 70;
    _setTheoryScoreValue(questionIndex, currentScore + delta);
  }

  void _clearTheoryScoreValue(int questionIndex) {
    final controller = _theoryScoreControllers[questionIndex];
    if (controller == null) {
      return;
    }

    controller.clear();
    setState(() {});
  }

  bool _allTheoryScoresValid(ResultPackageData resultPackage) {
    final questions = _theoryQuestions(resultPackage);
    if (questions.isEmpty) {
      return false;
    }
    for (var index = 0; index < questions.length; index += 1) {
      final controller = _theoryScoreControllers[index];
      if (controller == null || _parseTheoryScore(controller.text) == null) {
        return false;
      }
    }
    return true;
  }

  double _draftTheoryAverage(ResultPackageData resultPackage) {
    final questions = _theoryQuestions(resultPackage);
    if (questions.isEmpty) {
      return 0;
    }
    var total = 0;
    var count = 0;
    for (var index = 0; index < questions.length; index += 1) {
      final controller = _theoryScoreControllers[index];
      final parsed = controller == null
          ? null
          : _parseTheoryScore(controller.text);
      if (parsed == null) {
        continue;
      }
      total += parsed;
      count += 1;
    }
    if (count == 0) {
      return 0;
    }
    return total / count;
  }

  int _draftTheoryScoredCount(ResultPackageData resultPackage) {
    final questions = _theoryQuestions(resultPackage);
    if (questions.isEmpty) {
      return 0;
    }

    var count = 0;
    for (var index = 0; index < questions.length; index += 1) {
      final controller = _theoryScoreControllers[index];
      final parsed = controller == null
          ? null
          : _parseTheoryScore(controller.text);
      if (parsed != null) {
        count += 1;
      }
    }
    return count;
  }

  int _draftTheoryProjectedXp(ResultPackageData resultPackage) {
    final average = _draftTheoryAverage(resultPackage);
    final xpMax = _asIntValue(resultPackage.evidence['xpMax']);
    final safeXpMax = xpMax <= 0 ? 50 : xpMax;
    return ((average / 100) * safeXpMax).round();
  }

  Future<void> _saveTheoryScores(ResultPackageData resultPackage) async {
    if (_isSavingTheoryScore) {
      return;
    }

    final questions = _theoryQuestions(resultPackage);
    if (questions.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No theory questions were found to score.'),
        ),
      );
      return;
    }

    if (!_allTheoryScoresValid(resultPackage)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Enter a score between 0 and 100 for every theory question.',
          ),
        ),
      );
      return;
    }

    final payload = <Map<String, dynamic>>[];
    for (var index = 0; index < questions.length; index += 1) {
      final scoreController = _theoryScoreControllers[index];
      final feedbackController = _theoryFeedbackControllers[index];
      final parsedScore = scoreController == null
          ? null
          : _parseTheoryScore(scoreController.text);
      if (parsedScore == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Each theory question must have a valid score.'),
          ),
        );
        return;
      }
      payload.add({
        'questionIndex': index,
        'teacherScorePercent': parsedScore,
        'teacherFeedback': feedbackController?.text.trim() ?? '',
      });
    }

    setState(() => _isSavingTheoryScore = true);
    try {
      final updatedResultPackage = await widget.api
          .scoreTeacherTheoryResultPackage(
            token: widget.session.token,
            resultPackageId: _activeResultPackageId,
            questions: payload,
          );

      if (!mounted) {
        return;
      }

      // WHY: Resetting the controller seed forces the saved teacher scores to
      // rehydrate from the backend snapshot, which keeps local edit state aligned
      // with the audited result package after scoring or rescoring.
      _theoryControllerSeed = '';
      setState(() {
        _future = Future<ResultPackageData>.value(updatedResultPackage);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Theory score saved and XP updated.')),
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      if (mounted) {
        setState(() => _isSavingTheoryScore = false);
      }
    }
  }

  Future<void> _saveManualScore(ResultPackageData resultPackage) async {
    if (_isSavingManualScore) {
      return;
    }

    setState(() => _isSavingManualScore = true);
    try {
      final updatedResultPackage = await widget.api
          .scoreTeacherManualResultPackage(
            token: widget.session.token,
            resultPackageId: _activeResultPackageId,
            scoreCorrect: _manualScoreCorrect,
            scoreTotal: _manualScoreTotal,
            teacherFeedback: _manualFeedbackController.text.trim(),
          );

      if (!mounted) {
        return;
      }

      _manualReviewSeed = '';
      setState(() {
        _future = Future<ResultPackageData>.value(updatedResultPackage);
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Teacher score saved.')));
    } catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      if (mounted) {
        setState(() => _isSavingManualScore = false);
      }
    }
  }

  Widget _buildTheoryReviewPanel(ResultPackageData resultPackage) {
    final evidence = resultPackage.evidence;
    final questions = _theoryQuestions(resultPackage);
    final reviewStatus = (evidence['reviewStatus'] ?? 'pending_review')
        .toString()
        .trim();
    final xpMax = _asIntValue(evidence['xpMax']);
    final safeXpMax = xpMax <= 0 ? 50 : xpMax;
    final storedAverage = _asDoubleValue(
      evidence['averageTeacherScorePercent'],
    );
    final storedXpAwarded = _asIntValue(evidence['xpAwarded']);
    final liveAverage = _draftTheoryAverage(resultPackage);
    final scoredCount = _draftTheoryScoredCount(resultPackage);
    final totalQuestions = questions.length;
    final hasLiveScores = scoredCount > 0;
    final averageToShow = hasLiveScores ? liveAverage : storedAverage;
    final projectedXp = hasLiveScores
        ? _draftTheoryProjectedXp(resultPackage)
        : storedXpAwarded;
    final meetsAveragePassLevel = averageToShow >= 70;
    final averagePillBackground = meetsAveragePassLevel
        ? AppPalette.mint.withValues(alpha: 0.16)
        : AppPalette.sun.withValues(alpha: 0.26);
    final averagePillTextColor = meetsAveragePassLevel
        ? AppPalette.mint
        : const Color(0xFFB54708);
    final actionLabel = reviewStatus == 'scored'
        ? 'Update Theory Score'
        : 'Finalize Theory Score';
    final buttonEnabled =
        _allTheoryScoresValid(resultPackage) && !_isSavingTheoryScore;

    return _ReportSection(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Theory Review', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          Text(
            'Score each theory answer using /100, not /10. Theory missions keep a fixed $safeXpMax XP budget, and certification passes when the overall average is 70% or higher.',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: AppPalette.textMuted),
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(AppSpacing.item),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.82),
              borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
              border: Border.all(
                color: AppPalette.primaryBlue.withValues(alpha: 0.24),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Scoring guide',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 6),
                Text(
                  'Enter scores like 60, 75, or 100. Do not enter 6, 7, or 10. A score of 70 or above shows pass-level quality for that answer, but the final certification decision uses the average across all theory questions.',
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: AppPalette.textMuted),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.compact),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _Pill(
                label:
                    'Review: ${reviewStatus == 'scored' ? 'Scored' : 'Pending review'}',
              ),
              _Pill(
                label: hasLiveScores
                    ? 'Live average: ${_formatOneDecimal(averageToShow)}%'
                    : 'Average: ${_formatOneDecimal(averageToShow)}%',
                backgroundColor: averagePillBackground,
                textColor: averagePillTextColor,
              ),
              _Pill(label: 'Scored now: $scoredCount/$totalQuestions'),
              _Pill(
                label: hasLiveScores
                    ? 'Live XP: $projectedXp/$safeXpMax'
                    : 'Projected XP: $projectedXp/$safeXpMax',
                backgroundColor: averagePillBackground,
                textColor: averagePillTextColor,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.compact),
          ...questions.asMap().entries.map((entry) {
            final index = entry.key;
            final question = entry.value;
            final minimumWordCount = _asIntValue(question['minimumWordCount']);
            final studentWordCount = _asIntValue(question['studentWordCount']);
            final meetsMinimumWords = question['meetsMinimumWords'] == true;
            final learnFirst = (question['learnFirst'] ?? '').toString().trim();
            final expectedAnswer = (question['expectedAnswer'] ?? '')
                .toString()
                .trim();
            final studentAnswer = (question['studentAnswer'] ?? '')
                .toString()
                .trim();
            final scoreController = _theoryScoreControllers[index]!;
            final feedbackController = _theoryFeedbackControllers[index]!;
            final currentScore = _parseTheoryScore(scoreController.text);
            final showsPassLevel = currentScore != null && currentScore >= 70;
            final displayScore = currentScore ?? 70;

            return Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: AppSpacing.compact),
              padding: const EdgeInsets.all(AppSpacing.item),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.92),
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                border: Border.all(
                  color: meetsMinimumWords
                      ? AppPalette.mint.withValues(alpha: 0.45)
                      : AppPalette.orange.withValues(alpha: 0.45),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'Theory ${index + 1}',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),

                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: meetsMinimumWords
                              ? AppPalette.mint.withValues(alpha: 0.2)
                              : AppPalette.sun.withValues(alpha: 0.25),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '$studentWordCount/$minimumWordCount words',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: AppPalette.navy,
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                      ),
                      if (currentScore != null) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: showsPassLevel
                                ? AppPalette.mint.withValues(alpha: 0.18)
                                : const Color(0xFFFFF0F0),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            showsPassLevel
                                ? '70+ pass-level answer'
                                : 'Below 70',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: showsPassLevel
                                      ? AppPalette.mint
                                      : const Color(0xFFB42318),
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    (question['questionText'] ?? '').toString(),
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: ResultReportVisualTokens.navy,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (learnFirst.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      'Learn First',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppPalette.textMuted,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      learnFirst,
                      style: Theme.of(
                        context,
                      ).textTheme.bodySmall?.copyWith(color: AppPalette.navy),
                    ),
                  ],
                  if (expectedAnswer.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      'Expected answer',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppPalette.textMuted,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      expectedAnswer,
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        color: ResultReportVisualTokens.success,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Text(
                    resultStudentAnswerHeading(resultPackage.meta.studentName),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppPalette.textMuted,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FBFF),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: SafeLinkText(
                      studentAnswer.isEmpty
                          ? 'No written answer recorded.'
                          : studentAnswer,
                      style: Theme.of(
                        context,
                      ).textTheme.bodySmall?.copyWith(color: AppPalette.navy),
                    ),
                  ),
                  const SizedBox(height: 10),
                  QuestionReferencePanel(
                    api: widget.api,
                    token: widget.session.token,
                    missionId: resultPackage.missionId,
                    questionIndex: index,
                    actorId: widget.session.user.id,
                    asTeacher: true,
                    allowEdit: !widget.readOnly,
                  ),
                  QuestionEvidencePanel(
                    api: widget.api,
                    token: widget.session.token,
                    missionId: resultPackage.missionId,
                    questionIndex: index,
                    asTeacher: true,
                    allowUpload: !widget.readOnly,
                    title: 'Uploaded evidence',
                    initialFiles: _questionEvidenceFiles(resultPackage, index),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'Teacher score (/100)',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppPalette.textMuted,
                          fontWeight: FontWeight.w700,
                        ),
                      ),

                      TextButton(
                        onPressed: currentScore == null
                            ? null
                            : () => _clearTheoryScoreValue(index),
                        child: const Text('Clear'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [40, 55, 70, 85, 100]
                        .map((score) {
                          final selected = currentScore == score;
                          return InkWell(
                            onTap: () => _setTheoryScoreValue(index, score),
                            borderRadius: BorderRadius.circular(999),
                            child: Ink(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: selected
                                    ? AppPalette.primaryBlue.withValues(
                                        alpha: 0.14,
                                      )
                                    : Colors.white,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: selected
                                      ? AppPalette.primaryBlue
                                      : const Color(0xFFD9E7FF),
                                ),
                              ),
                              child: Text(
                                '$score',
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(
                                      color: selected
                                          ? AppPalette.primaryBlue
                                          : AppPalette.navy,
                                      fontWeight: FontWeight.w700,
                                    ),
                              ),
                            ),
                          );
                        })
                        .toList(growable: false),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FBFF),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFD9E7FF)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            FilledButton.tonalIcon(
                              onPressed: () =>
                                  _adjustTheoryScoreValue(index, -5),
                              icon: const Icon(Icons.remove_rounded),
                              label: const Text('5'),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                children: [
                                  Text(
                                    currentScore == null
                                        ? 'Score not set yet'
                                        : '$displayScore / 100',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium
                                        ?.copyWith(
                                          color: AppPalette.navy,
                                          fontWeight: FontWeight.w800,
                                        ),
                                    textAlign: TextAlign.center,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    currentScore == null
                                        ? 'Tap a preset or move the slider to set the score.'
                                        : showsPassLevel
                                        ? 'Pass-level answer for this question'
                                        : 'Below pass-level for this question',
                                    style: Theme.of(context).textTheme.bodySmall
                                        ?.copyWith(
                                          color: currentScore == null
                                              ? AppPalette.textMuted
                                              : showsPassLevel
                                              ? AppPalette.mint
                                              : const Color(0xFFB42318),
                                          fontWeight: FontWeight.w700,
                                        ),
                                    textAlign: TextAlign.center,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            FilledButton.tonalIcon(
                              onPressed: () =>
                                  _adjustTheoryScoreValue(index, 5),
                              icon: const Icon(Icons.add_rounded),
                              label: const Text('5'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            activeTrackColor: AppPalette.primaryBlue,
                            inactiveTrackColor: Colors.white.withValues(
                              alpha: 0.82,
                            ),
                            thumbColor: AppPalette.aqua,
                            overlayColor: AppPalette.primaryBlue.withValues(
                              alpha: 0.12,
                            ),
                            valueIndicatorColor: AppPalette.primaryBlue,
                          ),
                          child: Slider(
                            min: 0,
                            max: 100,
                            divisions: 100,
                            value: displayScore.toDouble(),
                            label: '$displayScore',
                            onChanged: (value) =>
                                _setTheoryScoreValue(index, value.round()),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Guide: 70+ shows pass-level quality for this answer. Final certification still depends on the average across all theory questions.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppPalette.textMuted,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: feedbackController,
                    minLines: 2,
                    maxLines: 4,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Teacher feedback (optional)',
                      hintText: 'Add short, concrete feedback for this answer.',
                    ),
                  ),
                ],
              ),
            );
          }),
          const SizedBox(height: 4),
          IgnorePointer(
            ignoring: !buttonEnabled,
            child: Opacity(
              opacity: buttonEnabled ? 1 : 0.5,
              child: GradientButton(
                label: _isSavingTheoryScore
                    ? 'Saving theory score...'
                    : actionLabel,
                colors: const [AppPalette.primaryBlue, AppPalette.aqua],
                onPressed: () => _saveTheoryScores(resultPackage),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildManualReviewPanel(ResultPackageData resultPackage) {
    final xpMax = widget.mission.xpReward <= 0 ? 50 : widget.mission.xpReward;
    final projectedPercent = _manualScoreTotal <= 0
        ? 0
        : ((_manualScoreCorrect / _manualScoreTotal) * 100).round();
    final projectedXp = ((projectedPercent / 100) * xpMax).round();
    final teacherReview =
        resultPackage.evidence['teacherReview'] is Map<dynamic, dynamic>
        ? (resultPackage.evidence['teacherReview'] as Map<dynamic, dynamic>)
              .cast<String, dynamic>()
        : const <String, dynamic>{};
    final savedAt = (teacherReview['scoredAt'] ?? '').toString().trim();

    return _ReportSection(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Teacher Review Score',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          Text(
            'Upload the student work if needed, then score it out of 10, 30, 50, or 100. XP updates from the final percentage.',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: AppPalette.textMuted),
          ),
          const SizedBox(height: AppSpacing.compact),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _Pill(
                label: 'Current score: $_manualScoreCorrect/$_manualScoreTotal',
              ),
              _Pill(label: 'Percent: $projectedPercent%'),
              _Pill(label: 'Projected XP: $projectedXp/$xpMax'),
              if (savedAt.isNotEmpty)
                _Pill(label: 'Saved: ${_formatReportDateTime(savedAt)}'),
            ],
          ),
          const SizedBox(height: AppSpacing.compact),
          Text('Score total', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [10, 30, 50, 100]
                .map((total) {
                  final selected = _manualScoreTotal == total;
                  return InkWell(
                    onTap: () {
                      setState(() {
                        _manualScoreTotal = total;
                        if (_manualScoreCorrect > total) {
                          _manualScoreCorrect = total;
                        }
                      });
                    },
                    borderRadius: BorderRadius.circular(999),
                    child: Ink(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: selected
                            ? AppPalette.primaryBlue.withValues(alpha: 0.14)
                            : Colors.white,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: selected
                              ? AppPalette.primaryBlue
                              : const Color(0xFFD9E7FF),
                        ),
                      ),
                      child: Text(
                        '/$total',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: selected
                              ? AppPalette.primaryBlue
                              : AppPalette.navy,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  );
                })
                .toList(growable: false),
          ),
          const SizedBox(height: AppSpacing.compact),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FBFF),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFD9E7FF)),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: () {
                        setState(() {
                          _manualScoreCorrect = (_manualScoreCorrect - 1).clamp(
                            0,
                            _manualScoreTotal,
                          );
                        });
                      },
                      icon: const Icon(Icons.remove_rounded),
                      label: const Text('1'),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        children: [
                          Text(
                            '$_manualScoreCorrect / $_manualScoreTotal',
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(
                                  color: AppPalette.navy,
                                  fontWeight: FontWeight.w800,
                                ),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '$projectedPercent%',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: AppPalette.textMuted,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    FilledButton.tonalIcon(
                      onPressed: () {
                        setState(() {
                          _manualScoreCorrect = (_manualScoreCorrect + 1).clamp(
                            0,
                            _manualScoreTotal,
                          );
                        });
                      },
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('1'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    activeTrackColor: AppPalette.primaryBlue,
                    inactiveTrackColor: Colors.white.withValues(alpha: 0.82),
                    thumbColor: AppPalette.aqua,
                    overlayColor: AppPalette.primaryBlue.withValues(
                      alpha: 0.12,
                    ),
                    valueIndicatorColor: AppPalette.primaryBlue,
                  ),
                  child: Slider(
                    min: 0,
                    max: _manualScoreTotal.toDouble(),
                    divisions: _manualScoreTotal,
                    value: _manualScoreCorrect.toDouble().clamp(
                      0,
                      _manualScoreTotal.toDouble(),
                    ),
                    label: '$_manualScoreCorrect',
                    onChanged: (value) {
                      setState(() {
                        _manualScoreCorrect = value.round().clamp(
                          0,
                          _manualScoreTotal,
                        );
                      });
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _manualFeedbackController,
            minLines: 2,
            maxLines: 4,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Teacher feedback (optional)',
              hintText: 'Add short, concrete feedback for the uploaded work.',
            ),
          ),
          const SizedBox(height: AppSpacing.compact),
          GradientButton(
            label: _isSavingManualScore
                ? 'Saving teacher score...'
                : 'Save Teacher Score',
            colors: const [AppPalette.primaryBlue, AppPalette.aqua],
            onPressed: _isSavingManualScore
                ? () {}
                : () => _saveManualScore(resultPackage),
          ),
        ],
      ),
    );
  }

  Widget _buildNoResultState() {
    final isTeacherEditable = !widget.readOnly && !widget.useManagementAccess;
    final isLessonSlotFallback = widget.mission.id.trim().isEmpty;
    final formatLabel = widget.mission.draftFormat == 'THEORY'
        ? isLessonSlotFallback
              ? 'No paper assessment has been uploaded for this lesson slot yet. Upload the student work first, then score each theory answer on the next screen.'
              : 'Upload the student work first, then score each theory answer on the next screen.'
        : isLessonSlotFallback
        ? 'No paper assessment has been uploaded for this lesson slot yet. Upload the student work first, then save the teacher review score out of 10, 30, 50, or 100.'
        : 'Upload the student work first, then save the teacher review score out of 10, 30, 50, or 100.';
    final noResultSummary = isLessonSlotFallback
        ? 'No saved paper result exists yet for ${widget.student.name} in this ${widget.mission.sessionType} ${widget.mission.subject?.name ?? 'lesson'} slot.'
        : 'This mission does not have a saved result package yet for ${widget.student.name}.';

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.screen),
        child: _ReportSection(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'No result available yet',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              Text(
                noResultSummary,
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: AppPalette.textMuted),
              ),
              if (isTeacherEditable) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(AppSpacing.item),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.88),
                    borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                  ),
                  child: Text(
                    formatLabel,
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: AppPalette.navy),
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.section),
              if (isTeacherEditable)
                GradientButton(
                  label: _isCreatingManualResult
                      ? 'Uploading result...'
                      : 'Upload Result',
                  colors: const [AppPalette.sun, AppPalette.orange],
                  onPressed: _isCreatingManualResult
                      ? () {}
                      : _createManualResultFromUpload,
                ),
              const SizedBox(height: AppSpacing.compact),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  TextButton.icon(
                    onPressed: _refreshNoResultState,
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Refresh'),
                  ),
                  if (isTeacherEditable &&
                      widget.onSwitchStudentRequested != null)
                    TextButton.icon(
                      onPressed: () async {
                        Navigator.of(context).pop();
                        await widget.onSwitchStudentRequested!.call();
                      },
                      icon: const Icon(Icons.swap_horiz_rounded),
                      label: const Text('Switch student'),
                    ),
                  TextButton.icon(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.arrow_back_rounded),
                    label: const Text('Back'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ResultReportVisualTokens.neutralSurface,
      body: SafeArea(
        child: FutureBuilder<ResultPackageData?>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }

            if (snapshot.hasError) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.screen),
                  child: _ReportSection(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Could not load result report',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: AppSpacing.item),
                        Text(
                          snapshot.error.toString(),
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                        const SizedBox(height: AppSpacing.section),
                        GradientButton(
                          label: 'Back',
                          colors: AppPalette.teacherGradient,
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }

            final resultPackage = snapshot.data;
            if (resultPackage == null) {
              return _buildNoResultState();
            }
            _syncTheoryReviewControllers(resultPackage);
            _syncManualReviewState(resultPackage);
            final latestTeacherUpload = _latestTeacherUpload(resultPackage);
            final effectiveScreenshotUrl = _screenshotUrl.trim().isNotEmpty
                ? _screenshotUrl.trim()
                : ((latestTeacherUpload?['url'] ?? '')
                          .toString()
                          .trim()
                          .isNotEmpty
                      ? (latestTeacherUpload?['url'] ?? '').toString().trim()
                      : _latestScreenshotFromLogs(resultPackage.sendLogs));
            final effectiveUploadMimeType =
                _uploadedWorkMimeType.trim().isNotEmpty
                ? _uploadedWorkMimeType.trim()
                : ((latestTeacherUpload?['mimeType'] ?? '')
                          .toString()
                          .trim()
                          .isNotEmpty
                      ? (latestTeacherUpload?['mimeType'] ?? '')
                            .toString()
                            .trim()
                      : (effectiveScreenshotUrl.trim().isNotEmpty
                            ? 'image/png'
                            : ''));
            final effectiveUploadFileName =
                _uploadedWorkFileName.trim().isNotEmpty
                ? _uploadedWorkFileName.trim()
                : ((latestTeacherUpload?['fileName'] ?? '')
                          .toString()
                          .trim()
                          .isNotEmpty
                      ? (latestTeacherUpload?['fileName'] ?? '')
                            .toString()
                            .trim()
                      : (effectiveScreenshotUrl.trim().isNotEmpty
                            ? 'Captured report view'
                            : ''));
            final absoluteScreenshotUrl = widget.api.resolveApiUrl(
              effectiveScreenshotUrl,
            );
            final evidenceQuestionIndexes =
                (resultPackage.evidence['questionEvidenceFiles']
                            as List<dynamic>? ??
                        const [])
                    .map((item) => _asIntValue((item as Map)['questionIndex']))
                    .toSet()
                    .toList()
                  ..sort();

            return SingleChildScrollView(
              padding: EdgeInsets.all(
                MediaQuery.sizeOf(context).width < 600 ? 12 : 24,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1020),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          TextButton.icon(
                            onPressed: () => Navigator.of(context).pop(),
                            icon: const Icon(Icons.arrow_back_rounded),
                            label: const Text('Back'),
                          ),
                          const Spacer(),
                          TextButton.icon(
                            onPressed: _refreshResultPackage,
                            icon: const Icon(Icons.refresh_rounded),
                            label: const Text('Refresh'),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.compact),
                      _ReportSection(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'FOCUS MISSION · RESULT REPORT',
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(
                                    color: ResultReportVisualTokens.accent,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 1,
                                  ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              widget.readOnly
                                  ? 'Student Result Report'
                                  : 'Result Report',
                              style: Theme.of(context).textTheme.headlineSmall
                                  ?.copyWith(
                                    color: ResultReportVisualTokens.navy,
                                    fontWeight: FontWeight.w800,
                                  ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '${resultPackage.displayTitle} · ${resultStudentName(resultPackage.meta.studentName, fallback: widget.student.name)}',
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(
                                    color: ResultReportVisualTokens.navy,
                                  ),
                            ),
                            const SizedBox(height: AppSpacing.item),
                            _StatusPanel(resultPackage: resultPackage),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppSpacing.item),
                      RepaintBoundary(
                        key: _reportBoundaryKey,
                        child: Column(
                          children: [
                            _MetaPanel(resultPackage: resultPackage),
                            if (resultPackage.certification != null) ...[
                              const SizedBox(height: AppSpacing.item),
                              _CertificationPanel(
                                certification: resultPackage.certification!,
                                missionType: resultPackage.missionType,
                              ),
                            ],
                            const SizedBox(height: AppSpacing.item),
                            _EvidencePanel(
                              resultPackage: resultPackage,
                              missionDraftJson: widget.mission.draftJson,
                            ),
                          ],
                        ),
                      ),
                      if (resultPackage.missionType == 'ESSAY_BUILDER')
                        QuestionReferencePanel(
                          api: widget.api,
                          token: widget.session.token,
                          missionId: resultPackage.missionId,
                          questionIndex: 0,
                          actorId: widget.session.user.id,
                          asTeacher: true,
                          allowEdit: !widget.readOnly,
                        ),
                      if (widget.readOnly &&
                          resultPackage.missionType == 'THEORY')
                        ...List.generate(
                          (resultPackage.evidence['questions']
                                      as List<dynamic>? ??
                                  const [])
                              .length,
                          (index) => Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Theory ${index + 1} references'),
                              QuestionReferencePanel(
                                api: widget.api,
                                token: widget.session.token,
                                missionId: resultPackage.missionId,
                                questionIndex: index,
                                actorId: widget.session.user.id,
                                asTeacher: true,
                                allowEdit: false,
                              ),
                            ],
                          ),
                        ),
                      if (!widget.readOnly &&
                          resultPackage.missionType == 'THEORY') ...[
                        const SizedBox(height: AppSpacing.item),
                        _buildTheoryReviewPanel(resultPackage),
                      ],
                      if (!widget.readOnly &&
                          resultPackage.missionType != 'THEORY') ...[
                        const SizedBox(height: AppSpacing.item),
                        _buildManualReviewPanel(resultPackage),
                      ],
                      if (widget.readOnly)
                        ...evidenceQuestionIndexes.map(
                          (index) => Padding(
                            padding: const EdgeInsets.only(
                              top: AppSpacing.item,
                            ),
                            child: QuestionEvidencePanel(
                              api: widget.api,
                              token: widget.session.token,
                              missionId: resultPackage.missionId,
                              questionIndex: index,
                              asTeacher: true,
                              allowUpload: false,
                              title: 'Question ${index + 1} uploaded evidence',
                              initialFiles: _questionEvidenceFiles(
                                resultPackage,
                                index,
                              ),
                            ),
                          ),
                        ),
                      if (!widget.readOnly &&
                          resultPackage.missionType == 'QUESTIONS')
                        ...List.generate(
                          (resultPackage.evidence['questions']
                                      as List<dynamic>? ??
                                  const [])
                              .length,
                          (index) => Padding(
                            padding: const EdgeInsets.only(
                              top: AppSpacing.item,
                            ),
                            child: QuestionEvidencePanel(
                              api: widget.api,
                              token: widget.session.token,
                              missionId: resultPackage.missionId,
                              questionIndex: index,
                              asTeacher: true,
                              allowUpload: true,
                              title: 'Question ${index + 1} uploaded evidence',
                              initialFiles: _questionEvidenceFiles(
                                resultPackage,
                                index,
                              ),
                            ),
                          ),
                        ),
                      if (!widget.readOnly) ...[
                        const SizedBox(height: AppSpacing.item),
                        _buildScreenshotPanel(
                          absoluteScreenshotUrl: absoluteScreenshotUrl,
                          hasScreenshot: effectiveScreenshotUrl
                              .trim()
                              .isNotEmpty,
                          effectiveUploadMimeType: effectiveUploadMimeType,
                          effectiveUploadFileName: effectiveUploadFileName,
                        ),
                        const SizedBox(height: AppSpacing.item),
                        _buildSendPanel(resultPackage),
                      ],
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildScreenshotPanel({
    required String absoluteScreenshotUrl,
    required bool hasScreenshot,
    required String effectiveUploadMimeType,
    required String effectiveUploadFileName,
  }) {
    final isImageUpload = effectiveUploadMimeType.startsWith('image/');

    return _ReportSection(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Work Evidence', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          Text(
            'Capture this report view or upload a PDF/image of the student work, then optionally attach it when sending results.',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: AppPalette.textMuted),
          ),
          const SizedBox(height: AppSpacing.compact),
          Row(
            children: [
              Expanded(
                child: GradientButton(
                  label: _isCapturing
                      ? 'Capturing report view...'
                      : 'Capture Report View',
                  colors: const [AppPalette.primaryBlue, AppPalette.aqua],
                  onPressed: _isCapturing ? () {} : _captureAndUploadScreenshot,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: GradientButton(
                  label: _isCapturing
                      ? 'Uploading file...'
                      : 'Upload PDF/Image',
                  colors: const [AppPalette.sun, AppPalette.orange],
                  onPressed: _isCapturing ? () {} : _pickAndUploadWorkEvidence,
                ),
              ),
            ],
          ),
          if (hasScreenshot) ...[
            const SizedBox(height: AppSpacing.compact),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text('Attach work evidence on send'),
              value: _attachScreenshot,
              onChanged: (value) => setState(() => _attachScreenshot = value),
            ),
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppSpacing.item),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.9),
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    effectiveUploadFileName.isEmpty
                        ? 'Uploaded work file'
                        : effectiveUploadFileName,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    effectiveUploadMimeType.isEmpty
                        ? 'Stored report evidence'
                        : effectiveUploadMimeType,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppPalette.textMuted,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (isImageUpload)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                      child: Image.network(
                        absoluteScreenshotUrl,
                        headers: {
                          'Authorization': 'Bearer ${widget.session.token}',
                        },
                        fit: BoxFit.cover,
                        height: 220,
                        width: double.infinity,
                        errorBuilder: (_, _, _) {
                          return Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(AppSpacing.item),
                            color: Colors.white,
                            child: const Text('Image preview unavailable.'),
                          );
                        },
                      ),
                    )
                  else
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(AppSpacing.item),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FBFF),
                        borderRadius: BorderRadius.circular(
                          AppSpacing.radiusMd,
                        ),
                        border: Border.all(
                          color: AppPalette.primaryBlue.withValues(alpha: 0.2),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.picture_as_pdf_rounded),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'File stored and ready to attach to the result send flow.',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(
                        ClipboardData(text: absoluteScreenshotUrl),
                      );
                      if (!mounted) {
                        return;
                      }
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Evidence link copied.')),
                      );
                    },
                    icon: const Icon(Icons.link_rounded),
                    label: const Text('Copy evidence link'),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSendPanel(ResultPackageData resultPackage) {
    return _ReportSection(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Send Result', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          Text(
            'Teacher email is always included. Add extra recipients if needed.',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: AppPalette.textMuted),
          ),
          const SizedBox(height: AppSpacing.compact),
          TextField(
            controller: _recipientsController,
            decoration: const InputDecoration(
              labelText: 'Additional recipients',
              hintText: 'example@school.org, team@school.org',
            ),
          ),
          const SizedBox(height: AppSpacing.compact),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Send in-app'),
            value: _sendInApp,
            onChanged: (value) => setState(() => _sendInApp = value),
          ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Send email'),
            value: _sendEmail,
            onChanged: (value) => setState(() => _sendEmail = value),
          ),
          const SizedBox(height: AppSpacing.compact),
          GradientButton(
            label: _isSending ? 'Sending result...' : 'Send Result',
            colors: const [AppPalette.sun, AppPalette.orange],
            onPressed: _isSending ? () {} : () => _sendResult(resultPackage),
          ),
          if (resultPackage.sendLogs.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.item),
            Text('Latest send', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            _SendLogCard(log: resultPackage.sendLogs.first),
          ],
        ],
      ),
    );
  }

  String _latestScreenshotFromLogs(List<ResultSendLog> logs) {
    for (final log in logs) {
      if (log.screenshotUrl.trim().isNotEmpty) {
        return log.screenshotUrl;
      }
    }
    return '';
  }

  Future<void> _captureAndUploadScreenshot() async {
    if (_isCapturing) {
      return;
    }

    setState(() => _isCapturing = true);
    try {
      final boundary =
          _reportBoundaryKey.currentContext?.findRenderObject()
              as RenderRepaintBoundary?;
      if (boundary == null) {
        throw const FocusMissionApiException(
          'Could not capture screenshot from this report view.',
        );
      }

      final ui.Image image = await boundary.toImage(pixelRatio: 2.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) {
        throw const FocusMissionApiException(
          'Screenshot capture returned empty image data.',
        );
      }
      final bytes = byteData.buffer.asUint8List();

      final uploaded = await widget.api.uploadTeacherResultScreenshot(
        token: widget.session.token,
        resultPackageId: _activeResultPackageId,
        fileBytes: bytes,
      );

      if (!mounted) {
        return;
      }

      setState(() {
        _screenshotUrl = uploaded.screenshotUrl;
        _uploadedWorkMimeType = uploaded.mimeType;
        _uploadedWorkFileName = uploaded.fileName;
        _attachScreenshot = true;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Report view uploaded.')));
    } catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      if (mounted) {
        setState(() => _isCapturing = false);
      }
    }
  }

  Future<void> _pickAndUploadWorkEvidence() async {
    if (_isCapturing) {
      return;
    }

    try {
      final result = await FilePicker.platform.pickFiles(
        withData: true,
        type: FileType.custom,
        allowedExtensions: const ['pdf', 'png', 'jpg', 'jpeg', 'webp', 'bmp'],
      );

      if (result == null || result.files.isEmpty) {
        return;
      }

      final file = result.files.single;
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty) {
        throw const FocusMissionApiException(
          'The selected file could not be read. Try again.',
        );
      }

      setState(() => _isCapturing = true);

      final uploaded = await widget.api.uploadTeacherResultScreenshot(
        token: widget.session.token,
        resultPackageId: _activeResultPackageId,
        fileBytes: bytes,
        fileName: file.name,
      );

      if (!mounted) {
        return;
      }

      setState(() {
        _screenshotUrl = uploaded.screenshotUrl;
        _uploadedWorkMimeType = uploaded.mimeType;
        _uploadedWorkFileName = uploaded.fileName;
        _attachScreenshot = true;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Work evidence uploaded.')));
    } catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      if (mounted) {
        setState(() => _isCapturing = false);
      }
    }
  }

  Future<void> _sendResult(ResultPackageData resultPackage) async {
    if (_isSending) {
      return;
    }

    if (!_sendInApp && !_sendEmail) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Select at least one send channel.')),
      );
      return;
    }

    final recipients = _parseRecipients(_recipientsController.text);
    final latestTeacherUpload = _latestTeacherUpload(resultPackage);
    final screenshotToSend = _attachScreenshot
        ? (_screenshotUrl.trim().isNotEmpty
              ? _screenshotUrl.trim()
              : ((latestTeacherUpload?['url'] ?? '')
                        .toString()
                        .trim()
                        .isNotEmpty
                    ? (latestTeacherUpload?['url'] ?? '').toString().trim()
                    : _latestScreenshotFromLogs(resultPackage.sendLogs)))
        : '';

    setState(() => _isSending = true);
    try {
      await widget.api.sendTeacherResultPackage(
        token: widget.session.token,
        resultPackageId: _activeResultPackageId,
        recipients: recipients,
        sendInApp: _sendInApp,
        sendEmail: _sendEmail,
        screenshotUrl: screenshotToSend,
      );

      if (!mounted) {
        return;
      }

      await _refreshResultPackage();
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Result sent.')));
    } catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      if (mounted) {
        setState(() => _isSending = false);
      }
    }
  }

  List<String> _parseRecipients(String raw) {
    return raw
        .split(RegExp(r'[\n,; ]+'))
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty)
        .toSet()
        .toList(growable: false);
  }
}

class _StatusPanel extends StatelessWidget {
  const _StatusPanel({required this.resultPackage});

  final ResultPackageData resultPackage;

  @override
  Widget build(BuildContext context) {
    final triesToComplete = _asIntValue(
      resultPackage.evidence['triesToComplete'] ??
          resultPackage.evidence['completionAttemptNumber'],
    );
    final isTheory = resultPackage.missionType == 'THEORY';
    final isManualTeacherResult =
        resultPackage.evidence['manualTeacherResult'] == true;
    final isPaperAssessment = resultPackage.resultKind == 'paper_assessment';
    final teacherReviewStatus =
        (resultPackage.evidence['teacherReviewStatus'] ?? 'pending')
            .toString()
            .trim();
    final reviewStatus =
        (resultPackage.evidence['reviewStatus'] ?? 'pending_review')
            .toString()
            .trim();
    final theoryAverage = _asDoubleValue(
      resultPackage.evidence['averageTeacherScorePercent'],
    );
    final theoryXpMax = _asIntValue(resultPackage.evidence['xpMax']);
    final safeTheoryXpMax = theoryXpMax <= 0 ? 50 : theoryXpMax;
    final scoreLabel = isTheory
        ? reviewStatus == 'scored'
              ? 'Average: ${_formatOneDecimal(theoryAverage)}%'
              : 'Score: Pending review'
        : isManualTeacherResult && teacherReviewStatus != 'scored'
        ? 'Score: Pending review'
        : 'Score: ${resultPackage.meta.scoreCorrect}/${resultPackage.meta.scoreTotal} (${resultPackage.meta.scorePercent}%)';
    final xpLabel = isTheory
        ? reviewStatus == 'scored'
              ? 'XP: ${resultPackage.meta.xpAwarded}/$safeTheoryXpMax'
              : 'XP: Pending'
        : isManualTeacherResult && teacherReviewStatus != 'scored'
        ? 'XP: Pending'
        : 'XP: ${resultPackage.meta.xpAwarded}';
    return _ReportFieldGrid(
      maxColumns: 6,
      children: [
        _MetaRow(
          label: 'Type',
          value: isPaperAssessment
              ? 'Paper assessment'
              : resultPackage.missionType.replaceAll('_', ' '),
        ),
        if (isTheory)
          _MetaRow(
            label: 'Review',
            value: reviewStatus == 'scored' ? 'Scored' : 'Pending review',
          ),
        if (!isTheory && isManualTeacherResult)
          _MetaRow(
            label: 'Review',
            value: teacherReviewStatus == 'scored'
                ? 'Scored'
                : 'Pending review',
          ),
        _MetaRow(
          label: 'Send',
          value: resultPackage.latestSendStatus.replaceAll('_', ' '),
        ),
        _MetaRow(
          label: isTheory ? 'Average score' : 'Score',
          value: scoreLabel.replaceFirst(RegExp(r'^(Score|Average): '), ''),
        ),
        _MetaRow(
          label: 'Tries',
          value: '${triesToComplete <= 0 ? 1 : triesToComplete}',
        ),
        _MetaRow(label: 'XP', value: xpLabel.replaceFirst('XP: ', '')),
      ],
    );
  }
}

class _MetaPanel extends StatelessWidget {
  const _MetaPanel({required this.resultPackage});

  final ResultPackageData resultPackage;

  @override
  Widget build(BuildContext context) {
    final meta = resultPackage.meta;
    final isPaperAssessment = resultPackage.resultKind == 'paper_assessment';
    return _ReportSection(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Meta', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: AppSpacing.compact),
          _ReportFieldGrid(
            children: [
              _MetaRow(label: 'Student', value: meta.studentName),
              _MetaRow(
                label: isPaperAssessment ? 'Assessment' : 'Mission',
                value: resultPackage.displayTitle,
              ),
              _MetaRow(label: 'Subject', value: meta.subject),
              _MetaRow(
                label: 'Task focus',
                value: meta.taskCodes.isEmpty
                    ? 'None'
                    : meta.taskCodes.join(', '),
              ),
              _MetaRow(
                label: isPaperAssessment ? 'Lesson Date' : 'Assigned Date',
                value: meta.assignedDate,
              ),
              _MetaRow(
                label: 'Started',
                value: _formatReportDateTime(meta.startTime),
              ),
              _MetaRow(
                label: 'Submitted',
                value: _formatReportDateTime(meta.submitTime),
              ),
              _MetaRow(
                label: 'Duration',
                value: formatResultDuration(meta.durationSeconds),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CertificationPanel extends StatelessWidget {
  const _CertificationPanel({
    required this.certification,
    required this.missionType,
  });

  final MissionCertificationSummary certification;
  final String missionType;

  Color get _accentColor {
    switch (certification.certificationPassStatus) {
      case 'passed':
        return ResultReportVisualTokens.success;
      case 'pending_review':
        return ResultReportVisualTokens.warning;
      case 'not_passed':
        return ResultReportVisualTokens.warning;
      default:
        return AppPalette.primaryBlue;
    }
  }

  String get _statusLabel {
    switch (certification.certificationPassStatus) {
      case 'passed':
        return 'Passed';
      case 'pending_review':
        return 'Pending review';
      case 'not_passed':
        return 'Not passed';
      default:
        return 'Not eligible';
    }
  }

  String get _countsTowardLabel {
    if (certification.certificationCounted) {
      return 'Yes';
    }
    return certification.certificationEligible ? 'Not yet' : 'No';
  }

  @override
  Widget build(BuildContext context) {
    final reason = certification.reason.trim();
    final taskCode = certification.certificationTaskCode.trim();
    final requiredCodes = certification.requiredTaskCodes;
    final isTheoryPendingReview =
        missionType == 'THEORY' &&
        certification.certificationPassStatus == 'pending_review';

    return _ReportSection(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  'Certification',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: _accentColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  _statusLabel,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: _accentColor,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            certification.certificationEnabled
                ? certification.certificationLabel
                : 'This subject does not currently use task-focus certification.',
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: AppPalette.textMuted),
          ),
          const SizedBox(height: AppSpacing.compact),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _Pill(label: 'Counts toward certification: $_countsTowardLabel'),
              _Pill(
                label: taskCode.isEmpty
                    ? 'Task focus: None'
                    : 'Task focus: $taskCode',
              ),
              if (certification.certificationEligible)
                _Pill(
                  label:
                      'Score used: ${certification.scorePercent.toStringAsFixed(1)}%',
                ),
            ],
          ),
          if (requiredCodes.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              'Required task focuses',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: requiredCodes
                  .map(
                    (code) => _Pill(
                      label: taskCode == code ? '$code · selected' : code,
                    ),
                  )
                  .toList(growable: false),
            ),
          ],
          if (isTheoryPendingReview || reason.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.compact),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppSpacing.item),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.82),
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                border: Border.all(color: _accentColor.withValues(alpha: 0.42)),
              ),
              child: Text(
                isTheoryPendingReview
                    ? 'Does not count yet until scored. ${reason.isEmpty ? '' : reason}'
                    : reason,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: AppPalette.navy),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _EvidencePanel extends StatelessWidget {
  const _EvidencePanel({
    required this.resultPackage,
    required this.missionDraftJson,
  });

  final ResultPackageData resultPackage;
  final Map<String, dynamic>? missionDraftJson;

  @override
  Widget build(BuildContext context) {
    final evidence = resultPackage.evidence;
    final format = (evidence['format'] ?? '').toString();
    final legacyReason = (evidence['legacyBackfillReason'] ?? '').toString();
    final manualReason = (evidence['manualTeacherResultReason'] ?? '')
        .toString();

    return _ReportSection(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Evidence', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: AppSpacing.compact),
          if (manualReason.trim().isNotEmpty) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppSpacing.item),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.78),
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                border: Border.all(
                  color: AppPalette.primaryBlue.withValues(alpha: 0.35),
                ),
              ),
              child: Text(
                manualReason,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: AppPalette.navy),
              ),
            ),
            const SizedBox(height: AppSpacing.compact),
          ],
          if (legacyReason.trim().isNotEmpty) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppSpacing.item),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.78),
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                border: Border.all(
                  color: AppPalette.sun.withValues(alpha: 0.45),
                ),
              ),
              child: Text(
                legacyReason,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: AppPalette.navy),
              ),
            ),
            const SizedBox(height: AppSpacing.compact),
          ],
          if (format == 'ESSAY_BUILDER')
            _EssayEvidence(
              evidence: evidence,
              missionDraftJson: missionDraftJson,
              studentName: resultPackage.meta.studentName,
            )
          else if (format == 'THEORY')
            _TheoryEvidence(
              evidence: evidence,
              studentName: resultPackage.meta.studentName,
            )
          else
            _QuestionEvidence(
              evidence: evidence,
              studentName: resultPackage.meta.studentName,
            ),
        ],
      ),
    );
  }
}

class _TheoryEvidence extends StatelessWidget {
  const _TheoryEvidence({required this.evidence, required this.studentName});

  final Map<String, dynamic> evidence;
  final String studentName;

  @override
  Widget build(BuildContext context) {
    final questions = evidence['questions'] as List<dynamic>? ?? const [];
    final triesToComplete = _asIntValue(
      evidence['triesToComplete'] ?? evidence['completionAttemptNumber'],
    );
    final questionsAnsweredCount = _asIntValue(
      evidence['questionsAnsweredCount'],
    );
    final completedResponsesCount = _asIntValue(
      evidence['completedResponsesCount'],
    );
    final reviewStatus = (evidence['reviewStatus'] ?? 'pending_review')
        .toString()
        .trim();
    final averageTeacherScorePercent = _asDoubleValue(
      evidence['averageTeacherScorePercent'],
    );
    final xpAwarded = _asIntValue(evidence['xpAwarded']);
    final xpMax = _asIntValue(evidence['xpMax']);
    final safeXpMax = xpMax <= 0 ? 50 : xpMax;

    if (questions.isEmpty) {
      return const Text('No theory evidence available.');
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(AppSpacing.item),
          decoration: BoxDecoration(
            color: ResultReportVisualTokens.neutralSurface,
            borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
            border: Border.all(color: AppPalette.sky.withValues(alpha: 0.5)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Summary', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 6),
              Text(
                'Tries to complete: ${triesToComplete <= 0 ? 1 : triesToComplete}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              Text(
                'Questions answered: $questionsAnsweredCount/${questions.length}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              Text(
                'Responses meeting minimum words: $completedResponsesCount/${questions.length}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              Text(
                'Review status: ${reviewStatus == 'scored' ? 'Scored' : 'Pending review'}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              Text(
                'Average teacher score: ${reviewStatus == 'scored' ? '${_formatOneDecimal(averageTeacherScorePercent)}%' : 'Pending'}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              Text(
                'XP awarded: ${reviewStatus == 'scored' ? '$xpAwarded/$safeXpMax' : 'Pending'}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.compact),
        ...questions.asMap().entries.map((entry) {
          final index = entry.key;
          final question = (entry.value as Map<dynamic, dynamic>)
              .cast<String, dynamic>();
          final meetsMinimumWords = question['meetsMinimumWords'] == true;
          final minimumWordCount = _asIntValue(question['minimumWordCount']);
          final studentWordCount = _asIntValue(question['studentWordCount']);
          final studentAnswer = (question['studentAnswer'] ?? '').toString();
          final learnFirst = (question['learnFirst'] ?? '').toString();
          final expectedAnswer = (question['expectedAnswer'] ?? '').toString();
          final teacherScorePercent = question['teacherScorePercent'];
          final teacherFeedback = (question['teacherFeedback'] ?? '')
              .toString()
              .trim();
          final scoredAt = (question['scoredAt'] ?? '').toString().trim();

          return Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.compact),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppSpacing.item),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                border: Border.all(
                  color: meetsMinimumWords
                      ? AppPalette.mint.withValues(alpha: 0.75)
                      : AppPalette.orange.withValues(alpha: 0.55),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'Theory ${index + 1}',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),

                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: meetsMinimumWords
                              ? AppPalette.mint.withValues(alpha: 0.3)
                              : AppPalette.sun.withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          meetsMinimumWords
                              ? 'Minimum met'
                              : 'Needs more detail',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: AppPalette.navy,
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                      ),

                      Text(
                        '$studentWordCount / $minimumWordCount words',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppPalette.textMuted,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      _Pill(
                        label: teacherScorePercent == null
                            ? 'Score: Pending review'
                            : 'Score: ${teacherScorePercent.toString()}/100',
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    (question['questionText'] ?? '').toString(),
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: ResultReportVisualTokens.navy,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (learnFirst.trim().isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.9),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Learn First',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: AppPalette.textMuted,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            learnFirst,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: AppPalette.navy),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (expectedAnswer.trim().isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      'Expected answer',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppPalette.textMuted,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      expectedAnswer,
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        color: ResultReportVisualTokens.success,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                  if (teacherScorePercent != null && scoredAt.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Scored ${_formatReportDateTime(scoredAt)}',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: ResultReportVisualTokens.muted,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Text(
                    resultStudentAnswerHeading(studentName),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppPalette.textMuted,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.9),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: SafeLinkText(
                      studentAnswer.trim().isEmpty
                          ? 'No written answer recorded.'
                          : studentAnswer,
                      style: Theme.of(
                        context,
                      ).textTheme.bodySmall?.copyWith(color: AppPalette.navy),
                    ),
                  ),
                  if (teacherFeedback.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      'Teacher feedback',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppPalette.textMuted,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEAF2FF),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        teacherFeedback,
                        style: Theme.of(
                          context,
                        ).textTheme.bodySmall?.copyWith(color: AppPalette.navy),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        }),
      ],
    );
  }
}

class _QuestionEvidence extends StatelessWidget {
  const _QuestionEvidence({required this.evidence, required this.studentName});

  final Map<String, dynamic> evidence;
  final String studentName;

  @override
  Widget build(BuildContext context) {
    final questions = evidence['questions'] as List<dynamic>? ?? const [];
    final isStandalonePaper =
        (evidence['format'] ?? '').toString().trim().toUpperCase() ==
        'STANDALONE_PAPER';
    final isManualTeacherResult = evidence['manualTeacherResult'] == true;
    final teacherReview = evidence['teacherReview'] is Map<dynamic, dynamic>
        ? (evidence['teacherReview'] as Map<dynamic, dynamic>)
              .cast<String, dynamic>()
        : const <String, dynamic>{};
    final hasManualTeacherScore =
        isManualTeacherResult && teacherReview['reviewType'] == 'manual_score';
    final triesToComplete = _asIntValue(
      evidence['triesToComplete'] ?? evidence['completionAttemptNumber'],
    );
    final totalPointsEarnedRaw = _asIntValue(evidence['totalPointsEarned']);
    final totalPointsPossibleRaw = _asIntValue(evidence['totalPointsPossible']);
    final fallbackPointsEarned = questions.where((entry) {
      final question = (entry as Map<dynamic, dynamic>).cast<String, dynamic>();
      return question['correctness'] == true;
    }).length;
    final fallbackPointsPossible = questions.length;
    final totalPointsPossible = totalPointsPossibleRaw > 0
        ? totalPointsPossibleRaw
        : fallbackPointsPossible;
    final totalPointsEarned = totalPointsPossibleRaw > 0
        ? totalPointsEarnedRaw
        : fallbackPointsEarned;
    final answeredFromPayload = _asIntValue(evidence['questionsAnsweredCount']);
    final answeredFromRows = questions.where((entry) {
      final question = (entry as Map<dynamic, dynamic>).cast<String, dynamic>();
      return (question['attempted'] == true) ||
          (question['selectedAnswer'] ?? '').toString().trim().isNotEmpty;
    }).length;
    final questionsAnsweredCount = answeredFromPayload > 0
        ? answeredFromPayload
        : answeredFromRows;

    if (questions.isEmpty) {
      if (isManualTeacherResult) {
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.all(AppSpacing.item),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.9),
            borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
            border: Border.all(
              color: AppPalette.primaryBlue.withValues(alpha: 0.24),
            ),
          ),
          child: Text(
            'This paper result was uploaded without digital question-by-question evidence. Review the attached work file, save the teacher score, and use the audit notes above for the lesson context.',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: AppPalette.navy),
          ),
        );
      }
      return const Text('No question evidence available.');
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(AppSpacing.item),
          decoration: BoxDecoration(
            color: ResultReportVisualTokens.neutralSurface,
            borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
            border: Border.all(color: AppPalette.sky.withValues(alpha: 0.5)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Summary', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 6),
              Text(
                'Tries to complete: ${triesToComplete <= 0 ? 1 : triesToComplete}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              Text(
                'Questions answered: $questionsAnsweredCount/${questions.length}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              Text(
                hasManualTeacherScore
                    ? 'Teacher reviewed score: ${_asIntValue(teacherReview['scoreCorrect'])}/${_asIntValue(teacherReview['scoreTotal'])}'
                    : 'Points: $totalPointsEarned/$totalPointsPossible',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        if (isManualTeacherResult) ...[
          const SizedBox(height: AppSpacing.compact),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(AppSpacing.item),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.9),
              borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
              border: Border.all(
                color: AppPalette.primaryBlue.withValues(alpha: 0.24),
              ),
            ),
            child: Text(
              'This result was created from uploaded offline work. Digital option-by-option selections were not recorded for the student.',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: AppPalette.navy),
            ),
          ),
        ],
        if (isStandalonePaper) ...[
          const SizedBox(height: AppSpacing.compact),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(AppSpacing.item),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.9),
              borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
              border: Border.all(
                color: AppPalette.primaryBlue.withValues(alpha: 0.24),
              ),
            ),
            child: Text(
              'This standalone paper can mix objective, fill gap, and theory items in one sitting. Review each card using the stored item type below.',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: AppPalette.navy),
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.compact),
        ...questions.asMap().entries.map((entry) {
          final index = entry.key;
          final question = (entry.value as Map<dynamic, dynamic>)
              .cast<String, dynamic>();
          final itemType = (question['itemType'] ?? '')
              .toString()
              .trim()
              .toUpperCase();
          if (itemType == 'FILL_GAP') {
            return Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.compact),
              child: _TeacherFillGapEvidenceCard(
                itemNumber: index + 1,
                question: question,
                studentName: studentName,
              ),
            );
          }
          if (itemType == 'THEORY') {
            return Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.compact),
              child: _TeacherTheoryEvidenceCard(
                itemNumber: index + 1,
                question: question,
                studentName: studentName,
              ),
            );
          }
          final presentation = ResultObjectiveQuestionPresentation.fromEvidence(
            question,
            studentName: studentName,
          );

          return Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.compact),
            child: _TeacherObjectiveEvidenceCard(
              itemNumber: index + 1,
              isManualTeacherResult: isManualTeacherResult,
              presentation: presentation,
              teacherFeedback: (question['teacherFeedback'] ?? '').toString(),
            ),
          );
        }),
      ],
    );
  }
}

class _TeacherObjectiveEvidenceCard extends StatelessWidget {
  const _TeacherObjectiveEvidenceCard({
    required this.itemNumber,
    required this.isManualTeacherResult,
    required this.presentation,
    required this.teacherFeedback,
  });

  final int itemNumber;
  final bool isManualTeacherResult;
  final ResultObjectiveQuestionPresentation presentation;
  final String teacherFeedback;

  @override
  Widget build(BuildContext context) {
    final correctness = presentation.correctness;
    final pointsEarned = presentation.pointsEarned;
    final maxPoints = presentation.maxPoints;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.item),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(
          color: isManualTeacherResult
              ? AppPalette.sky.withValues(alpha: 0.5)
              : correctness
              ? AppPalette.mint.withValues(alpha: 0.75)
              : AppPalette.orange.withValues(alpha: 0.55),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Q$itemNumber',
                style: Theme.of(context).textTheme.titleSmall,
              ),

              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: correctness
                      ? AppPalette.mint.withValues(alpha: 0.3)
                      : AppPalette.sun.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  isManualTeacherResult
                      ? 'Reference question'
                      : correctness
                      ? 'Correct'
                      : 'Incorrect',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppPalette.navy,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),

              if (!isManualTeacherResult)
                Text(
                  'Points: $pointsEarned/$maxPoints',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppPalette.textMuted,
                    fontWeight: FontWeight.w700,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            presentation.questionText,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: AppPalette.navy,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          ...['A', 'B', 'C', 'D'].map((letter) {
            final optionText = (presentation.options[letter] ?? '').trim();
            final optionState = presentation.stateFor(letter);
            final isCorrectOption =
                optionState == ResultOptionVisualState.correct ||
                optionState == ResultOptionVisualState.studentCorrect;
            final isSelectedWrong =
                optionState == ResultOptionVisualState.studentIncorrect;
            final tileColor = isCorrectOption
                ? ResultReportVisualTokens.successSurface
                : isSelectedWrong
                ? ResultReportVisualTokens.warningSurface
                : Colors.white;
            final borderColor = isCorrectOption
                ? ResultReportVisualTokens.successBorder
                : isSelectedWrong
                ? ResultReportVisualTokens.warningBorder
                : ResultReportVisualTokens.neutralBorder;
            final optionTag = presentation.optionTag(letter);

            return Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: tileColor,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: borderColor),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$letter) ',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppPalette.navy,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Expanded(
                      child: Text(
                        optionText.isEmpty ? '-' : optionText,
                        style: Theme.of(
                          context,
                        ).textTheme.bodySmall?.copyWith(color: AppPalette.navy),
                      ),
                    ),
                    if (optionTag.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          optionTag,
                          textAlign: TextAlign.end,
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: isSelectedWrong
                                    ? ResultReportVisualTokens.warning
                                    : ResultReportVisualTokens.success,
                                fontWeight: FontWeight.w800,
                              ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          }),
          if (!presentation.hasMeaningfulOptions) ...[
            const SizedBox(height: 8),
            _ResultAnswerComparison(
              studentName: presentation.studentName,
              studentAnswer: presentation.selectedAnswerValue,
              correctAnswer: presentation.correctAnswerValue,
              isCorrect: presentation.correctness,
            ),
          ],
          if (teacherFeedback.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Teacher feedback',
              style: Theme.of(context).textTheme.labelMedium,
            ),
            const SizedBox(height: 4),
            Text(teacherFeedback),
          ],
          if (presentation.legacySelectionUnavailable &&
              presentation.selectedLetter.isEmpty &&
              presentation.selectedAnswer.isEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Original selected option was not saved in this older record.',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: AppPalette.textMuted),
            ),
          ],
        ],
      ),
    );
  }
}

class _ResultAnswerComparison extends StatelessWidget {
  const _ResultAnswerComparison({
    required this.studentName,
    required this.studentAnswer,
    required this.correctAnswer,
    required this.isCorrect,
  });

  final String studentName;
  final String studentAnswer;
  final String correctAnswer;
  final bool isCorrect;

  @override
  Widget build(BuildContext context) {
    final studentAnswerCard = _ResultAnswerBox(
      label:
          '${resultStudentAnswerHeading(studentName)}${isCorrect ? ' · CORRECT' : ''}',
      value: studentAnswer,
      foregroundColor: isCorrect
          ? ResultReportVisualTokens.success
          : ResultReportVisualTokens.warning,
      backgroundColor: isCorrect
          ? ResultReportVisualTokens.successSurface
          : ResultReportVisualTokens.warningSurface,
      borderColor: isCorrect
          ? ResultReportVisualTokens.successBorder
          : ResultReportVisualTokens.warningBorder,
    );
    if (isCorrect) {
      return studentAnswerCard;
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final correctAnswerCard = _ResultAnswerBox(
          label: 'CORRECT ANSWER',
          value: correctAnswer,
          foregroundColor: ResultReportVisualTokens.success,
          backgroundColor: ResultReportVisualTokens.successSurface,
          borderColor: ResultReportVisualTokens.successBorder,
        );
        if (constraints.maxWidth < 560) {
          return Column(
            children: [
              studentAnswerCard,
              const SizedBox(height: 8),
              correctAnswerCard,
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: studentAnswerCard),
            const SizedBox(width: 8),
            Expanded(child: correctAnswerCard),
          ],
        );
      },
    );
  }
}

class _ResultAnswerBox extends StatelessWidget {
  const _ResultAnswerBox({
    required this.label,
    required this.value,
    required this.foregroundColor,
    required this.backgroundColor,
    required this.borderColor,
  });

  final String label;
  final String value;
  final Color foregroundColor;
  final Color backgroundColor;
  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: foregroundColor,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.45,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            value,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: AppPalette.navy),
          ),
        ],
      ),
    );
  }
}

class _TeacherFillGapEvidenceCard extends StatelessWidget {
  const _TeacherFillGapEvidenceCard({
    required this.itemNumber,
    required this.question,
    required this.studentName,
  });

  final int itemNumber;
  final Map<String, dynamic> question;
  final String studentName;

  @override
  Widget build(BuildContext context) {
    final isCorrect = question['correctness'] == true;
    final maxPoints = _asIntValue(question['maxPoints']);
    final pointsEarned = _asIntValue(question['pointsEarned']);
    final acceptedAnswers =
        (question['acceptedAnswers'] as List<dynamic>? ?? const <dynamic>[])
            .map((item) => item.toString())
            .where((item) => item.trim().isNotEmpty)
            .toList(growable: false);
    final studentAnswer = (question['studentAnswer'] ?? '').toString().trim();
    final expectedAnswer = (question['expectedAnswer'] ?? '').toString().trim();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.item),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(
          color: isCorrect
              ? AppPalette.mint.withValues(alpha: 0.75)
              : AppPalette.orange.withValues(alpha: 0.55),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Item $itemNumber',
                style: Theme.of(context).textTheme.titleSmall,
              ),

              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: isCorrect
                      ? AppPalette.mint.withValues(alpha: 0.3)
                      : AppPalette.sun.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  isCorrect ? 'Correct' : 'Incorrect',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppPalette.navy,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (maxPoints > 0)
                _Pill(label: 'Points: $pointsEarned/$maxPoints'),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            (question['questionText'] ?? '').toString(),
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: AppPalette.navy,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          _ResultAnswerComparison(
            studentName: studentName,
            studentAnswer: studentAnswer.isEmpty
                ? 'No answer recorded'
                : studentAnswer,
            correctAnswer: expectedAnswer.isEmpty ? '-' : expectedAnswer,
            isCorrect: isCorrect,
          ),
          if (acceptedAnswers.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text('Accepted answers: ${acceptedAnswers.join(', ')}'),
          ],
        ],
      ),
    );
  }
}

class _TeacherTheoryEvidenceCard extends StatelessWidget {
  const _TeacherTheoryEvidenceCard({
    required this.itemNumber,
    required this.question,
    required this.studentName,
  });

  final int itemNumber;
  final Map<String, dynamic> question;
  final String studentName;

  @override
  Widget build(BuildContext context) {
    final teacherScorePercent = question['teacherScorePercent'];
    final teacherFeedback = (question['teacherFeedback'] ?? '').toString();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.item),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(
          color: teacherScorePercent == null
              ? AppPalette.sun.withValues(alpha: 0.6)
              : AppPalette.mint.withValues(alpha: 0.75),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Theory $itemNumber',
                style: Theme.of(context).textTheme.titleSmall,
              ),

              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: teacherScorePercent == null
                      ? AppPalette.sun.withValues(alpha: 0.35)
                      : AppPalette.mint.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  teacherScorePercent == null ? 'Pending review' : 'Scored',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppPalette.navy,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),

              if (teacherScorePercent != null)
                Text(
                  'Score: ${_asIntValue(teacherScorePercent)}/100',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppPalette.textMuted,
                    fontWeight: FontWeight.w700,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            (question['questionText'] ?? '').toString(),
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
              color: ResultReportVisualTokens.navy,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            resultStudentAnswerHeading(studentName),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: AppPalette.textMuted,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FBFF),
              borderRadius: BorderRadius.circular(12),
            ),
            child: SafeLinkText(
              ((question['studentAnswer'] ?? '').toString()).trim().isEmpty
                  ? 'No written answer recorded.'
                  : (question['studentAnswer'] ?? '').toString(),
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: AppPalette.navy),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Minimum words: ${_asIntValue(question['minimumWordCount'])} · Student words: ${_asIntValue(question['studentWordCount'])}',
          ),
          if ((question['expectedAnswer'] ?? '')
              .toString()
              .trim()
              .isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              'Expected answer',
              style: Theme.of(context).textTheme.labelMedium,
            ),
            const SizedBox(height: 4),
            Text(
              question['expectedAnswer'].toString(),
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                color: ResultReportVisualTokens.success,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
          if (teacherFeedback.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              'Teacher feedback',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: AppPalette.textMuted,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(teacherFeedback),
          ],
        ],
      ),
    );
  }
}

class _EssayEvidence extends StatelessWidget {
  const _EssayEvidence({
    required this.evidence,
    required this.missionDraftJson,
    required this.studentName,
  });

  final Map<String, dynamic> evidence;
  final Map<String, dynamic>? missionDraftJson;
  final String studentName;

  @override
  Widget build(BuildContext context) {
    final perSentence = evidence['perSentence'] as List<dynamic>? ?? const [];
    final finalEssayText = (evidence['finalEssayText'] ?? '').toString();
    final finalWordCount = (evidence['finalWordCount'] ?? 0).toString();
    final blankCompletionCount = (evidence['blankCompletionCount'] ?? 0)
        .toString();
    final blankTargetCount = (evidence['blankTargetCount'] ?? 0).toString();
    final triesToComplete = _asIntValue(
      evidence['triesToComplete'] ?? evidence['completionAttemptNumber'],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(AppSpacing.item),
          decoration: BoxDecoration(
            color: ResultReportVisualTokens.neutralSurface,
            borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
            border: Border.all(color: AppPalette.sky.withValues(alpha: 0.5)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Summary', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 6),
              Text(
                'Tries to complete: ${triesToComplete <= 0 ? 1 : triesToComplete}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              Text(
                'Blank progress: $blankCompletionCount/$blankTargetCount',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              Text(
                'Word count: $finalWordCount',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.compact),
        ...perSentence.asMap().entries.map((entry) {
          final index = entry.key;
          final sentence = (entry.value as Map<dynamic, dynamic>)
              .cast<String, dynamic>();
          final sentenceId = (sentence['sentenceId'] ?? '').toString().trim();
          final role = (sentence['role'] ?? '').toString().toLowerCase().trim();
          final bullets =
              sentence['learnFirstBullets'] as List<dynamic>? ?? const [];
          final blankSelections =
              sentence['blankSelections'] as List<dynamic>? ?? const [];
          final accentColor = role == 'topic'
              ? AppPalette.primaryBlue
              : role == 'conclusion'
              ? AppPalette.mint
              : AppPalette.sun;
          final surfaceColor = role == 'topic'
              ? const Color(0xFFEAF2FF)
              : role == 'conclusion'
              ? const Color(0xFFEFFAF5)
              : const Color(0xFFFFF7EE);

          return Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.compact),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppSpacing.item),
              decoration: BoxDecoration(
                color: surfaceColor,
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                border: Border.all(color: accentColor.withValues(alpha: 0.5)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        'Sentence ${index + 1}',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: accentColor.withValues(alpha: 0.22),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          role.isEmpty ? 'detail' : role,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: AppPalette.navy,
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                      ),
                    ],
                  ),
                  if (bullets.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.9),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Learn First',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: AppPalette.navy,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                          const SizedBox(height: 6),
                          ...bullets.map(
                            (bullet) => Text(
                              '• ${bullet.toString()}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (blankSelections.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    ...blankSelections.asMap().entries.map((blankEntry) {
                      final blankIndex = blankEntry.key;
                      final blank = blankEntry.value;
                      final item = (blank as Map<dynamic, dynamic>)
                          .cast<String, dynamic>();
                      final blankId = (item['blankId'] ?? '').toString().trim();
                      var hint = (item['hint'] ?? '').toString().trim();
                      var selectedLetter = (item['chosenOptionLetter'] ?? '')
                          .toString()
                          .trim()
                          .toUpperCase();
                      var selectedText = (item['chosenOptionText'] ?? '')
                          .toString()
                          .trim();
                      var correctLetter = (item['correctOptionLetter'] ?? '')
                          .toString()
                          .trim()
                          .toUpperCase();
                      var correctText = (item['correctOptionText'] ?? '')
                          .toString()
                          .trim();
                      final optionMap = _extractBlankOptions(item);
                      final draftBlank = _findEssayDraftBlank(
                        missionDraftJson: missionDraftJson,
                        sentenceId: sentenceId,
                        sentenceIndex: index,
                        blankId: blankId,
                        blankIndex: blankIndex,
                      );
                      if (draftBlank != null) {
                        if (hint.isEmpty) {
                          hint = (draftBlank['hint'] ?? '').toString().trim();
                        }
                        final draftOptions =
                            draftBlank['options'] as Map<dynamic, dynamic>? ??
                            const {};
                        for (final letter in ['A', 'B', 'C', 'D']) {
                          if ((optionMap[letter] ?? '').trim().isEmpty) {
                            optionMap[letter] = (draftOptions[letter] ?? '')
                                .toString()
                                .trim();
                          }
                        }
                        if (correctLetter.isEmpty) {
                          final draftCorrect =
                              (draftBlank['correctOption'] ?? '')
                                  .toString()
                                  .trim()
                                  .toUpperCase();
                          if (['A', 'B', 'C', 'D'].contains(draftCorrect)) {
                            correctLetter = draftCorrect;
                          }
                        }
                      }
                      if (!['A', 'B', 'C', 'D'].contains(selectedLetter)) {
                        selectedLetter = '';
                      }
                      if (!['A', 'B', 'C', 'D'].contains(correctLetter)) {
                        correctLetter = '';
                      }
                      if (selectedText.isEmpty && selectedLetter.isNotEmpty) {
                        selectedText = (optionMap[selectedLetter] ?? '').trim();
                      }
                      if (correctText.isEmpty && correctLetter.isNotEmpty) {
                        correctText = (optionMap[correctLetter] ?? '').trim();
                      }

                      return Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.9),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: AppPalette.sky.withValues(alpha: 0.55),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              blankId.isNotEmpty
                                  ? 'Blank ${blankIndex + 1} · $blankId'
                                  : 'Blank ${blankIndex + 1}',
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    color: AppPalette.navy,
                                    fontWeight: FontWeight.w700,
                                  ),
                            ),
                            if (hint.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                'Hint: $hint',
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(color: AppPalette.textMuted),
                              ),
                            ],
                            const SizedBox(height: 8),
                            ...['A', 'B', 'C', 'D'].map((letter) {
                              final optionText = (optionMap[letter] ?? '')
                                  .trim();
                              final isCorrect = letter == correctLetter;
                              final isStudentAnswer = letter == selectedLetter;
                              final isStudentCorrect =
                                  isStudentAnswer && isCorrect;
                              final isStudentWrong =
                                  isStudentAnswer && !isCorrect;
                              final optionTag = isStudentCorrect
                                  ? resultCompactAnswerLabel(
                                      studentName,
                                      isCorrect: true,
                                    )
                                  : isStudentWrong
                                  ? resultCompactAnswerLabel(
                                      studentName,
                                      isCorrect: false,
                                    )
                                  : isCorrect
                                  ? 'Correct answer'
                                  : '';

                              Color tileColor = Colors.white;
                              Color borderColor =
                                  ResultReportVisualTokens.neutralBorder;
                              if (isCorrect) {
                                tileColor =
                                    ResultReportVisualTokens.successSurface;
                                borderColor =
                                    ResultReportVisualTokens.successBorder;
                              } else if (isStudentWrong) {
                                tileColor =
                                    ResultReportVisualTokens.warningSurface;
                                borderColor =
                                    ResultReportVisualTokens.warningBorder;
                              }

                              return Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: tileColor,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: borderColor),
                                  ),
                                  child: Row(
                                    children: [
                                      Text(
                                        '$letter) ',
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(
                                              color: AppPalette.navy,
                                              fontWeight: FontWeight.w700,
                                            ),
                                      ),
                                      Expanded(
                                        child: Text(
                                          optionText.isEmpty ? '-' : optionText,
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodySmall
                                              ?.copyWith(
                                                color: AppPalette.navy,
                                              ),
                                        ),
                                      ),
                                      if (optionTag.isNotEmpty) ...[
                                        const SizedBox(width: 8),
                                        Flexible(
                                          child: Text(
                                            optionTag,
                                            textAlign: TextAlign.end,
                                            style: Theme.of(context)
                                                .textTheme
                                                .labelSmall
                                                ?.copyWith(
                                                  color: isStudentWrong
                                                      ? ResultReportVisualTokens
                                                            .warning
                                                      : ResultReportVisualTokens
                                                            .success,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              );
                            }),
                            if (!optionMap.values.any(
                              (value) => value.trim().isNotEmpty,
                            )) ...[
                              const SizedBox(height: 4),
                              _ResultAnswerComparison(
                                studentName: studentName,
                                studentAnswer:
                                    '${selectedLetter.isNotEmpty ? '$selectedLetter) ' : ''}${selectedText.isNotEmpty ? selectedText : 'No answer recorded'}',
                                correctAnswer:
                                    '${correctLetter.isNotEmpty ? '$correctLetter) ' : ''}${correctText.isNotEmpty ? correctText : 'No correct answer recorded'}',
                                isCorrect:
                                    (selectedLetter.isNotEmpty &&
                                        selectedLetter == correctLetter) ||
                                    (selectedText.isNotEmpty &&
                                        selectedText == correctText),
                              ),
                            ],
                          ],
                        ),
                      );
                    }),
                  ] else ...[
                    const SizedBox(height: 8),
                    Text(
                      'No blank evidence available for this sentence.',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppPalette.textMuted,
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    (sentence['fullSentenceOutput'] ?? '').toString(),
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: AppPalette.navy,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
        const SizedBox(height: AppSpacing.compact),
        Text('Final Essay', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 4),
        _ResultAnswerBox(
          label: resultStudentAnswerHeading(studentName),
          value: finalEssayText.isEmpty ? 'No essay recorded' : finalEssayText,
          foregroundColor: ResultReportVisualTokens.accent,
          backgroundColor: ResultReportVisualTokens.neutralSurface,
          borderColor: ResultReportVisualTokens.neutralBorder,
        ),
        const SizedBox(height: 8),
        Text(
          'Word count: $finalWordCount · Blanks: $blankCompletionCount/$blankTargetCount',
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: AppPalette.textMuted),
        ),
      ],
    );
  }
}

// WHY: Reuse the HTML report palette without changing download generation or
// the app-wide panel widget. Every report section has the same quiet surface.
class _ReportSection extends StatelessWidget {
  const _ReportSection({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(AppSpacing.item),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
      border: Border.all(color: ResultReportVisualTokens.neutralBorder),
    ),
    child: child,
  );
}

class _ReportFieldGrid extends StatelessWidget {
  const _ReportFieldGrid({required this.children, this.maxColumns = 4});
  final List<Widget> children;
  final int maxColumns;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const gap = 8.0;
      const minimumFieldWidth = 150.0;
      final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
      final columns =
          ((constraints.maxWidth + gap) / (minimumFieldWidth * scale + gap))
              .floor()
              .clamp(
                1,
                children.length < maxColumns ? children.length : maxColumns,
              );
      final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: children
            .map((child) => SizedBox(width: width, child: child))
            .toList(),
      );
    },
  );
}

class _MetaRow extends StatelessWidget {
  const _MetaRow({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: BoxDecoration(
      color: ResultReportVisualTokens.neutralSurface,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: ResultReportVisualTokens.muted,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        SafeLinkText(
          value,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: ResultReportVisualTokens.navy,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );
}

class _Pill extends StatelessWidget {
  const _Pill({
    required this.label,
    this.backgroundColor = ResultReportVisualTokens.neutralSurface,
    this.textColor = AppPalette.navy,
  });

  final String label;
  final Color backgroundColor;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: Theme.of(
          context,
        ).textTheme.bodySmall?.copyWith(color: textColor),
      ),
    );
  }
}

class _SendLogCard extends StatelessWidget {
  const _SendLogCard({required this.log});

  final ResultSendLog log;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.item),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Sent at: ${_formatReportDateTime(log.sentAt)}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 6),
          Text(
            'In-app: ${log.inAppStatus.status}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          Text(
            'Email: ${log.emailStatus.status}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (log.emailStatus.failureReason.trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Email note: ${log.emailStatus.failureReason}',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: AppPalette.orange),
            ),
          ],
          if (log.emailRetry.pending) ...[
            const SizedBox(height: 4),
            Text(
              'Email pending retry (${log.emailRetry.retryCount}/${log.emailRetry.maxRetries})',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: AppPalette.primaryBlue),
            ),
          ],
        ],
      ),
    );
  }
}
