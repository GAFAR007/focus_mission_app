/**
 * WHAT:
 * FlexibleLearningHelperSheet renders the guided student helper shown from the
 * dashboard as a playful bottom sheet.
 * WHY:
 * Students need friendly encouragement and short progress analysis without
 * exposing free-text chat or any data outside their own missions, subjects,
 * timetable, and saved results.
 * HOW:
 * Present a chip-driven helper that builds scripted responses from the current
 * dashboard payload and on-demand subject reports fetched through the existing
 * student API layer.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/utils/focus_mission_api.dart';
import '../../../shared/models/learning_helper_page.dart';
import '../../../shared/models/student_seasonal_theme.dart';
import 'helper_world.dart';
import 'helper_speech_coordinator.dart';
import 'student_christmas_decorations.dart';

import '../../../core/constants/app_palette.dart';
import '../../../core/constants/app_spacing.dart';
import '../../../shared/models/focus_mission_models.dart';
import '../../../shared/widgets/soft_panel.dart';

typedef StudentSubjectReportLoader =
    Future<StudentSubjectReportData> Function(String subjectId);

Future<void> showFlexibleLearningHelperSheet(
  BuildContext context, {
  required AuthSession session,
  required StudentDashboardData dashboard,
  required List<TodaySchedule> timetable,
  required List<StudentSubjectReportSummary> subjects,
  required StudentSubjectReportLoader loadSubjectReport,
  FocusMissionApi? api,
  HelperSceneBridge? scene,
  Future<void> Function(String)? openMission,
  Future<void> Function(String)? openResult,
}) {
  HelperSpeechCoordinator.acquire();
  final guests = scene?.enter() ?? <Map<String, dynamic>>[];
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => FlexibleLearningHelperSheet(
      session: session,
      dashboard: dashboard,
      timetable: timetable,
      subjects: subjects,
      loadSubjectReport: loadSubjectReport,
      api: api,
      scene: scene,
      guests: guests,
      openMission: openMission,
      openResult: openResult,
    ),
  ).whenComplete(() {
    scene?.leave();
    HelperSpeechCoordinator.release();
  });
}

/// The existing helper now renders one server-authored page at a time.
class FlexibleLearningHelperSheet extends StatefulWidget {
  const FlexibleLearningHelperSheet({
    super.key,
    required this.session,
    required this.dashboard,
    required this.timetable,
    required this.subjects,
    required this.loadSubjectReport,
    this.api,
    this.scene,
    this.guests = const [],
    this.openMission,
    this.openResult,
  });
  final AuthSession session;
  final StudentDashboardData dashboard;
  final List<TodaySchedule> timetable;
  final List<StudentSubjectReportSummary> subjects;
  final StudentSubjectReportLoader loadSubjectReport;
  final FocusMissionApi? api;
  final HelperSceneBridge? scene;
  final List<Map<String, dynamic>> guests;
  final Future<void> Function(String)? openMission, openResult;
  @override
  State<FlexibleLearningHelperSheet> createState() => _LivingHelperState();
}

class _LivingHelperState extends State<FlexibleLearningHelperSheet>
    with WidgetsBindingObserver {
  late final _api = widget.api ?? FocusMissionApi();
  AudioPlayer? _audioPlayer;
  AudioPlayer get _player {
    if (_audioPlayer != null) return _audioPlayer!;
    final player = _audioPlayer = AudioPlayer();
    _position = player.onPositionChanged.listen((position) {
      if (!mounted || !_speaking) return;
      final envelope = _recording?['envelope'] as List? ?? [];
      final index = (position.inMilliseconds / 100).floor();
      setState(
        () => _mouth = index < envelope.length
            ? (envelope[index] as num).toDouble()
            : 0,
      );
    });
    _complete = player.onPlayerComplete.listen((_) => _finishedSpeaking());
    return player;
  }

  final _history = <Map<String, dynamic>>[];
  LearningHelperPage? _page;
  SharedPreferences? _preferences;
  Map<String, dynamic>? _recording;
  StreamSubscription<Duration>? _position;
  StreamSubscription<void>? _complete;
  Timer? _refresh;
  bool _loading = true,
      _voices = true,
      _speaking = false,
      _paused = false,
      _simple = false,
      _foreground = true;
  int _request = 0, _navigation = 0;
  double _mouth = 0;
  String _audioLabel = '', _guestId = '', _speaker = 'robot';
  DateTime? _lastSupport;
  Timer? _visit;
  int _visitorIndex = 0;
  String get _level {
    const levels = ['off', 'calm', 'interactive'];
    final staff = levels.indexOf(_page?.animationLevel ?? 'calm');
    final local = levels.indexOf(widget.scene?.level ?? 'interactive');
    return levels[(staff < local ? staff : local).clamp(0, 2)];
  }

  String get _voiceKey => 'helper.voice.${widget.session.user.id}';
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initialize();
    // WHY: One leased companion visits at a time; never create a second actor.
    _visit = Timer.periodic(const Duration(seconds: 38), (_) {
      if (!mounted ||
          !_foreground ||
          _speaking ||
          _paused ||
          _page?.theme != 'christmas' ||
          widget.guests.isEmpty ||
          _level != 'interactive' ||
          widget.scene?.motion == false) {
        return;
      }
      setState(
        () => _guestId = widget
            .guests[(++_visitorIndex) % widget.guests.length]['id']
            .toString(),
      );
    });
    _refresh = Timer.periodic(
      const Duration(seconds: 30),
      (_) => _refreshTheme(),
    );
  }

  Future<void> _initialize() async {
    _preferences = await SharedPreferences.getInstance();
    if (!mounted) return;
    _voices = _preferences!.getBool(_voiceKey) ?? widget.scene?.voices ?? true;
    await _navigate(const {'view': 'home'}, remember: false);
  }

  Future<void> _refreshTheme() async {
    if (!_foreground || _loading || _page == null || _simple) return;
    final navigation = _navigation;
    try {
      final page = await _api.fetchLearningHelper(
        token: widget.session.token,
        context: _page!.context,
      );
      if (!mounted || navigation != _navigation) return;
      if (page.theme != _page!.theme ||
          page.animationLevel != _page!.animationLevel ||
          page.voiceApproved != _page!.voiceApproved) {
        _request++;
        await _stop();
        if (mounted) {
          setState(() {
            _page = page;
            _guestId = '';
          });
        }
      }
    } catch (_) {
      /* WHY: An optional theme refresh never interrupts the current report. */
    }
  }

  Future<void> _stop() async {
    _speaking = false;
    _paused = false;
    _mouth = 0;
    if (_speaker != 'robot') _recording = null;
    await _audioPlayer?.stop();
  }

  Future<void> _navigate(
    Map<String, dynamic> context, {
    bool remember = true,
  }) async {
    final navigation = ++_navigation;
    ++_request;
    await _stop();
    if (!mounted || navigation != _navigation) return;
    if (remember && _page != null) _history.add(_page!.context);
    setState(() {
      _loading = true;
      _audioLabel = '';
      _recording = null;
    });
    try {
      final page = await _api.fetchLearningHelper(
        token: widget.session.token,
        context: context,
      );
      if (!mounted || navigation != _navigation) return;
      setState(() {
        _page = page;
        _loading = false;
        _guestId =
            page.theme == 'christmas' &&
                _level == 'interactive' &&
                widget.guests.isNotEmpty
            ? widget.guests
                  .firstWhere(
                    (g) => g['kind'] == 'elf',
                    orElse: () => widget.guests.first,
                  )['id']
                  .toString()
            : '';
      });
      if (_voices && page.voiceApproved && _foreground) {
        unawaited(_speak(_request));
      }
    } catch (_) {
      if (!mounted || navigation != _navigation) return;
      setState(() {
        _loading = false;
        _page = LearningHelperPage({
          'title': 'Your learning helper',
          'text':
              'Your learning information could not load just now. Try again, or use the simple helper.',
          'theme': widget.scene?.theme ?? 'off',
          'actions': [
            {'label': 'Try again', 'context': context},
            {'label': 'Use simple helper', 'simple': true},
          ],
        });
      });
    }
  }

  Future<void> _speak(int request) async {
    if (_page == null || !_voices || !_page!.voiceApproved || !_foreground) {
      return;
    }
    setState(() {
      _speaker = 'robot';
      _audioLabel = 'Preparing your voice…';
    });
    try {
      final recording =
          _recording ??
          await _api.fetchLearningHelperSpeech(
            token: widget.session.token,
            context: _page!.context,
          );
      // WHY: Rapid selections invalidate old speech even if inference completes
      // later. Only the response currently visible may start playing.
      if (!mounted || request != _request || !_voices || !_foreground) return;
      _recording = recording;
      await _player.play(
        BytesSource(
          Uint8List.fromList(base64Decode(recording['audio'] as String)),
          mimeType: recording['mime']?.toString() ?? 'audio/wav',
        ),
      );
      if (!mounted || request != _request) {
        await _audioPlayer?.stop();
        return;
      }
      setState(() {
        _speaking = true;
        _paused = false;
        _audioLabel = 'Speaking';
      });
    } catch (_) {
      if (mounted && request == _request) {
        setState(() => _audioLabel = 'Text is ready. Replay to try listening.');
      }
    }
  }

  Future<void> _finishedSpeaking() async {
    if (!mounted) return;
    final primary = _speaker == 'robot';
    setState(() {
      _speaking = false;
      _mouth = 0;
      _audioLabel = '';
      if (!primary) _recording = null;
    });
    final reduced =
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    if (!primary ||
        !_voices ||
        !_foreground ||
        _guestId.isEmpty ||
        reduced ||
        widget.scene?.motion == false ||
        _level != 'interactive' ||
        !const ['celebrate', 'support'].contains(_page?.emotion) ||
        (_lastSupport != null &&
            DateTime.now().difference(_lastSupport!).inSeconds < 60)) {
      return;
    }
    final request = _request;
    _lastSupport = DateTime.now();
    try {
      final recording = await _api.fetchLearningHelperSpeech(
        token: widget.session.token,
        context: _page!.context,
        speaker: _guestId,
      );
      if (!mounted || request != _request || !_voices || !_foreground) return;
      setState(() {
        _speaker = _guestId;
        _recording = recording;
      });
      await _player.play(
        BytesSource(
          Uint8List.fromList(base64Decode(recording['audio'] as String)),
          mimeType: 'audio/wav',
        ),
      );
      if (!mounted || request != _request) {
        await _audioPlayer?.stop();
        return;
      }
      setState(() {
        _speaking = true;
        _audioLabel = recording['text']?.toString() ?? 'A little encouragement';
      });
    } catch (_) {
      /* WHY: Optional companion speech never interrupts learning. */
    }
  }

  Future<void> _action(Map<String, dynamic> action) async {
    if (action['simple'] == true) {
      await _stop();
      if (mounted) setState(() => _simple = true);
      return;
    }
    final context = action['context'];
    if (context is Map) {
      await _navigate(Map<String, dynamic>.from(context));
      return;
    }
    final mission = action['openMissionId']?.toString(),
        result = action['openResultId']?.toString();
    final callback = mission != null ? widget.openMission : widget.openResult;
    if (callback != null && (mission != null || result != null)) {
      // WHY: Opening is an explicit student action. Existing dashboard callbacks
      // retain all normal authorization, Learn First and submission behavior.
      _request++;
      await _stop();
      if (!mounted) return;
      Navigator.of(this.context).pop();
      await callback(mission ?? result!);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground) {
      _request++;
      unawaited(_stop());
    }
  }

  @override
  void dispose() {
    _request++;
    WidgetsBinding.instance.removeObserver(this);
    _refresh?.cancel();
    _visit?.cancel();
    _position?.cancel();
    _complete?.cancel();
    _audioPlayer?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_simple) {
      return _SimpleHelperSheet(
        session: widget.session,
        dashboard: widget.dashboard,
        timetable: widget.timetable,
        subjects: widget.subjects,
        loadSubjectReport: widget.loadSubjectReport,
      );
    }
    final page = _page;
    final reduced =
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context) ||
        widget.scene?.motion == false;
    final theme =
        StudentSeasonalTheme.find(
          page?.theme ?? widget.scene?.theme ?? 'off',
        ) ??
        StudentSeasonalTheme.available.last;
    final ground = Color(0xFF000000 | theme.helperGround);
    final colors = [Color.lerp(ground, Colors.white, .62)!, ground];
    final size = MediaQuery.sizeOf(context);
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 680,
          maxHeight: size.height * .94,
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Material(
            color: colors.first,
            borderRadius: BorderRadius.circular(28),
            clipBehavior: Clip.antiAlias,
            child: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'FlexibleLearning Helper',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Close helper',
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                    SizedBox(
                      height: size.height < 600 ? 140 : 200,
                      child: HelperWorld(
                        state: {
                          'theme': page?.theme ?? widget.scene?.theme ?? 'off',
                          'style': theme.helperStyle,
                          'accent': theme.helperAccent,
                          'ground': theme.helperGround,
                          'emotion': _loading
                              ? 'thinking'
                              : page?.emotion ?? 'listening',
                          'mouth': _mouth,
                          'reduced': reduced,
                          'level': _level,
                          'guests': widget.guests,
                          'guestId': _guestId,
                          'speaker': _speaker,
                        },
                      ),
                    ),
                    if (_history.isNotEmpty ||
                        page?.breadcrumbs.isNotEmpty == true)
                      Row(
                        children: [
                          IconButton(
                            tooltip: 'Back',
                            onPressed: _history.isEmpty
                                ? null
                                : () => _navigate(
                                    _history.removeLast(),
                                    remember: false,
                                  ),
                            icon: const Icon(Icons.arrow_back_rounded),
                          ),
                          IconButton(
                            tooltip: 'Helper home',
                            onPressed: () {
                              _history.clear();
                              _navigate(const {
                                'view': 'home',
                              }, remember: false);
                            },
                            icon: const Icon(Icons.home_outlined),
                          ),
                          Expanded(
                            child: Text(
                              page?.breadcrumbs.join(' › ') ?? '',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                        ],
                      ),
                    Text(
                      _loading
                          ? 'One moment…'
                          : page?.title ?? 'Your learning helper',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      page?.text ?? 'Let’s take one small step together.',
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                    if (page?.progress case final progress?) ...[
                      const SizedBox(height: 12),
                      Text('${progress['label']}: ${progress['percent']}%'),
                      LinearProgressIndicator(
                        value: ((progress['percent'] as num? ?? 0) / 100).clamp(
                          0,
                          1,
                        ),
                        minHeight: 7,
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ],
                    if (page?.metrics.isNotEmpty == true)
                      ExpansionTile(
                        title: const Text('More about this subject'),
                        children: [
                          for (final metric in page!.metrics)
                            ListTile(
                              title: Text(metric['label'].toString()),
                              trailing: Text(metric['value'].toString()),
                            ),
                        ],
                      ),
                    const SizedBox(height: 8),
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 2,
                      children: [
                        IconButton(
                          tooltip: _voices
                              ? 'Mute helper'
                              : 'Enable helper voice',
                          onPressed: () async {
                            _request++;
                            await _stop();
                            if (!mounted) return;
                            setState(() => _voices = !_voices);
                            await _preferences?.setBool(_voiceKey, _voices);
                            if (_voices) unawaited(_speak(_request));
                          },
                          icon: Icon(
                            _voices
                                ? Icons.volume_up_outlined
                                : Icons.volume_off_outlined,
                          ),
                        ),
                        IconButton(
                          tooltip: _paused ? 'Resume' : 'Pause',
                          onPressed: !_speaking && !_paused
                              ? null
                              : () async {
                                  if (_paused) {
                                    await _player.resume();
                                  } else {
                                    await _player.pause();
                                  }
                                  if (mounted) {
                                    setState(() {
                                      _paused = !_paused;
                                      _speaking = !_paused;
                                      _mouth = 0;
                                    });
                                  }
                                },
                          icon: Icon(
                            _paused
                                ? Icons.play_arrow_rounded
                                : Icons.pause_rounded,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Replay',
                          onPressed: _voices && page?.voiceApproved == true
                              ? () async {
                                  _request++;
                                  _recording = null;
                                  await _stop();
                                  if (mounted) unawaited(_speak(_request));
                                }
                              : null,
                          icon: const Icon(Icons.replay_rounded),
                        ),
                        IconButton(
                          tooltip: 'Stop speaking',
                          onPressed: () async {
                            _request++;
                            await _stop();
                            if (mounted) setState(() => _audioLabel = '');
                          },
                          icon: const Icon(Icons.stop_rounded),
                        ),
                        if (_audioLabel.isNotEmpty)
                          SizedBox(
                            width: size.width.clamp(0, 600).toDouble() - 80,
                            child: Text(
                              _audioLabel,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                      ],
                    ),
                    if (_loading) const LinearProgressIndicator(minHeight: 4),
                    if (!_loading && page != null) ...[
                      for (final item in page.items)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: item['context'] != null
                              ? _HelperAction(
                                  action: item,
                                  onTap: () => _action(item),
                                )
                              : ListTile(
                                  title: Text(item['label']?.toString() ?? ''),
                                  subtitle: item['date'] == null
                                      ? null
                                      : Text(
                                          item['date']
                                              .toString()
                                              .split('T')
                                              .first,
                                        ),
                                ),
                        ),
                      for (final action in page.actions)
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: _HelperAction(
                            action: action,
                            onTap: () => _action(action),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HelperAction extends StatelessWidget {
  const _HelperAction({required this.action, required this.onTap});
  final Map<String, dynamic> action;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => OutlinedButton(
    onPressed: onTap,
    style: OutlinedButton.styleFrom(
      minimumSize: const Size(double.infinity, 52),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    child: Row(
      children: [
        if (action['status'] != null) ...[
          Icon(
            Icons.circle,
            size: 12,
            color: switch (action['status']) {
              'Achieved' => const Color(0xFF23836F),
              'In progress' => const Color(0xFF3379B7),
              'Needs improvement' => const Color(0xFFAB770D),
              'Submitted' || 'Awaiting marking' => const Color(0xFF8060B0),
              _ => const Color(0xFF75818F),
            },
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(action['label']?.toString() ?? ''),
              if (action['status'] != null)
                Text(
                  '${action['status']}${action['score'] != null ? ' · ${action['score']}%' : ''}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
            ],
          ),
        ),
        const Icon(Icons.chevron_right_rounded),
      ],
    ),
  );
}

class _SimpleHelperSheet extends StatefulWidget {
  const _SimpleHelperSheet({
    required this.session,
    required this.dashboard,
    required this.timetable,
    required this.subjects,
    required this.loadSubjectReport,
  });

  final AuthSession session;
  final StudentDashboardData dashboard;
  final List<TodaySchedule> timetable;
  final List<StudentSubjectReportSummary> subjects;
  final StudentSubjectReportLoader loadSubjectReport;

  @override
  State<_SimpleHelperSheet> createState() =>
      _FlexibleLearningHelperSheetState();
}

class _FlexibleLearningHelperSheetState extends State<_SimpleHelperSheet> {
  final ScrollController _scrollController = ScrollController();
  final List<_HelperMessage> _messages = <_HelperMessage>[];
  bool _isBusy = false;

  @override
  void initState() {
    super.initState();
    _messages.add(_buildWelcomeMessage());
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;

    return FractionallySizedBox(
      heightFactor: 0.92,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.item,
          AppSpacing.item,
          AppSpacing.item,
          AppSpacing.item + keyboard,
        ),
        child: SoftPanel(
          colors: const [Color(0xFFFFFCFF), Color(0xFFE9F7FF)],
          child: Column(
            children: [
              _HelperHeader(
                userName: widget.session.user.name,
                subjectCount: widget.subjects.length,
              ),
              const SizedBox(height: AppSpacing.item),
              Expanded(
                child: ListView.separated(
                  controller: _scrollController,
                  itemCount: _messages.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: AppSpacing.item),
                  itemBuilder: (context, index) {
                    return _HelperBubble(message: _messages[index]);
                  },
                ),
              ),
              const SizedBox(height: AppSpacing.item),
              _HelperActionTray(
                isBusy: _isBusy,
                subjects: widget.subjects,
                onPromptTap: _handlePrompt,
                onSubjectTap: _handleSubjectTap,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _handlePrompt(_HelperPrompt prompt) async {
    if (_isBusy) {
      return;
    }

    _appendMessage(_HelperMessage.user(prompt.label));

    switch (prompt) {
      case _HelperPrompt.nextStep:
        _appendMessage(_buildNextStepMessage());
        break;
      case _HelperPrompt.todayPlan:
        _appendMessage(_buildTodayPlanMessage());
        break;
      case _HelperPrompt.weeklyPulse:
        _appendMessage(_buildWeeklyPulseMessage());
        break;
      case _HelperPrompt.readAResult:
        _appendMessage(_buildResultPromptMessage());
        break;
      case _HelperPrompt.encourageMe:
        _appendMessage(_buildEncouragementMessage());
        break;
    }
  }

  Future<void> _handleSubjectTap(StudentSubjectReportSummary subject) async {
    if (_isBusy) {
      return;
    }

    _appendMessage(_HelperMessage.user('Check ${subject.subjectName}'));
    final loadingIndex = _appendMessage(
      _HelperMessage.assistant(
        headline: 'Checking ${subject.subjectName}',
        body:
            'I am reading only your saved ${subject.subjectName} progress and result history.',
        chips: const <String>['Student-only view'],
        isLoading: true,
      ),
    );

    setState(() {
      _isBusy = true;
    });

    try {
      final report = await widget.loadSubjectReport(subject.subjectId);
      if (!mounted) {
        return;
      }
      _replaceMessage(loadingIndex, _buildSubjectMessage(subject, report));
    } catch (error) {
      if (!mounted) {
        return;
      }
      _replaceMessage(
        loadingIndex,
        _HelperMessage.assistant(
          headline: 'I could not read that subject yet',
          body:
              'I can only use your saved subject report. Please try again in a moment.',
          chips: const <String>['No extra data used'],
          footer: error.toString(),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isBusy = false;
        });
        _scrollToBottom();
      }
    }
  }

  _HelperMessage _buildWelcomeMessage() {
    final today = widget.dashboard.today;
    final dayLabel = today?.day ?? 'today';
    final subjectCount = widget.subjects.length;
    final intro =
        'Hey ${_firstName(widget.session.user.name)}. I only use your own timetable, subjects, XP, streak, and saved results.';
    final subjectText = subjectCount == 0
        ? 'Your teacher has not linked subjects yet, but I can still keep the mood light.'
        : 'You currently have $subjectCount ${subjectCount == 1 ? 'subject' : 'subjects'} on your board.';

    return _HelperMessage.assistant(
      headline: 'FlexibleLearning Helper',
      body: '$intro $subjectText',
      chips: <String>[
        'Today: $dayLabel',
        '${widget.dashboard.student.streak} day streak',
        '${widget.dashboard.dailyXp.totalXp}/${widget.dashboard.dailyXp.totalXpCap} XP today',
      ],
      footer:
          'Pick a quick prompt below. I will keep every answer short, friendly, and student-only.',
    );
  }

  _HelperMessage _buildNextStepMessage() {
    final today = widget.dashboard.today;
    if (today == null) {
      return _HelperMessage.assistant(
        headline: 'Your next best move',
        body:
            'Your timetable looks quiet right now. Open one of your subject cards or check back when a mission is added.',
        chips: <String>[
          '${widget.subjects.length} subjects on file',
          '${widget.dashboard.recentSessions.length} recent sessions',
        ],
        footer:
            'Tiny steps still count. You do not need to do everything at once.',
      );
    }

    final remainingXp =
        (widget.dashboard.dailyXp.totalXpCap - widget.dashboard.dailyXp.totalXp)
            .clamp(0, widget.dashboard.dailyXp.totalXpCap);
    final missionLabel = widget.dashboard.recentSessions.isEmpty
        ? 'Start your morning mission first.'
        : 'Open the next mission card that matches your timetable.';

    return _HelperMessage.assistant(
      headline: 'Your clean next step',
      body:
          '$missionLabel ${today.morningMission.name} is sitting at the top of your board for a calm start.',
      chips: <String>[
        'Morning: ${today.morningMission.name}',
        'Room: ${today.room}',
        '$remainingXp XP left today',
      ],
      footer:
          'If you want a deeper result breakdown, tap one of your subject chips below.',
    );
  }

  _HelperMessage _buildTodayPlanMessage() {
    final today = widget.dashboard.today;
    if (today == null) {
      return _HelperMessage.assistant(
        headline: 'Today plan',
        body:
            'I cannot see a timetable entry for today yet. Your board will update as soon as a lesson is assigned.',
        chips: const <String>['No lesson assigned yet'],
        footer: 'You can still use me for encouragement or subject summaries.',
      );
    }

    final morningTeacher = today.morningTeacher?.name ?? 'Teacher pending';
    final afternoonTeacher = today.afternoonTeacher?.name ?? 'Teacher pending';

    return _HelperMessage.assistant(
      headline: 'Your plan for ${today.day}',
      body:
          'Morning is ${today.morningMission.name} with $morningTeacher. Afternoon is ${today.afternoonMission.name} with $afternoonTeacher.',
      chips: <String>[
        'Morning: ${today.morningMission.name}',
        'Afternoon: ${today.afternoonMission.name}',
        today.room,
      ],
      footer:
          'That is the full student view I can see for today. No hidden extras, no other-user data.',
    );
  }

  _HelperMessage _buildWeeklyPulseMessage() {
    final sessions = widget.dashboard.recentSessions;
    final focusAverage = _averageFocus(sessions);
    final assessmentSubjects = widget.dashboard.subjectProgress
        .where((subject) => subject.completedAssessments > 0)
        .length;
    final certificateReady = widget.dashboard.subjectCertification
        .where((subject) => subject.certificateUnlocked)
        .length;
    final tone = switch (focusAverage) {
      >= 85 => 'You are in a really steady groove.',
      >= 65 => 'Your focus is building nicely.',
      _ => 'A quiet reset and one mission can change the feel of the day.',
    };

    return _HelperMessage.assistant(
      headline: 'Weekly pulse',
      body:
          '$tone I can see ${sessions.length} recent ${sessions.length == 1 ? 'session' : 'sessions'} and a ${widget.dashboard.student.streak}-day streak.',
      chips: <String>[
        'Focus avg $focusAverage%',
        'XP ${widget.dashboard.student.xp}',
        '$assessmentSubjects subjects with completed assessments',
        '$certificateReady certificates unlocked',
      ],
      footer:
          'I only measure what your own dashboard has saved, so this stays simple and fair.',
    );
  }

  _HelperMessage _buildResultPromptMessage() {
    if (widget.subjects.isEmpty) {
      return _HelperMessage.assistant(
        headline: 'Result reading',
        body:
            'I need at least one linked subject before I can read a saved result. Your teacher can add that through the timetable.',
        chips: const <String>['No linked subjects yet'],
      );
    }

    return _HelperMessage.assistant(
      headline: 'Pick a subject',
      body:
          'Tap one subject chip below and I will read only that saved report, including your assessment progress, latest score, and remaining task focuses.',
      chips: <String>[
        '${widget.subjects.length} subjects ready',
        'Student-only analysis',
      ],
      footer:
          'I do not answer general questions outside your own subjects and results.',
    );
  }

  _HelperMessage _buildEncouragementMessage() {
    final xpToday = widget.dashboard.dailyXp.totalXp;
    final streak = widget.dashboard.student.streak;
    final body = switch ((xpToday, streak)) {
      (>= 150, >= 3) =>
        'You have already built real momentum. Keep it gentle and protect the streak.',
      (>= 60, _) =>
        'You are already moving. One more small mission is enough to keep the day feeling alive.',
      (_, >= 3) =>
        'That streak is proof that small steps work. You do not need a giant session to keep going.',
      _ =>
        'Fresh boards are not bad boards. Start tiny, get one win, and let the rest follow.',
    };

    return _HelperMessage.assistant(
      headline: 'Pep talk',
      body: body,
      chips: <String>[
        '$xpToday XP today',
        '$streak day streak',
        '${widget.dashboard.recentSessions.length} recent sessions',
      ],
      footer:
          'I am here for encouragement, mission direction, and your own saved progress only.',
    );
  }

  _HelperMessage _buildSubjectMessage(
    StudentSubjectReportSummary subject,
    StudentSubjectReportData report,
  ) {
    final latestResult = report.missionHistory.isEmpty
        ? null
        : report.missionHistory.first;
    final assessment = report.assessmentProgress;
    final certification = report.certification;
    final assessmentLabel = assessment == null
        ? 'No assessment score saved yet'
        : '${assessment.completionPercentage}% assessment completion · ${assessment.averageScore}% average';
    final certificateLabel = certification.certificationEnabled
        ? '${certification.completionPercentage}% certification complete'
        : 'Certification not active';
    final latestLabel = latestResult == null
        ? 'No completed result saved yet'
        : 'Latest result ${latestResult.scorePercent}% · +${latestResult.xpAwarded} XP';

    final footer = latestResult == null
        ? 'Start the next ${subject.subjectName} mission and I will have more real evidence to read.'
        : latestResult.taskCodes.isEmpty
        ? latestResult.statusLabel
        : 'Task focuses: ${latestResult.taskCodes.join(', ')}';

    return _HelperMessage.assistant(
      headline: '${subject.subjectName} snapshot',
      body: '$assessmentLabel. $certificateLabel. $latestLabel.',
      chips: <String>[
        subject.subjectName,
        if (latestResult != null) latestResult.title,
        if (certification.remainingTaskCodes.isNotEmpty)
          'Still needed: ${certification.remainingTaskCodes.take(3).join(', ')}',
      ],
      footer: footer,
    );
  }

  int _appendMessage(_HelperMessage message) {
    final index = _messages.length;
    setState(() {
      _messages.add(message);
    });
    _scrollToBottom();
    return index;
  }

  void _replaceMessage(int index, _HelperMessage message) {
    setState(() {
      _messages[index] = message;
    });
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) {
        return;
      }
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent + 120,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    });
  }

  int _averageFocus(List<SessionSummary> sessions) {
    if (sessions.isEmpty) {
      return 0;
    }
    final total = sessions.fold<int>(0, (sum, item) => sum + item.focusScore);
    return (total / sessions.length).round();
  }

  String _firstName(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      return 'friend';
    }
    return trimmed.split(RegExp(r'\s+')).first;
  }
}

enum _HelperPrompt {
  nextStep('What should I do next?', Icons.flag_circle_rounded),
  todayPlan('What is my plan today?', Icons.event_note_rounded),
  weeklyPulse('How am I doing?', Icons.insights_rounded),
  readAResult('Help me read a result', Icons.article_rounded),
  encourageMe('Give me a boost', Icons.favorite_rounded);

  const _HelperPrompt(this.label, this.icon);

  final String label;
  final IconData icon;
}

class _HelperHeader extends StatelessWidget {
  const _HelperHeader({required this.userName, required this.subjectCount});

  final String userName;
  final int subjectCount;

  @override
  Widget build(BuildContext context) {
    return SoftPanel(
      padding: const EdgeInsets.all(AppSpacing.item),
      colors: const [Color(0xFFEFFAFF), Color(0xFFFFF9F2)],
      child: Row(
        children: [
          Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [AppPalette.aqua, AppPalette.sun],
              ),
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Icon(
              Icons.auto_awesome_rounded,
              color: Colors.white,
              size: 28,
            ),
          ),
          const SizedBox(width: AppSpacing.item),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'FlexibleLearning Helper',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 4),
                Text(
                  'Hi $userName. I can only talk about your own $subjectCount subjects, timetable, XP, and saved results.',
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(color: AppPalette.textMuted),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Close helper',
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
    );
  }
}

class _HelperActionTray extends StatelessWidget {
  const _HelperActionTray({
    required this.isBusy,
    required this.subjects,
    required this.onPromptTap,
    required this.onSubjectTap,
  });

  final bool isBusy;
  final List<StudentSubjectReportSummary> subjects;
  final ValueChanged<_HelperPrompt> onPromptTap;
  final ValueChanged<StudentSubjectReportSummary> onSubjectTap;

  @override
  Widget build(BuildContext context) {
    return SoftPanel(
      padding: const EdgeInsets.all(AppSpacing.item),
      colors: const [Color(0xFFF8FCFF), Color(0xFFFDF8FF)],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Quick prompts', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: AppSpacing.compact),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: _HelperPrompt.values
                .map(
                  (prompt) => ActionChip(
                    avatar: Icon(prompt.icon, size: 18, color: AppPalette.navy),
                    label: Text(prompt.label),
                    onPressed: isBusy ? null : () => onPromptTap(prompt),
                    backgroundColor: Colors.white.withValues(alpha: 0.88),
                    side: BorderSide(
                      color: AppPalette.primaryBlue.withValues(alpha: 0.18),
                    ),
                  ),
                )
                .toList(growable: false),
          ),
          const SizedBox(height: AppSpacing.item),
          Text('Subject check', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          Text(
            'Choose one subject if you want a results snapshot.',
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: AppPalette.textMuted),
          ),
          const SizedBox(height: AppSpacing.compact),
          if (subjects.isEmpty)
            const Text('No linked subjects yet.')
          else
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: subjects
                  .map(
                    (subject) => FilterChip(
                      label: Text(subject.subjectName),
                      selected: false,
                      onSelected: isBusy ? null : (_) => onSubjectTap(subject),
                      avatar: Icon(
                        _subjectIcon(subject.subjectName, subject.subjectIcon),
                        size: 18,
                        color: Colors.white,
                      ),
                      backgroundColor: _subjectColor(
                        subject.subjectColor,
                      ).withValues(alpha: 0.12),
                      side: BorderSide(
                        color: _subjectColor(
                          subject.subjectColor,
                        ).withValues(alpha: 0.22),
                      ),
                    ),
                  )
                  .toList(growable: false),
            ),
        ],
      ),
    );
  }
}

class _HelperBubble extends StatelessWidget {
  const _HelperBubble({required this.message});

  final _HelperMessage message;

  @override
  Widget build(BuildContext context) {
    final alignment = message.isUser
        ? CrossAxisAlignment.end
        : CrossAxisAlignment.start;
    final colors = message.isUser
        ? const [Color(0xFFEDEBFF), Color(0xFFDFF5FF)]
        : const [Colors.white, Color(0xFFF8FCFF)];

    return Column(
      crossAxisAlignment: alignment,
      children: [
        SoftPanel(
          padding: const EdgeInsets.all(AppSpacing.item),
          colors: colors,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (message.headline != null) ...[
                  Text(
                    message.headline!,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 6),
                ],
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!message.isUser) ...[
                      Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [AppPalette.aqua, AppPalette.sun],
                          ),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.sentiment_satisfied_alt_rounded,
                          color: Colors.white,
                          size: 16,
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: Text(
                        message.body,
                        style: Theme.of(
                          context,
                        ).textTheme.bodyLarge?.copyWith(color: AppPalette.navy),
                      ),
                    ),
                    if (message.isLoading) ...[
                      const SizedBox(width: 10),
                      const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2.4),
                      ),
                    ],
                  ],
                ),
                if (message.chips.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.compact),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: message.chips
                        .map(
                          (chip) => Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.72),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              chip,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: AppPalette.navy),
                            ),
                          ),
                        )
                        .toList(growable: false),
                  ),
                ],
                if ((message.footer ?? '').trim().isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.compact),
                  Text(
                    message.footer!,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppPalette.textMuted,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _HelperMessage {
  const _HelperMessage({
    required this.isUser,
    required this.body,
    this.headline,
    this.footer,
    this.chips = const <String>[],
    this.isLoading = false,
  });

  final bool isUser;
  final String body;
  final String? headline;
  final String? footer;
  final List<String> chips;
  final bool isLoading;

  factory _HelperMessage.user(String body) {
    return _HelperMessage(isUser: true, body: body);
  }

  factory _HelperMessage.assistant({
    required String body,
    String? headline,
    String? footer,
    List<String> chips = const <String>[],
    bool isLoading = false,
  }) {
    return _HelperMessage(
      isUser: false,
      body: body,
      headline: headline,
      footer: footer,
      chips: chips,
      isLoading: isLoading,
    );
  }
}

Color _subjectColor(String value) {
  final normalized = value.trim().replaceFirst('#', '');
  if (normalized.length != 6) {
    return AppPalette.primaryBlue;
  }
  final parsed = int.tryParse(normalized, radix: 16);
  if (parsed == null) {
    return AppPalette.primaryBlue;
  }
  return Color(0xFF000000 | parsed);
}

IconData _subjectIcon(String subjectName, String rawIcon) {
  final source = '${subjectName.toLowerCase()} ${rawIcon.toLowerCase()}';
  if (source.contains('sport')) {
    return Icons.sports_soccer_rounded;
  }
  if (source.contains('science')) {
    return Icons.science_rounded;
  }
  if (source.contains('business')) {
    return Icons.work_rounded;
  }
  if (source.contains('english')) {
    return Icons.menu_book_rounded;
  }
  if (source.contains('math')) {
    return Icons.calculate_rounded;
  }
  if (source.contains('health')) {
    return Icons.favorite_rounded;
  }
  if (source.contains('ict') || source.contains('comput')) {
    return Icons.computer_rounded;
  }
  if (source.contains('art')) {
    return Icons.palette_rounded;
  }
  if (source.contains('re')) {
    return Icons.auto_stories_rounded;
  }
  if (source.contains('life')) {
    return Icons.self_improvement_rounded;
  }
  return Icons.school_rounded;
}
