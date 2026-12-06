/**
 * WHAT:
 * MissionPlayScreen runs the student mission experience from learn-first stage
 * through question answering and final completion.
 * WHY:
 * The mission flow is teach-first, so the student must read the learning note
 * before the question appears for each item.
 * HOW:
 * Track the current item, gate each question behind its learning stage, record
 * answers, and complete the session through the backend when finished.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments

import 'dart:async';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/constants/app_palette.dart';
import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/focus_mission_api.dart';
import '../../../core/utils/youtube_video.dart';
import '../../../shared/models/focus_mission_models.dart';
import '../../../shared/widgets/essay_question_panel.dart';
import '../../../shared/widgets/focus_scaffold.dart';
import '../../../shared/widgets/gradient_button.dart';
import '../../../shared/widgets/learning_video_card.dart';
import '../../../shared/widgets/question_evidence_panel.dart';
import '../../../shared/widgets/question_picture.dart';
import '../../../shared/widgets/question_reference_panel.dart';
import '../../../shared/widgets/soft_panel.dart';
import 'celebration_sound_stub.dart'
    if (dart.library.html) 'celebration_sound_web.dart'
    as celebration_sound;

class MissionPlayScreen extends StatefulWidget {
  const MissionPlayScreen({
    super.key,
    required this.session,
    required this.startedMission,
    this.api,
  });

  final AuthSession session;
  final StartedMission startedMission;
  final FocusMissionApi? api;

  @override
  State<MissionPlayScreen> createState() => _MissionPlayScreenState();
}

class _MissionPlayScreenState extends State<MissionPlayScreen>
    with SingleTickerProviderStateMixin {
  final FocusMissionApi _defaultApi = FocusMissionApi();
  final math.Random _random = math.Random();
  // WHY: Essay Builder has one clear qualification-safe range. Historical
  // missions may still carry narrower generated ranges such as 100-140, but
  // those old values must not block otherwise valid student work.
  static const int _essayMinimumWords = 100;
  static const int _essayMaximumWords = 500;
  static const int _objectiveMissionXpReward = 30;
  static const int _assessmentMissionXpReward = 50;
  static const int _essayMissionXpReward = 20;
  final TextEditingController _essaySubmissionController =
      TextEditingController();

  int _currentIndex = 0;
  final Map<int, int> _answers = <int, int>{};
  final Map<int, int> _selectedOptions = <int, int>{};
  final Map<int, TextEditingController> _theoryAnswerControllers =
      <int, TextEditingController>{};
  final Map<int, String> _theorySubmittedAnswers = <int, String>{};
  EssayBuilderDraft? _essayDraft;
  final Map<String, String> _essaySelections = <String, String>{};
  final List<String> _essaySentences = <String>[];
  bool _showQuestionStage = true;
  bool _showTheorySource = false;
  bool _showEssayBuilderReview = false;
  bool _isSubmitting = false;
  bool _isRecordingRetry = false;
  bool _retryRecorded = false;
  bool _isDraftLoading = false;
  _WorkDraftSaveStatus _workDraftSaveStatus = _WorkDraftSaveStatus.idle;
  final Map<int, Timer> _theoryDraftSaveTimers = <int, Timer>{};
  Timer? _essayDraftSaveTimer;
  Future<void> _theoryDraftSaveQueue = Future<void>.value();
  CompleteMissionResult? _completedResult;
  _AssessmentRetryState? _assessmentRetryState;
  String? _errorMessage;
  Timer? _xpPulseTimer;
  bool _showXpPulse = false;
  bool _xpPulsePositive = false;
  int _xpPulseValue = 0;
  int _coachVersion = 0;
  late final AnimationController _confettiController;
  List<_ConfettiParticle> _confettiParticles = const [];
  List<_FireworkSpark> _fireworkSparks = const [];
  AudioPlayer? _celebrationPlayer;

  FocusMissionApi get _api => widget.api ?? _defaultApi;

  MissionPayload get _mission => widget.startedMission.mission;
  bool get _isEssayBuilderMission => _essayDraft != null;
  bool get _isTheoryMission => _mission.draftFormat == 'THEORY';
  bool get _allowsLearningVideoSupport => supportsLearningVideosForMission(
    draftFormat: _mission.draftFormat,
    questionCount: _mission.questions.length,
  );
  bool get _usesScoreBasedObjectiveXp =>
      !_isTheoryMission &&
      !_isEssayBuilderMission &&
      _mission.questions.length >= 10;
  bool get _usesAssessmentRetryFlow =>
      _usesScoreBasedObjectiveXp && _mission.questions.length == 10;

  int get _essayTotalCount {
    final draft = _essayDraft;
    if (draft == null) {
      return 0;
    }
    final target = draft.targets.targetSentenceCount;
    if (target > 0) {
      return math.min(target, draft.sentences.length);
    }
    return draft.sentences.length;
  }

  String get _essayParagraph => _essaySentences.join(' ').trim();

  int get _essayTargetBlankCount {
    final draft = _essayDraft;
    if (draft == null) {
      return 0;
    }
    final target = draft.targets.targetBlankCount;
    if (target > 0) {
      return target;
    }
    return draft.sentences.fold<int>(
      0,
      (sum, sentence) =>
          sum + sentence.parts.where((part) => part.isBlank).length,
    );
  }

  int get _essayCompletedBlankCount {
    return _essaySelections.values
        .where((value) => value.trim().isNotEmpty)
        .length;
  }

  int get _essayWordCount {
    if (_essayParagraph.isEmpty) {
      return 0;
    }
    return _essayParagraph
        .split(RegExp(r'\s+'))
        .where((word) => word.trim().isNotEmpty)
        .length;
  }

  String get _essaySubmissionText => _essaySubmissionController.text;

  int get _essaySubmissionWordCount {
    if (_essaySubmissionText.isEmpty) {
      return 0;
    }
    return _essaySubmissionText
        .split(RegExp(r'\s+'))
        .where((word) => word.trim().isNotEmpty)
        .length;
  }

  String get _theorySourceText {
    final rawText = _mission.sourceRawText.trim();
    if (rawText.isNotEmpty) {
      return rawText;
    }
    return _mission.sourceUnitText.trim();
  }

  List<_TheorySourceSection> _parseTheorySourceSections(String sourceText) {
    final normalized = sourceText
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceAll('\t', ' ')
        .replaceAll(RegExp(r'[ ]{2,}'), ' ')
        .trim();
    if (normalized.isEmpty) {
      return const <_TheorySourceSection>[];
    }

    final sections = <_TheorySourceSection>[];
    String? currentHeading;
    final currentParagraphParts = <String>[];
    final currentParagraphs = <String>[];

    void flushParagraph() {
      if (currentParagraphParts.isEmpty) {
        return;
      }
      currentParagraphs.add(_joinTheorySourceParagraph(currentParagraphParts));
      currentParagraphParts.clear();
    }

    void flushSection() {
      flushParagraph();
      final hasHeading = currentHeading?.trim().isNotEmpty == true;
      if (!hasHeading && currentParagraphs.isEmpty) {
        currentHeading = null;
        return;
      }
      sections.add(
        _TheorySourceSection(
          heading: hasHeading ? currentHeading!.trim() : null,
          paragraphs: List<String>.unmodifiable([...currentParagraphs]),
        ),
      );
      currentHeading = null;
      currentParagraphs.clear();
    }

    for (final rawLine in normalized.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty) {
        flushParagraph();
        continue;
      }

      if (_looksLikeTheorySourceHeading(line)) {
        flushSection();
        currentHeading = line;
        continue;
      }

      currentParagraphParts.add(line);
    }

    flushSection();

    if (sections.isEmpty) {
      return <_TheorySourceSection>[
        _TheorySourceSection(
          paragraphs: <String>[
            _joinTheorySourceParagraph(normalized.split('\n')),
          ],
        ),
      ];
    }

    return sections;
  }

  int get _theoryAnsweredCount => _theorySubmittedAnswers.length;

  int _countWords(String value) {
    if (value.trim().isEmpty) {
      return 0;
    }
    return value
        .trim()
        .split(RegExp(r'\s+'))
        .where((word) => word.trim().isNotEmpty)
        .length;
  }

  bool _isWordChar(String char) {
    return RegExp(r'[A-Za-z0-9]').hasMatch(char);
  }

  String _joinEssaySegments(List<String> segments) {
    var result = '';
    for (final raw in segments) {
      final segment = raw.trim();
      if (segment.isEmpty) {
        continue;
      }
      if (result.isEmpty) {
        result = segment;
        continue;
      }

      final leftChar = result[result.length - 1];
      final rightChar = segment[0];
      final needsSpace = _isWordChar(leftChar) && _isWordChar(rightChar);
      result = '$result${needsSpace ? ' ' : ''}$segment';
    }

    return result
        .replaceAll(RegExp(r'\s+([,.;:!?])'), r'$1')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  bool _looksLikeTheorySourceHeading(String line) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) {
      return false;
    }

    if (RegExp(r'^\d+\.\s+\S+').hasMatch(trimmed)) {
      return true;
    }

    final wordCount = trimmed
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .length;
    if (wordCount > 8) {
      return false;
    }

    if (trimmed.endsWith('.') ||
        trimmed.endsWith('?') ||
        trimmed.endsWith('!')) {
      return false;
    }

    // WHY: Uploaded PDF text often separates short headings onto their own
    // line, so the student view reshapes those lines into readable sections.
    return RegExp(r'^[A-Z0-9]').hasMatch(trimmed);
  }

  String _joinTheorySourceParagraph(Iterable<String> lines) {
    var result = '';
    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty) {
        continue;
      }
      if (result.isEmpty) {
        result = line;
        continue;
      }

      final leftChar = result[result.length - 1];
      final rightChar = line[0];
      final needsSpace = _isWordChar(leftChar) && _isWordChar(rightChar);
      result = '$result${needsSpace ? ' ' : ''}$line';
    }

    return result
        .replaceAll(RegExp(r'\s+([,.;:!?])'), r'$1')
        .replaceAll(RegExp(r'\(\s+'), '(')
        .replaceAll(RegExp(r'\s+\)'), ')')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  @override
  void initState() {
    super.initState();
    _confettiController =
        AnimationController(
            vsync: this,
            duration: const Duration(milliseconds: 2200),
          )
          ..addListener(() {
            if (mounted && _confettiController.isAnimating) {
              setState(() {});
            }
          })
          ..addStatusListener((status) {
            if (status == AnimationStatus.completed && mounted) {
              setState(() {
                _confettiParticles = const [];
                _fireworkSparks = const [];
              });
            }
          });
    if (kIsWeb) {
      unawaited(celebration_sound.warmupHurraySound());
    } else {
      _celebrationPlayer = AudioPlayer();
      unawaited(_preloadCelebrationSound());
    }
    _essayDraft = _mission.essayBuilderDraft;
    if (_isTheoryMission || _isEssayBuilderMission) {
      _isDraftLoading = true;
      unawaited(_restoreMissionWorkDraft());
    }
    if (!_isEssayBuilderMission) {
      _showQuestionStage = _shouldStartOnQuestion(
        _mission.questions.isEmpty ? null : _mission.questions.first,
      );
    }
  }

  @override
  void dispose() {
    _xpPulseTimer?.cancel();
    for (final timer in _theoryDraftSaveTimers.values) {
      timer.cancel();
    }
    _essayDraftSaveTimer?.cancel();
    _confettiController.dispose();
    _celebrationPlayer?.dispose();
    _essaySubmissionController.dispose();
    for (final controller in _theoryAnswerControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      LearningWorkspace(child: Builder(builder: _buildWorkspace));

  Widget _buildWorkspace(BuildContext context) {
    if (_isDraftLoading) {
      return const FocusScaffold(
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return FocusScaffold(
      onBack: () => Navigator.of(context).pop(),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1512),
          child: _completedResult != null
              ? _buildSummary(context)
              : _assessmentRetryState != null
              ? _buildAssessmentRetrySummary(context)
              : _isEssayBuilderMission
              ? _buildEssayBuilder(context)
              : _isTheoryMission
              ? _buildTheoryMission(context)
              : _buildQuiz(context),
        ),
      ),
    );
  }

  Future<void> _restoreMissionWorkDraft() async {
    try {
      final draft = await _api.fetchMissionWorkDraft(
        token: widget.session.token,
        missionId: _mission.id,
      );
      if (!mounted || draft.status == 'submitted') {
        return;
      }
      setState(() {
        if (_isTheoryMission) {
          for (final response in draft.theoryResponses) {
            _theorySubmittedAnswers[response.questionIndex] =
                response.answerText;
            _theoryAnswerControllerFor(response.questionIndex).text =
                response.answerText;
          }
          if (_mission.questions.isNotEmpty) {
            _currentIndex =
                List<int>.generate(
                  _mission.questions.length,
                  (index) => index,
                ).firstWhere(
                  (index) =>
                      (_theorySubmittedAnswers[index] ?? '').trim().isEmpty,
                  orElse: () => _mission.questions.length - 1,
                );
            _showQuestionStage = true;
          }
        } else if (_isEssayBuilderMission) {
          _essaySelections
            ..clear()
            ..addEntries(
              draft.essaySelections.map(
                (item) => MapEntry(item.blankId, item.selectedOption),
              ),
            );
          _essaySubmissionController.text = draft.finalEssayText;
          _restoreCompletedEssaySentences(draft.currentSentenceIndex);
        }
        _workDraftSaveStatus = _WorkDraftSaveStatus.saved;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _workDraftSaveStatus = _WorkDraftSaveStatus.error);
      }
    } finally {
      if (mounted) {
        setState(() => _isDraftLoading = false);
      }
    }
  }

  void _restoreCompletedEssaySentences(int requestedCount) {
    final draft = _essayDraft;
    if (draft == null) {
      return;
    }
    _essaySentences.clear();
    final count = math.min(requestedCount, _essayTotalCount);
    for (final sentence in draft.sentences.take(count)) {
      final blankIds = sentence.parts
          .where((part) => part.isBlank)
          .map((part) => part.blankId)
          .where((id) => id.isNotEmpty)
          .toList(growable: false);
      if (blankIds.isEmpty ||
          !blankIds.every((id) => _essaySelections.containsKey(id))) {
        break;
      }
      final text = _buildEssaySentenceText(sentence);
      if (text.trim().isEmpty) {
        break;
      }
      _essaySentences.add(text.trim());
    }
  }

  void _scheduleTheoryDraftSave(int questionIndex) {
    _theoryDraftSaveTimers.remove(questionIndex)?.cancel();
    _theoryDraftSaveTimers[questionIndex] = Timer(
      const Duration(milliseconds: 1500),
      () {
        _theoryDraftSaveTimers.remove(questionIndex);
        // WHY: Each Theory question owns its debounce so moving to another
        // question cannot cancel an earlier answer that is still waiting.
        unawaited(_saveTheoryDraft(questionIndex));
      },
    );
  }

  Future<void> _saveTheoryDraft(int questionIndex) async {
    // WHY: Different question debounces may expire together. Serial requests
    // prevent the backend's per-question merge from racing against itself.
    final queuedSave = _theoryDraftSaveQueue.then(
      (_) => _persistTheoryDraft(questionIndex),
    );
    _theoryDraftSaveQueue = queuedSave;
    await queuedSave;
  }

  Future<void> _persistTheoryDraft(int questionIndex) async {
    final controller = _theoryAnswerControllerFor(questionIndex);
    if (mounted) {
      setState(() => _workDraftSaveStatus = _WorkDraftSaveStatus.saving);
    }
    try {
      await _api.saveMissionWorkDraft(
        token: widget.session.token,
        missionId: _mission.id,
        theoryResponses: [
          {'questionIndex': questionIndex, 'answerText': controller.text},
        ],
      );
      if (mounted) {
        setState(() => _workDraftSaveStatus = _WorkDraftSaveStatus.saved);
      }
    } catch (_) {
      if (mounted) {
        // WHY: A failed autosave never clears the controller. The learner can
        // keep editing and retry without losing the local answer.
        setState(() => _workDraftSaveStatus = _WorkDraftSaveStatus.error);
      }
    }
  }

  void _scheduleEssayDraftSave() {
    _essayDraftSaveTimer?.cancel();
    _essayDraftSaveTimer = Timer(const Duration(milliseconds: 1500), () {
      unawaited(_saveEssayDraft());
    });
  }

  Future<void> _saveEssayDraft() async {
    final draft = _essayDraft;
    if (draft == null) {
      return;
    }
    if (mounted) {
      setState(() => _workDraftSaveStatus = _WorkDraftSaveStatus.saving);
    }
    final selectedAnswers = <Map<String, dynamic>>[];
    for (final sentence in draft.sentences) {
      for (final part in sentence.parts.where((item) => item.isBlank)) {
        final selectedOption = _essaySelections[part.blankId];
        if (selectedOption != null && selectedOption.isNotEmpty) {
          selectedAnswers.add({
            'sentenceId': sentence.id,
            'blankId': part.blankId,
            'selectedOption': selectedOption,
          });
        }
      }
    }
    try {
      await _api.saveMissionWorkDraft(
        token: widget.session.token,
        missionId: _mission.id,
        essayBuilder: {
          'selectedAnswers': selectedAnswers,
          'currentSentenceIndex': _essaySentences.length,
          'finalEssayText': _essaySubmissionController.text,
        },
      );
      if (mounted) {
        setState(() => _workDraftSaveStatus = _WorkDraftSaveStatus.saved);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _workDraftSaveStatus = _WorkDraftSaveStatus.error);
      }
    }
  }

  String get _workDraftStatusLabel {
    switch (_workDraftSaveStatus) {
      case _WorkDraftSaveStatus.saving:
        return 'Saving...';
      case _WorkDraftSaveStatus.saved:
        return 'Saved';
      case _WorkDraftSaveStatus.error:
        return 'Could not save — retry';
      case _WorkDraftSaveStatus.idle:
        return '';
    }
  }

  String get _referenceActivityLabel {
    if (_isEssayBuilderMission) return 'Essay Builder';
    if (_isTheoryMission) return 'Theory';
    if (_mission.questions.length == 5) return 'Q5 Daily';
    if (_mission.questions.length == 8) return 'Q8 Revision';
    final sequence = _mission.assessmentSequenceByTaskCode.values.toSet().join(
      ' / ',
    );
    return sequence.isEmpty
        ? (_mission.questions.length == 10
              ? 'Assessment'
              : _mission.displayTitle)
        : 'Assessment $sequence';
  }

  String get _referenceObjective =>
      '${_mission.taskCodes.isEmpty ? '' : '${_mission.taskCodes.join(' · ')} · '}${_mission.displayTitle}';

  Widget _buildReferenceQuestionProgress(BuildContext context) => SoftPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.article_outlined, color: Color(0xFF3B8ED8)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Question progress',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          'Complete each question in order. Your current question is highlighted.',
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: LearningColors.muted(context)),
        ),
        const SizedBox(height: 14),
        ...List.generate(_mission.questions.length, (index) {
          final complete = _isTheoryMission
              ? _theorySubmittedAnswers.containsKey(index)
              : _usesAssessmentRetryFlow
              ? _selectedOptions.containsKey(index)
              : _answers.containsKey(index);
          final active = index == _currentIndex;
          return Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: active
                  ? const Color(0xFFE7F3FF)
                  : LearningColors.surface(context),
              border: Border.all(
                color: active
                    ? const Color(0xFF6BB3FF)
                    : LearningColors.border(context),
              ),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: const Color(0xFFE7F5FF),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Text(
                    '${index + 1}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _mission.questions[index].prompt,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: LearningColors.ink(context),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        complete ? 'Completed' : 'Not completed',
                        style: TextStyle(
                          fontSize: 11,
                          color: LearningColors.muted(context),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  complete ? Icons.check_circle_outline : Icons.circle_outlined,
                  size: 14,
                  color: LearningColors.muted(context),
                ),
              ],
            ),
          );
        }),
        const Divider(height: 28),
        if (!_isTheoryMission && _mission.questions.isNotEmpty) ...[
          _CoachBanner(
            key: const ValueKey('learning-coach'),
            message: _buildCoachMessage(
              question: _mission.questions[_currentIndex],
              answerLocked: _usesAssessmentRetryFlow
                  ? _selectedOptions.containsKey(_currentIndex)
                  : _answers.containsKey(_currentIndex),
              selectedIndex: _selectedOptions[_currentIndex],
            ),
            // WHY: Assessment feedback stays neutral until the complete attempt
            // is marked, without revealing whether a selected answer is correct.
            positive:
                !_usesAssessmentRetryFlow &&
                _answers.containsKey(_currentIndex),
          ),
          const SizedBox(height: 12),
        ],
        if (_mission.teacherNote.trim().isNotEmpty)
          Text(
            _mission.teacherNote,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: LearningColors.muted(context),
            ),
          ),
      ],
    ),
  );

  Widget _buildQuiz(BuildContext context) {
    if (_mission.questions.isEmpty) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(
            MediaQuery.sizeOf(context).width < 700 ? 12 : 60,
          ),
          child: SoftPanel(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'No questions are ready yet',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: AppSpacing.item),
                Text(
                  'Ask the teacher to create an AI mission or add more question-bank content for this subject.',
                  style: Theme.of(context).textTheme.bodyMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppSpacing.section),
                GradientButton(
                  label: 'Back to Dashboard',
                  colors: AppPalette.teacherGradient,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final question = _mission.questions[_currentIndex];
    final selectedIndex = _selectedOptions[_currentIndex];
    final answerLocked = _usesAssessmentRetryFlow
        ? selectedIndex != null
        : _answers.containsKey(_currentIndex);
    final wrongSelectionLocked =
        !_usesAssessmentRetryFlow &&
        !answerLocked &&
        selectedIndex != null &&
        selectedIndex != question.correctIndex;
    final learnStageOnly = _isLearnStage(question);

    return Stack(
      children: [
        SingleChildScrollView(
          padding: EdgeInsets.all(
            MediaQuery.sizeOf(context).width < 700 ? 12 : 60,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LearningPageHeading(
                title: _referenceActivityLabel,
                subtitle: _usesAssessmentRetryFlow
                    ? 'Complete every question, then review your assessment result.'
                    : 'Quick questions with familiar Learn First guidance and feedback.',
                objective: _referenceObjective,
              ),
              LearningActivityStrip(
                label: _referenceActivityLabel,
                details: [
                  _mission.subject?.name ?? '',
                  _mission.taskCodes.join(' · '),
                  _mission.sessionType.toUpperCase(),
                ],
                trailing: TextButton(
                  onPressed: _promptStartDailyMission,
                  child: const Text('Start Daily Mission'),
                ),
              ),
              LearningProgressStrip(
                label: _referenceActivityLabel,
                completed: _usesAssessmentRetryFlow
                    ? _selectedOptions.length
                    : _answers.length,
                total: _mission.questions.length,
                current: _currentIndex,
              ),
              LearningSplitView(
                main: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (question.learningText.trim().isNotEmpty) ...[
                      _LearningSequence(
                        question: question,
                        questionIndex: _currentIndex + 1,
                        showVideo: _allowsLearningVideoSupport,
                      ),
                      const SizedBox(height: 16),
                    ],
                    SoftPanel(
                      colors: [LearningColors.cream(context)],
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (learnStageOnly) ...[
                            SoftPanel(
                              colors: const [
                                Color(0xFFF8FCFF),
                                Color(0xFFEAF6FF),
                              ],
                              child: Text(
                                'Read the learning note first, then tap continue to unlock the question.',
                                style: Theme.of(context).textTheme.bodyMedium
                                    ?.copyWith(
                                      color: LearningColors.muted(context),
                                    ),
                              ),
                            ),
                          ] else ...[
                            Text(
                              'Question ${_currentIndex + 1} of ${_mission.questions.length}',
                              style: Theme.of(context).textTheme.labelLarge
                                  ?.copyWith(
                                    color: LearningColors.ink(context),
                                  ),
                            ),
                            const SizedBox(height: 14),
                            QuestionPicture(
                              dataUrl: question.imageDataUrl,
                              description: question.imageDescription,
                            ),
                            Text(
                              question.prompt,
                              style: Theme.of(context).textTheme.headlineSmall
                                  ?.copyWith(fontWeight: FontWeight.w800),
                            ),
                            if (question.allowStudentUpload) ...[
                              const SizedBox(height: AppSpacing.item),
                              QuestionEvidencePanel(
                                api: _api,
                                token: widget.session.token,
                                missionId: _mission.id,
                                questionIndex: _currentIndex,
                                questionId: question.id,
                                asTeacher: false,
                                allowUpload: !_isSubmitting,
                                title: 'Upload supporting file',
                              ),
                            ],
                            const SizedBox(height: AppSpacing.section),
                            ...List.generate(
                              question.options.length,
                              (index) => Padding(
                                padding: const EdgeInsets.only(
                                  bottom: AppSpacing.compact,
                                ),
                                child: _AnswerOptionCard(
                                  label: question.options[index],
                                  optionLabel: String.fromCharCode(65 + index),
                                  revealResult: !_usesAssessmentRetryFlow,
                                  isSelected: selectedIndex == index,
                                  isCorrect: question.correctIndex == index,
                                  answerLocked:
                                      answerLocked || wrongSelectionLocked,
                                  onTap: answerLocked || wrongSelectionLocked
                                      ? null
                                      : () => _pickAnswer(index),
                                ),
                              ),
                            ),
                            if (selectedIndex != null) ...[
                              const SizedBox(height: AppSpacing.item),
                              _FeedbackPanel(
                                isCorrect:
                                    selectedIndex == question.correctIndex,
                                explanation: question.explanation,
                                answerText:
                                    question.options[question.correctIndex],
                                assessmentFlow: _usesAssessmentRetryFlow,
                              ),
                              if (_allowsLearningVideoSupport &&
                                  LearningVideoPlacements.normalize(
                                        question.learningVideoPlacement,
                                      ) ==
                                      LearningVideoPlacements
                                          .afterExplanation &&
                                  parseYouTubeVideoUrl(
                                        question.learningVideoUrl,
                                      ) !=
                                      null) ...[
                                const SizedBox(height: AppSpacing.item),
                                LearningVideoCard(
                                  url: question.learningVideoUrl,
                                  placement: question.learningVideoPlacement,
                                  showStudentGuidance: true,
                                ),
                              ],
                            ],
                          ],
                        ],
                      ),
                    ),
                    if (_errorMessage != null) ...[
                      const SizedBox(height: AppSpacing.item),
                      SoftPanel(
                        colors: const [Color(0xFFFFF4F4), Color(0xFFFFE0E0)],
                        child: Text(
                          _errorMessage!,
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ),
                    ],
                    AnimatedSlide(
                      duration: const Duration(milliseconds: 260),
                      curve: Curves.easeOutBack,
                      offset: _showXpPulse ? Offset.zero : const Offset(0, 0.2),
                      child: AnimatedOpacity(
                        duration: const Duration(milliseconds: 240),
                        opacity: _showXpPulse ? 1 : 0,
                        child: Padding(
                          padding: const EdgeInsets.only(top: AppSpacing.item),
                          child: _XpPulsePill(
                            label: _objectiveXpPulseLabel(),
                            positive: _xpPulsePositive,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.section),
                    GradientButton(
                      label: _buttonLabel(answerLocked),
                      colors: _buttonColors(answerLocked),
                      onPressed: _buttonAction(answerLocked),
                    ),
                  ],
                ),
                aside: _buildReferenceQuestionProgress(context),
              ),
            ],
          ),
        ),
        if (_confettiParticles.isNotEmpty)
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _ConfettiBurstPainter(
                  particles: _confettiParticles,
                  sparks: _fireworkSparks,
                  progress: Curves.easeOutQuart.transform(
                    _confettiController.value,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  TextEditingController _theoryAnswerControllerFor(int index) {
    return _theoryAnswerControllers.putIfAbsent(
      index,
      () => TextEditingController(text: _theorySubmittedAnswers[index] ?? ''),
    );
  }

  Widget _buildTheoryMission(BuildContext context) {
    if (_mission.questions.isEmpty) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(
            MediaQuery.sizeOf(context).width < 700 ? 12 : 60,
          ),
          child: SoftPanel(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'No theory questions are ready yet',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: AppSpacing.item),
                Text(
                  'Ask your teacher to generate or add theory questions first.',
                  style: Theme.of(context).textTheme.bodyMedium,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      );
    }

    final question = _mission.questions[_currentIndex];
    final answerLocked = _theorySubmittedAnswers.containsKey(_currentIndex);
    final learnStageOnly = _isLearnStage(question);
    final controller = _theoryAnswerControllerFor(_currentIndex);
    final currentAnswer = answerLocked
        ? (_theorySubmittedAnswers[_currentIndex] ?? '')
        : controller.text.trim();
    final minimumWords = question.minWordCount > 0 ? question.minWordCount : 12;
    final wordCount = _countWords(currentAnswer);
    final hasSourceText = _theorySourceText.isNotEmpty;
    final showSourceBody = _showTheorySource && hasSourceText;
    final theorySourceSections = hasSourceText
        ? _parseTheorySourceSections(_theorySourceText)
        : const <_TheorySourceSection>[];

    return Stack(
      children: [
        SingleChildScrollView(
          padding: EdgeInsets.all(
            MediaQuery.sizeOf(context).width < 700 ? 12 : 60,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LearningPageHeading(
                title: 'Theory',
                subtitle:
                    'Explain what you understand in your own words and save your draft.',
                objective: _referenceObjective,
              ),
              LearningActivityStrip(
                label: 'Theory',
                details: [
                  _mission.subject?.name ?? '',
                  _mission.taskCodes.join(' · '),
                  _mission.sessionType.toUpperCase(),
                ],
              ),
              LearningProgressStrip(
                label: 'Theory',
                completed: _theoryAnsweredCount,
                total: _mission.questions.length,
                current: _currentIndex,
              ),
              LearningSplitView(
                main: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SoftPanel(
                      colors: const [Color(0xFFFFFCF5), Color(0xFFF4EEDF)],
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  hasSourceText
                                      ? 'Uploaded lesson text'
                                      : 'Lesson source',
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                              ),
                              TextButton.icon(
                                onPressed: hasSourceText
                                    ? () {
                                        setState(() {
                                          _showTheorySource =
                                              !_showTheorySource;
                                        });
                                      }
                                    : null,
                                icon: Icon(
                                  showSourceBody
                                      ? Icons.visibility_off_rounded
                                      : Icons.visibility_rounded,
                                ),
                                label: Text(showSourceBody ? 'Hide' : 'Open'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _mission.sourceFileName.trim().isNotEmpty
                                ? _mission.sourceFileName
                                : 'The teacher uploaded lesson text for this theory mission.',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: const Color(0xFF6E728C)),
                          ),
                          if (showSourceBody) ...[
                            const SizedBox(height: 12),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(AppSpacing.item),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFFCF7),
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(
                                  color: const Color(0xFFE4D8BE),
                                ),
                                boxShadow: const [
                                  BoxShadow(
                                    color: Color(0x14B8A98A),
                                    blurRadius: 20,
                                    offset: Offset(0, 8),
                                  ),
                                ],
                              ),
                              child: DefaultTextStyle.merge(
                                style: const TextStyle(
                                  color: Color(0xFF33415C),
                                ),
                                child: _TheorySourcePreview(
                                  sections: theorySourceSections,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.section),
                    SoftPanel(
                      colors: [LearningColors.surface(context)],
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (learnStageOnly) ...[
                            _LearningSequence(
                              question: question,
                              questionIndex: _currentIndex + 1,
                              showVideo: _allowsLearningVideoSupport,
                            ),
                            const SizedBox(height: AppSpacing.section),
                            SoftPanel(
                              colors: const [
                                Color(0xFFF8FCFF),
                                Color(0xFFEAF6FF),
                              ],
                              child: Text(
                                'Read the Learn First guidance, then continue to the writing question.',
                                style: Theme.of(context).textTheme.bodyMedium
                                    ?.copyWith(
                                      color: LearningColors.muted(context),
                                    ),
                              ),
                            ),
                          ] else ...[
                            if (question.learningText.trim().isNotEmpty) ...[
                              _LearningSequence(
                                question: question,
                                questionIndex: _currentIndex + 1,
                                showVideo: _allowsLearningVideoSupport,
                              ),
                              const SizedBox(height: AppSpacing.section),
                            ],
                            QuestionPicture(
                              dataUrl: question.imageDataUrl,
                              description: question.imageDescription,
                            ),
                            Text(
                              question.prompt,
                              style: Theme.of(context).textTheme.headlineSmall
                                  ?.copyWith(fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'Write at least $minimumWords words for this answer.',
                              style: Theme.of(context).textTheme.bodyMedium
                                  ?.copyWith(
                                    color: LearningColors.muted(context),
                                  ),
                            ),
                            const SizedBox(height: AppSpacing.item),
                            Shortcuts(
                              shortcuts: const <ShortcutActivator, Intent>{
                                SingleActivator(
                                  LogicalKeyboardKey.keyV,
                                  control: true,
                                ): DoNothingAndStopPropagationIntent(),
                                SingleActivator(
                                  LogicalKeyboardKey.keyV,
                                  meta: true,
                                ): DoNothingAndStopPropagationIntent(),
                                SingleActivator(
                                  LogicalKeyboardKey.insert,
                                  shift: true,
                                ): DoNothingAndStopPropagationIntent(),
                              },
                              child: TextField(
                                controller: controller,
                                minLines: 5,
                                maxLines: 8,
                                enabled: !_isSubmitting,
                                enableInteractiveSelection: false,
                                onChanged: (value) {
                                  setState(() {
                                    _errorMessage = null;
                                    if (value.trim().isEmpty) {
                                      _theorySubmittedAnswers.remove(
                                        _currentIndex,
                                      );
                                    } else {
                                      _theorySubmittedAnswers[_currentIndex] =
                                          value;
                                    }
                                    _workDraftSaveStatus =
                                        _WorkDraftSaveStatus.saving;
                                  });
                                  // WHY: Debounce avoids one network request per
                                  // keystroke while still protecting written work.
                                  _scheduleTheoryDraftSave(_currentIndex);
                                },
                                decoration: InputDecoration(
                                  hintText:
                                      'Write your answer here using the lesson text and Learn First notes.',
                                  filled: true,
                                  fillColor: LearningColors.surface(context),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(20),
                                    borderSide: const BorderSide(
                                      color: Color(0xFFD7E2F3),
                                    ),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(20),
                                    borderSide: const BorderSide(
                                      color: AppPalette.primaryBlue,
                                      width: 1.4,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Words: $wordCount / $minimumWords',
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    color: wordCount >= minimumWords
                                        ? AppPalette.aqua
                                        : AppPalette.orange,
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                            if (_workDraftStatusLabel.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                _workDraftStatusLabel,
                                key: const Key('theory_draft_save_status'),
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(
                                      color:
                                          _workDraftSaveStatus ==
                                              _WorkDraftSaveStatus.error
                                          ? AppPalette.orange
                                          : LearningColors.muted(context),
                                    ),
                              ),
                            ],
                            if (question.allowStudentUpload) ...[
                              const SizedBox(height: AppSpacing.item),
                              QuestionEvidencePanel(
                                api: _api,
                                token: widget.session.token,
                                missionId: _mission.id,
                                questionIndex: _currentIndex,
                                questionId: question.id,
                                asTeacher: false,
                                allowUpload: !_isSubmitting,
                                title: 'Upload supporting file',
                              ),
                            ],
                            QuestionReferencePanel(
                              api: _api,
                              token: widget.session.token,
                              missionId: _mission.id,
                              questionIndex: _currentIndex,
                              actorId: widget.session.user.id,
                              allowEdit: !_isSubmitting,
                            ),
                            const SizedBox(height: AppSpacing.item),
                            GradientButton(
                              label: 'Save Answer',
                              colors: AppPalette.teacherGradient,
                              onPressed: _isSubmitting
                                  ? () {}
                                  : _submitTheoryAnswer,
                            ),
                            if (answerLocked &&
                                LearningVideoPlacements.normalize(
                                      question.learningVideoPlacement,
                                    ) ==
                                    LearningVideoPlacements.afterExplanation &&
                                parseYouTubeVideoUrl(
                                      question.learningVideoUrl,
                                    ) !=
                                    null) ...[
                              const SizedBox(height: AppSpacing.item),
                              LearningVideoCard(
                                url: question.learningVideoUrl,
                                placement: question.learningVideoPlacement,
                                showStudentGuidance: true,
                              ),
                            ],
                          ],
                        ],
                      ),
                    ),
                    if (_errorMessage != null) ...[
                      const SizedBox(height: AppSpacing.item),
                      SoftPanel(
                        colors: const [Color(0xFFFFF4F4), Color(0xFFFFE0E0)],
                        child: Text(
                          _errorMessage!,
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ),
                    ],
                    AnimatedSlide(
                      duration: const Duration(milliseconds: 260),
                      curve: Curves.easeOutBack,
                      offset: _showXpPulse ? Offset.zero : const Offset(0, 0.2),
                      child: AnimatedOpacity(
                        duration: const Duration(milliseconds: 240),
                        opacity: _showXpPulse ? 1 : 0,
                        child: Padding(
                          padding: const EdgeInsets.only(top: AppSpacing.item),
                          child: _XpPulsePill(
                            label: _xpPulsePositive
                                ? 'Answer saved. Keep building.'
                                : 'Add a bit more detail and retry.',
                            positive: _xpPulsePositive,
                          ),
                        ),
                      ),
                    ),
                    if (learnStageOnly || answerLocked) ...[
                      const SizedBox(height: AppSpacing.section),
                      GradientButton(
                        label: learnStageOnly
                            ? 'Continue to Question'
                            : _currentIndex == _mission.questions.length - 1
                            ? (_isSubmitting
                                  ? 'Saving Mission...'
                                  : 'Finish Mission')
                            : 'Next Question',
                        colors:
                            answerLocked &&
                                _currentIndex == _mission.questions.length - 1
                            ? const [AppPalette.primaryBlue, AppPalette.sun]
                            : AppPalette.progressGradient,
                        onPressed: learnStageOnly
                            ? () {
                                setState(() {
                                  _showQuestionStage = true;
                                  _errorMessage = null;
                                });
                              }
                            : _currentIndex == _mission.questions.length - 1
                            ? (_isSubmitting ? () {} : _completeMission)
                            : () {
                                setState(() {
                                  _moveToQuestion(_currentIndex + 1);
                                  _errorMessage = null;
                                });
                              },
                      ),
                    ],
                    if (_currentIndex > 0) ...[
                      const SizedBox(height: AppSpacing.compact),
                      Center(
                        child: TextButton.icon(
                          onPressed: _isSubmitting
                              ? null
                              : () {
                                  setState(() {
                                    // WHY: Restored answers remain editable; a calm
                                    // secondary action lets learners revisit saved
                                    // work without competing with the primary CTA.
                                    _moveToQuestion(_currentIndex - 1);
                                    _showQuestionStage = true;
                                    _errorMessage = null;
                                  });
                                },
                          icon: const Icon(Icons.arrow_back_rounded),
                          label: const Text('Previous Question'),
                        ),
                      ),
                    ],
                  ],
                ),
                aside: _buildReferenceQuestionProgress(context),
              ),
            ],
          ),
        ),
        if (_confettiParticles.isNotEmpty)
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _ConfettiBurstPainter(
                  particles: _confettiParticles,
                  sparks: _fireworkSparks,
                  progress: Curves.easeOutQuart.transform(
                    _confettiController.value,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _submitTheoryAnswer() async {
    final controller = _theoryAnswerControllerFor(_currentIndex);
    final answerText = controller.text;

    if (answerText.trim().isEmpty) {
      setState(() {
        _errorMessage = 'Write your answer before saving this question.';
        _xpPulsePositive = false;
        _showXpPulse = false;
      });
      return;
    }

    _xpPulseTimer?.cancel();
    setState(() {
      _theorySubmittedAnswers[_currentIndex] = answerText;
      _errorMessage = null;
    });
    _theoryDraftSaveTimers.remove(_currentIndex)?.cancel();
    await _saveTheoryDraft(_currentIndex);
  }

  Widget _buildEssayBuilder(BuildContext context) {
    final draft = _essayDraft;
    if (draft == null) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(
            MediaQuery.sizeOf(context).width < 700 ? 12 : 60,
          ),
          child: SoftPanel(
            child: Text(
              'This essay builder draft is not ready yet. Ask your teacher to regenerate the mission.',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: LearningColors.muted(context),
              ),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    final displayedSentences = draft.sentences
        .take(_essayTotalCount > 0 ? _essayTotalCount : draft.sentences.length)
        .toList(growable: false);
    final totalSentences = _essayTotalCount;
    final targetBlankCount = _essayTargetBlankCount;
    final completedSentences = _essaySentences.length;
    final completedBlanks = _essayCompletedBlankCount;
    final currentWordCount = _essayWordCount;
    final hasWordMinimum = currentWordCount >= _essayMinimumWords;
    final exceedsWordMaximum = currentWordCount > _essayMaximumWords;
    final allRequiredBlanksComplete =
        targetBlankCount > 0 && completedBlanks >= targetBlankCount;
    final isComplete =
        completedSentences >= totalSentences && totalSentences > 0;
    final isSubmissionFormUnlocked = isComplete && allRequiredBlanksComplete;
    final showFinalEssay = isSubmissionFormUnlocked && !_showEssayBuilderReview;
    final submissionWordCount = _essaySubmissionWordCount;
    final hasSubmissionEssayMinimum = submissionWordCount >= _essayMinimumWords;
    final exceedsSubmissionEssayMaximum =
        submissionWordCount > _essayMaximumWords;
    final canSubmit =
        isComplete &&
        allRequiredBlanksComplete &&
        hasWordMinimum &&
        !exceedsWordMaximum &&
        hasSubmissionEssayMinimum &&
        !exceedsSubmissionEssayMaximum;
    final currentSentenceIndex = math.min(
      completedSentences,
      math.max(0, displayedSentences.length - 1),
    );
    final activeSentence = displayedSentences.isNotEmpty
        ? (isComplete ? null : displayedSentences[currentSentenceIndex])
        : null;
    final activePreview = activeSentence == null
        ? ''
        : _buildEssaySentencePreview(activeSentence);
    final activePreviewSpans = activeSentence == null
        ? const <InlineSpan>[]
        : _buildEssaySentencePreviewSpans(context, activeSentence);

    return Stack(
      children: [
        SingleChildScrollView(
          padding: EdgeInsets.all(
            MediaQuery.sizeOf(context).width < 700 ? 12 : 60,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LearningPageHeading(
                title: showFinalEssay
                    ? 'Review & Write Your Final Essay'
                    : 'Essay Builder',
                subtitle: showFinalEssay
                    ? 'Write your own final essay, check the word minimum, and review before submitting.'
                    : isComplete
                    ? 'Review your saved choices, then return to your final essay.'
                    : 'Build sentences and see your guided essay update as you learn.',
                objective: _referenceObjective,
              ),
              SoftPanel(
                child: Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    ChoiceChip(
                      key: const Key('essay_multiple_choice_tab'),
                      label: const Text('Multiple choice'),
                      selected: !showFinalEssay,
                      materialTapTargetSize: MaterialTapTargetSize.padded,
                      onSelected: _isSubmitting
                          ? null
                          : (_) {
                              // WHY: Switching views keeps both drafts intact;
                              // completed choices stay available for review.
                              setState(() => _showEssayBuilderReview = true);
                            },
                    ),
                    ChoiceChip(
                      key: const Key('essay_final_tab'),
                      label: Text(
                        isSubmissionFormUnlocked
                            ? 'Final essay'
                            : 'Final essay · locked',
                      ),
                      selected: showFinalEssay,
                      materialTapTargetSize: MaterialTapTargetSize.padded,
                      // WHY: Navigation must never bypass guided completion.
                      onSelected: isSubmissionFormUnlocked && !_isSubmitting
                          ? (_) =>
                                setState(() => _showEssayBuilderReview = false)
                          : null,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              LearningActivityStrip(
                label: showFinalEssay ? 'Final Essay' : 'Essay Builder',
                details: [
                  _mission.subject?.name ?? '',
                  _mission.taskCodes.join(' · '),
                  '$currentWordCount guided words',
                ],
              ),
              if (!showFinalEssay)
                LearningProgressStrip(
                  label: 'Essay Builder',
                  completed: completedSentences,
                  total: totalSentences,
                  current: currentSentenceIndex,
                  noun: 'sentences',
                ),
              LearningSplitView(
                main: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!showFinalEssay) ...[
                      EssayQuestionPanel(
                        api: _api,
                        token: widget.session.token,
                        missionId: _mission.id,
                        taskCodes: _mission.taskCodes,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        isComplete
                            ? 'Your saved multiple choice'
                            : 'Build your essay',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(
                              color: LearningColors.canvasInk(context),
                            ),
                      ),
                      if (!hasWordMinimum && isComplete) ...[
                        const SizedBox(height: 10),
                        SoftPanel(
                          colors: const [Color(0xFFFFF9EE), Color(0xFFFFEED8)],
                          child: Text(
                            'Add more detail to reach at least $_essayMinimumWords words before submitting.',
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(
                                  color: LearningColors.ink(context),
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                        ),
                      ],
                      if (exceedsWordMaximum) ...[
                        const SizedBox(height: 10),
                        SoftPanel(
                          colors: const [Color(0xFFFFEFEA), Color(0xFFFFE5DB)],
                          child: Text(
                            'Word count is above $_essayMaximumWords. Submission is blocked until the essay is within range.',
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(
                                  color: AppPalette.orange,
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      ...List.generate(displayedSentences.length, (index) {
                        final sentence = displayedSentences[index];
                        if (index < completedSentences) {
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: SoftPanel(
                              child: ExpansionTile(
                                key: Key('essay_completed_sentence_$index'),
                                tilePadding: EdgeInsets.zero,
                                title: Text(
                                  'Sentence ${index + 1} · ${sentence.role}',
                                ),
                                subtitle: const Text('Review saved choices'),
                                children: [
                                  _buildEssaySentenceEditor(
                                    context,
                                    sentence,
                                    index + 1,
                                    learnFirst: sentence.learnFirst,
                                    readOnly: true,
                                  ),
                                ],
                              ),
                            ),
                          );
                        }

                        if (index == currentSentenceIndex && !isComplete) {
                          return _buildEssaySentenceEditor(
                            context,
                            sentence,
                            index + 1,
                            learnFirst: sentence.learnFirst,
                          );
                        }

                        return _EssaySentenceCard(
                          title: 'Sentence ${index + 1} · ${sentence.role}',
                          body:
                              'Locked until you finish the previous sentence.',
                          isLocked: true,
                        );
                      }),
                      const SizedBox(height: AppSpacing.section),
                    ],
                    if (showFinalEssay) ...[
                      SoftPanel(
                        colors: [LearningColors.surface(context)],
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Your final essay',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Write between $_essayMinimumWords and $_essayMaximumWords words',
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    color: LearningColors.muted(context),
                                  ),
                            ),
                            const SizedBox(height: 10),
                            Shortcuts(
                              shortcuts: const <ShortcutActivator, Intent>{
                                SingleActivator(
                                  LogicalKeyboardKey.keyV,
                                  control: true,
                                ): DoNothingAndStopPropagationIntent(),
                                SingleActivator(
                                  LogicalKeyboardKey.keyV,
                                  meta: true,
                                ): DoNothingAndStopPropagationIntent(),
                                SingleActivator(
                                  LogicalKeyboardKey.insert,
                                  shift: true,
                                ): DoNothingAndStopPropagationIntent(),
                              },
                              child: TextField(
                                controller: _essaySubmissionController,
                                minLines: 14,
                                maxLines: 20,
                                enableInteractiveSelection: false,
                                onChanged: (_) {
                                  setState(() {
                                    _errorMessage = null;
                                    _workDraftSaveStatus =
                                        _WorkDraftSaveStatus.saving;
                                  });
                                  _scheduleEssayDraftSave();
                                },
                                decoration: InputDecoration(
                                  hintText:
                                      'Write your final essay response here using what you learned above.',
                                  filled: true,
                                  fillColor: LearningColors.surface(context),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(20),
                                    borderSide: const BorderSide(
                                      color: Color(0xFFD7E2F3),
                                    ),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(20),
                                    borderSide: const BorderSide(
                                      color: AppPalette.primaryBlue,
                                      width: 1.4,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Final essay words: $submissionWordCount / $_essayMinimumWords-$_essayMaximumWords',
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    color:
                                        hasSubmissionEssayMinimum &&
                                            !exceedsSubmissionEssayMaximum
                                        ? AppPalette.aqua
                                        : AppPalette.orange,
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                            if (exceedsSubmissionEssayMaximum) ...[
                              const SizedBox(height: 6),
                              Text(
                                'Your final essay is above $_essayMaximumWords words. Shorten it before submitting.',
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(
                                      color: AppPalette.orange,
                                      fontWeight: FontWeight.w600,
                                    ),
                              ),
                            ],
                            if (_workDraftStatusLabel.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                _workDraftStatusLabel,
                                key: const Key('essay_draft_save_status'),
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(
                                      color:
                                          _workDraftSaveStatus ==
                                              _WorkDraftSaveStatus.error
                                          ? AppPalette.orange
                                          : LearningColors.muted(context),
                                    ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.section),
                    if (isSubmissionFormUnlocked && !showFinalEssay)
                      GradientButton(
                        label: 'Continue to final essay',
                        colors: const [AppPalette.primaryBlue, AppPalette.sun],
                        onPressed: () =>
                            setState(() => _showEssayBuilderReview = false),
                      ),
                    if (showFinalEssay || !isSubmissionFormUnlocked)
                      GradientButton(
                        label: canSubmit
                            ? (_isSubmitting
                                  ? 'Saving Mission...'
                                  : 'Submit Essay Mission')
                            : !isComplete
                            ? 'Complete the current sentence'
                            : !allRequiredBlanksComplete
                            ? 'Finish all blanks before submit'
                            : !hasWordMinimum
                            ? 'Reach minimum words to submit'
                            : !hasSubmissionEssayMinimum
                            ? 'Write at least 100 words to submit'
                            : exceedsSubmissionEssayMaximum
                            ? 'Reduce final essay to 500 words'
                            : 'Reduce words to submit',
                        colors: canSubmit
                            ? const [AppPalette.primaryBlue, AppPalette.sun]
                            : const [Color(0xFFD7DDEA), Color(0xFFC7D2E7)],
                        onPressed: canSubmit && !_isSubmitting
                            ? _completeMission
                            : () {},
                      ),
                    if (_errorMessage != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        _errorMessage!,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppPalette.orange,
                        ),
                      ),
                    ],
                  ],
                ),
                aside: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SoftPanel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            showFinalEssay
                                ? 'Your guided essay'
                                : 'My essay · live preview',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                          SoftPanel(
                            colors: const [
                              Color(0xFFF7FCFF),
                              Color(0xFFE9F4FF),
                            ],
                            child:
                                _essayParagraph.isEmpty &&
                                    activePreview.isEmpty &&
                                    activePreviewSpans.isEmpty
                                ? Text(
                                    'Your essay will appear here as you complete each sentence.',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodyMedium,
                                  )
                                : Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      if (_essayParagraph.isNotEmpty)
                                        Text(
                                          _essayParagraph,
                                          style: Theme.of(
                                            context,
                                          ).textTheme.bodyMedium,
                                        ),
                                      if (activePreviewSpans.isNotEmpty) ...[
                                        if (_essayParagraph.isNotEmpty)
                                          const SizedBox(height: 6),
                                        RichText(
                                          text: TextSpan(
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodyMedium
                                                ?.copyWith(
                                                  color: LearningColors.ink(
                                                    context,
                                                  ),
                                                ),
                                            children: activePreviewSpans,
                                          ),
                                        ),
                                      ],
                                      if (activePreviewSpans.isEmpty &&
                                          activePreview.isNotEmpty &&
                                          _essayParagraph.isNotEmpty) ...[
                                        const SizedBox(height: 6),
                                        Text(
                                          activePreview,
                                          style: Theme.of(
                                            context,
                                          ).textTheme.bodyMedium,
                                        ),
                                      ],
                                    ],
                                  ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'Target words: $_essayMinimumWords-$_essayMaximumWords',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '$completedSentences of $totalSentences guided sentences completed',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const SizedBox(height: 8),
                          LinearProgressIndicator(
                            value: totalSentences == 0
                                ? 0
                                : completedSentences / totalSentences,
                            minHeight: 7,
                            color: const Color(0xFF3B8ED8),
                            backgroundColor: const Color(0xFFDAEBFF),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    if (showFinalEssay)
                      EssayQuestionPanel(
                        api: _api,
                        token: widget.session.token,
                        missionId: _mission.id,
                        taskCodes: _mission.taskCodes,
                      ),
                    Container(
                      padding: LearningColors.isDark(context)
                          ? const EdgeInsets.all(12)
                          : EdgeInsets.zero,
                      decoration: BoxDecoration(
                        color: LearningColors.isDark(context)
                            ? LearningColors.surface(context)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: QuestionReferencePanel(
                        api: _api,
                        token: widget.session.token,
                        missionId: _mission.id,
                        questionIndex: 0,
                        actorId: widget.session.user.id,
                        allowEdit: !_isSubmitting,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.section),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSummary(BuildContext context) {
    final completedResult = _completedResult;
    if (completedResult == null) {
      return const SizedBox.shrink();
    }
    final theoryXpPending =
        _isTheoryMission && completedResult.theoryXpPending == true;
    final total = _isEssayBuilderMission
        ? _essayTotalCount
        : _isTheoryMission
        ? _mission.questions.length
        : _mission.questions.length;
    final correct = _isEssayBuilderMission
        ? _essaySentences.length
        : _isTheoryMission
        ? _theoryAnsweredCount
        : _correctAnswers();
    final focusScore = _isEssayBuilderMission
        ? _essayFocusScore()
        : _isTheoryMission
        ? _theoryFocusScore()
        : _focusScore();
    final fallbackEarnedXp = _isEssayBuilderMission
        ? _essayMissionXpReward
        : _isTheoryMission
        ? 0
        : total >= 10
        ? ((_assessmentMissionXpReward * focusScore) / 100).round()
        : _objectiveMissionXpReward;
    final earnedXp = theoryXpPending
        ? 0
        : completedResult.sessionXpAwarded > 0
        ? completedResult.sessionXpAwarded
        : fallbackEarnedXp;

    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.all(
          MediaQuery.sizeOf(context).width < 700 ? 12 : 60,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: SoftPanel(
            colors: const [Color(0xFFF6FFF8), Color(0xFFE6F8FF)],
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  theoryXpPending
                      ? 'Submitted for Review'
                      : _usesAssessmentRetryFlow
                      ? 'Assessment passed'
                      : 'Mission Complete',
                  style: Theme.of(context).textTheme.displaySmall,
                ),
                const SizedBox(height: AppSpacing.item),
                Text(
                  _mission.displayTitle,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                if (theoryXpPending) ...[
                  const SizedBox(height: 10),
                  Text(
                    'Your teacher will score each theory answer and award XP after review.',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: LearningColors.muted(context),
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.section),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    _SummaryChip(
                      label: _isEssayBuilderMission
                          ? 'Completed'
                          : _isTheoryMission
                          ? 'Answered'
                          : 'Correct',
                      value: '$correct / $total',
                      colors: AppPalette.studentGradient,
                    ),
                    _SummaryChip(
                      label: 'Focus',
                      value: '$focusScore%',
                      colors: const [AppPalette.primaryBlue, AppPalette.aqua],
                    ),
                    _SummaryChip(
                      label: theoryXpPending ? 'XP Status' : 'XP Earned',
                      value: theoryXpPending ? 'Pending' : '+$earnedXp',
                      colors: const [AppPalette.sun, AppPalette.orange],
                    ),
                    if (completedResult.subjectCompletionBonusXp > 0)
                      _SummaryChip(
                        label: 'Subject bonus',
                        value: '+${completedResult.subjectCompletionBonusXp}',
                        colors: const [AppPalette.mint, AppPalette.aqua],
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.section),
                Text(
                  'Great work. Your answers have been saved and the dashboard will refresh your XP and recent activity.',
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
                const SizedBox(height: AppSpacing.section),
                GradientButton(
                  label: 'Return to Dashboard',
                  colors: AppPalette.progressGradient,
                  onPressed: () =>
                      Navigator.of(context).pop(completedResult.student),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAssessmentRetrySummary(BuildContext context) {
    final retryState = _assessmentRetryState;
    if (retryState == null) {
      return const SizedBox.shrink();
    }

    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.all(
          MediaQuery.sizeOf(context).width < 700 ? 12 : 60,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: SoftPanel(
            colors: const [Color(0xFFFFFCF5), Color(0xFFFFF1DE)],
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Almost there',
                  style: Theme.of(context).textTheme.displaySmall,
                ),
                const SizedBox(height: AppSpacing.item),
                Text(
                  _mission.displayTitle,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: AppSpacing.item),
                Text(
                  'You answered ${retryState.correctCount} out of ${retryState.totalCount} correctly. Reach ${retryState.requiredCorrect} out of ${retryState.totalCount} to pass this assessment and lock your XP.',
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
                const SizedBox(height: AppSpacing.section),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    _SummaryChip(
                      label: 'Correct',
                      value:
                          '${retryState.correctCount} / ${retryState.totalCount}',
                      colors: AppPalette.studentGradient,
                    ),
                    _SummaryChip(
                      label: 'Focus',
                      value: '${retryState.focusScore}%',
                      colors: const [AppPalette.primaryBlue, AppPalette.aqua],
                    ),
                    _SummaryChip(
                      label: 'Goal',
                      value:
                          '${retryState.requiredCorrect} / ${retryState.totalCount}',
                      colors: const [AppPalette.sun, AppPalette.orange],
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.section),
                Text(
                  'Review the questions below, then start a new full attempt when you are ready.',
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
                const SizedBox(height: AppSpacing.section),
                ...List.generate(_mission.questions.length, (index) {
                  final question = _mission.questions[index];
                  if (_answers[index] == question.correctIndex) {
                    return const SizedBox.shrink();
                  }
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Text(
                      'Question ${index + 1}: ${question.prompt}\n${question.explanation.isEmpty ? question.learningText : question.explanation}',
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                  );
                }),
                GradientButton(
                  label: 'Retry Full Assessment',
                  colors: AppPalette.progressGradient,
                  onPressed: _resetObjectiveAttempt,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _resetObjectiveAttempt() {
    setState(() {
      // WHY: Q5, Q8 and assessment retries restart from question one so the learner
      // replays the full mission against the same pass requirement.
      _selectedOptions.clear();
      _answers.clear();
      _moveToQuestion(0);
      _showXpPulse = false;
      _xpPulsePositive = false;
      _xpPulseValue = 0;
      _errorMessage = null;
      _assessmentRetryState = null;
      _retryRecorded = false;
    });
  }

  Future<void> _recordStoppedAttempt() async {
    if (_isRecordingRetry || _retryRecorded) return;
    setState(() => _isRecordingRetry = true);
    try {
      final result = await _api.completeStudentMission(
        token: widget.session.token,
        studentId: widget.startedMission.studentId,
        subjectId: widget.startedMission.subjectId,
        sessionType: widget.startedMission.sessionType,
        missionId: _mission.id,
        focusScore: 0,
        completedQuestions: _selectedOptions.length,
        behaviourStatus: 'steady',
        notes: 'Learning attempt stopped; full restart required.',
        startTime: widget.startedMission.startedAt.trim().isEmpty
            ? null
            : widget.startedMission.startedAt,
        submitTime: DateTime.now().toUtc().toIso8601String(),
        resultEvidence: _buildResultEvidence(),
      );
      if (!result.retryRequired) {
        throw const FocusMissionApiException(
          'The retry was not recorded. Please try saving again.',
        );
      }
      if (mounted) {
        setState(() {
          _retryRecorded = true;
          _errorMessage = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _errorMessage =
              'Your attempt could not be saved. Tap Save attempt and restart to try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _isRecordingRetry = false);
    }
  }

  void _pickAnswer(int index) {
    final question = _mission.questions[_currentIndex];
    final selectedIndex = _selectedOptions[_currentIndex];
    final answerLocked = _usesAssessmentRetryFlow
        ? selectedIndex != null
        : _answers.containsKey(_currentIndex);
    final wrongSelectionLocked =
        !_usesAssessmentRetryFlow &&
        !answerLocked &&
        selectedIndex != null &&
        selectedIndex != question.correctIndex;
    if (answerLocked || wrongSelectionLocked) {
      // WHY: After a wrong tap, the learner must use Try Again so they
      // intentionally reset before attempting another option.
      return;
    }

    final isCorrect = index == question.correctIndex;
    final previewXp = _previewXpForAnswer(isCorrect);
    _xpPulseTimer?.cancel();
    if (isCorrect && !_usesAssessmentRetryFlow) {
      _triggerConfettiBurst(success: true);
    }

    setState(() {
      _selectedOptions[_currentIndex] = index;
      if (_usesAssessmentRetryFlow || isCorrect) {
        // WHY: Ten-question assessments lock each answer after one tap and
        // wait until the full mission ends before deciding pass or retry.
        _answers[_currentIndex] = index;
        _errorMessage = null;
      } else {
        // WHY: A clear retry cue reduces ambiguity after a wrong answer.
        _errorMessage =
            'Take another look at Learn First, then restart from Question 1.';
      }
      // WHY: Assessment feedback must not reveal marks or XP before completion.
      _showXpPulse = !_usesAssessmentRetryFlow;
      _xpPulsePositive = isCorrect;
      _xpPulseValue = previewXp;
      _coachVersion += 1;
    });

    if (!isCorrect &&
        !_usesAssessmentRetryFlow &&
        (_mission.questions.length == 5 || _mission.questions.length == 8)) {
      // WHY: Keep the stopped attempt durable before clearing answers on restart.
      unawaited(_recordStoppedAttempt());
    }

    _xpPulseTimer = Timer(const Duration(milliseconds: 1300), () {
      if (!mounted) {
        return;
      }
      setState(() {
        _showXpPulse = false;
      });
    });
  }

  Widget _buildEssaySentenceEditor(
    BuildContext context,
    EssayBuilderSentence sentence,
    int displayIndex, {
    required EssaySentenceLearnFirst learnFirst,
    bool readOnly = false,
  }) {
    // WHY: Use the scoped learning theme for sentence text and editable blanks,
    // including dark mode, instead of this State's parent dashboard theme.
    final blankParts = sentence.parts.where((part) => part.isBlank).toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.item),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _LearningPanel(
            text: [...learnFirst.bullets].join('\n\n'),
            questionIndex: displayIndex,
            title: learnFirst.title.isEmpty ? 'Learn First' : learnFirst.title,
          ),
          const SizedBox(height: 10),
          SoftPanel(
            colors: const [Color(0xFFF7FCFF), Color(0xFFE9F4FF)],
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                QuestionPicture(
                  dataUrl: sentence.imageDataUrl,
                  description: sentence.imageDescription,
                ),
                Text(
                  'Sentence $displayIndex · ${sentence.role}',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 6),
                RichText(
                  text: TextSpan(
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: LearningColors.ink(context),
                      fontWeight: FontWeight.w600,
                    ),
                    children: _buildEssaySentencePreviewSpans(
                      context,
                      sentence,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                ...blankParts.map((part) {
                  final options = [
                    'A',
                    'B',
                    'C',
                    'D',
                  ].where((key) => part.options.containsKey(key)).toList();
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          part.hint.isEmpty
                              ? 'Choose the best option'
                              : part.hint,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: LearningColors.muted(context)),
                        ),
                        const SizedBox(height: 6),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: options
                              .map(
                                (key) => Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: _AnswerOptionCard(
                                    label: part.options[key] ?? '',
                                    optionLabel: key,
                                    revealResult: false,
                                    isSelected:
                                        _essaySelections[part.blankId] == key,
                                    isCorrect: false,
                                    // WHY: Reviewing a completed sentence must
                                    // not clear evidence or append it twice.
                                    answerLocked: readOnly,
                                    onTap: readOnly
                                        ? null
                                        : () => _selectEssayOption(
                                            sentence: sentence,
                                            part: part,
                                            optionKey: key,
                                          ),
                                  ),
                                ),
                              )
                              .toList(growable: false),
                        ),
                      ],
                    ),
                  );
                }),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _selectEssayOption({
    required EssayBuilderSentence sentence,
    required EssayBuilderPart part,
    required String optionKey,
  }) {
    final normalizedOption = optionKey.trim().toUpperCase();
    final expectedOption = part.correctOption.trim().toUpperCase();
    final safeExpectedOption = ['A', 'B', 'C', 'D'].contains(expectedOption)
        ? expectedOption
        : 'A';

    if (normalizedOption != safeExpectedOption) {
      setState(() {
        // WHY: EssayBuilder progression must remain teach-first and intentional.
        // Wrong picks trigger a sentence retry before unlocking the next step.
        _clearEssaySentenceSelections(sentence);
        _errorMessage =
            'Not quite. Re-read LEARN FIRST and retry this sentence.';
      });
      _scheduleEssayDraftSave();
      return;
    }

    setState(() {
      _essaySelections[part.blankId] = normalizedOption;
      _errorMessage = null;
      _workDraftSaveStatus = _WorkDraftSaveStatus.saving;
    });

    _tryCompleteEssaySentence(sentence);
    _scheduleEssayDraftSave();
  }

  void _clearEssaySentenceSelections(EssayBuilderSentence sentence) {
    for (final part in sentence.parts) {
      if (!part.isBlank || part.blankId.trim().isEmpty) {
        continue;
      }
      _essaySelections.remove(part.blankId);
    }
  }

  void _tryCompleteEssaySentence(EssayBuilderSentence sentence) {
    final blankIds = sentence.parts
        .where((part) => part.isBlank)
        .map((part) => part.blankId)
        .where((value) => value.isNotEmpty)
        .toList();
    if (blankIds.isEmpty) {
      return;
    }

    final isComplete = blankIds.every((id) => _essaySelections.containsKey(id));
    if (!isComplete) {
      return;
    }

    final sentenceText = _buildEssaySentenceText(sentence);
    if (sentenceText.trim().isEmpty) {
      return;
    }

    setState(() {
      _essaySentences.add(sentenceText.trim());
      _errorMessage = null;
    });
  }

  String _buildEssaySentenceText(EssayBuilderSentence sentence) {
    final segments = <String>[];
    for (final part in sentence.parts) {
      if (part.isBlank) {
        final selectedKey = _essaySelections[part.blankId];
        segments.add(part.options[selectedKey] ?? '');
      } else {
        segments.add(part.value);
      }
    }
    return _joinEssaySegments(segments);
  }

  String _buildEssaySentencePreview(EssayBuilderSentence sentence) {
    final segments = <String>[];
    for (final part in sentence.parts) {
      if (part.isBlank) {
        final selectedKey = _essaySelections[part.blankId];
        final selected = selectedKey == null
            ? '____'
            : (part.options[selectedKey] ?? '____');
        segments.add(selected);
      } else {
        segments.add(part.value);
      }
    }
    return _joinEssaySegments(segments);
  }

  List<InlineSpan> _buildEssaySentencePreviewSpans(
    BuildContext context,
    EssayBuilderSentence sentence,
  ) {
    final spans = <InlineSpan>[];
    for (final part in sentence.parts) {
      if (part.isBlank) {
        final selectedKey = _essaySelections[part.blankId];
        final selectedText = selectedKey == null
            ? ''
            : (part.options[selectedKey] ?? '');
        spans.add(
          _buildEssayBlankSpan(
            context,
            text: selectedText,
            isFilled: selectedKey != null && selectedText.isNotEmpty,
          ),
        );
      } else {
        spans.add(TextSpan(text: part.value));
      }
    }
    return spans;
  }

  InlineSpan _buildEssayBlankSpan(
    BuildContext context, {
    required String text,
    required bool isFilled,
  }) {
    return WidgetSpan(
      alignment: PlaceholderAlignment.baseline,
      baseline: TextBaseline.alphabetic,
      child: Container(
        constraints: const BoxConstraints(minWidth: 72),
        margin: const EdgeInsets.symmetric(horizontal: 3),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: isFilled
                  ? LearningColors.ink(context)
                  : LearningColors.muted(context),
              width: 2,
            ),
          ),
        ),
        child: Text(
          text.isEmpty ? ' ' : text,
          style: TextStyle(
            color: isFilled
                ? LearningColors.ink(context)
                : LearningColors.muted(context),
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  String _buttonLabel(bool answerLocked) {
    final question = _mission.questions[_currentIndex];
    final selectedIndex = _selectedOptions[_currentIndex];

    if (_isLearnStage(question)) {
      return 'Continue to Question';
    }

    if (!answerLocked &&
        selectedIndex != null &&
        selectedIndex != question.correctIndex &&
        !_usesAssessmentRetryFlow) {
      if (_mission.questions.length != 5 && _mission.questions.length != 8) {
        return 'Retry';
      }
      return _isRecordingRetry
          ? 'Saving attempt…'
          : _retryRecorded
          ? 'Restart from Question 1'
          : 'Save attempt and restart';
    }

    if (!answerLocked) {
      return 'Choose an Answer';
    }

    if (_currentIndex == _mission.questions.length - 1) {
      return _isSubmitting ? 'Saving Mission...' : 'Finish Mission';
    }

    return 'Next Question';
  }

  List<Color> _buttonColors(bool answerLocked) {
    final question = _mission.questions[_currentIndex];
    final selectedIndex = _selectedOptions[_currentIndex];

    if (_isLearnStage(question)) {
      return AppPalette.progressGradient;
    }

    if (!answerLocked &&
        selectedIndex != null &&
        selectedIndex != question.correctIndex &&
        !_usesAssessmentRetryFlow) {
      return const [Color(0xFFFFD39A), Color(0xFFFFB87A)];
    }

    if (!answerLocked) {
      return const [Color(0xFFD7DDEA), Color(0xFFC7D2E7)];
    }

    return _currentIndex == _mission.questions.length - 1
        ? const [AppPalette.primaryBlue, AppPalette.sun]
        : AppPalette.progressGradient;
  }

  VoidCallback _buttonAction(bool answerLocked) {
    final question = _mission.questions[_currentIndex];
    final selectedIndex = _selectedOptions[_currentIndex];

    if (_isLearnStage(question)) {
      return () {
        setState(() {
          // WHY: Learn First must be completed before the question appears, so
          // the stage flips only when the student explicitly continues.
          _showQuestionStage = true;
          _errorMessage = null;
        });
      };
    }

    if (!answerLocked) {
      if (!_usesAssessmentRetryFlow &&
          selectedIndex != null &&
          selectedIndex != question.correctIndex) {
        if (_mission.questions.length != 5 && _mission.questions.length != 8) {
          return _resetObjectiveAttempt;
        }
        return () async {
          if (_isRecordingRetry) return;
          if (!_retryRecorded) await _recordStoppedAttempt();
          if (_retryRecorded && mounted) _resetObjectiveAttempt();
        };
      }
      return () {};
    }

    if (_currentIndex == _mission.questions.length - 1) {
      return _isSubmitting ? () {} : _completeMission;
    }

    return () {
      setState(() {
        _moveToQuestion(_currentIndex + 1);
        _errorMessage = null;
      });
    };
  }

  bool _hasLearningStage(MissionQuestion? question) {
    if (question == null) {
      return false;
    }

    return question.learningText.trim().isNotEmpty;
  }

  bool _shouldStartOnQuestion(MissionQuestion? question) {
    return !_hasLearningStage(question);
  }

  bool _isLearnStage(MissionQuestion question) {
    return _hasLearningStage(question) && !_showQuestionStage;
  }

  void _moveToQuestion(int index) {
    _currentIndex = index;
    // WHY: Every new item should reopen on Learn First when teaching content
    // exists, otherwise the question would appear before the student reads it.
    _showQuestionStage = _shouldStartOnQuestion(_mission.questions[index]);
  }

  int _correctAnswers() {
    var total = 0;

    for (var index = 0; index < _mission.questions.length; index += 1) {
      if (_answers[index] == _mission.questions[index].correctIndex) {
        total += 1;
      }
    }

    return total;
  }

  int _focusScore() {
    if (_mission.questions.isEmpty) {
      return 0;
    }

    return ((_correctAnswers() / _mission.questions.length) * 100).round();
  }

  int _essayFocusScore() {
    final total = _essayTotalCount;
    if (total == 0) {
      return 0;
    }
    return ((_essaySentences.length / total) * 100).round();
  }

  int _theoryFocusScore() {
    if (_mission.questions.isEmpty) {
      return 0;
    }

    return ((_theoryAnsweredCount / _mission.questions.length) * 100).round();
  }

  String _behaviourStatus() {
    final focusScore = _isEssayBuilderMission
        ? _essayFocusScore()
        : _isTheoryMission
        ? _theoryFocusScore()
        : _focusScore();

    if (focusScore >= 80) {
      return 'great';
    }

    if (focusScore >= 55) {
      return 'steady';
    }

    return 'warning';
  }

  String _buildCoachMessage({
    required MissionQuestion question,
    required bool answerLocked,
    required int? selectedIndex,
  }) {
    final remaining = math.max(
      0,
      _mission.questions.length - (_currentIndex + 1),
    );
    final plural = remaining == 1 ? '' : 's';

    if (_isLearnStage(question)) {
      const learnMessages = [
        'AI Coach: Read this part first. You are building power for the next question.',
        'AI Coach: Quick read first, then you unlock the question.',
        'AI Coach: Learn mode active. Take it step by step.',
      ];
      return learnMessages[(_currentIndex + _coachVersion) %
          learnMessages.length];
    }

    if (!answerLocked) {
      if (selectedIndex != null && selectedIndex != question.correctIndex) {
        const retryMessages = [
          'Try again. You can do this.',
          'Not yet. Read and choose again.',
          'Almost there. Pick the best match.',
        ];
        return retryMessages[(_currentIndex + _coachVersion) %
            retryMessages.length];
      }
      if (remaining > 0) {
        return '$remaining more question$plural to go, you are almost there.';
      }
      return _usesScoreBasedObjectiveXp
          ? 'Final question. Finish strong and lock your score.'
          : 'Final question. Finish strong and lock your reward.';
    }

    if (_usesAssessmentRetryFlow) {
      return remaining > 0
          ? 'Answer saved. Keep going to see your result after the final question.'
          : 'All answers saved. Finish the assessment to see your result.';
    }

    if (selectedIndex == question.correctIndex) {
      const correctMessages = [
        'Great answer. Keep building toward your reward.',
        'Correct. Keep this rhythm going.',
        'Sharp work. You are getting closer.',
      ];
      return correctMessages[(_answers.length + _coachVersion) %
          correctMessages.length];
    }

    if (_usesAssessmentRetryFlow) {
      return remaining > 0
          ? 'Answer saved. Keep going so you can see your full score at the end.'
          : 'All answers are locked in. Finish the mission to see your score.';
    }

    return 'Nice work. You unlocked the next step.';
  }

  int _previewXpForAnswer(bool isCorrect) {
    if (!isCorrect ||
        _mission.questions.isEmpty ||
        !_usesScoreBasedObjectiveXp) {
      return 0;
    }

    return math.max(
      1,
      (_assessmentMissionXpReward / _mission.questions.length).ceil(),
    );
  }

  String _objectiveXpPulseLabel() {
    if (_xpPulsePositive) {
      if (_usesScoreBasedObjectiveXp) {
        return 'Nice! Potential +$_xpPulseValue XP';
      }

      return 'Nice! Finish strong to lock +$_objectiveMissionXpReward XP.';
    }

    if (_usesScoreBasedObjectiveXp) {
      return 'Keep going. Next one can add XP.';
    }

    return 'Keep going. Pass the mission to lock your XP.';
  }

  void _triggerConfettiBurst({required bool success}) {
    const successPalette = <Color>[
      Color(0xFF00C2FF),
      Color(0xFF6A5BFF),
      Color(0xFF2CD67F),
      Color(0xFFFFC94D),
      Color(0xFFFF6B8A),
      Color(0xFF00E2C7),
    ];
    const supportPalette = <Color>[
      Color(0xFF9EC5FF),
      Color(0xFFB6C8FF),
      Color(0xFFD5E7FF),
      Color(0xFFFFDAB0),
    ];

    final palette = success ? successPalette : supportPalette;
    final particleCount = success ? 60 : 30;

    final particles = List<_ConfettiParticle>.generate(particleCount, (index) {
      final randomValue = _random.nextDouble();
      final startX = randomValue;
      final startY = -0.06 - (_random.nextDouble() * 0.18);
      final fallDistance = 0.6 + (_random.nextDouble() * 0.35);
      final horizontalDrift = (_random.nextDouble() - 0.5) * 0.2;
      final spin = (_random.nextDouble() * math.pi * 2);
      final size = success
          ? 4 + (_random.nextDouble() * 7)
          : 3 + (_random.nextDouble() * 5);

      return _ConfettiParticle(
        color: palette[index % palette.length],
        startX: startX,
        startY: startY,
        fallDistance: fallDistance,
        horizontalDrift: horizontalDrift,
        spin: spin,
        size: size,
        ribbon: index.isEven,
      );
    });

    final fireworkPalette = success ? successPalette : supportPalette;
    final sparks = List<_FireworkSpark>.generate(success ? 14 : 8, (index) {
      final step = (math.pi * 2) / (success ? 14 : 8);
      return _FireworkSpark(
        color: fireworkPalette[index % fireworkPalette.length],
        angle: (step * index) + (_random.nextDouble() * 0.15),
        length: 0.18 + (_random.nextDouble() * 0.24),
        thickness: 2 + (_random.nextDouble() * 1.8),
        delay: _random.nextDouble() * 0.25,
      );
    });

    // WHY: Firework-like sparks keep the burst feeling alive and paced slower.
    setState(() {
      _confettiParticles = particles;
      _fireworkSparks = sparks;
    });

    if (success) {
      // WHY: Tie the sound to accurate bursts so the hurray sound feels earned.
      unawaited(_playHurraySound());
    }

    _confettiController
      ..stop()
      ..reset()
      ..forward();
  }

  Future<void> _preloadCelebrationSound() async {
    final player = _celebrationPlayer;
    if (player == null) {
      return;
    }

    try {
      await player.setSourceAsset('sounds/hurray.wav');
      await player.setVolume(0.88);
    } catch (_) {
      // WHY: Failing silently keeps the UI intact if asset fails to load.
    }
  }

  Future<void> _playHurraySound() async {
    // WHY: A warm burst sound reinforces the slower firework animation.
    if (kIsWeb) {
      await celebration_sound.playHurraySound();
      return;
    }

    final player = _celebrationPlayer;
    if (player == null) {
      return;
    }

    try {
      await player.setVolume(0.88);
      if (player.state == PlayerState.playing) {
        await player.stop();
      }
      await player.play(AssetSource('sounds/hurray.wav'));
    } catch (_) {
      // WHY: Swallow playback failures to keep the UI uninterrupted.
    }
  }

  Future<void> _promptStartDailyMission() async {
    final shouldStart = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Start Daily Mission'),
          content: const Text(
            'Do you want to leave this screen and open your daily mission cards?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Stay Here'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Start Daily Mission'),
            ),
          ],
        );
      },
    );

    if (shouldStart != true || !mounted) {
      return;
    }

    await _startDailyMissionFromToday();
  }

  Future<void> _startDailyMissionFromToday() async {
    try {
      final dashboard = await _api.fetchStudentDashboard(
        token: widget.session.token,
        studentId: widget.startedMission.studentId,
      );
      final today = dashboard.today;
      if (today == null) {
        throw const FocusMissionApiException(
          'No daily mission is scheduled for today.',
        );
      }

      final requestedSessionType = widget.startedMission.sessionType
          .toLowerCase();
      final resolvedSessionType = requestedSessionType == 'afternoon'
          ? 'afternoon'
          : 'morning';
      final subjectId = resolvedSessionType == 'morning'
          ? today.morningMission.id
          : today.afternoonMission.id;

      final startedMission = await _api.startSession(
        token: widget.session.token,
        studentId: widget.startedMission.studentId,
        subjectId: subjectId,
        sessionType: resolvedSessionType,
      );

      if (!mounted) {
        return;
      }

      // WHY: Replace the current route so the student lands directly in the
      // daily mission flow without being bounced through dashboard first.
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => MissionPlayScreen(
            session: widget.session,
            startedMission: startedMission,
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
    }
  }

  Future<void> _completeMission() async {
    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      final isEssayBuilder = _isEssayBuilderMission;
      final isTheoryMission = _isTheoryMission;
      final essayDraft = _essayDraft;
      if (isEssayBuilder && essayDraft != null) {
        if (_essaySentences.length < _essayTotalCount) {
          setState(() {
            _isSubmitting = false;
            // WHY: Essay builder missions only submit once all guided sentences
            // are completed so the student finishes the full draft.
            _errorMessage =
                'Finish all sentences before submitting your essay mission.';
          });
          return;
        }

        if (_essayCompletedBlankCount < _essayTargetBlankCount) {
          setState(() {
            _isSubmitting = false;
            // WHY: Every required blank must be completed before submission so
            // teacher evidence reflects the full guided attempt.
            _errorMessage =
                'Finish all required blanks before submitting your essay mission.';
          });
          return;
        }

        if (_essayWordCount < _essayMinimumWords) {
          setState(() {
            _isSubmitting = false;
            // WHY: Submit should unlock only once the minimum word target is met.
            _errorMessage =
                'Your essay needs at least $_essayMinimumWords words before submission.';
          });
          return;
        }

        if (_essayWordCount > _essayMaximumWords) {
          setState(() {
            _isSubmitting = false;
            // WHY: Keep the guided essay inside the same clear 100-500 policy
            // even when an older mission stores a narrower generated range.
            _errorMessage =
                'Your essay is above $_essayMaximumWords words. Reduce it before submitting.';
          });
          return;
        }

        if (_essaySubmissionWordCount < _essayMinimumWords) {
          setState(() {
            _isSubmitting = false;
            // WHY: Final submission requires a student-authored response after
            // completing guided sentence selections.
            _errorMessage =
                'Write at least $_essayMinimumWords words in the final essay response before submitting.';
          });
          return;
        }

        if (_essaySubmissionWordCount > _essayMaximumWords) {
          setState(() {
            _isSubmitting = false;
            // WHY: The API and student UI must enforce the same upper boundary
            // so oversized final responses cannot bypass the visible policy.
            _errorMessage =
                'Keep the final essay response to $_essayMaximumWords words or fewer before submitting.';
          });
          return;
        }
      }

      if (isTheoryMission &&
          _theorySubmittedAnswers.length < _mission.questions.length) {
        setState(() {
          _isSubmitting = false;
          _errorMessage =
              'Submit an answer for each theory question before finishing the mission.';
        });
        return;
      }

      if (isTheoryMission) {
        for (var index = 0; index < _mission.questions.length; index += 1) {
          final minimumWords = _mission.questions[index].minWordCount > 0
              ? _mission.questions[index].minWordCount
              : 12;
          final answer = _theoryAnswerControllerFor(index).text;
          if (_countWords(answer) < minimumWords) {
            setState(() {
              _isSubmitting = false;
              // WHY: Draft saves accept incomplete thinking, but the existing
              // word threshold still applies at the explicit final submission.
              _errorMessage =
                  'Theory question ${index + 1} needs at least $minimumWords words before finishing the mission.';
            });
            return;
          }
          _theorySubmittedAnswers[index] = answer;
        }
      }

      final completedCount = isEssayBuilder
          ? _essayTotalCount
          : isTheoryMission
          ? _mission.questions.length
          : _mission.questions.length;
      final correctCount = isEssayBuilder
          ? _essaySentences.length
          : isTheoryMission
          ? _theorySubmittedAnswers.length
          : _correctAnswers();
      // WHY: The existing completion service owns objective marks and retry
      // history. Do not reject a complete assessment locally or trust its score.
      // WHY: XP and focus are awarded only after the full mission is completed,
      // which keeps progress tied to finished work instead of partial attempts.
      for (final timer in _theoryDraftSaveTimers.values) {
        timer.cancel();
      }
      _theoryDraftSaveTimers.clear();
      _essayDraftSaveTimer?.cancel();
      if (isEssayBuilder) {
        await _saveEssayDraft();
      } else if (isTheoryMission) {
        for (var index = 0; index < _mission.questions.length; index += 1) {
          await _saveTheoryDraft(index);
        }
      }
      debugPrint(
        'Publishing ${isEssayBuilder
            ? 'essay builder'
            : isTheoryMission
            ? 'theory'
            : 'multiple choice'} mission: ${_mission.id}',
      );
      final submitTime = DateTime.now().toUtc().toIso8601String();
      final updatedStudent = await _api.completeStudentMission(
        token: widget.session.token,
        studentId: widget.startedMission.studentId,
        subjectId: widget.startedMission.subjectId,
        sessionType: widget.startedMission.sessionType,
        missionId: _mission.id,
        focusScore: isEssayBuilder
            ? _essayFocusScore()
            : isTheoryMission
            ? _theoryFocusScore()
            : _focusScore(),
        correctAnswers: correctCount,
        completedQuestions: completedCount,
        behaviourStatus: _behaviourStatus(),
        notes: isEssayBuilder
            ? _essayParagraph
            : isTheoryMission
            ? '${_mission.displayTitle}: ${_theorySubmittedAnswers.length} of ${_mission.questions.length} theory responses submitted.'
            : '${_mission.displayTitle}: ${_correctAnswers()} of ${_mission.questions.length} correct.',
        startTime: widget.startedMission.startedAt.trim().isEmpty
            ? null
            : widget.startedMission.startedAt,
        submitTime: submitTime,
        resultEvidence: _buildResultEvidence(),
      );

      if (!mounted) {
        return;
      }

      if (updatedStudent.retryRequired) {
        setState(() {
          _assessmentRetryState = _AssessmentRetryState(
            correctCount: updatedStudent.correctAnswers,
            totalCount: updatedStudent.totalQuestions,
            requiredCorrect: updatedStudent.requiredCorrect,
            focusScore: updatedStudent.totalQuestions == 0
                ? 0
                : (100 *
                          updatedStudent.correctAnswers /
                          updatedStudent.totalQuestions)
                      .round(),
          );
          _errorMessage = null;
        });
        return;
      }

      debugPrint(
        'Publish complete for ${isEssayBuilder
            ? 'essay builder'
            : isTheoryMission
            ? 'theory'
            : 'multiple choice'} mission: ${_mission.id}',
      );
      setState(() => _completedResult = updatedStudent);
      if (updatedStudent.subjectCompletionBonusXp > 0) {
        await _showSubjectCompletionDialog(
          updatedStudent.subjectCompletionBonusXp,
        );
      }
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _errorMessage = error.toString());
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  Future<void> _showSubjectCompletionDialog(int bonusXp) async {
    final subjectName = _mission.subject?.name ?? 'this subject';
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return Dialog(
          insetPadding: EdgeInsets.all(
            MediaQuery.sizeOf(context).width < 700 ? 12 : 60,
          ),
          backgroundColor: Colors.transparent,
          child: SoftPanel(
            colors: const [Color(0xFFF8FFFB), Color(0xFFE8F9FF)],
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Subject Complete',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: AppSpacing.item),
                Text(
                  'You completed all assessments for $subjectName.',
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
                const SizedBox(height: 8),
                _SummaryChip(
                  label: 'Bonus XP',
                  value: '+$bonusXp',
                  colors: const [AppPalette.mint, AppPalette.aqua],
                ),
                const SizedBox(height: AppSpacing.section),
                GradientButton(
                  label: 'Awesome',
                  colors: AppPalette.progressGradient,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Map<String, dynamic> _buildResultEvidence() {
    if (_isEssayBuilderMission) {
      return {'essayBuilder': _buildEssayBuilderEvidence()};
    }

    if (_isTheoryMission) {
      return {'theoryResponses': _buildTheoryResponsesEvidence()};
    }

    return {'questionResponses': _buildQuestionResponsesEvidence()};
  }

  List<Map<String, dynamic>> _buildTheoryResponsesEvidence() {
    return _theorySubmittedAnswers.entries
        .map(
          (entry) => {
            'questionIndex': entry.key,
            'answerText': entry.value,
            'wordCount': _countWords(entry.value),
          },
        )
        .toList(growable: false);
  }

  List<Map<String, dynamic>> _buildQuestionResponsesEvidence() {
    final responses = <Map<String, dynamic>>[];
    for (var index = 0; index < _mission.questions.length; index += 1) {
      final selectedIndex = _answers[index] ?? _selectedOptions[index];
      if (selectedIndex == null || selectedIndex < 0) {
        continue;
      }
      responses.add({'questionIndex': index, 'selectedIndex': selectedIndex});
    }
    return responses;
  }

  Map<String, dynamic> _buildEssayBuilderEvidence() {
    final draft = _essayDraft;
    if (draft == null) {
      return const {};
    }

    final sentences = draft.sentences
        .take(_essayTotalCount > 0 ? _essayTotalCount : draft.sentences.length)
        .toList(growable: false);
    final sentenceResponses = sentences
        .map((sentence) {
          final blankSelections = sentence.parts
              .where((part) => part.isBlank && part.blankId.trim().isNotEmpty)
              .map((part) {
                final selectedOption = _essaySelections[part.blankId] ?? '';
                return {
                  'blankId': part.blankId,
                  'selectedOption': selectedOption,
                };
              })
              .where(
                (blank) =>
                    (blank['selectedOption'] as String).trim().isNotEmpty,
              )
              .toList(growable: false);

          return {
            'sentenceId': sentence.id,
            'blankSelections': blankSelections,
          };
        })
        .toList(growable: false);

    return {
      'sentenceResponses': sentenceResponses,
      'guidedEssayText': _essayParagraph,
      'submissionEssayText': _essaySubmissionText,
      'finalEssayText': _essaySubmissionText.trim().isNotEmpty
          ? _essaySubmissionText
          : _essayParagraph,
      'finalWordCount': _essaySubmissionText.trim().isNotEmpty
          ? _essaySubmissionWordCount
          : _essayWordCount,
      'blankCompletedCount': _essayCompletedBlankCount,
      'blankTargetCount': _essayTargetBlankCount,
    };
  }
}

enum _WorkDraftSaveStatus { idle, saving, saved, error }

class _AnswerOptionCard extends StatelessWidget {
  const _AnswerOptionCard({
    required this.label,
    required this.optionLabel,
    this.revealResult = true,
    required this.isSelected,
    required this.isCorrect,
    required this.answerLocked,
    required this.onTap,
  });

  final String label;
  final String optionLabel;
  final bool revealResult;
  final bool isSelected;
  final bool isCorrect;
  final bool answerLocked;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = _resolveColors(context);
    final borderColor = isSelected
        ? AppPalette.primaryBlue
        : LearningColors.border(context);

    return AnimatedScale(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutBack,
      scale: isSelected ? 1.01 : 1,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.all(AppSpacing.item),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: colors,
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
              border: Border.all(color: borderColor, width: isSelected ? 2 : 1),
            ),
            child: Row(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: const Color(0xFFE7F5FF),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Center(
                    child: Text(
                      optionLabel,
                      style: TextStyle(
                        color: LearningColors.ink(context),
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.item),
                Expanded(
                  child: Text(
                    label,
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: LearningColors.ink(context),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Color> _resolveColors(BuildContext context) {
    if (!answerLocked || !revealResult) {
      return [LearningColors.surface(context), LearningColors.surface(context)];
    }
    if (isCorrect) {
      return const [Color(0xFFE7FFF0), Color(0xFFD4F7E5)];
    }
    if (isSelected) {
      return [LearningColors.cream(context), LearningColors.cream(context)];
    }
    return [LearningColors.surface(context), LearningColors.surface(context)];
  }
}

class _CoachBanner extends StatelessWidget {
  const _CoachBanner({
    super.key,
    required this.message,
    required this.positive,
  });

  final String message;
  final bool positive;

  @override
  Widget build(BuildContext context) {
    return SoftPanel(
      colors: positive
          ? const [Color(0xFFEFFFF5), Color(0xFFDDFBE9)]
          : const [Color(0xFFF5FAFF), Color(0xFFE6F3FF)],
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: AppPalette.teacherGradient,
              ),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(Icons.auto_awesome_rounded, color: Colors.white),
          ),
          const SizedBox(width: AppSpacing.item),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: LearningColors.ink(context),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _XpPulsePill extends StatelessWidget {
  const _XpPulsePill({required this.label, required this.positive});

  final String label;
  final bool positive;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: positive
              ? const [Color(0xFFE8FFF2), Color(0xFFD9F8E8)]
              : const [Color(0xFFFFF8EE), Color(0xFFFFEEDC)],
        ),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: positive ? AppPalette.mint : const Color(0xFFEFC59A),
        ),
      ),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: Theme.of(
          context,
        ).textTheme.titleSmall?.copyWith(color: AppPalette.navy),
      ),
    );
  }
}

class _LearningSequence extends StatelessWidget {
  const _LearningSequence({
    required this.question,
    required this.questionIndex,
    required this.showVideo,
  });

  final MissionQuestion question;
  final int questionIndex;
  final bool showVideo;

  @override
  Widget build(BuildContext context) {
    final video = showVideo
        ? parseYouTubeVideoUrl(question.learningVideoUrl)
        : null;
    final placement = LearningVideoPlacements.normalize(
      question.learningVideoPlacement,
    );
    final showBefore =
        video != null && placement == LearningVideoPlacements.beforeLearnFirst;
    final showAfter =
        video != null && placement == LearningVideoPlacements.afterLearnFirst;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showBefore) ...[
          LearningVideoCard(
            url: video.canonicalUrl,
            placement: placement,
            showStudentGuidance: true,
          ),
          const SizedBox(height: AppSpacing.item),
        ],
        _LearningPanel(
          text: question.learningText,
          questionIndex: questionIndex,
        ),
        if (showAfter) ...[
          const SizedBox(height: AppSpacing.item),
          LearningVideoCard(
            url: video.canonicalUrl,
            placement: placement,
            showStudentGuidance: true,
          ),
        ],
      ],
    );
  }
}

class _LearningPanel extends StatelessWidget {
  const _LearningPanel({
    required this.text,
    required this.questionIndex,
    this.title = 'Learn First',
  });
  final String text;
  final String title;
  final int questionIndex;

  @override
  Widget build(BuildContext context) {
    // WHY: Structured authored guidance may use the six reference headings.
    // Unstructured existing content stays verbatim; no teaching text is invented.
    final headings = RegExp(
      r'(What is it\?|What does it do\?|Why do I need it\?|How do I use it\?|Where does it go\?|How do I check it\?)',
      caseSensitive: false,
    );
    final matches = headings.allMatches(text).toList();
    final icons = [
      Icons.help_outline_rounded,
      Icons.settings_outlined,
      Icons.star_outline_rounded,
      Icons.north_east_rounded,
      Icons.home_outlined,
      Icons.check_rounded,
    ];
    final sections = <Widget>[];
    for (var i = 0; i < matches.length; i++) {
      final match = matches[i];
      final body = text
          .substring(
            match.end,
            i + 1 < matches.length ? matches[i + 1].start : text.length,
          )
          .trim()
          .replaceFirst(RegExp(r'^[:\s]+'), '');
      sections.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: LearningColors.surface(context),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(
                icons[i % icons.length],
                size: 17,
                color: const Color(0xFF2876C1),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    match.group(0)!,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: LearningColors.ink(context),
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    body,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.5,
                      color: LearningColors.ink(context),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: LearningColors.cream(context),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: LearningColors.isDark(context)
              ? const Color(0xFFE4C66C)
              : const Color(0xFFF0DFC0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: LearningColors.isDark(context)
                    ? const [Color(0xFFFFE39C), Color(0xFFFFF0BF)]
                    : const [Color(0xFFE5F7FF), Color(0xFFFFF8EA)],
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: const Color(0xFFBEDFF6),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.menu_book_rounded,
                    color: Color(0xFF244371),
                    size: 21,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -.5,
                          color: LearningColors.ink(context),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Read this before you answer Question $questionIndex',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: LearningColors.muted(context),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(22),
            child:
                matches.isEmpty ||
                    text.substring(0, matches.first.start).trim().isNotEmpty
                ? Text(
                    text,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.6,
                      color: LearningColors.ink(context),
                    ),
                  )
                : LayoutBuilder(
                    builder: (context, constraints) => Wrap(
                      spacing: 18,
                      runSpacing: 14,
                      children: sections
                          .map(
                            (section) => SizedBox(
                              width: constraints.maxWidth < 650
                                  ? constraints.maxWidth
                                  : (constraints.maxWidth - 18) / 2,
                              child: section,
                            ),
                          )
                          .toList(),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _FeedbackPanel extends StatelessWidget {
  const _FeedbackPanel({
    required this.isCorrect,
    required this.explanation,
    required this.answerText,
    this.assessmentFlow = false,
  });

  final bool isCorrect;
  final String explanation;
  final String answerText;
  final bool assessmentFlow;

  @override
  Widget build(BuildContext context) {
    if (assessmentFlow) {
      return const SoftPanel(
        child: Text('Answer saved. Finish all questions to see your result.'),
      );
    }
    return SoftPanel(
      colors: isCorrect
          ? const [Color(0xFFEFFFF4), Color(0xFFDFF9EC)]
          : const [Color(0xFFFFF7EE), Color(0xFFFFEAD3)],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isCorrect
                ? 'Nice work'
                : assessmentFlow
                ? 'Answer saved'
                : 'Try again',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          Text(
            isCorrect
                ? answerText
                : assessmentFlow
                ? 'Keep going. Finish all 10 questions to see your final score.'
                : 'Read the explanation, then restart from Question 1.',
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          if (explanation.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              explanation,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: LearningColors.muted(context),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _AssessmentRetryState {
  const _AssessmentRetryState({
    required this.correctCount,
    required this.totalCount,
    required this.requiredCorrect,
    required this.focusScore,
  });

  final int correctCount;
  final int totalCount;
  final int requiredCorrect;
  final int focusScore;
}

class _ConfettiParticle {
  const _ConfettiParticle({
    required this.color,
    required this.startX,
    required this.startY,
    required this.fallDistance,
    required this.horizontalDrift,
    required this.spin,
    required this.size,
    required this.ribbon,
  });

  final Color color;
  final double startX;
  final double startY;
  final double fallDistance;
  final double horizontalDrift;
  final double spin;
  final double size;
  final bool ribbon;
}

class _FireworkSpark {
  const _FireworkSpark({
    required this.color,
    required this.angle,
    required this.length,
    required this.thickness,
    required this.delay,
  });

  final Color color;
  final double angle;
  final double length;
  final double thickness;
  final double delay;
}

class _ConfettiBurstPainter extends CustomPainter {
  const _ConfettiBurstPainter({
    required this.particles,
    required this.sparks,
    required this.progress,
  });

  final List<_ConfettiParticle> particles;
  final List<_FireworkSpark> sparks;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..style = PaintingStyle.fill;
    final alpha = (1 - progress).clamp(0.0, 1.0);
    final wave = progress * math.pi * 2;

    for (final particle in particles) {
      final x =
          (particle.startX +
                  (math.sin(wave + particle.spin) * particle.horizontalDrift))
              .clamp(0.02, 0.98);
      final y = particle.startY + (particle.fallDistance * progress);

      final dx = x * size.width;
      final dy = y * size.height;
      final rotation = particle.spin + (progress * 8);

      canvas.save();
      canvas.translate(dx, dy);
      canvas.rotate(rotation);
      paint.color = particle.color.withValues(alpha: alpha);

      if (particle.ribbon) {
        final ribbon = RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset.zero,
            width: particle.size * 0.7,
            height: particle.size * 2.1,
          ),
          Radius.circular(particle.size * 0.4),
        );
        canvas.drawRRect(ribbon, paint);
      } else {
        canvas.drawCircle(Offset.zero, particle.size * 0.5, paint);
      }

      canvas.restore();
    }

    paint.style = PaintingStyle.stroke;
    final sparkCenter = Offset(size.width * 0.5, size.height * 0.15);
    for (final spark in sparks) {
      final sparkProgress = (progress - spark.delay).clamp(0.0, 1.0);
      if (sparkProgress <= 0) {
        continue;
      }

      final sparkLength = spark.length * size.height * 0.35;
      paint
        ..color = spark.color.withValues(
          alpha: (1 - sparkProgress).clamp(0.0, 1.0),
        )
        ..strokeWidth = spark.thickness
        ..strokeCap = StrokeCap.round;

      final sparkEnd =
          sparkCenter +
          Offset(math.cos(spark.angle), math.sin(spark.angle)) *
              (sparkLength * sparkProgress);
      canvas.drawLine(sparkCenter, sparkEnd, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _ConfettiBurstPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.particles != particles ||
        oldDelegate.sparks != sparks;
  }
}

class _SummaryChip extends StatelessWidget {
  const _SummaryChip({
    required this.label,
    required this.value,
    required this.colors,
  });

  final String label;
  final String value;
  final List<Color> colors;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 150,
      child: SoftPanel(
        colors: [
          colors.first.withValues(alpha: 0.22),
          colors.last.withValues(alpha: 0.14),
        ],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(value, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(label, style: Theme.of(context).textTheme.bodyMedium),
          ],
        ),
      ),
    );
  }
}

class _TheorySourceSection {
  const _TheorySourceSection({
    this.heading,
    this.paragraphs = const <String>[],
  });

  final String? heading;
  final List<String> paragraphs;
}

class _TheorySourcePreview extends StatelessWidget {
  const _TheorySourcePreview({required this.sections});

  final List<_TheorySourceSection> sections;
  static const Color _headingColor = Color(0xFF2D3E5E);
  static const Color _bodyColor = Color(0xFF44516B);
  static const Color _sectionSurface = Color(0xFFFFF9EE);
  static const Color _sectionBorder = Color(0xFFECE1C9);

  @override
  Widget build(BuildContext context) {
    if (sections.isEmpty) {
      return Text(
        'No lesson text is available yet.',
        style: Theme.of(
          context,
        ).textTheme.bodyMedium?.copyWith(color: _bodyColor),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: List.generate(sections.length, (index) {
        final section = sections[index];
        return Padding(
          padding: EdgeInsets.only(
            bottom: index == sections.length - 1 ? 0 : AppSpacing.item,
          ),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(AppSpacing.item),
            decoration: BoxDecoration(
              color: _sectionSurface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _sectionBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (section.heading?.trim().isNotEmpty == true) ...[
                  Text(
                    section.heading!,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: _headingColor,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (section.paragraphs.isNotEmpty) const SizedBox(height: 10),
                ],
                ...List.generate(section.paragraphs.length, (paragraphIndex) {
                  final paragraph = section.paragraphs[paragraphIndex];
                  return Padding(
                    padding: EdgeInsets.only(
                      bottom: paragraphIndex == section.paragraphs.length - 1
                          ? 0
                          : 12,
                    ),
                    child: SelectableText(
                      paragraph,
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        color: _bodyColor,
                        height: 1.55,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),
        );
      }),
    );
  }
}

class _EssaySentenceCard extends StatelessWidget {
  const _EssaySentenceCard({
    required this.title,
    required this.body,
    required this.isLocked,
  });

  final String title;
  final String body;
  final bool isLocked;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.item),
      child: SoftPanel(
        colors: isLocked
            ? const [Color(0xFFF2F4F8), Color(0xFFE9EDF5)]
            : const [Color(0xFFF7FCFF), Color(0xFFE9F4FF)],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 6),
            Text(
              body,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: isLocked
                    ? LearningColors.muted(context)
                    : LearningColors.ink(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
