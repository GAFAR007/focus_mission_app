/**
 * WHAT: Staff-selected seasonal ornaments and gentle effects inside student cards.
 * WHY: Seasonal surprises belong throughout student cards without covering work.
 * HOW: Read the authorized student preference, reserve clear ornament space, play audio on taps,
 * and respect pause and system reduced motion. Approved voices default on,
 * with no playback before a greeting. No progress or API side effects.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments
import 'dart:async';
import 'dart:math' as math;
import 'christmas_world_controller.dart';
import 'christmas_world_card.dart';
import 'helper_speech_coordinator.dart';
import '../../../shared/models/christmas_voice_pack.dart';
import 'package:flutter/material.dart';
import '../../../shared/widgets/soft_panel.dart';
import '../../../shared/models/student_seasonal_theme.dart';
import '../../../shared/models/focus_mission_models.dart';
import '../../../core/utils/focus_mission_api.dart';
import 'christmas_bell_stub.dart'
    if (dart.library.html) 'christmas_bell_web.dart'
    as bell;

typedef ChristmasHomeBuilder =
    Widget Function(BuildContext context, Widget ornaments, Widget santa);

class StudentChristmasDecorations extends StatefulWidget {
  static HelperSceneBridge? helperScene(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<_ChristmasScope>();
    return scope == null
        ? null
        : HelperSceneBridge(
            scope.world,
            scope.theme,
            scope.motion,
            scope.voices,
            scope.level,
          );
  }

  const StudentChristmasDecorations({
    super.key,
    required this.builder,
    this.theme,
    this.session,
    this.api,
    this.onBellTap,
    this.onTuneTap,
    this.ambient = true,
    this.animationLevel = 'calm',
    this.approvedVoicePack = 'off',
    this.xp,
    this.completedMissions,
  });
  final ChristmasHomeBuilder builder;
  final String? theme;
  final AuthSession? session;
  final FocusMissionApi? api;
  final VoidCallback? onBellTap;
  final VoidCallback? onTuneTap;
  final bool ambient;
  final String animationLevel;
  // WHY: Explicit staff scenes use the owner-approved bundled pack; student
  // scenes continue to load their approval from the authorized API.
  final String approvedVoicePack;
  final int? xp, completedMissions;
  @override
  State<StudentChristmasDecorations> createState() =>
      _StudentChristmasDecorationsState();
}

class _StudentChristmasDecorationsState
    extends State<StudentChristmasDecorations>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final _snow = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 24),
  );
  final _bell = bell.ChristmasBell();
  bool _paused = false;
  int _giftCount = 0;
  String _message = 'Little surprises are tucked around your cards.';
  String _savedTheme = 'off';
  String _staffLevel = 'calm';
  String? _localLevel;
  // WHY: Owner-approved defaults match the controls; personal silence remains
  // available and the greeting gesture still gates all actual voice playback.
  bool _voices = true, _effects = true;
  ChristmasVoicePack? _voicePack;
  String _approvedVoicePack = 'off';
  bool _voiceUnlocked = false, _voiceBusy = false;
  int _lastVoiceSerial = 0;
  String? _voiceActor;
  bool _disposing = false;
  ChristmasWorldAtlas? _atlas;
  bool _atlasLoading = false;
  late var _world = ChristmasWorldController(
    firstName: widget.session?.user.name ?? '',
  );
  Duration _lastTick = Duration.zero;
  bool _foreground = true;
  double _worldDelta = 0;
  bool get _christmas => _theme == 'christmas' && widget.ambient;
  String get _ceiling =>
      widget.theme != null ? widget.animationLevel : _staffLevel;
  String get _level {
    const levels = ['off', 'calm', 'interactive'];
    final cap = levels.indexOf(_ceiling);
    final local = levels.indexOf(_localLevel ?? _ceiling);
    return levels[math.max(0, math.min(cap, local))];
  }

  Future<void> _loadAtlas() async {
    if (!_christmas || _atlas != null || _atlasLoading) return;
    _atlasLoading = true;
    try {
      final atlas = await ChristmasWorldAtlas.load();
      if (!mounted) {
        atlas.dispose();
        return;
      }
      setState(() => _atlas = atlas);
      final pack = await ChristmasVoicePack.load();
      if (!mounted) return;
      _voicePack = pack;
      _applyVoicePack();
    } catch (error) {
      debugPrint('Christmas character artwork unavailable: $error');
      /* WHY: Optional artwork can never block the dashboard. */
    } finally {
      _atlasLoading = false;
    }
  }

  void _tickWorld() {
    final now = _snow.lastElapsedDuration ?? Duration.zero;
    final seconds = (now - _lastTick).inMicroseconds / 1000000;
    _lastTick = now;
    // WHY: Throttle pose updates to 30fps; scrolling and learning retain priority.
    if (seconds > 0 && _christmas) {
      _worldDelta += seconds;
      if (_worldDelta >= 1 / 30) {
        _world.advance(_worldDelta);
        _drainVoice();
        _worldDelta = 0;
      }
    }
  }

  void _applyVoicePack() {
    final pack = _voicePack;
    if (pack == null) return;
    for (final line in pack.lines.values) {
      _world.voiceDurations[line.id] = line.duration;
      _world.voiceTexts[line.id] = line.text;
    }
  }

  void _userSpeech(String text) {
    // WHY: Even with approved voices enabled by default, audio starts only
    // after a trusted character greeting, never from page load.
    _voiceUnlocked = true;
    _bell.stopVoice();
    _voiceBusy = false;
    _drainVoice();
  }

  void _drainVoice() {
    if (_voiceBusy &&
        !_world.visiblePlaces.contains(
          _world.actors.where((a) => a.id == _voiceActor).firstOrNull?.location,
        )) {
      _bell.stopVoice();
    }
    if (!_voices ||
        !_voiceUnlocked ||
        _voiceBusy ||
        _voicePack == null ||
        _approvedVoicePack != ChristmasVoicePack.version ||
        !_foreground ||
        !TickerMode.of(context) ||
        _paused ||
        _world.level == 'off') {
      return;
    }
    if (HelperSpeechCoordinator.active.value) return;
    for (final speech in _world.speeches) {
      if (speech.serial <= _lastVoiceSerial || speech.start > _world.time) {
        continue;
      }
      _lastVoiceSerial = speech.serial;
      if (speech.end <= _world.time ||
          !_world.visiblePlaces.contains(speech.actor.location)) {
        continue;
      }
      final line = _voicePack!.lines[speech.key];
      if (line == null) continue;
      _voiceBusy = true;
      _voiceActor = speech.actor.id;
      unawaited(
        _bell.playVoice(
          line.asset,
          onPosition: (position) {
            if (!mounted || _disposing) return;
            _world.setSpeaking(
              speech.actor.id,
              true,
              _reducedMotion ? 0 : line.mouthAt(position),
            );
          },
          onDone: () {
            _voiceBusy = false;
            if (mounted && !_disposing) {
              _world.setSpeaking(speech.actor.id, false);
            }
          },
        ),
      );
      break;
    }
  }

  Timer? _refresh;
  int _request = 0;
  bool _loading = false;
  String get _theme => widget.theme ?? _savedTheme;
  bool get _enabled => StudentSeasonalTheme.find(_theme) != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    HelperSpeechCoordinator.active.addListener(_helperSpeechChanged);
    _snow.addListener(_tickWorld);
    _staffLevel = widget.animationLevel;
    if (widget.theme != null) {
      _approvedVoicePack = widget.approvedVoicePack;
    }
    _loadTheme();
    // WHY: Staff activation/deactivation reaches an already open student page;
    // covered routes stay quiet and no learning/session state is modified.
    _refresh = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted && _foreground && TickerMode.of(context) && !_loading) {
        _loadTheme();
      }
    });
  }

  Future<void> _loadTheme() async {
    if (widget.theme != null || widget.session == null || widget.api == null) {
      return;
    }
    final request = ++_request;
    _loading = true;
    try {
      final preference = await widget.api!.fetchStudentSeasonalPreference(
        token: widget.session!.token,
        studentId: widget.session!.user.id,
      );
      if (!mounted || request != _request) return;
      final theme = preference.theme;
      final safeTheme = StudentSeasonalTheme.find(theme) == null
          ? 'off'
          : theme;
      if (safeTheme != _savedTheme ||
          preference.animationLevel != _staffLevel ||
          preference.voicePack != _approvedVoicePack) {
        _bell.stop();
        setState(() {
          _savedTheme = safeTheme;
          _staffLevel = preference.animationLevel;
          _approvedVoicePack = preference.voicePack;
          _message = 'Little surprises are tucked around your cards.';
        });
        _updateMotion();
        _loadAtlas();
      }
    } catch (_) {
      // WHY: A decoration lookup must never prevent missions or reports loading.
      // Initial failure stays off; later transient failures keep confirmed state.
    } finally {
      if (request == _request) _loading = false;
    }
  }

  bool get _reducedMotion =>
      MediaQuery.disableAnimationsOf(context) ||
      MediaQuery.accessibleNavigationOf(context);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateMotion();
    _loadAtlas();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (mounted) _updateMotion();
  }

  @override
  void didUpdateWidget(covariant StudentChristmasDecorations oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session?.user.id != widget.session?.user.id) {
      _world.dispose();
      _world = ChristmasWorldController(
        firstName: widget.session?.user.name ?? '',
      );
      _applyVoicePack();
      _voices = true;
      _effects = true;
      _paused = false;
      _voiceUnlocked = false;
      _lastVoiceSerial = 0;
      _approvedVoicePack = widget.theme != null
          ? widget.approvedVoicePack
          : 'off';
      _localLevel = null;
      _bell.stop();
    }
    if (oldWidget.theme != widget.theme ||
        oldWidget.session?.token != widget.session?.token ||
        oldWidget.session?.user.id != widget.session?.user.id ||
        oldWidget.api != widget.api) {
      _request++;
      _savedTheme = 'off';
      _bell.stop();
      _loadTheme();
    }
    if (widget.theme != null &&
        oldWidget.approvedVoicePack != widget.approvedVoicePack) {
      _approvedVoicePack = widget.approvedVoicePack;
      _bell.stopVoice();
    }
    _updateMotion();
    _loadAtlas();
    if (widget.xp != null) {
      _world.observeProgress(
        xp: widget.xp!,
        completed: widget.completedMissions ?? 0,
      );
    }
  }

  void _updateMotion() {
    // WHY: Optional decoration must respect both local pause and accessibility.
    final visible =
        _foreground &&
        TickerMode.of(context) &&
        !HelperSpeechCoordinator.active.value;
    // WHY: A tune must stop when another route covers its student page.
    if (!visible || _paused || _level == 'off') {
      _bell.stop();
      if (_world.speeches.isNotEmpty) {
        _lastVoiceSerial = _world.speeches.last.serial;
      }
    }
    _world.configure(
      level: _christmas ? _level : 'off',
      paused: _paused || !visible,
      reducedMotion: _reducedMotion,
    );
    if (widget.xp != null) {
      _world.observeProgress(
        xp: widget.xp!,
        completed: widget.completedMissions ?? 0,
      );
    }
    if (_enabled &&
        widget.ambient &&
        visible &&
        !_paused &&
        !_reducedMotion &&
        _level != 'off') {
      if (!_snow.isAnimating) {
        _lastTick = Duration.zero;
        _snow.repeat();
      }
    } else {
      _snow.stop();
    }
  }

  @override
  void dispose() {
    _disposing = true;
    WidgetsBinding.instance.removeObserver(this);
    HelperSpeechCoordinator.active.removeListener(_helperSpeechChanged);
    _refresh?.cancel();
    _request++;
    _snow.removeListener(_tickWorld);
    _snow.dispose();
    _world.dispose();
    _atlas?.dispose();
    _bell.dispose();
    super.dispose();
  }

  void _helperSpeechChanged() {
    if (mounted && !_disposing) {
      _bell.stop();
      _voiceBusy = false;
      _updateMotion();
    }
  }

  void _notice(String message) {
    if (!mounted) return;
    setState(() => _message = message);
    // WHY: Gifts deep down a page should be readable without scrolling to the top.
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 3),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
    );
  }

  void _play(bool melody) {
    if (!_effects) return;
    final callback = melody ? widget.onTuneTap : widget.onBellTap;
    if (callback != null) {
      callback();
      return;
    }
    // WHY: Start directly inside the tap gesture; no delayed preload/await first.
    unawaited(
      _bell.ring(melody: melody).then((played) {
        if (!played) {
          _notice(
            'Sound could not play. Check your volume and tap the bell again.',
          );
        }
      }),
    );
  }

  void _gift() {
    const messages = [
      'You bring something special to this world.',
      'Small steps still take you somewhere wonderful.',
      'Your ideas matter. Keep being curious!',
      'You can be proud of the effort you make.',
      'There is only one you, and that is a lovely thing.',
      'A fresh start can begin with one small step.',
    ];
    _notice(messages[_giftCount++ % messages.length]);
  }

  void _settings() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, refresh) => SafeArea(
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Christmas world',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    widget.session?.user.role == 'teacher'
                        ? 'Choose what feels comfortable. You can pause motion or turn sounds off.'
                        : 'Choose what feels comfortable. Your teacher sets the maximum animation level.',
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    initialValue: _level,
                    decoration: const InputDecoration(labelText: 'Animations'),
                    items: [
                      for (final level in ['off', 'calm', 'interactive'].take(
                        ['off', 'calm', 'interactive'].indexOf(_ceiling) + 1,
                      ))
                        DropdownMenuItem(
                          value: level,
                          child: Text(
                            level == 'off'
                                ? 'Off'
                                : level == 'calm'
                                ? 'Calm'
                                : 'Interactive',
                          ),
                        ),
                    ],
                    onChanged: (value) {
                      setState(() => _localLevel = value);
                      _updateMotion();
                      refresh(() {});
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Character voices'),
                    subtitle: Text(
                      _approvedVoicePack == ChristmasVoicePack.version
                          ? 'Free AI-generated recordings. Greet a character to start. No microphone.'
                          : 'An administrator can approve the free voice pack. Speech bubbles are available.',
                    ),
                    value:
                        _voices &&
                        _approvedVoicePack == ChristmasVoicePack.version,
                    onChanged:
                        // WHY: A preference can be changed while assets load;
                        // playback itself still requires the approved pack.
                        _bell.supportsVoice &&
                            _approvedVoicePack == ChristmasVoicePack.version
                        ? (value) {
                            setState(() => _voices = value);
                            if (!value) _bell.stopVoice();
                            refresh(() {});
                          }
                        : null,
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Sound effects'),
                    value: _effects,
                    onChanged: (value) {
                      setState(() => _effects = value);
                      if (!value) _bell.stop();
                      refresh(() {});
                    },
                  ),
                  const Text(
                    'Reduced-motion preferences are always respected.',
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () => Navigator.pop(sheetContext),
                    child: const Text('Done'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _header() => Container(
    key: const Key('christmas_ornaments'),
    margin: const EdgeInsets.only(bottom: 12),
    child: Row(
      children: [
        ExcludeSemantics(
          child: _SeasonalMotif(theme: _theme, kind: 1, size: 42),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                StudentSeasonalTheme.find(_theme)?.name ?? '',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              Semantics(
                liveRegion: true,
                child: Text(_message, style: const TextStyle(fontSize: 13)),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: _reducedMotion
              ? 'Reduced motion is on'
              : _paused
              ? (_theme == 'christmas'
                    ? 'Play Christmas decorations'
                    : 'Play decorations')
              : (_theme == 'christmas'
                    ? 'Pause Christmas decorations'
                    : 'Pause decorations'),
          onPressed: _reducedMotion
              ? null
              : () {
                  setState(() => _paused = !_paused);
                  _updateMotion();
                  if (_paused) _bell.stop();
                },
          icon: Icon(
            _paused || _reducedMotion
                ? Icons.play_circle_outline_rounded
                : Icons.pause_circle_outline_rounded,
          ),
        ),
        if (_christmas)
          IconButton(
            tooltip: 'Christmas world settings',
            onPressed: _settings,
            icon: const Icon(Icons.tune_rounded),
          ),
        if (_theme == 'christmas')
          IconButton(
            tooltip: 'Stop Christmas sound',
            onPressed: _bell.stop,
            icon: const Icon(Icons.volume_off_rounded),
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    // WHY: Staff must explicitly activate decoration; saved work is untouched.
    if (!_enabled) {
      return widget.builder(
        context,
        const SizedBox.shrink(),
        const SizedBox.shrink(),
      );
    }
    return _ChristmasScope(
      theme: _theme,
      motion: !_paused && !_reducedMotion && _level != 'off',
      snow: _snow,
      onPlay: _play,
      onGift: _gift,
      world: _christmas ? _world : null,
      voices: _voices,
      level: _level,
      atlas: _atlas,
      onSpeech: _userSpeech,
      child: Builder(
        builder: (context) => Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _SnowPainter(_snow, theme: _theme),
                    ),
                  ),
                ),
              ),
            ),
            widget.builder(context, _header(), const SizedBox(height: 16)),
          ],
        ),
      ),
    );
  }
}

