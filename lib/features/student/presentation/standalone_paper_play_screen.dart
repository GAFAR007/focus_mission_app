/**
 * WHAT:
 * StandalonePaperPlayScreen runs the student-facing standalone Test and Exam
 * delivery flow.
 * WHY:
 * Standalone papers need timed, one-question-at-a-time delivery with autosave,
 * leave-page integrity checks, and manual or automatic submission without
 * touching the mission player.
 * HOW:
 * Start or resume the student's paper session from the backend, render one
 * item at a time, serialize autosaves without replacing live writing with
 * server snapshots, heartbeat the server, and honor expiry or integrity locks.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/constants/app_palette.dart';
import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/focus_mission_api.dart';
import '../../../shared/models/focus_mission_models.dart';
import '../../../shared/widgets/focus_scaffold.dart';
import '../../../shared/widgets/gradient_button.dart';
import '../../../shared/widgets/soft_panel.dart';
import '../../../shared/widgets/student_answer_input.dart';
import '../../../shared/widgets/question_picture.dart';
import 'standalone_paper_focus_monitor_stub.dart'
    if (dart.library.html) 'standalone_paper_focus_monitor_web.dart';
import 'student_result_report_screen.dart';

class StandalonePaperPlayScreen extends StatefulWidget {
  const StandalonePaperPlayScreen({
    super.key,
    required this.session,
    required this.paperId,
    this.initialAvailability,
    this.api,
  });

  final AuthSession session;
  final String paperId;
  final StandalonePaperAvailability? initialAvailability;
  final FocusMissionApi? api;

  @override
  State<StandalonePaperPlayScreen> createState() =>
      _StandalonePaperPlayScreenState();
}

class _StandalonePaperPlayScreenState extends State<StandalonePaperPlayScreen>
    with WidgetsBindingObserver {
  static const Duration _heartbeatInterval = Duration(seconds: 8);
  static const Duration _integrityEventCooldown = Duration(seconds: 2);
  static const Duration _textAutosaveDelay = Duration(milliseconds: 700);

  late final FocusMissionApi _api;
  late final StandalonePaperFocusMonitor _focusMonitor;

  StandalonePaperPlayerPaper? _paper;
  StandalonePaperSessionState? _sessionState;
  final Map<int, TextEditingController> _textControllers =
      <int, TextEditingController>{};
  final Map<int, Timer> _textAutosaveTimers = <int, Timer>{};
  final Map<int, String> _savedTextAnswers = <int, String>{};
  final Set<int> _savingTextIndexes = <int>{};
  final Set<int> _textSaveErrors = <int>{};
  final Map<int, bool> _essayChoiceModes = <int, bool>{};
  Future<void> _progressSaveQueue = Future<void>.value();
  final Map<String, DateTime> _recentIntegrityEvents = <String, DateTime>{};
  Timer? _heartbeatTimer;
  Timer? _countdownTimer;
  final ValueNotifier<DateTime> _clockTick = ValueNotifier(DateTime.now());

  int _currentIndex = 0;
  bool _showUnitText = false;
  bool _isLoading = true;
  bool _isSubmitting = false;
  bool _isIntegrityRequestRunning = false;
  bool _isSyncingSession = false;
  bool _immersiveModeEnabled = false;
  bool _awaitingBeginConsent = false;
  String? _errorMessage;
  String _sessionMessage = '';

  StandalonePaperPlayerPaper get _paperOrThrow => _paper!;
  StandalonePaperSessionState get _sessionOrThrow => _sessionState!;

  bool get _hasLoadedPaper => _paper != null && _sessionState != null;
  bool get _isExam => _paper?.isExam == true;
  bool get _isSessionActive => _sessionState?.isActive == true;
  bool get _isSessionLocked => _sessionState?.isLocked == true;
  bool get _isSessionSubmitted => _sessionState?.isSubmitted == true;
  int get _totalItems => _paper?.items.length ?? 0;
  bool get _isLastItem => _currentIndex >= _totalItems - 1;

  @override
  void initState() {
    super.initState();
    _api = widget.api ?? FocusMissionApi();
    _focusMonitor = createStandalonePaperFocusMonitor();
    WidgetsBinding.instance.addObserver(this);
    if (_shouldShowBeforeBeginGate(widget.initialAvailability)) {
      _awaitingBeginConsent = true;
      _isLoading = false;
    } else {
      _startOrResumePaper();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopRuntimeMonitors();
    _clockTick.dispose();
    _restoreSystemUiMode();
    for (final timer in _textAutosaveTimers.values) {
      timer.cancel();
    }
    for (final controller in _textControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_isSessionActive) {
      return;
    }
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      // WHY: Tests and exams only should audit when the app loses foreground,
      // because the server decides whether the paper warns or locks.
      _recordIntegrityEvent('app_backgrounded', detail: state.name);
    }
  }

  Future<void> _startOrResumePaper() async {
    setState(() {
      _isLoading = true;
      _awaitingBeginConsent = false;
      _errorMessage = null;
    });

    try {
      final started = await _api.startStandalonePaperSession(
        token: widget.session.token,
        studentId: widget.session.user.id,
        paperId: widget.paperId,
      );

      if (!mounted) {
        return;
      }

      _applyStartedSession(started, isStartOrResume: true);
      setState(() => _isLoading = false);
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _isLoading = false;
        _errorMessage = error.toString();
      });
    }
  }

  void _applyStartedSession(
    StartedStandalonePaperSession started, {
    bool isStartOrResume = false,
  }) {
    // WHY: An older in-flight heartbeat must never reopen a server-locked or
    // submitted sitting. Only a fresh start/resume can restore an active one.
    if (!isStartOrResume &&
        _sessionState?.id == started.session.id &&
        !_isSessionActive &&
        started.session.isActive) {
      return;
    }
    final restorePosition =
        _sessionState == null || _sessionState!.id != started.session.id;
    if (restorePosition && _sessionState != null) {
      // WHY: A teacher reset creates a different sitting. Never carry an old
      // attempt's answers into the new one.
      for (final timer in _textAutosaveTimers.values) {
        timer.cancel();
      }
      _textAutosaveTimers.clear();
      for (final controller in _textControllers.values) {
        controller.dispose();
      }
      _textControllers.clear();
      _savedTextAnswers.clear();
      _textSaveErrors.clear();
      _essayChoiceModes.clear();
    }
    _paper = started.paper;
    _sessionState = started.session;
    _sessionMessage = started.message.trim();
    _syncControllersFromSession();
    // WHY: Background replies describe where the student was when requested;
    // only initial restore should choose the visible question from the server.
    if (restorePosition) {
      _currentIndex = _safeItemIndex(started.session.currentItemIndex);
    }
    _updateRuntimeMonitors();
    if (_sessionMessage.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _sessionMessage.isEmpty) {
          return;
        }
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(_sessionMessage)));
        _sessionMessage = '';
      });
    }
  }

  void _syncControllersFromSession() {
    final session = _sessionState;
    if (session == null) {
      return;
    }
    final expectedIndexes = <int>{};
    for (final item in _paperOrThrow.items) {
      final itemType = item.itemType.trim().toUpperCase();
      if (itemType == 'OBJECTIVE') {
        continue;
      }
      final index = item.itemIndex;
      final savedText = _responseFor(index)?.textAnswer ?? '';
      expectedIndexes.add(index);
      // WHY: Initialize once, as Theory/Essay missions do. Heartbeats, flags,
      // navigation and slow saves must not overwrite newer text or its cursor.
      _textControllers.putIfAbsent(
        index,
        () => TextEditingController(text: savedText),
      );
      _savedTextAnswers.putIfAbsent(index, () => savedText.trim());
    }

    final staleIndexes = _textControllers.keys
        .where((index) => !expectedIndexes.contains(index))
        .toList(growable: false);
    for (final index in staleIndexes) {
      _textAutosaveTimers.remove(index)?.cancel();
      _textControllers.remove(index)?.dispose();
      _savedTextAnswers.remove(index);
      _textSaveErrors.remove(index);
    }
  }

  void _updateRuntimeMonitors() {
    _stopRuntimeMonitors();
    if (!_isSessionActive) {
      _restoreSystemUiMode();
      return;
    }

    _heartbeatTimer = Timer.periodic(_heartbeatInterval, (_) {
      _sendHeartbeat();
    });
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) {
        return;
      }
      // WHY: Only the clock label changes each second; rebuilding the paper
      // needlessly reloads media and can interrupt the student's visual focus.
      _clockTick.value = DateTime.now();
      if (_secondsRemaining == 0) {
        _refreshSessionFromServer();
      }
    });
    _focusMonitor.start(
      onTabHidden: () => _recordIntegrityEvent('page_hidden'),
      onWindowBlur: () => _recordIntegrityEvent('window_blur'),
      onFullscreenExit: () {
        if (_isExam) {
          _recordIntegrityEvent('fullscreen_exit');
        }
      },
    );

    if (_isExam) {
      _enableSystemUiMode();
    } else {
      _restoreSystemUiMode();
    }
  }

  void _stopRuntimeMonitors() {
    _heartbeatTimer?.cancel();
    _countdownTimer?.cancel();
    _heartbeatTimer = null;
    _countdownTimer = null;
    _focusMonitor.dispose();
  }

  Future<void> _enableSystemUiMode() async {
    if (_immersiveModeEnabled) {
      return;
    }
    _immersiveModeEnabled = true;
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  Future<void> _restoreSystemUiMode() async {
    if (!_immersiveModeEnabled) {
      return;
    }
    _immersiveModeEnabled = false;
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  Future<void> _sendHeartbeat() async {
    final session = _sessionState;
    if (session == null || !_isSessionActive || session.id.trim().isEmpty) {
      return;
    }

    try {
      final started = await _api.recordStandalonePaperHeartbeat(
        token: widget.session.token,
        studentId: widget.session.user.id,
        sessionId: session.id,
      );
      if (!mounted) {
        return;
      }
      setState(() => _applyStartedSession(started));
      // WHY: Retry unsaved writing after connectivity returns, including long
      // stretches of continuous typing that have not reached the debounce yet.
      unawaited(_flushTextAnswers());
    } catch (_) {
      // WHY: Heartbeat failure should not crash the sitting UI. The next save
      // or refresh will reconcile with the backend if the network blips.
    }
  }

  Future<void> _refreshSessionFromServer() async {
    final session = _sessionState;
    if (session == null || session.id.trim().isEmpty || _isSyncingSession) {
      return;
    }

    _isSyncingSession = true;
    try {
      final started = await _api.getStandalonePaperSession(
        token: widget.session.token,
        studentId: widget.session.user.id,
        sessionId: session.id,
      );
      if (!mounted) {
        return;
      }
      setState(() => _applyStartedSession(started));
    } catch (_) {
      // WHY: The runner keeps the local answer state visible during transient
      // refresh failures so the student does not lose confidence mid-paper.
    } finally {
      _isSyncingSession = false;
    }
  }

  Future<void> _recordIntegrityEvent(
    String eventType, {
    String detail = '',
  }) async {
    final session = _sessionState;
    if (session == null ||
        session.id.trim().isEmpty ||
        !_isSessionActive ||
        _isIntegrityRequestRunning) {
      return;
    }

    final lastAt = _recentIntegrityEvents['departure'];
    if (lastAt != null &&
        DateTime.now().difference(lastAt) < _integrityEventCooldown) {
      return;
    }
    _recentIntegrityEvents['departure'] = DateTime.now();
    _isIntegrityRequestRunning = true;

    try {
      final started = await _api.recordStandalonePaperIntegrityEvent(
        token: widget.session.token,
        studentId: widget.session.user.id,
        sessionId: session.id,
        eventType: eventType,
        detail: detail,
      );
      if (!mounted) {
        return;
      }
      setState(() => _applyStartedSession(started));
    } catch (_) {
      // WHY: Integrity reporting is best-effort from the client side. The
      // backend remains the source of truth when the event call succeeds.
    } finally {
      _isIntegrityRequestRunning = false;
    }
  }

  Future<void> _saveObjectiveAnswer(int itemIndex, int selectedOptionIndex) =>
      _queueProgressSave(() async {
        final session = _sessionState;
        if (!mounted || session == null || !_isSessionActive) {
          return;
        }

        try {
          final started = await _api.saveStandalonePaperSessionProgress(
            token: widget.session.token,
            studentId: widget.session.user.id,
            sessionId: session.id,
            itemIndex: itemIndex,
            selectedOptionIndex: selectedOptionIndex,
            flagged: _responseFor(itemIndex)?.flagged,
            currentItemIndex: _currentIndex,
          );
          if (!mounted) {
            return;
          }
          setState(() => _applyStartedSession(started));
        } catch (error) {
          if (!mounted) {
            return;
          }
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(error.toString())));
        }
      });

  Future<T> _queueProgressSave<T>(Future<T> Function() save) {
    // WHY: Response updates share one server session. Send them in order so
    // an older autosave cannot arrive after a newer answer or navigation save.
    final queued = _progressSaveQueue.then((_) => save());
    _progressSaveQueue = queued.then<void>(
      (_) {},
      onError: (Object error, StackTrace stack) {},
    );
    return queued;
  }

  bool _hasUnsavedText(int index) =>
      _textControllers[index] != null &&
      _textControllers[index]!.text.trim() != _savedTextAnswers[index];

  void _scheduleTextAutosave(int itemIndex) {
    if (!_isSessionActive) {
      return;
    }

    _textAutosaveTimers[itemIndex]?.cancel();
    _textAutosaveTimers[itemIndex] = Timer(_textAutosaveDelay, () {
      _textAutosaveTimers.remove(itemIndex);
      unawaited(_saveTextAnswer(itemIndex));
    });
  }

  Future<bool> _saveTextAnswer(int itemIndex) {
    _textAutosaveTimers.remove(itemIndex)?.cancel();
    return _queueProgressSave(() => _persistTextAnswer(itemIndex));
  }

  Future<bool> _persistTextAnswer(int itemIndex) async {
    final session = _sessionState;
    final controller = _textControllers[itemIndex];
    if (!mounted ||
        session == null ||
        controller == null ||
        !_isSessionActive ||
        session.id.trim().isEmpty) {
      return false;
    }
    if (!_hasUnsavedText(itemIndex)) return true;
    final text = controller.text;
    setState(() {
      _savingTextIndexes.add(itemIndex);
      _textSaveErrors.remove(itemIndex);
    });

    try {
      final started = await _api.saveStandalonePaperSessionProgress(
        token: widget.session.token,
        studentId: widget.session.user.id,
        sessionId: session.id,
        itemIndex: itemIndex,
        textAnswer: text,
        flagged: _responseFor(itemIndex)?.flagged,
        currentItemIndex: _currentIndex,
      );
      if (!mounted) {
        return false;
      }
      setState(() {
        _applyStartedSession(started);
        // WHY: A successful HTTP response may instead report expiry/locking.
        // Acknowledge only the answer actually persisted by the active server.
        final persisted = started.session.responses.any(
          (response) =>
              response.itemIndex == itemIndex &&
              response.textAnswer.trim() == text.trim(),
        );
        if (started.session.isActive && persisted) {
          _savedTextAnswers[itemIndex] = text.trim();
        } else {
          _textSaveErrors.add(itemIndex);
        }
      });
      return !_hasUnsavedText(itemIndex);
    } catch (_) {
      // WHY: Keep the student's text visible and retryable through a network
      // failure; never claim Saved or silently submit an unsaved answer.
      if (mounted) setState(() => _textSaveErrors.add(itemIndex));
      return false;
    } finally {
      if (mounted) setState(() => _savingTextIndexes.remove(itemIndex));
    }
  }

  Future<bool> _flushTextAnswers() async {
    for (final index in _textControllers.keys.toList(growable: false)) {
      if (!mounted) return false;
      if (_hasUnsavedText(index) && !await _saveTextAnswer(index)) {
        return false;
      }
    }
    return mounted && !_textControllers.keys.any(_hasUnsavedText);
  }

  Future<void> _toggleFlag(int itemIndex) async {
    // WHY: A flag update includes the answer. Flush writing first and queue
    // the update so toggling a flag cannot race an older autosave.
    if (_textControllers.containsKey(itemIndex) &&
        !await _saveTextAnswer(itemIndex)) {
      return;
    }
    await _queueProgressSave(() async {
      final session = _sessionState;
      if (!mounted || session == null || !_isSessionActive) {
        return;
      }
      final response = _responseFor(itemIndex);
      if (response == null) {
        return;
      }

      final itemType = _paperOrThrow.items[itemIndex].itemType
          .trim()
          .toUpperCase();
      try {
        final started = await _api.saveStandalonePaperSessionProgress(
          token: widget.session.token,
          studentId: widget.session.user.id,
          sessionId: session.id,
          itemIndex: itemIndex,
          selectedOptionIndex: itemType == 'OBJECTIVE'
              ? response.selectedOptionIndex
              : null,
          textAnswer: itemType == 'OBJECTIVE'
              ? null
              : _textControllers[itemIndex]?.text ?? response.textAnswer,
          flagged: !response.flagged,
          currentItemIndex: _currentIndex,
        );
        if (!mounted) {
          return;
        }
        setState(() => _applyStartedSession(started));
      } catch (_) {}
    });
  }

  Future<void> _goToItem(int nextIndex) async {
    final clampedIndex = _safeItemIndex(nextIndex);
    if (clampedIndex == _currentIndex || !_hasLoadedPaper) {
      setState(() => _currentIndex = clampedIndex);
      return;
    }

    final currentItem = _paperOrThrow.items[_currentIndex];
    if (currentItem.itemType.trim().toUpperCase() != 'OBJECTIVE') {
      await _saveTextAnswer(_currentIndex);
    }

    if (!mounted) return;
    setState(() => _currentIndex = clampedIndex);
    if (_isSessionActive) {
      await _queueProgressSave(() async {
        final session = _sessionState;
        if (mounted && session != null && _isSessionActive) {
          try {
            final started = await _api.saveStandalonePaperSessionProgress(
              token: widget.session.token,
              studentId: widget.session.user.id,
              sessionId: session.id,
              itemIndex: clampedIndex,
              textAnswer:
                  _paperOrThrow.items[clampedIndex].itemType
                          .trim()
                          .toUpperCase() ==
                      'OBJECTIVE'
                  ? null
                  : _textControllers[clampedIndex]?.text ??
                        _responseFor(clampedIndex)?.textAnswer,
              selectedOptionIndex:
                  _paperOrThrow.items[clampedIndex].itemType
                          .trim()
                          .toUpperCase() ==
                      'OBJECTIVE'
                  ? _responseFor(clampedIndex)?.selectedOptionIndex
                  : null,
              flagged: _responseFor(clampedIndex)?.flagged,
              currentItemIndex: clampedIndex,
            );
            if (!mounted) {
              return;
            }
            setState(() => _applyStartedSession(started));
          } catch (_) {}
        }
      });
    }
  }

  Future<void> _submitPaper() async {
    final session = _sessionState;
    final paper = _paper;
    if (session == null || paper == null || _isSubmitting) {
      return;
    }

    // WHY: Every written answer must reach the server before manual final
    // submission, including answers retained after an earlier offline save.
    if (!await _flushTextAnswers()) {
      if (mounted && _isSessionActive) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Your writing is still here. Retry saving before submitting.',
            ),
          ),
        );
      }
      return;
    }
    if (!mounted || !_isSessionActive) {
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text('Submit ${paper.isExam ? 'Exam' : 'Test'}'),
          content: Text(
            'Your answers will be locked when you submit. You can still come back to view the result later.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Keep working'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Submit now'),
            ),
          ],
        );
      },
    );

    if (confirmed != true ||
        !mounted ||
        !_isSessionActive ||
        !await _flushTextAnswers()) {
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      final started = await _queueProgressSave(
        () => _api.submitStandalonePaperSession(
          token: widget.session.token,
          studentId: widget.session.user.id,
          sessionId: session.id,
        ),
      );
      if (!mounted) {
        return;
      }
      setState(() => _applyStartedSession(started));
    } catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  Future<void> _openResult() async {
    final resultPackageId = _sessionState?.resultPackageId.trim() ?? '';
    if (resultPackageId.isEmpty) {
      return;
    }

    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => StudentResultReportScreen(
          session: widget.session,
          resultPackageId: resultPackageId,
          api: _api,
        ),
      ),
    );

    if (!mounted) {
      return;
    }
    await _refreshSessionFromServer();
  }

  int _safeItemIndex(int index) {
    if (_totalItems <= 0) {
      return 0;
    }
    if (index < 0) {
      return 0;
    }
    if (index >= _totalItems) {
      return _totalItems - 1;
    }
    return index;
  }

  StandalonePaperSessionResponse? _responseFor(int itemIndex) {
    final responses =
        _sessionState?.responses ?? const <StandalonePaperSessionResponse>[];
    for (final response in responses) {
      if (response.itemIndex == itemIndex) {
        return response;
      }
    }
    return null;
  }

  int? get _secondsRemaining {
    final endsAt = _sessionState?.endsAt;
    if (endsAt == null || endsAt.trim().isEmpty) {
      return null;
    }
    final parsed = DateTime.tryParse(endsAt);
    if (parsed == null) {
      return null;
    }
    return parsed.difference(_clockTick.value).inSeconds.clamp(0, 1 << 31);
  }

  bool _shouldShowBeforeBeginGate(StandalonePaperAvailability? availability) {
    if (availability == null) {
      return false;
    }
    final latestSession = availability.latestSession;
    if (latestSession == null) {
      return true;
    }
    return latestSession.status.trim().toLowerCase() == 'reset_by_teacher';
  }

  Future<bool> _handleBackNavigation() async {
    if (!_isSessionActive) {
      return true;
    }
    await _recordIntegrityEvent('manual_back_attempt');
    if (!mounted) {
      return false;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          _isExam
              ? 'Leaving this exam is locked. Stay on the paper or ask your teacher to reopen it later.'
              : 'Leaving this test is logged. Stay on the paper or submit when you are done.',
        ),
      ),
    );
    return false;
  }

  @override
  Widget build(BuildContext context) =>
      LearningWorkspace(child: Builder(builder: _buildWorkspace));

  Widget _buildWorkspace(BuildContext context) {
    // WHY: Reuse the mission design while retaining this player's separate
    // timer, autosave, focus monitoring and server-owned sitting lifecycle.
    return PopScope(
      canPop: !_isSessionActive,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          return;
        }
        _handleBackNavigation();
      },
      child: FocusScaffold(
        onBack: () async {
          if (await _handleBackNavigation() && context.mounted) {
            Navigator.of(context).pop();
          }
        },
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : _awaitingBeginConsent &&
                  widget.initialAvailability != null &&
                  !_hasLoadedPaper
            ? _StandaloneBeforeBeginShell(
                paper: widget.initialAvailability!,
                onBack: () => Navigator.of(context).pop(),
                onBegin: _startOrResumePaper,
              )
            : _errorMessage != null
            ? _StandalonePaperErrorState(
                message: _errorMessage!,
                onBack: () => Navigator.of(context).pop(),
                onRetry: _startOrResumePaper,
              )
            : !_hasLoadedPaper
            ? _StandalonePaperErrorState(
                message: 'This paper could not be loaded.',
                onBack: () => Navigator.of(context).pop(),
                onRetry: _startOrResumePaper,
              )
            : _buildLoadedState(context),
      ),
    );
  }

  Widget _buildLoadedState(BuildContext context) {
    final paper = _paperOrThrow;
    final session = _sessionOrThrow;
    final item = paper.items[_currentIndex];
    final response = _responseFor(_currentIndex);

    if (_isSessionLocked) {
      return _StandalonePaperStatusShell(
        title: '${paper.isExam ? 'Exam' : 'Test'} locked',
        subtitle:
            'This ${paper.isExam ? 'exam' : 'test'} was locked after the focus rules were broken. Your answers are saved. Ask your teacher to reinstate it, then choose Resume.',
        primaryLabel: 'Resume',
        onPrimary: _startOrResumePaper,
        secondaryLabel: session.resultPackageId.trim().isEmpty
            ? null
            : 'Open result',
        onSecondary: session.resultPackageId.trim().isEmpty
            ? null
            : _openResult,
        pills: <String>[
          paper.subject?.name ?? 'Subject',
          _paperKindLabel(paper),
          'Leaves ${session.leaveCount}',
        ],
      );
    }

    if (_isSessionSubmitted) {
      final reviewStatus = session.reviewStatus.trim().isEmpty
          ? 'submitted'
          : session.reviewStatus;
      return _StandalonePaperStatusShell(
        title: _secondsRemaining == 0 && session.status == 'time_expired'
            ? 'Time is up'
            : '${paper.isExam ? 'Exam' : 'Test'} submitted',
        subtitle: session.status == 'time_expired'
            ? 'Time expired, so your answers were submitted automatically and are now locked.'
            : 'Your answers are submitted. You can open the result now and come back later if theory review is still pending.',
        primaryLabel: session.resultPackageId.trim().isEmpty
            ? 'Back to dashboard'
            : 'Open result',
        onPrimary: session.resultPackageId.trim().isEmpty
            ? () => Navigator.of(context).pop()
            : _openResult,
        secondaryLabel: session.resultPackageId.trim().isEmpty
            ? null
            : 'Back to dashboard',
        onSecondary: session.resultPackageId.trim().isEmpty
            ? null
            : () => Navigator.of(context).pop(),
        pills: <String>[
          paper.subject?.name ?? 'Subject',
          _paperKindLabel(paper),
          _reviewStatusLabel(reviewStatus),
        ],
      );
    }

    final hasEssayChoices =
        item.itemType == 'FILL_GAP' && item.options.length == 4;
    final writtenText =
        _textControllers[_currentIndex]?.text ?? response?.textAnswer ?? '';
    final showEssayChoices =
        hasEssayChoices &&
        (_essayChoiceModes[_currentIndex] ??
            (writtenText.trim().isEmpty ||
                item.options.contains(writtenText.trim())));
    final clock = ValueListenableBuilder<DateTime>(
      valueListenable: _clockTick,
      // WHY: Only the clock rebuilds each second. The answer
      // controller, selection and picture stay undisturbed.
      builder: (context, value, child) => Row(
        children: [
          Icon(
            Icons.timer_outlined,
            color: LearningColors.primary(context),
            size: 30,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Time left'),
                Text(
                  _secondsRemaining == null
                      ? 'No time limit'
                      : _formatCountdown(_secondsRemaining!),
                  key: const ValueKey('paper-digital-timer'),
                  // WHY: Tabular digits keep the countdown calm
                  // and readable without shifting its width.
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    final questionTypes = Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final type in const ['OBJECTIVE', 'THEORY', 'FILL_GAP'])
          if (paper.items.any((question) => question.itemType == type))
            ChoiceChip(
              key: ValueKey('paper-type-$type'),
              label: Text(_paperQuestionTypeLabel(type)),
              selected: item.itemType == type,
              // WHY: This switches position within the existing
              // paper, flushing writing through the same save queue.
              onSelected: _isSubmitting
                  ? null
                  : (_) => _goToItem(
                      paper.items.indexWhere(
                        (question) => question.itemType == type,
                      ),
                    ),
            ),
      ],
    );
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1512),
        child: SingleChildScrollView(
          padding: EdgeInsets.all(
            MediaQuery.sizeOf(context).width < 700 ? 12 : 60,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LearningPageHeading(
                title: paper.title,
                subtitle:
                    'Take one question at a time. Your answers save as you go.',
                objectiveLabel: 'Paper details',
                objective:
                    '${paper.subject?.name ?? 'Subject'} · ${_paperKindLabel(paper)}',
              ),
              LearningActivityStrip(
                label: _paperKindLabel(paper),
                details: [
                  paper.subject?.name ?? 'Subject',
                  _sessionTypeLabel(paper.sessionType),
                  'Question ${_currentIndex + 1} of ${paper.items.length}',
                ],
              ),
              SoftPanel(
                child: LayoutBuilder(
                  builder: (context, constraints) => constraints.maxWidth < 650
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            clock,
                            const SizedBox(height: 12),
                            questionTypes,
                          ],
                        )
                      : Row(
                          children: [
                            Expanded(child: questionTypes),
                            const SizedBox(width: 16),
                            SizedBox(width: 240, child: clock),
                          ],
                        ),
                ),
              ),
              const SizedBox(height: AppSpacing.item),
              LearningProgressStrip(
                label: _paperKindLabel(paper),
                completed: session.answeredCount,
                total: paper.items.length,
                current: _currentIndex,
                noun: 'questions',
              ),
              if (_sessionMessage.isNotEmpty) ...[
                SoftPanel(child: Text(_sessionMessage)),
                const SizedBox(height: AppSpacing.item),
              ],
              if (paper.sourceUnitText.trim().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.item),
                  child: SoftPanel(
                    colors: const [Color(0xFFFFFFFF), Color(0xFFF5F9FF)],
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Unit text',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                            TextButton(
                              onPressed: () => setState(
                                () => _showUnitText = !_showUnitText,
                              ),
                              child: Text(
                                _showUnitText ? 'Hide text' : 'Show text',
                              ),
                            ),
                          ],
                        ),
                        if (_showUnitText) ...[
                          const SizedBox(height: 8),
                          Text(
                            paper.sourceUnitText,
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              LearningSplitView(
                main: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SoftPanel(
                      colors: item.itemType == 'OBJECTIVE'
                          ? [LearningColors.cream(context)]
                          : [LearningColors.surface(context)],
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          LearningActivityStrip(
                            label: 'Question ${_currentIndex + 1}',
                            details: [
                              item.itemType.trim().toUpperCase() == 'OBJECTIVE'
                                  ? 'Multiple choice'
                                  : item.itemType.trim().toUpperCase() ==
                                        'THEORY'
                                  ? 'Written answer'
                                  : 'Fill the gap',
                            ],
                          ),
                          const SizedBox(height: 10),
                          QuestionPicture(
                            dataUrl: item.imageDataUrl,
                            description: item.imageDescription,
                          ),
                          if (item.learningText.trim().isNotEmpty) ...[
                            SoftPanel(
                              colors: [LearningColors.cream(context)],
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      const Icon(Icons.menu_book_rounded),
                                      const SizedBox(width: 10),
                                      Text(
                                        'Learn First',
                                        style: Theme.of(
                                          context,
                                        ).textTheme.titleMedium,
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Read this before you answer Question ${_currentIndex + 1}',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
                                  ),
                                  const SizedBox(height: 16),
                                  Text(
                                    item.learningText,
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodyLarge,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                          ],
                          Text(
                            item.prompt,
                            style: Theme.of(context).textTheme.headlineSmall,
                          ),
                          const SizedBox(height: AppSpacing.item),
                          if (item.itemType.trim().toUpperCase() == 'OBJECTIVE')
                            _ObjectiveAnswerFeedback(response: response),
                          if (item.itemType.trim().toUpperCase() == 'OBJECTIVE')
                            ...item.options.asMap().entries.map((entry) {
                              final optionIndex = entry.key;
                              final selected =
                                  response?.selectedOptionIndex == optionIndex;
                              final feedbackColor = response?.isCorrect == true
                                  ? const Color(0xFF176B3A)
                                  : response?.isCorrect == false
                                  ? const Color(0xFFB3261E)
                                  : LearningColors.primary(context);
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(20),
                                  onTap: () => _saveObjectiveAnswer(
                                    _currentIndex,
                                    optionIndex,
                                  ),
                                  child: Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.all(16),
                                    decoration: BoxDecoration(
                                      color: selected
                                          ? feedbackColor.withValues(
                                              alpha: 0.10,
                                            )
                                          : Colors.white.withValues(
                                              alpha: 0.92,
                                            ),
                                      borderRadius: BorderRadius.circular(20),
                                      border: Border.all(
                                        color: selected
                                            ? feedbackColor
                                            : const Color(0xFFDCE7F8),
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Container(
                                          width: 34,
                                          height: 34,
                                          decoration: BoxDecoration(
                                            color: selected
                                                ? feedbackColor
                                                : const Color(0xFFEAF2FF),
                                            borderRadius: BorderRadius.circular(
                                              999,
                                            ),
                                          ),
                                          child: Center(
                                            child: Text(
                                              String.fromCharCode(
                                                65 + optionIndex,
                                              ),
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .titleSmall
                                                  ?.copyWith(
                                                    color: selected
                                                        ? Colors.white
                                                        : LearningColors.ink(
                                                            context,
                                                          ),
                                                  ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Text(
                                            entry.value,
                                            style: Theme.of(
                                              context,
                                            ).textTheme.bodyLarge,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            })
                          else ...[
                            if (item.itemType.trim().toUpperCase() ==
                                'THEORY') ...[
                              const Text('Your teacher will mark this answer.'),
                              const SizedBox(height: 12),
                            ],
                            if (hasEssayChoices) ...[
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  ChoiceChip(
                                    key: const ValueKey('essay-answer-choices'),
                                    label: const Text('Multiple choice'),
                                    selected: showEssayChoices,
                                    onSelected: _isSubmitting
                                        ? null
                                        : (_) => setState(
                                            () =>
                                                _essayChoiceModes[_currentIndex] =
                                                    true,
                                          ),
                                  ),
                                  ChoiceChip(
                                    key: const ValueKey('essay-answer-writing'),
                                    label: const Text('Written answer'),
                                    selected: !showEssayChoices,
                                    // WHY: Both views share one text answer. A
                                    // view switch never replaces student writing.
                                    onSelected: _isSubmitting
                                        ? null
                                        : (_) => setState(
                                            () =>
                                                _essayChoiceModes[_currentIndex] =
                                                    false,
                                          ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              if (showEssayChoices)
                                for (final entry
                                    in item.options.asMap().entries)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 10),
                                    child: OutlinedButton(
                                      key: ValueKey(
                                        'essay-option-${entry.key}',
                                      ),
                                      style: OutlinedButton.styleFrom(
                                        minimumSize: const Size(
                                          double.infinity,
                                          64,
                                        ),
                                        alignment: Alignment.centerLeft,
                                        backgroundColor:
                                            writtenText.trim() == entry.value
                                            ? const Color(0xFFE7F3FF)
                                            : LearningColors.surface(context),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            20,
                                          ),
                                        ),
                                      ),
                                      onPressed: _isSubmitting
                                          ? null
                                          : () {
                                              // WHY: A deliberate choice saves its
                                              // text through the existing ordered queue.
                                              final controller =
                                                  _textControllers[_currentIndex]!;
                                              controller
                                                  .value = TextEditingValue(
                                                text: entry.value,
                                                selection:
                                                    TextSelection.collapsed(
                                                      offset:
                                                          entry.value.length,
                                                    ),
                                              );
                                              setState(() {});
                                              unawaited(
                                                _saveTextAnswer(_currentIndex),
                                              );
                                            },
                                      child: Text(
                                        '${String.fromCharCode(65 + entry.key)}) ${entry.value}',
                                      ),
                                    ),
                                  ),
                            ],
                            if (!showEssayChoices)
                              StudentAnswerInput(
                                child: TextFormField(
                                  selectionControls:
                                      StudentAnswerInput.selectionControls,
                                  key: ValueKey(
                                    'paper-answer-${session.id}-$_currentIndex',
                                  ),
                                  readOnly: _isSubmitting,
                                  controller: _textControllers.putIfAbsent(
                                    _currentIndex,
                                    () => TextEditingController(
                                      text: response?.textAnswer ?? '',
                                    ),
                                  ),
                                  minLines:
                                      item.itemType.trim().toUpperCase() ==
                                          'THEORY'
                                      ? 8
                                      : 3,
                                  maxLines:
                                      item.itemType.trim().toUpperCase() ==
                                          'THEORY'
                                      ? 12
                                      : 4,
                                  decoration: InputDecoration(
                                    labelText:
                                        item.itemType.trim().toUpperCase() ==
                                            'THEORY'
                                        ? 'Write your answer'
                                        : 'Fill the gap answer',
                                  ),
                                  onChanged: (_) {
                                    setState(() {});
                                    _scheduleTextAutosave(_currentIndex);
                                  },
                                ),
                              ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: Semantics(
                                    liveRegion: true,
                                    child: Text(
                                      _textSaveErrors.contains(_currentIndex)
                                          ? 'Not saved yet. Your answer is still here.'
                                          : _savingTextIndexes.contains(
                                                  _currentIndex,
                                                ) ||
                                                _hasUnsavedText(_currentIndex)
                                          ? 'Saving...'
                                          : 'Saved',
                                    ),
                                  ),
                                ),
                                if (_textSaveErrors.contains(_currentIndex))
                                  TextButton(
                                    onPressed: () =>
                                        _saveTextAnswer(_currentIndex),
                                    child: const Text('Retry save'),
                                  ),
                              ],
                            ),
                            Wrap(
                              spacing: 10,
                              runSpacing: 10,
                              children: [
                                _StandalonePaperPill(
                                  // WHY: Report the current editor count without altering marking.
                                  label:
                                      'Words ${(_textControllers[_currentIndex]?.text.trim().isEmpty ?? true) ? 0 : _textControllers[_currentIndex]!.text.trim().split(RegExp(r"\s+")).where((word) => word.trim().isNotEmpty).length}',
                                ),
                                if (item.itemType.trim().toUpperCase() ==
                                    'THEORY')
                                  _StandalonePaperPill(
                                    label: 'Minimum ${item.minWordCount}',
                                  ),
                              ],
                            ),
                          ],
                          const SizedBox(height: 12),
                          TextButton.icon(
                            onPressed: () => _toggleFlag(_currentIndex),
                            icon: Icon(
                              response?.flagged == true
                                  ? Icons.flag_rounded
                                  : Icons.outlined_flag_rounded,
                            ),
                            label: Text(
                              response?.flagged == true
                                  ? 'Question flagged'
                                  : 'Flag question',
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.item),
                    const SizedBox(height: AppSpacing.item),
                    // WHY: Keep secondary navigation readable on the navy canvas.
                    SoftPanel(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: _currentIndex == 0
                                  ? null
                                  : () => _goToItem(_currentIndex - 1),
                              child: const Text('Previous'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: GradientButton(
                              label: _isSubmitting
                                  ? 'Submitting...'
                                  : _isLastItem
                                  ? 'Submit ${paper.isExam ? 'Exam' : 'Test'}'
                                  : 'Next question',
                              colors: paper.isExam
                                  ? const [Color(0xFFF0B45D), Color(0xFFE58E3F)]
                                  : AppPalette.studentGradient,
                              onPressed: _isSubmitting
                                  ? () {}
                                  : _isLastItem
                                  ? _submitPaper
                                  : () => _goToItem(_currentIndex + 1),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                aside: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SoftPanel(
                      colors: const [Color(0xFFF7FBFF), Color(0xFFEAF5FF)],
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Question progress',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 10),
                          const Text(
                            'Green = correct · Red = incorrect · Orange = flagged\n'
                            'Blue = saved, not marked · White = unanswered · Outline = current question',
                          ),
                          const SizedBox(height: 10),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxHeight: 600),
                            child: SingleChildScrollView(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: List<Widget>.generate(_totalItems, (
                                  index,
                                ) {
                                  final itemResponse = _responseFor(index);
                                  final answered = itemResponse == null
                                      ? false
                                      : itemResponse.itemType
                                                .trim()
                                                .toUpperCase() ==
                                            'OBJECTIVE'
                                      ? itemResponse.selectedOptionIndex >= 0
                                      : itemResponse.textAnswer
                                            .trim()
                                            .isNotEmpty;
                                  final flagged = itemResponse?.flagged == true;
                                  // WHY: Flagging takes priority; selection uses an outline
                                  // so visiting a question never hides its answer status.
                                  final correctness =
                                      answered &&
                                          itemResponse.itemType
                                                  .trim()
                                                  .toUpperCase() ==
                                              'OBJECTIVE'
                                      ? itemResponse.isCorrect
                                      : null;
                                  final status = flagged
                                      ? 'flagged'
                                      : correctness == true
                                      ? 'correct'
                                      : correctness == false
                                      ? 'incorrect'
                                      : answered
                                      ? 'saved, not marked'
                                      : 'unanswered';
                                  final statusColor = flagged
                                      ? const Color(0xFFFFD8A8)
                                      : correctness == true
                                      ? const Color(0xFFE8FFF0)
                                      : correctness == false
                                      ? const Color(0xFFFFDAD6)
                                      : answered
                                      ? const Color(0xFFE3ECFF)
                                      : Colors.white.withValues(alpha: 0.92);
                                  return Semantics(
                                    label: 'Question ${index + 1}, $status',
                                    selected: index == _currentIndex,
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(20),
                                      onTap: () => _goToItem(index),
                                      child: Container(
                                        key: ValueKey(
                                          'paper-question-navigator-$index',
                                        ),
                                        margin: const EdgeInsets.only(
                                          bottom: 8,
                                        ),
                                        padding: const EdgeInsets.all(12),
                                        constraints: const BoxConstraints(
                                          minHeight: 72,
                                        ),
                                        decoration: BoxDecoration(
                                          color: statusColor,
                                          borderRadius: BorderRadius.circular(
                                            20,
                                          ),
                                          border: Border.all(
                                            color: index == _currentIndex
                                                ? LearningColors.ink(context)
                                                : const Color(0xFFDCE7F8),
                                            width: index == _currentIndex
                                                ? 3
                                                : 1,
                                          ),
                                        ),
                                        child: Row(
                                          children: [
                                            SizedBox(
                                              width: 28,
                                              child: Text(
                                                '${index + 1}',
                                                style: Theme.of(
                                                  context,
                                                ).textTheme.titleSmall,
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    'Q${index + 1} · ${paper.items[index].prompt}',
                                                    maxLines: 2,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: Theme.of(context)
                                                        .textTheme
                                                        .bodyMedium
                                                        ?.copyWith(
                                                          fontWeight:
                                                              FontWeight.w700,
                                                        ),
                                                  ),
                                                  const SizedBox(height: 4),
                                                  Text(
                                                    '${_paperQuestionTypeLabel(paper.items[index].itemType)} · $status',
                                                    style: Theme.of(
                                                      context,
                                                    ).textTheme.bodySmall,
                                                  ),
                                                ],
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            Icon(
                                              flagged
                                                  ? Icons.flag_outlined
                                                  : answered
                                                  ? Icons.check_circle_outline
                                                  : Icons.circle_outlined,
                                              size: 18,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  );
                                }),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StandalonePaperStatusShell extends StatelessWidget {
  const _StandalonePaperStatusShell({
    required this.title,
    required this.subtitle,
    required this.primaryLabel,
    required this.onPrimary,
    required this.pills,
    this.secondaryLabel,
    this.onSecondary,
  });

  final String title;
  final String subtitle;
  final String primaryLabel;
  final VoidCallback onPrimary;
  final List<String> pills;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.screen),
            child: SoftPanel(
              colors: const [Color(0xFFFFFFFF), Color(0xFFF5FAFF)],
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    subtitle,
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: LearningColors.muted(context),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.item),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: pills
                        .map((pill) => _StandalonePaperPill(label: pill))
                        .toList(growable: false),
                  ),
                  const SizedBox(height: AppSpacing.section),
                  GradientButton(
                    label: primaryLabel,
                    colors: AppPalette.studentGradient,
                    onPressed: onPrimary,
                  ),
                  if ((secondaryLabel ?? '').trim().isNotEmpty) ...[
                    const SizedBox(height: 10),
                    OutlinedButton(
                      onPressed: onSecondary,
                      child: Text(secondaryLabel!),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StandaloneBeforeBeginShell extends StatelessWidget {
  const _StandaloneBeforeBeginShell({
    required this.paper,
    required this.onBack,
    required this.onBegin,
  });

  final StandalonePaperAvailability paper;
  final VoidCallback onBack;
  final VoidCallback onBegin;

  @override
  Widget build(BuildContext context) {
    final isExam = paper.isExam;
    final timerLabel = paper.durationMinutes > 0
        ? '${paper.durationMinutes} minute timer'
        : 'No timer set';
    final rules = isExam
        ? <String>[
            'Do not leave this page or switch apps after you begin.',
            'If a timer is set, it keeps running until the exam ends.',
            'Leaving the page or app locks the exam immediately.',
            'Keep fullscreen on where possible during the exam.',
          ]
        : <String>[
            'Do not leave this page after you begin.',
            'If a timer is set, it keeps running until the test ends.',
            'Leaving once gives a warning.',
            'Leaving a second time locks the test.',
          ];

    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.screen),
            child: SoftPanel(
              colors: isExam
                  ? const [Color(0xFFFFFBF3), Color(0xFFFFF0D8)]
                  : const [Color(0xFFF4FBFF), Color(0xFFE8F7FF)],
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Before you begin',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    paper.title,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Read the rules before starting this ${isExam ? 'exam' : 'test'}. Once you press begin, the session starts for real.',
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: LearningColors.muted(context),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.item),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      _StandalonePaperPill(
                        label: isExam ? 'Exam mode' : 'Test mode',
                      ),
                      _StandalonePaperPill(
                        label: paper.subject?.name ?? 'Subject',
                      ),
                      _StandalonePaperPill(
                        label: _sessionTypeLabel(paper.sessionType),
                      ),
                      _StandalonePaperPill(label: timerLabel),
                    ],
                  ),
                  if (paper.teacherNote.trim().isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.item),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.84),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        paper.teacherNote,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: LearningColors.ink(context),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.section),
                  ...rules.map(
                    (rule) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Icon(
                              Icons.check_circle_outline_rounded,
                              size: 20,
                              color: LearningColors.ink(context),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              rule,
                              style: Theme.of(context).textTheme.bodyLarge,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.section),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      OutlinedButton(
                        onPressed: onBack,
                        child: const Text('Back'),
                      ),
                      GradientButton(
                        label: 'I understand, begin',
                        colors: isExam
                            ? const [Color(0xFFF0B45D), Color(0xFFE58E3F)]
                            : AppPalette.studentGradient,
                        onPressed: onBegin,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StandalonePaperErrorState extends StatelessWidget {
  const _StandalonePaperErrorState({
    required this.message,
    required this.onBack,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onBack;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.screen),
          child: SoftPanel(
            colors: const [Color(0xFFFFFBF5), Color(0xFFFFF0E1)],
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Paper unavailable',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 10),
                Text(message),
                const SizedBox(height: AppSpacing.item),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    OutlinedButton(
                      onPressed: onBack,
                      child: const Text('Back'),
                    ),
                    GradientButton(
                      label: 'Try again',
                      colors: AppPalette.studentGradient,
                      onPressed: onRetry,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StandalonePaperPill extends StatelessWidget {
  const _StandalonePaperPill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(label, style: Theme.of(context).textTheme.bodySmall),
    );
  }
}

String _paperKindLabel(StandalonePaperPlayerPaper paper) =>
    paper.isExam ? 'Exam' : 'Test';

String _sessionTypeLabel(String value) =>
    value.trim().toLowerCase() == 'afternoon' ? 'Afternoon' : 'Morning';

String _reviewStatusLabel(String value) {
  switch (value.trim().toLowerCase()) {
    case 'pending_review':
      return 'Pending review';
    case 'scored':
      return 'Reviewed';
    default:
      return 'Submitted';
  }
}

String _formatCountdown(int seconds) {
  final hours = (seconds ~/ 3600).toString().padLeft(2, '0');
  final minutes = ((seconds % 3600) ~/ 60).toString().padLeft(2, '0');
  final remainderSeconds = (seconds % 60).toString().padLeft(2, '0');
  return '$hours:$minutes:$remainderSeconds';
}

// WHY: Text and icons accompany colour so feedback remains accessible.
class _ObjectiveAnswerFeedback extends StatelessWidget {
  const _ObjectiveAnswerFeedback({required this.response});
  final StandalonePaperSessionResponse? response;
  @override
  Widget build(BuildContext context) {
    final answered = (response?.selectedOptionIndex ?? -1) >= 0;
    final correct = response?.isCorrect;
    final color = correct == true
        ? const Color(0xFF176B3A)
        : correct == false
        ? const Color(0xFFB3261E)
        : LearningColors.primary(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 6,
          children: [
            Text(
              'Green = correct',
              style: TextStyle(
                color: Color(0xFF176B3A),
                fontWeight: FontWeight.w600,
              ),
            ),
            Text(
              'Red = incorrect',
              style: TextStyle(
                color: Color(0xFFB3261E),
                fontWeight: FontWeight.w600,
              ),
            ),
            Text(
              'Blue = saved, not checked',
              style: TextStyle(color: LearningColors.primary(context)),
            ),
            Text('White = not selected'),
          ],
        ),
        // WHY: Reserve feedback space so saving an answer does not shift the options.
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Semantics(
              liveRegion: true,
              child: Row(
                children: [
                  Icon(
                    correct == true
                        ? Icons.check_circle_outline
                        : correct == false
                        ? Icons.cancel_outlined
                        : Icons.info_outline,
                    color: color,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      !answered
                          ? 'Choose an answer to see feedback.'
                          : correct == true
                          ? 'Correct answer'
                          : correct == false
                          ? 'Incorrect answer'
                          : 'Answer saved. Feedback is not available yet.',
                      style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// WHY: Essay-length responses use the existing THEORY marking and persistence.
String _paperQuestionTypeLabel(String type) => switch (type) {
  'OBJECTIVE' => 'Multiple choice',
  'THEORY' => 'Theory & essay',
  _ => 'Fill the gap',
};
