/**
 * WHAT: Per-student seasonal decoration controls for management and teachers.
 * WHY: Staff choose suitable optional effects; a month filter makes themes easy
 * to find without silently activating them or changing qualification progress.
 * HOW: Read/save through the authorized API, retain confirmed state on errors,
 * and ignore stale replies when staff switch to another learner.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments
import 'package:flutter/material.dart';
import '../../core/utils/focus_mission_api.dart';
import '../models/student_seasonal_theme.dart';
import '../../features/management/presentation/christmas_voice_studio.dart';

class StudentSeasonalThemePanel extends StatefulWidget {
  const StudentSeasonalThemePanel({
    super.key,
    required this.token,
    required this.studentId,
    this.api,
    this.allowVoiceStudio = false,
  });
  final String token;
  final String studentId;
  final FocusMissionApi? api;
  final bool allowVoiceStudio;
  @override
  State<StudentSeasonalThemePanel> createState() =>
      _StudentSeasonalThemePanelState();
}

class _StudentSeasonalThemePanelState extends State<StudentSeasonalThemePanel> {
  late final _api = widget.api ?? FocusMissionApi();
  int _request = 0;
  // WHY: Start with all finished themes visible; filtering is always optional.
  int _month = 0;
  String? _theme;
  String? _choice;
  String _level = 'calm', _levelChoice = 'calm';
  String _voice = 'off', _voiceChoice = 'off';
  String? _error;
  bool _busy = true;
  List<StudentSeasonalTheme> get _themes =>
      StudentSeasonalTheme.forMonth(_month == 0 ? null : _month);
  String? _visibleChoice(String? theme) =>
      theme == 'off' || _themes.any((t) => t.id == theme) ? theme : null;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(StudentSeasonalThemePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.studentId != widget.studentId ||
        oldWidget.token != widget.token) {
      _theme = null;
      _choice = null;
      _load();
    }
  }

  Future<void> _load() async {
    final request = ++_request;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final preference = await _api.fetchStudentSeasonalPreference(
        token: widget.token,
        studentId: widget.studentId,
      );
      if (!mounted || request != _request) return;
      setState(() {
        _theme = preference.theme;
        _choice = _visibleChoice(preference.theme);
        _level = _levelChoice = preference.animationLevel;
        _voice = _voiceChoice = preference.voicePack;
      });
    } catch (_) {
      if (mounted && request == _request) {
        setState(() => _error = 'Theme settings could not load. Please retry.');
      }
    } finally {
      if (mounted && request == _request) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (_choice == null || _busy) return;
    final request = ++_request;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final preference = await _api.saveStudentSeasonalPreference(
        token: widget.token,
        studentId: widget.studentId,
        theme: _choice!,
        animationLevel: _levelChoice,
        voicePack: widget.allowVoiceStudio ? _voiceChoice : null,
      );
      // WHY: A response for the previous student must never update this card.
      if (!mounted || request != _request) return;
      setState(() {
        _theme = preference.theme;
        _choice = _visibleChoice(preference.theme);
        _level = _levelChoice = preference.animationLevel;
        _voice = _voiceChoice = preference.voicePack;
      });
    } catch (_) {
      if (mounted && request == _request) {
        setState(() => _error = 'Theme was not saved. Please try again.');
      }
    } finally {
      if (mounted && request == _request) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    child: ExpansionTile(
      leading: const Icon(Icons.auto_awesome_outlined),
      title: const Text('Student appearance · Seasonal themes'),
      subtitle: Text(
        _theme == null
            ? 'Loading theme…'
            : 'Active: ${StudentSeasonalTheme.find(_theme!)?.name ?? 'Off'}',
      ),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      children: [
        // WHY: Leave room for the field's floating label inside the tile clip.
        const SizedBox(height: 12),
        DropdownButtonFormField<int>(
          key: const Key('seasonal_month_filter'),
          initialValue: _month,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Filter by month'),
          items: [
            const DropdownMenuItem(value: 0, child: Text('All months')),
            for (var i = 1; i <= 12; i++)
              DropdownMenuItem(
                value: i,
                child: Text(StudentSeasonalTheme.monthNames[i - 1]),
              ),
          ],
          onChanged: _busy
              ? null
              : (month) => setState(() {
                  _month = month!;
                  _choice = _visibleChoice(_theme);
                }),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          key: ValueKey('seasonal_theme_choice_$_month-$_theme-$_request'),
          initialValue: _choice,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Available theme'),
          hint: const Text('Choose a theme'),
          items: [
            const DropdownMenuItem(
              value: 'off',
              child: Text('Off · No decorations'),
            ),
            for (final theme in _themes)
              DropdownMenuItem(
                value: theme.id,
                child: Text(
                  '${theme.name} · ${theme.monthLabel}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: _busy || _theme == null
              ? null
              : (theme) => setState(() => _choice = theme),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          key: ValueKey('seasonal_animation_$_request-$_level'),
          initialValue: _levelChoice,
          decoration: const InputDecoration(labelText: 'Animation limit'),
          items: const [
            DropdownMenuItem(
              value: 'off',
              child: Text('Off · Still decorations'),
            ),
            DropdownMenuItem(
              value: 'calm',
              child: Text('Calm · Gentle movement'),
            ),
            DropdownMenuItem(
              value: 'interactive',
              child: Text('Interactive · Christmas world'),
            ),
          ],
          isExpanded: true,
          onChanged: _busy || _theme == null
              ? null
              : (value) => setState(() => _levelChoice = value!),
        ),
        const SizedBox(height: 12),
        const Text(
          'Choose a theme and apply it for this student. Month filtering is a suggestion; staff can activate any available theme. Students keep pause and sound controls.',
        ),
        const SizedBox(height: 12),
        if (widget.allowVoiceStudio && !_busy)
          ChristmasVoiceStudio(
            key: ValueKey('voice_studio_${widget.studentId}'),
            approved: _voiceChoice == 'kokoro-free-v1',
            onChanged: (value) =>
                setState(() => _voiceChoice = value ? 'kokoro-free-v1' : 'off'),
          ),
        FilledButton.icon(
          key: const Key('apply_student_theme'),
          onPressed:
              _busy ||
                  _choice == null ||
                  (_choice == _theme &&
                      _levelChoice == _level &&
                      _voiceChoice == _voice)
              ? null
              : _save,
          icon: const Icon(Icons.check_rounded),
          label: const Text('Apply theme'),
        ),
        if (_busy) const LinearProgressIndicator(),
        if (_error != null) ...[
          Text(_error!),
          TextButton(
            onPressed: _busy ? null : _load,
            child: const Text('Reload theme'),
          ),
        ],
      ],
    ),
  );
}