class _ChristmasScope extends InheritedWidget {
  const _ChristmasScope({
    required super.child,
    required this.motion,
    required this.theme,
    required this.snow,
    required this.onPlay,
    required this.onGift,
    this.world,
    required this.voices,
    required this.level,
    this.atlas,
    required this.onSpeech,
  });
  final bool motion;
  final String theme;
  final Animation<double> snow;
  final ValueChanged<bool> onPlay;
  final VoidCallback onGift;
  final ChristmasWorldController? world;
  final bool voices;
  final String level;
  final ChristmasWorldAtlas? atlas;
  final ValueChanged<String> onSpeech;
  @override
  bool updateShouldNotify(_ChristmasScope oldWidget) =>
      motion != oldWidget.motion ||
      theme != oldWidget.theme ||
      voices != oldWidget.voices ||
      level != oldWidget.level ||
      atlas != oldWidget.atlas ||
      world != oldWidget.world;
}

/// A presentation lease; it never reads or writes academic records.
class HelperSceneBridge {
  HelperSceneBridge(
    this.world,
    this.theme,
    this.motion,
    this.voices,
    this.level,
  );
  final ChristmasWorldController? world;
  final String theme, level;
  final bool motion, voices;
  List<Map<String, dynamic>> enter() => world?.enterHelper() ?? const [];
  void leave() => world?.leaveHelper();
}

/// Keeps surprises and snow inside the existing card, with no outer frame.
class ChristmasScatter extends StatelessWidget {
  const ChristmasScatter({
    super.key,
    required this.child,
    required this.seed,
    this.count = 3,
    this.compact = false,
    this.label = 'Dashboard card',
  });
  final Widget child;
  final int seed;
  final int count;
  final bool compact;
  final String label;
  @override
  Widget build(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<_ChristmasScope>();
    if (scope == null) return child;
    if (compact) return _inside(scope, child);
    // WHY: The descendant panel owns its fill and width. Decorating its content
    // avoids a second frame or alternating left/right gutters around the card.
    return SoftPanelContentDecoration(
      builder: (content) => _inside(scope, content),
      child: child,
    );
  }

  Widget _inside(_ChristmasScope scope, Widget content) {
    final variant = seed.abs() % 3;
    final world = scope.world;
    final hasWorld = world != null && !compact && world.level != 'off';
    if (hasWorld) {
      return AnimatedBuilder(
        animation: world,
        builder: (context, _) => Listener(
          onPointerDown: (_) => world.holdCard(seed, true),
          onPointerUp: (_) => world.holdCard(seed, false),
          onPointerCancel: (_) => world.holdCard(seed, false),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: Stack(
              key: ValueKey('christmas_scatter_$seed'),
              children: [
                Positioned.fill(
                  child: IgnorePointer(
                    key: ValueKey('christmas_card_snow_$seed'),
                    child: ExcludeSemantics(
                      child: RepaintBoundary(
                        child: CustomPaint(
                          painter: _SnowPainter(
                            scope.snow,
                            inside: true,
                            theme: scope.theme,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(width: double.infinity, child: content),
                    TweenAnimationBuilder<double>(
                      tween: Tween(end: world.cardExtent(seed)),
                      duration: scope.motion
                          ? const Duration(milliseconds: 450)
                          : Duration.zero,
                      curve: Curves.easeInOut,
                      builder: (context, extent, child) =>
                          SizedBox(height: extent, child: child),
                      child: SizedBox(
                        child: ChristmasWorldCard(
                          world: world,
                          seed: seed,
                          label: label,
                          atlas: scope.atlas,
                          onSpeech: scope.onSpeech,
                          onObjectTap: (id, kind) {
                            world.nudgeObject(id);
                            if (kind == 'bell') scope.onPlay(seed.isOdd);
                            if (kind == 'gift') scope.onGift();
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }
    Widget ornament(int index) => _ChristmasOrnament(
      key: ValueKey('christmas_${seed}_$index'),
      kind: index,
      melody: seed.isOdd,
      rotation: (seed % 5 - 2) * .07,
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: Stack(
        key: ValueKey('christmas_scatter_$seed'),
        children: [
          Positioned.fill(
            child: IgnorePointer(
              key: ValueKey('christmas_card_snow_$seed'),
              child: ExcludeSemantics(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _SnowPainter(
                      scope.snow,
                      inside: true,
                      theme: scope.theme,
                    ),
                  ),
                ),
              ),
            ),
          ),
          // WHY: Equal horizontal insets keep content aligned for every seed.
          // Short interior bands keep ornaments off reading and action areas.
          Padding(
            padding: compact
                ? const EdgeInsets.fromLTRB(0, 58, 0, 0)
                : EdgeInsets.only(top: 58, bottom: hasWorld ? 164 : 48),
            child: SizedBox(width: double.infinity, child: content),
          ),
          Positioned(
            top: variant == 2 ? 0 : 4,
            left: variant == 1 ? null : 12,
            right: variant == 1 ? 16 : null,
            child: ornament(0),
          ),
          Positioned(
            top: variant == 2 ? 10 : 0,
            left: variant == 1 ? 24 : null,
            right: variant == 1 ? null : 24,
            child: ornament(1),
          ),
          if (hasWorld)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 160,
              child: ChristmasWorldCard(
                world: world,
                seed: seed,
                label: label,
                atlas: scope.atlas,
                onSpeech: scope.onSpeech,
              ),
            ),
          if (!compact && count >= 3)
            Positioned(
              bottom: hasWorld ? 116 : 0,
              left: variant == 1 ? null : 38 + variant * 16,
              right: variant == 1 ? 40 : null,
              child: ornament(2),
            ),
        ],
      ),
    );
  }
}

class _ChristmasOrnament extends StatefulWidget {
  const _ChristmasOrnament({
    super.key,
    required this.kind,
    required this.melody,
    required this.rotation,
  });
  final int kind;
  final bool melody;
  final double rotation;
  @override
  State<_ChristmasOrnament> createState() => _ChristmasOrnamentState();
}

class _ChristmasOrnamentState extends State<_ChristmasOrnament>
    with SingleTickerProviderStateMixin {
  late final _reaction = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 850),
  );
  bool _sparkled = false;
  _ChristmasScope get _scope =>
      context.dependOnInheritedWidgetOfExactType<_ChristmasScope>()!;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // WHY: Pause stops an in-flight reaction too, rather than just ambient snow.
    if (!_scope.motion) _reaction.stop();
  }

  @override
  void dispose() {
    _reaction.dispose();
    super.dispose();
  }

  void _tap() {
    final scope = _scope;
    if (scope.motion) {
      _reaction.forward(from: 0);
    } else {
      setState(() => _sparkled = !_sparkled);
    }
    if (widget.kind == 0 && scope.theme == 'christmas') {
      scope.onPlay(widget.melody);
    }
    if (widget.kind == 0 && scope.theme != 'christmas') scope.onGift();
    if (widget.kind == 2) scope.onGift();
  }

  @override
  Widget build(BuildContext context) {
    final scope = _scope;
    final label = scope.theme != 'christmas'
        ? '${['Sparkle', 'Explore', 'Open a surprise in'][widget.kind]} ${StudentSeasonalTheme.find(scope.theme)!.name}'
        : widget.kind == 0
        ? widget.melody
              ? 'Play Christmas tune'
              : 'Ring Christmas bell'
        : widget.kind == 1
        ? 'Make Christmas tree sparkle'
        : 'Open Christmas gift';
    return SizedBox(
      width: 48,
      height: 48,
      child: AnimatedBuilder(
        animation: _reaction,
        builder: (context, _) {
          final t = _reaction.value;
          final burst =
              (widget.kind == 1 || scope.theme != 'christmas') &&
              scope.motion &&
              t > 0 &&
              t < 1;
          return Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              if (burst)
                IgnorePointer(
                  child: ExcludeSemantics(
                    child: CustomPaint(
                      size: const Size(48, 48),
                      painter: _OrnamentBurstPainter(t),
                    ),
                  ),
                ),
              Transform.rotate(
                angle:
                    widget.rotation +
                    (scope.motion
                        ? math.sin(t * math.pi * 6) * (1 - t) * .25
                        : 0),
                // WHY: The reaction never shrinks the 48-pixel tap target.
                child: SizedBox(
                  width: 48,
                  height: 48,
                  child: IconButton(
                    tooltip: label,
                    onPressed: _tap,
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    icon: Stack(
                      alignment: Alignment.center,
                      clipBehavior: Clip.none,
                      children: [
                        _SeasonalMotif(theme: scope.theme, kind: widget.kind),
                        if (_sparkled && !scope.motion)
                          const Positioned(
                            top: -4,
                            right: -8,
                            child: Icon(
                              Icons.auto_awesome_rounded,
                              size: 18,
                              color: Color(0xFFDBAE42),
                            ),
                          ),
                        if (scope.theme == 'christmas' &&
                            widget.kind == 0 &&
                            widget.melody)
                          const Positioned(
                            right: -6,
                            bottom: -3,
                            child: Icon(
                              Icons.music_note_rounded,
                              size: 15,
                              color: Color(0xFF986309),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

// WHY: Keep all finished themes in the existing presentation layer. These are
// original vector motifs, so there are no external image requests or tracking.
class _SeasonalMotif extends StatelessWidget {
  const _SeasonalMotif({
    required this.theme,
    required this.kind,
    this.size = 29,
  });
  final String theme;
  final int kind;
  final double size;
  @override
  Widget build(BuildContext context) {
    if (theme == 'christmas' && kind == 1) {
      return CustomPaint(
        size: Size(size, size * 38 / 28),
        painter: const _ChristmasTreePainter(),
      );
    }
    if (theme == 'easter') {
      return CustomPaint(
        size: Size.square(size + 4),
        painter: _EasterMotifPainter(kind),
      );
    }
    final icons = switch (theme) {
      'winter' => [
        Icons.ac_unit_rounded,
        Icons.auto_awesome_rounded,
        Icons.redeem_rounded,
      ],
      'kindness' => [
        Icons.favorite_rounded,
        Icons.local_florist_rounded,
        Icons.redeem_rounded,
      ],
      'calm' => [
        Icons.star_rounded,
        Icons.nights_stay_rounded,
        Icons.wb_sunny_rounded,
      ],
      _ => [
        Icons.notifications_active_rounded,
        Icons.park_rounded,
        Icons.redeem_rounded,
      ],
    };
    final colors = switch (theme) {
      'winter' => const [
        Color(0xFF4394B7),
        Color(0xFF6B8DC2),
        Color(0xFF5E9B91),
      ],
      'kindness' => const [
        Color(0xFFC4567E),
        Color(0xFF9B72AD),
        Color(0xFFCB746A),
      ],
      'calm' => const [Color(0xFFBC943D), Color(0xFF7F8CBF), Color(0xFFC59B4C)],
      _ => const [Color(0xFF986309), Color(0xFF23705A), Color(0xFFB2434F)],
    };
    return Icon(icons[kind], color: colors[kind], size: size);
  }
}

class _EasterMotifPainter extends CustomPainter {
  const _EasterMotifPainter(this.kind);
  final int kind;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 48, size.height / 48);
    if (kind == 0) {
      final egg = Path()
        ..moveTo(24, 3)
        ..cubicTo(11, 3, 5, 28, 10, 38)
        ..cubicTo(15, 49, 34, 49, 39, 38)
        ..cubicTo(44, 28, 37, 3, 24, 3);
      canvas.drawPath(egg, Paint()..color = const Color(0xFFB59AD3));
      canvas.save();
      canvas.clipPath(egg);
      final stripe = Paint()
        ..color = const Color(0xFFF4D57E)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4;
      canvas.drawPath(
        Path()
          ..moveTo(6, 20)
          ..lineTo(15, 25)
          ..lineTo(24, 20)
          ..lineTo(33, 25)
          ..lineTo(42, 20),
        stripe,
      );
      canvas.drawLine(const Offset(5, 35), const Offset(44, 35), stripe);
      canvas.restore();
      canvas.drawCircle(
        const Offset(19, 12),
        2,
        Paint()..color = const Color(0xFFF9F3FB),
      );
    } else if (kind == 1) {
      final fur = Paint()..color = const Color(0xFFF1DDC5);
      canvas.drawOval(const Rect.fromLTWH(11, 1, 10, 27), fur);
      canvas.drawOval(const Rect.fromLTWH(27, 1, 10, 27), fur);
      canvas.drawOval(
        const Rect.fromLTWH(14, 5, 4, 17),
        Paint()..color = const Color(0xFFDFAABD),
      );
      canvas.drawOval(
        const Rect.fromLTWH(30, 5, 4, 17),
        Paint()..color = const Color(0xFFDFAABD),
      );
      canvas.drawOval(const Rect.fromLTWH(7, 20, 34, 27), fur);
      for (final x in [17.0, 31.0]) {
        canvas.drawCircle(
          Offset(x, 30),
          2,
          Paint()..color = const Color(0xFF4C4E67),
        );
      }
      canvas.drawCircle(
        const Offset(24, 36),
        3,
        Paint()..color = const Color(0xFFCF879A),
      );
      final smile = Paint()
        ..color = const Color(0xFF8D6970)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4;
      canvas.drawArc(
        const Rect.fromLTWH(18, 35, 12, 7),
        0,
        math.pi,
        false,
        smile,
      );
    } else {
      canvas.drawLine(
        const Offset(24, 24),
        const Offset(24, 47),
        Paint()
          ..color = const Color(0xFF6B9C76)
          ..strokeWidth = 3,
      );
      canvas.drawOval(
        const Rect.fromLTWH(8, 33, 16, 7),
        Paint()..color = const Color(0xFF87B68D),
      );
      for (var i = 0; i < 6; i++) {
        final angle = i * math.pi / 3;
        canvas.drawCircle(
          Offset(24 + math.cos(angle) * 10, 18 + math.sin(angle) * 10),
          7,
          Paint()..color = const Color(0xFFC8A1D8),
        );
      }
      canvas.drawCircle(
        const Offset(24, 18),
        7,
        Paint()..color = const Color(0xFFF3CE68),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_EasterMotifPainter oldDelegate) =>
      oldDelegate.kind != kind;
}

class _OrnamentBurstPainter extends CustomPainter {
  const _OrnamentBurstPainter(this.progress);
  final double progress;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFFDBAE42).withValues(alpha: 1 - progress);
    for (var i = 0; i < 8; i++) {
      final a = i * math.pi / 4;
      final c = Offset(
        24 + math.cos(a) * (8 + 22 * progress),
        24 + math.sin(a) * (8 + 22 * progress),
      );
      canvas.drawCircle(c, 2.5 * (1 - progress) + .8, paint);
      canvas.drawLine(
        c - const Offset(4, 0),
        c + const Offset(4, 0),
        paint..strokeWidth = 1.5,
      );
      canvas.drawLine(c - const Offset(0, 4), c + const Offset(0, 4), paint);
    }
  }

  @override
  bool shouldRepaint(_OrnamentBurstPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

class _SnowPainter extends CustomPainter {
  _SnowPainter(this.motion, {this.inside = false, this.theme = 'christmas'})
    : super(repaint: motion);
  final Animation<double> motion;
  final bool inside;
  final String theme;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFFCEE6F6).withValues(alpha: .6);
    // WHY: Sparse, slow interior flakes sit above the fill but behind content.
    // The enclosing IgnorePointer preserves every reading and action target.
    for (var i = 0; i < (inside ? 14 : 24); i++) {
      final x =
          ((i * .6180339 + math.sin(motion.value * math.pi * 2 + i) * .015) %
              1) *
          size.width;
      final y = ((i * .173 + motion.value) % 1) * size.height;
      final radius = inside ? 1.3 + i % 2 : 1.5 + i % 3;
      if (theme == 'kindness') {
        final heart = Path()
          ..moveTo(x, y + radius * 2)
          ..cubicTo(x - 6, y - 1, x - 3, y - 5, x, y - 2)
          ..cubicTo(x + 3, y - 5, x + 6, y - 1, x, y + radius * 2);
        canvas.drawPath(
          heart,
          Paint()..color = const Color(0xFFE7B4CC).withValues(alpha: .45),
        );
      } else if (theme == 'easter') {
        canvas.drawOval(
          Rect.fromCenter(center: Offset(x, y), width: 3, height: 6),
          Paint()..color = const Color(0xFFBCA5D6).withValues(alpha: .45),
        );
      } else {
        canvas.drawCircle(Offset(x, y), radius, paint);
      }
      if (i % 5 == 0 && theme != 'kindness' && theme != 'easter') {
        final stroke = Paint()
          ..color = const Color(0xFFB8D5EA)
          ..strokeWidth = 1;
        canvas.drawLine(Offset(x - 5, y), Offset(x + 5, y), stroke);
        canvas.drawLine(Offset(x, y - 5), Offset(x, y + 5), stroke);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SnowPainter oldDelegate) =>
      oldDelegate.motion != motion ||
      oldDelegate.inside != inside ||
      oldDelegate.theme != theme;
}

class _ChristmasTreePainter extends CustomPainter {
  const _ChristmasTreePainter();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 66, size.height / 88);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(29, 64, 8, 17),
        const Radius.circular(2),
      ),
      Paint()..color = const Color(0xFF906744),
    );
    for (final tier in [
      const Rect.fromLTWH(7, 39, 52, 34),
      const Rect.fromLTWH(13, 25, 40, 32),
      const Rect.fromLTWH(20, 12, 26, 29),
    ]) {
      canvas.drawPath(
        Path()
          ..moveTo(tier.center.dx, tier.top)
          ..lineTo(tier.right, tier.bottom)
          ..quadraticBezierTo(
            tier.center.dx,
            tier.bottom + 5,
            tier.left,
            tier.bottom,
          )
          ..close(),
        Paint()..color = const Color(0xFF2E7D67),
      );
    }
    final garland = Paint()
      ..color = const Color(0xFFF0D28A)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.drawPath(
      Path()
        ..moveTo(22, 29)
        ..quadraticBezierTo(33, 38, 44, 35)
        ..moveTo(17, 46)
        ..quadraticBezierTo(33, 55, 51, 52)
        ..moveTo(11, 63)
        ..quadraticBezierTo(33, 73, 56, 68),
      garland,
    );
    for (var i = 0; i < 7; i++) {
      const points = [
        Offset(29, 28),
        Offset(39, 39),
        Offset(23, 46),
        Offset(44, 52),
        Offset(20, 64),
        Offset(36, 65),
        Offset(49, 67),
      ];
      canvas.drawCircle(
        points[i],
        2.5,
        Paint()
          ..color = i.isEven
              ? const Color(0xFFE9B951)
              : const Color(0xFFC46C70),
      );
    }
    final star = Path();
    for (var i = 0; i < 10; i++) {
      final angle = -math.pi / 2 + i * math.pi / 5;
      final r = i.isEven ? 8.0 : 3.8;
      final x = 33 + math.cos(angle) * r, y = 11 + math.sin(angle) * r;
      if (i == 0) {
        star.moveTo(x, y);
      } else {
        star.lineTo(x, y);
      }
    }
    canvas.drawPath(star..close(), Paint()..color = const Color(0xFFE3B34B));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ChristmasTreePainter oldDelegate) => false;
}
