/**
 * WHAT:
 * standalone_paper_screen provides dedicated teacher screens for standalone
 * Test and Exam draft authoring outside the daily mission and assessment flows.
 * WHY:
 * Mixed-format standalone papers need a separate review surface with direct PDF
 * import, typed item editing, and clean teacher/student export controls.
 * HOW:
 * Load standalone paper drafts for the selected student and subject, let the
 * teacher review and edit saved papers in the library, preview current teacher
 * and student formatting, then use the existing save and publish controls.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments

import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../../../core/utils/download_binary_file.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/constants/app_palette.dart';
import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/download_text_file.dart';
import '../../../core/utils/focus_mission_api.dart';
import '../../../shared/models/focus_mission_models.dart';
import '../../../shared/widgets/focus_scaffold.dart';
import '../../../shared/widgets/gradient_button.dart';
import '../../../shared/widgets/safe_link_text.dart';
import '../../../shared/widgets/soft_panel.dart';
import '../../../shared/widgets/question_picture.dart';
import '../models/standalone_paper_models.dart';

class StandalonePaperLibraryScreen extends StatefulWidget {
  const StandalonePaperLibraryScreen({
    super.key,
    required this.session,
    required this.student,
    this.students = const [],
    this.api,
  });

  final AuthSession session;
  final StudentSummary student;
  final List<StudentSummary> students;
  final FocusMissionApi? api;

  @override
  State<StandalonePaperLibraryScreen> createState() =>
      _StandalonePaperLibraryScreenState();
}

class _StandalonePaperLibraryScreenState
    extends State<StandalonePaperLibraryScreen> {
  late final FocusMissionApi _api;
  late StudentSummary _student;
  List<StandalonePaperDraft> _papers = const [];
  List<StandalonePaperDraft> _availablePapers = const [];
  String _sourcePaperId = '';
  String? _catalogError;
  Map<String, List<ReportUnitOption>> _unitsBySubject = {};
  String _kind = '';
  String _status = '';
  String _subjectId = '';
  String _unitId = '';
  String _paperId = '';
  bool _isLoading = true;
  bool _isAssigning = false;
  final Map<String, String> _pendingUnitIds = {};
  String? _error;
  String? _unitError;
  int _loadGeneration = 0;
  GlobalKey<_StandalonePaperScreenState> _editorKey = GlobalKey();
  final _questionsKey = GlobalKey();

  String get _preferenceKey =>
      'paper-library:${widget.session.user.id}:${_student.id}';

  int _compareUnits(StandalonePaperDraft a, StandalonePaperDraft b) =>
      (a.unitNumber ?? 2147483647).compareTo(b.unitNumber ?? 2147483647);

  List<StandalonePaperDraft> _matching(List<StandalonePaperDraft> papers) =>
      papers
          .where(
            (paper) =>
                (_kind.isEmpty || paper.paperKind == _kind) &&
                (_status.isEmpty || paper.status == _status) &&
                (_subjectId.isEmpty || paper.subject?.id == _subjectId) &&
                (_unitId.isEmpty ||
                    (_unitId == 'unassigned'
                        ? paper.unitId.isEmpty
                        : paper.unitId == _unitId)),
          )
          .toList()
        ..sort(_compareUnits);

  List<StandalonePaperDraft> get _filtered => _matching(_papers);
  List<StandalonePaperDraft> get _available => _matching(_availablePapers);

  StandalonePaperDraft? get _selectedPaper {
    for (final paper in _filtered) {
      if (paper.id == _paperId) return paper;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _api = widget.api ?? FocusMissionApi();
    _student = widget.student;
    // WHY: The teacher workspace's selected learner is authoritative on entry;
    // restore that learner's valid paper/unit choices without switching identity.
    _loadPapers(restore: true);
  }

  Future<bool> _allowChange() async =>
      !_isAssigning &&
      (await _editorKey.currentState?._allowLibraryChange() ?? true);

  Future<void> _remember() async {
    final key = _preferenceKey;
    final value = jsonEncode({
      'kind': _kind,
      'status': _status,
      'subject': _subjectId,
      'unit': _unitId,
      'paper': _paperId,
    });
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(key, value);
    } catch (_) {
      // WHY: Browsing remains available when browser storage is unavailable.
    }
  }

  void _selectValidPaper() {
    final available = _filtered;
    if (!available.any((paper) => paper.id == _paperId)) {
      _paperId = available.isEmpty ? '' : available.first.id;
      _editorKey = GlobalKey();
    }
  }

  Future<void> _loadPapers({bool restore = false}) async {
    final generation = ++_loadGeneration;
    final studentId = _student.id;
    final preferenceKey = _preferenceKey;
    setState(() {
      _isLoading = true;
      _error = null;
      _unitError = null;
      _catalogError = null;
    });
    try {
      Map<String, dynamic>? remembered;
      if (restore) {
        try {
          final saved = (await SharedPreferences.getInstance()).getString(
            preferenceKey,
          );
          if (saved != null) {
            remembered = jsonDecode(saved) as Map<String, dynamic>;
          }
        } catch (_) {
          /* WHY: An invalid local preference must not block real records. */
        }
      }
      final groups = await Future.wait([
        for (final kind in ['TEST', 'EXAM'])
          _api.fetchStandalonePapers(
            token: widget.session.token,
            studentId: studentId,
            paperKind: kind,
          ),
      ]);
      if (!mounted || generation != _loadGeneration) return;
      final papers = groups.expand((group) => group).toList()
        ..sort(
          (a, b) =>
              (b.updatedAt ?? DateTime.tryParse(b.targetDate) ?? DateTime(1970))
                  .compareTo(
                    a.updatedAt ??
                        DateTime.tryParse(a.targetDate) ??
                        DateTime(1970),
                  ),
        );
      List<StandalonePaperDraft> available = const [];
      String? catalogError;
      try {
        available = await _api.fetchReusableStandalonePapers(
          token: widget.session.token,
          studentId: studentId,
        );
      } catch (error) {
        // WHY: A catalog error must not hide this learner's existing papers.
        catalogError = 'Available subject papers could not be loaded: $error';
      }
      final units = <String, List<ReportUnitOption>>{};
      String? unitError;
      for (final subjectId in [
        ...papers,
        ...available,
      ].map((p) => p.subject?.id).whereType<String>().toSet()) {
        try {
          units[subjectId] = await _api.fetchStandalonePaperUnits(
            token: widget.session.token,
            studentId: studentId,
            subjectId: subjectId,
          );
        } catch (error) {
          unitError = 'Units could not be loaded: $error';
        }
      }
      // WHY: Late responses from a previous learner must never replace this learner's paper or results.
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _papers = papers;
        _availablePapers = available;
        _sourcePaperId = '';
        _catalogError = catalogError;
        _unitsBySubject = units;
        _unitError = unitError;
        if (remembered != null) {
          _kind = ['TEST', 'EXAM'].contains(remembered['kind'])
              ? remembered['kind'] as String
              : '';
          _status = ['draft', 'published'].contains(remembered['status'])
              ? remembered['status'] as String
              : '';
          _subjectId =
              [
                ...papers,
                ...available,
              ].any((p) => p.subject?.id == remembered!['subject'])
              ? remembered['subject'] as String
              : '';
          _unitId = remembered['unit']?.toString() ?? '';
          _paperId = remembered['paper']?.toString() ?? '';
        }
        if (_unitId != 'unassigned' &&
            !units.values.expand((v) => v).any((u) => u.id == _unitId)) {
          _unitId = '';
        }
        _selectValidPaper();
        _isLoading = false;
      });
      _remember();
    } catch (error) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _error = error.toString();
        _isLoading = false;
      });
    }
  }

  Future<void> _changeFilter(VoidCallback change) async {
    if (!await _allowChange() || !mounted) return;
    setState(() {
      change();
      _selectValidPaper();
    });
    _remember();
  }

  Future<void> _changeLearner(String? id) async {
    if (id == null || id == _student.id || !await _allowChange() || !mounted) {
      return;
    }
    final student = widget.students.firstWhere((s) => s.id == id);
    setState(() {
      _student = student;
      _papers = const [];
      _availablePapers = const [];
      _sourcePaperId = '';
      _catalogError = null;
      _unitsBySubject = {};
      _subjectId = '';
      _unitId = '';
      _paperId = '';
      _error = null;
      _editorKey = GlobalKey();
    });
    await _loadPapers(restore: true);
  }

  Future<void> _refresh() async {
    if (!await _allowChange() || !mounted) return;
    setState(() => _editorKey = GlobalKey());
    await _loadPapers();
  }

  Future<void> _reusePaper(StandalonePaperDraft source) async {
    if (source.updatedAt == null || !await _allowChange() || !mounted) return;
    setState(() => _isAssigning = true);
    try {
      final paper = await _api.reuseStandalonePaper(
        token: widget.session.token,
        paperId: source.id,
        studentId: _student.id,
        expectedUpdatedAt: source.updatedAt!,
      );
      if (!mounted) return;
      // WHY: Only a confirmed saved draft is selected. Never relabel the source
      // as this learner's paper or copy sitting/results into the editor.
      setState(() {
        _papers = [paper, ..._papers.where((p) => p.id != paper.id)];
        _kind = paper.paperKind;
        _status = 'draft';
        _subjectId = paper.subject?.id ?? '';
        _unitId = paper.unitId;
        _paperId = paper.id;
        _sourcePaperId = '';
        _editorKey = GlobalKey();
      });
      _remember();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Draft added. Set its lesson date, review and publish when ready.',
          ),
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) setState(() => _isAssigning = false);
    }
  }

  Widget _buildAvailablePapers() {
    final available = _available;
    final selected = available.where((p) => p.id == _sourcePaperId).firstOrNull;
    return SoftPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Available subject papers',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          const Text(
            'Choose a subject paper to reuse for this learner. Sorted by unit number.',
          ),
          const SizedBox(height: 12),
          if (_catalogError != null) ...[
            Text(_catalogError!),
            TextButton(
              onPressed: _isLoading || _isAssigning ? null : _refresh,
              child: const Text('Retry available papers'),
            ),
          ] else if (available.isEmpty)
            const Text(
              'No available variations match these filters. Papers become available when this learner has the subject in their timetable or active qualification plan.',
            )
          else ...[
            DropdownButtonFormField<String>(
              key: ValueKey('paper-source-${selected?.id ?? ''}'),
              initialValue: selected?.id,
              isExpanded: true,
              itemHeight: null,
              decoration: InputDecoration(
                labelText: 'Choose variation (${available.length})',
              ),
              hint: const Text('Choose a Test or Exam to reuse'),
              items: [
                for (final source in available)
                  DropdownMenuItem(
                    value: source.id,
                    child: Text(
                      '${source.unitNumber == null ? 'Unit not assigned' : 'Unit ${source.unitNumber}'} · ${source.paperKind == 'EXAM' ? 'Exam' : 'Test'} · Variation ${_availablePapers.indexOf(source) + 1} · ${source.isDraft ? 'Draft' : 'Published'} · ${source.title} · ${source.subject?.name ?? ''}',
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: _isLoading || _isAssigning
                  ? null
                  : (value) => setState(() => _sourcePaperId = value ?? ''),
            ),
            const SizedBox(height: 12),
            if (selected != null)
              Text(
                '${selected.title}\n${selected.subject?.name ?? ''} · ${selected.unitLabel}\n${selected.itemCount} questions. A separate draft will be added for ${_student.name}.',
              ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                key: const ValueKey('reuse-paper'),
                onPressed: selected == null || _isAssigning || _isLoading
                    ? null
                    : () => _reusePaper(selected),
                icon: const Icon(Icons.add_rounded),
                label: Text(
                  _isAssigning ? 'Adding draft…' : 'Add draft for this learner',
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  void _paperRemoved(String id) {
    setState(() {
      _papers = _papers.where((p) => p.id != id).toList();
      _selectValidPaper();
    });
    _remember();
  }

  void _paperChanged(StandalonePaperDraft paper) {
    if (!mounted || paper.studentId != _student.id) return;
    setState(() {
      _papers = _papers.map((p) => p.id == paper.id ? paper : p).toList();
      // WHY: Save/publish updates the selected record in place; changing status must not discard its editor.
      if (_status.isNotEmpty && _status != paper.status) _status = '';
    });
    _remember();
  }

  Future<void> _assignUnit(StandalonePaperDraft paper) async {
    final next = _pendingUnitIds[paper.id] ?? paper.unitId;
    // WHY: Unit metadata changes on this same paper must retain unsaved questions.
    // The server still validates subject ownership, stale assignments and active sittings.
    if (_isAssigning ||
        (_editorKey.currentState?._isWorking ?? true) ||
        next == paper.unitId) {
      return;
    }
    setState(() => _isAssigning = true);
    try {
      final updated = await _api.assignStandalonePaperUnit(
        token: widget.session.token,
        paperId: paper.id,
        studentId: _student.id,
        unitId: next,
        expectedUnitId: paper.unitId,
      );
      if (!mounted) return;
      setState(() {
        _papers = _papers.map((p) => p.id == updated.id ? updated : p).toList();
        _pendingUnitIds.remove(paper.id);
        if (_unitId.isNotEmpty) _unitId = next.isEmpty ? 'unassigned' : next;
      });
      _remember();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Unit assignment saved.')));
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) setState(() => _isAssigning = false);
    }
  }

  Widget _buildPaperControls(StandalonePaperDraft paper) {
    final units =
        _unitsBySubject[paper.subject?.id] ?? const <ReportUnitOption>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(paper.title, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _InfoPill(label: paper.unitLabel),
            _InfoPill(label: paper.isDraft ? 'Draft' : 'Published'),
            _InfoPill(label: '${paper.items.length} questions'),
            if (paper.subject != null) _InfoPill(label: paper.subject!.name),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            OutlinedButton.icon(
              key: ValueKey('preview-paper-${paper.id}'),
              onPressed: () => _showCopy('teacher'),
              icon: const Icon(Icons.visibility_outlined),
              label: const Text('View questions'),
            ),
            FilledButton.icon(
              key: ValueKey('manage-paper-${paper.id}'),
              onPressed: () => _showCopy(paper.isDraft ? 'edit' : 'teacher'),
              icon: const Icon(Icons.edit_note_rounded),
              label: const Text('Review paper'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          key: ValueKey('paper-assigned-unit-${paper.id}-${paper.unitId}'),
          initialValue: _pendingUnitIds[paper.id] ?? paper.unitId,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: 'Link to subject unit',
            helperText:
                'Choose an existing ${paper.subject?.name ?? "subject"} unit.',
            helperMaxLines: 3,
          ),
          items: [
            const DropdownMenuItem(value: '', child: Text('Unit not assigned')),
            if (paper.unitId.isNotEmpty &&
                !units.any((u) => u.id == paper.unitId))
              DropdownMenuItem(
                value: paper.unitId,
                enabled: false,
                child: Text(paper.unitLabel),
              ),
            for (final unit in units)
              DropdownMenuItem(value: unit.id, child: Text(_unitLabel(unit))),
          ],
          onChanged:
              _isAssigning ||
                  _unitError != null ||
                  (units.isEmpty && paper.unitId.isEmpty)
              ? null
              : (value) =>
                    setState(() => _pendingUnitIds[paper.id] = value ?? ''),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed:
              _isAssigning ||
                  _unitError != null ||
                  (_pendingUnitIds[paper.id] ?? paper.unitId) == paper.unitId
              ? null
              : () => _assignUnit(paper),
          icon: const Icon(Icons.link_rounded),
          label: Text(
            _isAssigning ? 'Saving assignment...' : 'Save unit assignment',
          ),
        ),
        Text(
          'Only this learner’s paper is linked. Saved answers, marks and attempts are preserved.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  String _unitLabel(ReportUnitOption unit) => unit.unitNumber == null
      ? unit.title
      : unit.title.toLowerCase() == 'unit ${unit.unitNumber}'
      ? unit.title
      : 'Unit ${unit.unitNumber} – ${unit.title}';

  void _showCopy(String tab) {
    _editorKey.currentState?._showLibraryCopy(tab);
    final context = _questionsKey.currentContext;
    if (context != null) {
      Scrollable.ensureVisible(
        context,
        duration: const Duration(milliseconds: 250),
      );
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) async {
      if (!didPop && await _allowChange() && context.mounted) {
        Navigator.of(context).pop();
      }
    },
    child: LearningWorkspace(child: Builder(builder: _buildWorkspace)),
  );

  Widget _buildWorkspace(BuildContext context) {
    final subjects = <String, String>{
      for (final p in [..._papers, ..._availablePapers])
        if (p.subject != null) p.subject!.id: p.subject!.name,
    };
    final units = <String, ReportUnitOption>{
      for (final entry in _unitsBySubject.entries)
        if (_subjectId.isEmpty || entry.key == _subjectId)
          for (final unit in entry.value) unit.id: unit,
    };
    final filtered = _filtered;
    final paper = _selectedPaper;
    return FocusScaffold(
      onBack: () async {
        if (await _allowChange() && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(
            MediaQuery.sizeOf(context).width < 700 ? 12 : 60,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LearningPageHeading(
                teacher: true,
                title: 'Tests & Exams',
                subtitle:
                    'Select a paper, edit the draft or preview either copy here.',
                objectiveLabel: 'Learner',
                objective: _student.name,
              ),
              LearningActivityStrip(
                label: 'Paper library',
                details: ['${_papers.length} saved papers'],
                trailing: IconButton(
                  tooltip: 'Refresh papers',
                  onPressed: _isLoading || _isAssigning ? null : _refresh,
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ),
              SoftPanel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (widget.students.length > 1) ...[
                      DropdownButtonFormField<String>(
                        key: ValueKey('paper-learner-${_student.id}'),
                        initialValue: _student.id,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Learner'),
                        items: [
                          for (final student in widget.students)
                            DropdownMenuItem(
                              value: student.id,
                              child: Text(student.name),
                            ),
                        ],
                        onChanged: _isLoading ? null : _changeLearner,
                      ),
                      const SizedBox(height: 12),
                    ],
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final entry in const {
                          '': 'All papers',
                          'TEST': 'Tests',
                          'EXAM': 'Exams',
                        }.entries)
                          ChoiceChip(
                            label: Text(entry.value),
                            selected: _kind == entry.key,
                            onSelected: (_) =>
                                _changeFilter(() => _kind = entry.key),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final entry in const {
                          '': 'All statuses',
                          'draft': 'Drafts',
                          'published': 'Published',
                        }.entries)
                          ChoiceChip(
                            label: Text(entry.value),
                            selected: _status == entry.key,
                            onSelected: (_) =>
                                _changeFilter(() => _status = entry.key),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      key: ValueKey('paper-subject-$_subjectId'),
                      initialValue: subjects.containsKey(_subjectId)
                          ? _subjectId
                          : '',
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Subject'),
                      items: [
                        const DropdownMenuItem(
                          value: '',
                          child: Text('All subjects'),
                        ),
                        for (final entry in subjects.entries)
                          DropdownMenuItem(
                            value: entry.key,
                            child: Text(entry.value),
                          ),
                      ],
                      onChanged: (value) => _changeFilter(() {
                        _subjectId = value ?? '';
                        _unitId = '';
                      }),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      key: ValueKey('paper-unit-$_unitId'),
                      initialValue:
                          _unitId == 'unassigned' || units.containsKey(_unitId)
                          ? _unitId
                          : '',
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Unit'),
                      items: [
                        const DropdownMenuItem(
                          value: '',
                          child: Text('All units'),
                        ),
                        const DropdownMenuItem(
                          value: 'unassigned',
                          child: Text('Unit not assigned'),
                        ),
                        for (final unit
                            in (units.values.toList()..sort(
                              (a, b) => (a.unitNumber ?? 2147483647).compareTo(
                                b.unitNumber ?? 2147483647,
                              ),
                            )))
                          DropdownMenuItem(
                            value: unit.id,
                            child: Text(_unitLabel(unit)),
                          ),
                      ],
                      onChanged: (value) =>
                          _changeFilter(() => _unitId = value ?? ''),
                    ),
                    if (_unitError != null) Text(_unitError!),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      key: ValueKey('paper-selection-$_paperId'),
                      initialValue: paper?.id,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Select Test or Exam',
                      ),
                      hint: const Text('No matching papers'),
                      items: [
                        for (final p in filtered)
                          DropdownMenuItem(
                            value: p.id,
                            child: Text(
                              '${p.title} · ${p.unitLabel} · ${p.paperKind == 'EXAM' ? 'Exam' : 'Test'} · ${p.isDraft ? 'Draft' : 'Published'}${p.targetDate.isEmpty ? '' : ' · ${p.targetDate}'}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: _isLoading
                          ? null
                          : (value) => _changeFilter(() {
                              if (value != null && value != _paperId) {
                                _paperId = value;
                                _editorKey = GlobalKey();
                              }
                            }),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.item),
              if (!_isLoading && _error == null) ...[
                _buildAvailablePapers(),
                const SizedBox(height: AppSpacing.item),
              ],
              if (_isLoading)
                const Center(child: CircularProgressIndicator())
              else if (_error != null)
                SoftPanel(
                  child: Column(
                    children: [
                      Text(_error!),
                      TextButton(
                        onPressed: _refresh,
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                )
              else if (paper == null)
                SoftPanel(
                  child: const Text(
                    'No Tests or Exams match the selected learner, unit and filters.',
                  ),
                )
              else ...[
                if (paper.subject case final subject?)
                  StandalonePaperScreen(
                    key: _editorKey,
                    embedded: true,
                    session: widget.session,
                    students: [_student],
                    subject: SubjectSummary(
                      id: subject.id,
                      name: subject.name,
                      icon: subject.icon,
                      color: subject.color,
                    ),
                    initialTargetDate:
                        DateTime.tryParse(paper.targetDate) ?? DateTime.now(),
                    initialSessionType: paper.sessionType,
                    paperKind: paper.paperKind,
                    initialPaperId: paper.id,
                    onReturnToLibrary: _refresh,
                    onPaperChanged: _paperChanged,
                    onPaperRemoved: _paperRemoved,
                    assignmentLabel: paper.unitLabel,
                    paperControls: _buildPaperControls(paper),
                    externalBusy: _isAssigning,
                    questionsKey: _questionsKey,
                    api: _api,
                  )
                else
                  const SoftPanel(
                    child: Text(
                      'This paper’s subject is unavailable. Refresh to load its current details.',
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class StandaloneTestScreen extends StatelessWidget {
  const StandaloneTestScreen({
    super.key,
    required this.session,
    required this.students,
    required this.subject,
    required this.initialTargetDate,
    required this.initialSessionType,
    this.api,
  });

  final AuthSession session;
  final List<StudentSummary> students;
  final SubjectSummary subject;
  final DateTime initialTargetDate;
  final String initialSessionType;
  final FocusMissionApi? api;

  @override
  Widget build(BuildContext context) {
    return StandalonePaperScreen(
      session: session,
      students: students,
      subject: subject,
      initialTargetDate: initialTargetDate,
      initialSessionType: initialSessionType,
      paperKind: 'TEST',
      api: api,
    );
  }
}

class StandaloneExamScreen extends StatelessWidget {
  const StandaloneExamScreen({
    super.key,
    required this.session,
    required this.students,
    required this.subject,
    required this.initialTargetDate,
    required this.initialSessionType,
    this.api,
  });

  final AuthSession session;
  final List<StudentSummary> students;
  final SubjectSummary subject;
  final DateTime initialTargetDate;
  final String initialSessionType;
  final FocusMissionApi? api;

  @override
  Widget build(BuildContext context) {
    return StandalonePaperScreen(
      session: session,
      students: students,
      subject: subject,
      initialTargetDate: initialTargetDate,
      initialSessionType: initialSessionType,
      paperKind: 'EXAM',
      api: api,
    );
  }
}

class StandalonePaperScreen extends StatefulWidget {
  const StandalonePaperScreen({
    super.key,
    required this.session,
    required this.students,
    required this.subject,
    required this.initialTargetDate,
    required this.initialSessionType,
    required this.paperKind,
    this.initialPaperId,
    this.embedded = false,
    this.onPaperChanged,
    this.onPaperRemoved,
    this.assignmentLabel,
    this.paperControls,
    this.externalBusy = false,
    this.questionsKey,
    this.onReturnToLibrary,
    this.api,
  });

  final AuthSession session;
  final List<StudentSummary> students;
  final SubjectSummary subject;
  final DateTime initialTargetDate;
  final String initialSessionType;
  final String paperKind;
  final String? initialPaperId;
  final bool embedded;
  final ValueChanged<StandalonePaperDraft>? onPaperChanged;
  final ValueChanged<String>? onPaperRemoved;
  final String? assignmentLabel;
  final Widget? paperControls;
  final bool externalBusy;
  final GlobalKey? questionsKey;
  final VoidCallback? onReturnToLibrary;
  final FocusMissionApi? api;

  @override
  State<StandalonePaperScreen> createState() => _StandalonePaperScreenState();
}

class _StandalonePaperScreenState extends State<StandalonePaperScreen> {
  static const List<String> _allowedSourceExtensions = [
    'pdf',
    'docx',
    'txt',
    'png',
    'jpg',
    'jpeg',
    'webp',
    'bmp',
  ];

  late final FocusMissionApi _api;
  late final TextEditingController _titleController;
  late final TextEditingController _teacherNoteController;
  late final TextEditingController _unitTextController;
  late final TextEditingController _durationController;

  final List<_StandalonePaperItemController> _itemEditors = [];
  final Map<int, _TheoryReviewController> _theoryReviewControllers =
      <int, _TheoryReviewController>{};
  final Map<String, String> _bulkPaperIdsByStudentId = <String, String>{};

  List<StandalonePaperDraft> _papers = const [];
  UploadedStandalonePaperDraft? _uploadedDraft;
  StandalonePaperImportReadiness? _importReadiness;
  StandalonePaperSessionState? _latestSession;
  String _rawUploadedSourceText = '';
  String _selectedSourceFileName = '';
  String _selectedSourceFileType = '';
  String _activePaperId = '';
  String _sessionType = 'morning';
  DateTime? _targetDate;
  bool _isLoading = true;
  bool _isSaving = false;
  bool _isDeleting = false;
  bool _isImporting = false;
  bool _isPublishing = false;
  bool _isRefreshingSession = false;
  bool _isDownloadingResult = false;
  int _sessionRequest = 0;
  bool _isResettingSession = false;
  bool _isReinstating = false;
  bool _allowExitAndResume = false;
  bool _isScoringSession = false;
  bool _bulkPublished = false;
  String? _pendingImportKind;
  String? _errorMessage;
  int _reviewIndex = 0;
  String _reviewTab = 'edit';
  String _questionFilter = '';
  String? _savedReviewSignature;
  bool _confirmingClose = false;

  String get _reviewSignature => jsonEncode({
    'title': _titleController.text,
    'note': _teacherNoteController.text,
    'unit': _unitTextController.text,
    'duration': _durationController.text,
    'date': _targetDateKey,
    'slot': _sessionType,
    'items': _itemEditors.map((editor) => editor.toItem().toJson()).toList(),
  });

  void _showLibraryCopy(String tab) => setState(() => _reviewTab = tab);

  bool get _isWorking =>
      widget.externalBusy ||
      _isLoading ||
      _isSaving ||
      _isDeleting ||
      _isImporting ||
      _isPublishing ||
      _isRefreshingSession ||
      _isReinstating ||
      _isResettingSession ||
      _isScoringSession;

  Future<bool> _allowLibraryChange() async {
    if (_confirmingClose ||
        _isLoading ||
        _isRefreshingSession ||
        _isResettingSession ||
        _isReinstating ||
        _isScoringSession ||
        _isSaving ||
        _isPublishing ||
        _isImporting ||
        _isDeleting) {
      return false;
    }
    // WHY: Copy switches share controllers. Only leaving the record can discard unsaved edits.
    if (_savedReviewSignature == null ||
        _savedReviewSignature == _reviewSignature) {
      return true;
    }
    _confirmingClose = true;
    final discard = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Leave draft review?'),
        content: const Text('Your changes have not been saved.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep editing'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Discard changes'),
          ),
        ],
      ),
    );
    _confirmingClose = false;
    return discard == true && mounted;
  }

  Future<void> _requestLibraryClose() async {
    if (await _allowLibraryChange() && mounted) {
      widget.onReturnToLibrary?.call();
    }
  }

  List<StudentSummary> get _selectedStudents => widget.students;
  StudentSummary get _primaryStudent => widget.students.first;
  bool get _isBulkMode => widget.students.length > 1;
  String get _paperKind => widget.paperKind.trim().toUpperCase();
  bool get _isExam => _paperKind == 'EXAM';
  String get _paperLabel => _isExam ? 'Exam' : 'Test';
  bool get _hasSavedDraft => _isBulkMode
      ? _bulkPaperIdsByStudentId.isNotEmpty &&
            _bulkPaperIdsByStudentId.length == _selectedStudents.length
      : _activePaperId.trim().isNotEmpty;
  String get _targetStudentLabel => _isBulkMode
      ? '${_selectedStudents.length} students'
      : _primaryStudent.name;
  String? get _sharedYearGroup {
    final labels = _selectedStudents
        .map((student) => student.yearGroup.trim())
        .where((label) => label.isNotEmpty)
        .toSet();
    return labels.length == 1 ? labels.first : null;
  }

  @override
  void initState() {
    super.initState();
    _api = widget.api ?? FocusMissionApi();
    _titleController = TextEditingController();
    _teacherNoteController = TextEditingController();
    _unitTextController = TextEditingController();
    _durationController = TextEditingController(text: '0');
    _sessionType = _normalizeStandaloneSessionType(widget.initialSessionType);
    _targetDate = _dateOnly(widget.initialTargetDate);
    _resetDraft(keepTargetDate: true);
    if (_isBulkMode) {
      _isLoading = false;
    } else {
      _loadPapers();
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _teacherNoteController.dispose();
    _unitTextController.dispose();
    _durationController.dispose();
    for (final editor in _itemEditors) {
      editor.dispose();
    }
    for (final controller in _theoryReviewControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _loadPapers() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final papers = await _api.fetchStandalonePapers(
        token: widget.session.token,
        studentId: _primaryStudent.id,
        paperKind: _paperKind,
      );

      if (!mounted) {
        return;
      }

      // WHY: A removed paper must not silently become a new blank draft.
      if (widget.onReturnToLibrary != null &&
          !papers.any((paper) => paper.id == widget.initialPaperId)) {
        throw StateError(
          'This paper is no longer available. Return to the library and refresh.',
        );
      }

      setState(() {
        _papers = papers;
        _isLoading = false;
        // WHY: Library navigation opens the selected saved paper rather than a
        // blank draft, using freshly fetched content within the existing editor.
        for (final paper in papers) {
          if (paper.id == widget.initialPaperId) {
            _applyPaper(paper);
            break;
          }
        }
      });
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

  void _resetDraft({bool keepTargetDate = false}) {
    _titleController.text = '${widget.subject.name} $_paperLabel';
    _teacherNoteController.clear();
    _unitTextController.clear();
    _durationController.text = '0';
    _activePaperId = '';
    _bulkPaperIdsByStudentId.clear();
    _bulkPublished = false;
    _uploadedDraft = null;
    _importReadiness = null;
    _latestSession = null;
    _rawUploadedSourceText = '';
    _selectedSourceFileName = '';
    _selectedSourceFileType = '';
    _sessionType = _normalizeStandaloneSessionType(widget.initialSessionType);
    if (!keepTargetDate) {
      _targetDate = _dateOnly(widget.initialTargetDate);
    }
    for (final editor in _itemEditors) {
      editor.dispose();
    }
    _itemEditors
      ..clear()
      ..add(_StandalonePaperItemController.empty('OBJECTIVE'));
    _syncTheoryReviewControllers();
  }

  void _applyPaper(StandalonePaperDraft paper, {bool clearImportState = true}) {
    _titleController.text = paper.title;
    _teacherNoteController.text = paper.teacherNote;
    _unitTextController.text = paper.sourceUnitText;
    _durationController.text = paper.durationMinutes.toString();
    _allowExitAndResume = paper.allowExitAndResume;
    _activePaperId = paper.id;
    _latestSession = null;
    _isRefreshingSession = false;
    if (clearImportState) {
      _uploadedDraft = null;
      _importReadiness = null;
    }
    _rawUploadedSourceText = paper.sourceRawText;
    _selectedSourceFileName = paper.sourceFileName;
    _selectedSourceFileType = paper.sourceFileType;
    _sessionType = _normalizeStandaloneSessionType(paper.sessionType);
    _targetDate = paper.targetDate.trim().isEmpty
        ? _dateOnly(widget.initialTargetDate)
        : _dateOnly(
            DateTime.tryParse(paper.targetDate) ?? widget.initialTargetDate,
          );
    for (final editor in _itemEditors) {
      editor.dispose();
    }
    _itemEditors
      ..clear()
      ..addAll(paper.items.map(_StandalonePaperItemController.fromItem));
    _reviewIndex = _itemEditors.isEmpty
        ? 0
        : _reviewIndex.clamp(0, _itemEditors.length - 1);
    _reviewTab = paper.isDraft ? 'edit' : 'teacher';
    _savedReviewSignature = _reviewSignature;
    if (widget.onPaperChanged != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onPaperChanged!(paper);
      });
    }
    _syncTheoryReviewControllers();
    if (_isBulkMode) {
      _latestSession = null;
    } else {
      _loadLatestSessionForPaper(paper.id);
    }
  }

  Future<void> _pickAndPopulateDraftForKind(String importKind) async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowMultiple: false,
        withData: true,
        allowedExtensions: _allowedSourceExtensions,
      );

      if (result == null || result.files.isEmpty) {
        return;
      }

      final file = result.files.single;
      final bytes = file.bytes;

      if (bytes == null || bytes.isEmpty) {
        throw Exception(
          'The selected file could not be read. Try another file or upload it again.',
        );
      }

      setState(() {
        _isImporting = true;
        _pendingImportKind = _normalizeImportKind(importKind);
        _errorMessage = null;
        _importReadiness = null;
      });

      final uploaded = await _api.uploadStandalonePaperSourceDraft(
        token: widget.session.token,
        studentId: _primaryStudent.id,
        subjectId: widget.subject.id,
        paperKind: _paperKind,
        sessionType: _sessionType,
        fileBytes: bytes,
        fileName: file.name,
        title: _titleController.text.trim(),
        targetDate: _targetDateKey,
        importKind: importKind,
      );

      if (!mounted) {
        return;
      }

      String? appendMessage;
      setState(() {
        _uploadedDraft = uploaded;
        _importReadiness = uploaded.draftReadiness;
        _rawUploadedSourceText = uploaded.extractedText;
        _selectedSourceFileName = uploaded.fileName;
        _selectedSourceFileType = uploaded.mimeType;
        if (uploaded.prefilledPaper != null) {
          appendMessage = _appendImportedPaper(
            uploaded.prefilledPaper!,
            importKind: _normalizeImportKind(importKind),
          );
        } else {
          _errorMessage = uploaded.draftReadiness.summary;
        }
      });

      if (appendMessage != null && mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(appendMessage!)));
      }
    } catch (error) {
      if (!mounted) {
        return;
      }

      setState(() {
        _errorMessage = error.toString();
      });
    } finally {
      if (mounted) {
        setState(() {
          _isImporting = false;
          _pendingImportKind = null;
        });
      }
    }
  }

  String? _appendImportedPaper(
    StandalonePaperDraft importedPaper, {
    required String importKind,
  }) {
    final importedItems = importedPaper.items;
    if (importedItems.isEmpty) {
      _errorMessage =
          'No ${_importKindLabel(importKind)} items were found to append.';
      return null;
    }

    final existingItems = _itemEditors
        .map((editor) => editor.toItem())
        .toList();
    final hasMeaningfulExistingItems = _hasMeaningfulDraftItems();
    final mergedItems = hasMeaningfulExistingItems
        ? <StandalonePaperItem>[...existingItems, ...importedItems]
        : importedItems;

    if (mergedItems.length > 60) {
      _errorMessage =
          'This $_paperLabel would grow to ${mergedItems.length} items. Standalone papers can hold up to 60 items.';
      return null;
    }

    final mergedUnitText = _mergeImportedTextSections(
      _unitTextController.text,
      importedPaper.sourceUnitText,
    );
    final mergedRawText = _mergeImportedTextSections(
      _rawUploadedSourceText,
      importedPaper.sourceRawText,
    );

    if (!hasMeaningfulExistingItems &&
        (_titleController.text.trim().isEmpty ||
            _titleController.text.trim() ==
                '${widget.subject.name} $_paperLabel')) {
      _titleController.text = importedPaper.title.trim().isEmpty
          ? '${widget.subject.name} $_paperLabel'
          : importedPaper.title;
    }

    if (_teacherNoteController.text.trim().isEmpty &&
        importedPaper.teacherNote.trim().isNotEmpty) {
      _teacherNoteController.text = importedPaper.teacherNote;
    }

    _unitTextController.text = mergedUnitText;
    _rawUploadedSourceText = mergedRawText;
    _selectedSourceFileName = _mergeImportedSourceFileNames(
      _selectedSourceFileName,
      importedPaper.sourceFileName,
    );
    _selectedSourceFileType = _mergeImportedSourceFileTypes(
      _selectedSourceFileType,
      importedPaper.sourceFileType,
    );

    for (final editor in _itemEditors) {
      editor.dispose();
    }
    _itemEditors
      ..clear()
      ..addAll(mergedItems.map(_StandalonePaperItemController.fromItem));
    _syncTheoryReviewControllers();

    _errorMessage = null;
    return '${importedItems.length} ${_importKindLabel(importKind)} item${importedItems.length == 1 ? '' : 's'} added. Total ${mergedItems.length} items.';
  }

  bool _hasMeaningfulDraftItems() {
    for (final editor in _itemEditors) {
      if (_itemEditorHasContent(editor)) {
        return true;
      }
    }
    return false;
  }

  bool _itemEditorHasContent(_StandalonePaperItemController editor) {
    if (editor.learningTextController.text.trim().isNotEmpty ||
        editor.promptController.text.trim().isNotEmpty ||
        editor.expectedAnswerController.text.trim().isNotEmpty ||
        editor.acceptedAnswersController.text.trim().isNotEmpty ||
        editor.explanationController.text.trim().isNotEmpty) {
      return true;
    }

    if (editor.itemType == 'OBJECTIVE') {
      return editor.optionControllers.any(
        (controller) => controller.text.trim().isNotEmpty,
      );
    }

    return false;
  }

  String _normalizeImportKind(String value) {
    final normalized = value.trim().toUpperCase();
    if (normalized == 'ESSAY' || normalized == 'FILL_GAP') {
      return 'FILL_GAP';
    }
    if (normalized == 'THEORY') {
      return 'THEORY';
    }
    return 'OBJECTIVE';
  }

  String _importKindLabel(String value) {
    switch (_normalizeImportKind(value)) {
      case 'THEORY':
        return 'theory';
      case 'FILL_GAP':
        return 'essay';
      default:
        return 'objective';
    }
  }

  String _mergeImportedTextSections(String existing, String incoming) {
    final current = existing.trim();
    final next = incoming.trim();

    if (current.isEmpty) {
      return next;
    }
    if (next.isEmpty || current.contains(next)) {
      return current;
    }
    if (next.contains(current)) {
      return next;
    }

    return '$current\n\n$next';
  }

  String _mergeImportedSourceFileNames(String existing, String incoming) {
    final current = existing.trim();
    final next = incoming.trim();

    if (current.isEmpty) {
      return next;
    }
    if (next.isEmpty || current == next) {
      return current;
    }

    final parts = <String>{
      ...current
          .split(' | ')
          .map((value) => value.trim())
          .where((value) => value.isNotEmpty),
    };
    parts.add(next);
    return parts.join(' | ');
  }

  String _mergeImportedSourceFileTypes(String existing, String incoming) {
    final current = existing.trim();
    final next = incoming.trim();

    if (current.isEmpty) {
      return next;
    }
    if (next.isEmpty || current == next) {
      return current;
    }

    return 'mixed';
  }

  Future<void> _pickTargetDate() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _targetDate ?? widget.initialTargetDate,
      firstDate: DateTime(2024),
      lastDate: DateTime(2032),
    );

    if (selected == null) {
      return;
    }

    setState(() => _targetDate = _dateOnly(selected));
  }

  void _addItem(String itemType) {
    setState(() {
      _itemEditors.add(_StandalonePaperItemController.empty(itemType));
      if (widget.onReturnToLibrary != null) {
        _reviewIndex = _itemEditors.length - 1;
        _reviewTab = 'edit';
      }
    });
  }

  void _removeItem(int index) {
    if (_itemEditors.length <= 1) {
      return;
    }

    setState(() {
      final removed = _itemEditors.removeAt(index);
      removed.dispose();
      _reviewIndex = _reviewIndex.clamp(0, _itemEditors.length - 1);
    });
  }

  String get _targetDateKey {
    final resolved = _targetDate ?? widget.initialTargetDate;
    final date = _dateOnly(resolved);
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '${date.year}-$month-$day';
  }

  String? _validateDraft() {
    if (_titleController.text.trim().isEmpty) {
      return 'Add a title for this $_paperLabel draft.';
    }

    if (_unitTextController.text.trim().isEmpty) {
      return 'Add Unit text or populate the draft from a structured file.';
    }

    final durationMinutes = int.tryParse(_durationController.text.trim()) ?? -1;
    if (durationMinutes < 0 || durationMinutes > 600) {
      return 'Duration must be between 0 and 600 minutes.';
    }

    if (_itemEditors.isEmpty) {
      return 'Add at least one item to this $_paperLabel.';
    }

    for (var index = 0; index < _itemEditors.length; index += 1) {
      final error = _itemEditors[index].validate(index + 1);
      if (error != null) {
        return error;
      }
    }

    return null;
  }

  Future<void> _saveDraft() async {
    final validationError = _validateDraft();
    if (validationError != null) {
      setState(() => _errorMessage = validationError);
      return;
    }

    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });

    try {
      final items = _itemEditors.map((editor) => editor.toItem()).toList();
      final durationMinutes =
          int.tryParse(_durationController.text.trim()) ?? 0;
      if (_isBulkMode) {
        final savedPaperIds = Map<String, String>.from(
          _bulkPaperIdsByStudentId,
        );
        StandalonePaperDraft? firstSavedPaper;
        for (final student in _selectedStudents) {
          final existingPaperId = (savedPaperIds[student.id] ?? '').trim();
          final saved = existingPaperId.isEmpty
              ? await _api.createStandalonePaper(
                  token: widget.session.token,
                  studentId: student.id,
                  subjectId: widget.subject.id,
                  paperKind: _paperKind,
                  sessionType: _sessionType,
                  title: _titleController.text.trim(),
                  teacherNote: _teacherNoteController.text.trim(),
                  sourceUnitText: _unitTextController.text.trim(),
                  sourceRawText: _rawUploadedSourceText.trim(),
                  sourceFileName: _selectedSourceFileName.trim(),
                  sourceFileType: _selectedSourceFileType.trim(),
                  targetDate: _targetDateKey,
                  durationMinutes: durationMinutes,
                  items: items,
                )
              : await _api.updateStandalonePaper(
                  token: widget.session.token,
                  paperId: existingPaperId,
                  sessionType: _sessionType,
                  title: _titleController.text.trim(),
                  teacherNote: _teacherNoteController.text.trim(),
                  sourceUnitText: _unitTextController.text.trim(),
                  sourceRawText: _rawUploadedSourceText.trim(),
                  sourceFileName: _selectedSourceFileName.trim(),
                  sourceFileType: _selectedSourceFileType.trim(),
                  targetDate: _targetDateKey,
                  durationMinutes: durationMinutes,
                  items: items,
                );
          savedPaperIds[student.id] = saved.id;
          firstSavedPaper ??= saved;
        }

        if (!mounted) {
          return;
        }

        setState(() {
          _bulkPaperIdsByStudentId
            ..clear()
            ..addAll(savedPaperIds);
          _bulkPublished = false;
          _activePaperId =
              firstSavedPaper?.id ?? savedPaperIds[_primaryStudent.id] ?? '';
          if (firstSavedPaper != null) {
            _applyPaper(firstSavedPaper);
          }
        });

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '$_paperLabel draft saved for ${_selectedStudents.length} students.',
            ),
          ),
        );
        return;
      }

      final saved = _activePaperId.trim().isEmpty
          ? await _api.createStandalonePaper(
              token: widget.session.token,
              studentId: _primaryStudent.id,
              subjectId: widget.subject.id,
              paperKind: _paperKind,
              sessionType: _sessionType,
              title: _titleController.text.trim(),
              teacherNote: _teacherNoteController.text.trim(),
              sourceUnitText: _unitTextController.text.trim(),
              sourceRawText: _rawUploadedSourceText.trim(),
              sourceFileName: _selectedSourceFileName.trim(),
              sourceFileType: _selectedSourceFileType.trim(),
              targetDate: _targetDateKey,
              durationMinutes: durationMinutes,
              items: items,
            )
          : await _api.updateStandalonePaper(
              token: widget.session.token,
              paperId: _activePaperId,
              sessionType: _sessionType,
              title: _titleController.text.trim(),
              teacherNote: _teacherNoteController.text.trim(),
              sourceUnitText: _unitTextController.text.trim(),
              sourceRawText: _rawUploadedSourceText.trim(),
              sourceFileName: _selectedSourceFileName.trim(),
              sourceFileType: _selectedSourceFileType.trim(),
              targetDate: _targetDateKey,
              durationMinutes: durationMinutes,
              items: items,
            );

      if (!mounted) {
        return;
      }

      final updatedPapers = <StandalonePaperDraft>[
        saved,
        ..._papers.where((paper) => paper.id != saved.id),
      ];

      setState(() {
        _papers = updatedPapers;
        _applyPaper(saved);
      });

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('$_paperLabel draft saved.')));
    } catch (error) {
      if (!mounted) {
        return;
      }

      setState(() => _errorMessage = error.toString());
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  Future<void> _deleteDraft() async {
    if ((!_hasSavedDraft && _activePaperId.trim().isEmpty) || _isDeleting) {
      return;
    }

    setState(() {
      _isDeleting = true;
      _errorMessage = null;
    });

    try {
      if (_isBulkMode) {
        for (final paperId in _bulkPaperIdsByStudentId.values) {
          if (paperId.trim().isEmpty) {
            continue;
          }
          await _api.deleteStandalonePaper(
            token: widget.session.token,
            paperId: paperId,
          );
        }

        if (!mounted) {
          return;
        }

        setState(() => _resetDraft(keepTargetDate: true));

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '$_paperLabel draft deleted for ${_selectedStudents.length} students.',
            ),
          ),
        );
        return;
      }

      final removedPaperId = _activePaperId;
      await _api.deleteStandalonePaper(
        token: widget.session.token,
        paperId: removedPaperId,
      );

      if (!mounted) {
        return;
      }

      setState(() {
        _papers = _papers
            .where((paper) => paper.id != _activePaperId)
            .toList(growable: false);
        _resetDraft(keepTargetDate: true);
      });

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('$_paperLabel draft deleted.')));
      widget.onPaperRemoved?.call(removedPaperId);
    } catch (error) {
      if (!mounted) {
        return;
      }

      setState(() => _errorMessage = error.toString());
    } finally {
      if (mounted) {
        setState(() => _isDeleting = false);
      }
    }
  }

  Future<void> _publishDraft() async {
    // WHY: Publishing is explicit and must refer to the saved reviewed draft.
    if (widget.onReturnToLibrary != null &&
        _savedReviewSignature != null &&
        _savedReviewSignature != _reviewSignature) {
      setState(
        () => _errorMessage = 'Save the draft before publishing your changes.',
      );
      return;
    }
    if ((!_hasSavedDraft && _activePaperId.trim().isEmpty) || _isPublishing) {
      return;
    }

    setState(() {
      _isPublishing = true;
      _errorMessage = null;
    });

    try {
      if (_isBulkMode) {
        for (final paperId in _bulkPaperIdsByStudentId.values) {
          if (paperId.trim().isEmpty) {
            continue;
          }
          await _api.publishStandalonePaper(
            token: widget.session.token,
            paperId: paperId,
          );
        }

        if (!mounted) {
          return;
        }

        setState(() => _bulkPublished = true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '$_paperLabel published for ${_selectedStudents.length} students in ${_sessionTypeLabel(_sessionType)}.',
            ),
          ),
        );
        return;
      }

      final paper = await _api.publishStandalonePaper(
        token: widget.session.token,
        paperId: _activePaperId,
      );

      if (!mounted) {
        return;
      }

      setState(() {
        _papers = <StandalonePaperDraft>[
          paper,
          ..._papers.where((entry) => entry.id != paper.id),
        ];
        _applyPaper(paper);
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '$_paperLabel published for ${_sessionTypeLabel(_sessionType)}.',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _errorMessage = error.toString());
    } finally {
      if (mounted) {
        setState(() => _isPublishing = false);
      }
    }
  }

  Future<void> _unpublishDraft() async {
    if ((!_hasSavedDraft && _activePaperId.trim().isEmpty) || _isPublishing) {
      return;
    }

    setState(() {
      _isPublishing = true;
      _errorMessage = null;
    });

    try {
      if (_isBulkMode) {
        for (final paperId in _bulkPaperIdsByStudentId.values) {
          if (paperId.trim().isEmpty) {
            continue;
          }
          await _api.unpublishStandalonePaper(
            token: widget.session.token,
            paperId: paperId,
          );
        }

        if (!mounted) {
          return;
        }

        setState(() => _bulkPublished = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '$_paperLabel moved back to draft mode for ${_selectedStudents.length} students.',
            ),
          ),
        );
        return;
      }

      final paper = await _api.unpublishStandalonePaper(
        token: widget.session.token,
        paperId: _activePaperId,
      );

      if (!mounted) {
        return;
      }

      setState(() {
        _papers = <StandalonePaperDraft>[
          paper,
          ..._papers.where((entry) => entry.id != paper.id),
        ];
        _applyPaper(paper);
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$_paperLabel moved back to draft mode.')),
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _errorMessage = error.toString());
    } finally {
      if (mounted) {
        setState(() => _isPublishing = false);
      }
    }
  }

  Future<void> _loadLatestSessionForPaper(
    String paperId, {
    bool showBusy = false,
  }) async {
    final request = ++_sessionRequest;
    final normalizedPaperId = paperId.trim();
    if (normalizedPaperId.isEmpty) {
      if (mounted) {
        setState(() {
          _latestSession = null;
          _isRefreshingSession = false;
        });
      }
      _syncTheoryReviewControllers();
      return;
    }

    if (mounted) {
      setState(() => _isRefreshingSession = true);
    }

    try {
      final session = await _api.fetchLatestStandalonePaperSession(
        token: widget.session.token,
        paperId: normalizedPaperId,
      );

      if (!mounted ||
          request != _sessionRequest ||
          _activePaperId != normalizedPaperId) {
        return;
      }

      setState(() {
        _latestSession = session?.paperId == normalizedPaperId ? session : null;
      });
      _syncTheoryReviewControllers();
    } catch (error) {
      if (!mounted ||
          request != _sessionRequest ||
          _activePaperId != normalizedPaperId) {
        return;
      }
      setState(() => _errorMessage = error.toString());
    } finally {
      if (mounted &&
          request == _sessionRequest &&
          _activePaperId == normalizedPaperId) {
        setState(() => _isRefreshingSession = false);
      }
    }
  }

  void _syncTheoryReviewControllers() {
    final session = _latestSession;
    final relevantIndexes = <int>{};
    for (final response
        in session?.responses ?? const <StandalonePaperSessionResponse>[]) {
      if (response.itemType.trim().toUpperCase() != 'THEORY') {
        continue;
      }
      relevantIndexes.add(response.itemIndex);
      _theoryReviewControllers.putIfAbsent(
        response.itemIndex,
        () => _TheoryReviewController(
          scoreText: response.teacherScorePercent?.toString() ?? '',
          feedbackText: response.teacherFeedback,
        ),
      );
      final controller = _theoryReviewControllers[response.itemIndex]!;
      final expectedScore = response.teacherScorePercent?.toString() ?? '';
      if (controller.scoreController.text.trim() != expectedScore) {
        controller.scoreController.text = expectedScore;
      }
      if (controller.feedbackController.text.trim() !=
          response.teacherFeedback.trim()) {
        controller.feedbackController.text = response.teacherFeedback.trim();
      }
    }

    final staleIndexes = _theoryReviewControllers.keys
        .where((index) => !relevantIndexes.contains(index))
        .toList(growable: false);
    for (final index in staleIndexes) {
      _theoryReviewControllers.remove(index)?.dispose();
    }
  }

  Future<void> _downloadStudentResult({
    bool progress = false,
    bool blank = false,
  }) async {
    final sitting = _latestSession;
    final paperId = _activePaperId;
    if ((!blank && (sitting == null || sitting.paperId != paperId)) ||
        _isDownloadingResult) {
      return;
    }
    setState(() => _isDownloadingResult = true);
    try {
      final bytes = await _api.downloadStandaloneStudentResult(
        token: widget.session.token,
        studentId: _primaryStudent.id,
        paperId: paperId,
        sessionId: sitting?.id ?? '',
        progress: progress,
        blank: blank,
      );
      // WHY: A completed request for a previous selection must not download silently.
      if (!mounted ||
          _activePaperId != paperId ||
          _latestSession?.id != sitting?.id) {
        return;
      }
      final name =
          '${blank
                  ? 'blank'
                  : progress
                  ? 'progress'
                  : 'result'}-${_primaryStudent.name}-${_titleController.text}-attempt-${sitting?.attemptNumber ?? 'not-started'}-${sitting?.id ?? paperId}'
              .replaceAll(RegExp(r'[^a-zA-Z0-9_-]+'), '-');
      if (kIsWeb) {
        await downloadBinaryFile(
          fileName: '$name.pdf',
          bytes: Uint8List.fromList(bytes),
          mimeType: 'application/pdf',
        );
      } else {
        await FilePicker.platform.saveFile(
          dialogTitle: 'Save student result',
          fileName: '$name.pdf',
          type: FileType.custom,
          allowedExtensions: ['pdf'],
          bytes: Uint8List.fromList(bytes),
        );
      }
    } catch (error) {
      if (mounted && _activePaperId == paperId) {
        setState(() => _errorMessage = error.toString());
      }
    } finally {
      if (mounted) setState(() => _isDownloadingResult = false);
    }
  }

  Future<void> _refreshLatestSession() async {
    await _loadLatestSessionForPaper(_activePaperId, showBusy: true);
  }

  Future<void> _setExitAndResume(bool allowed) async {
    if (_isWorking || _activePaperId.isEmpty) return;
    setState(() => _isReinstating = true);
    try {
      final paper = await _api.setStandalonePaperExitAndResume(
        token: widget.session.token,
        paperId: _activePaperId,
        allowExitAndResume: allowed,
      );
      if (!mounted) return;
      setState(() => _allowExitAndResume = paper.allowExitAndResume);
    } catch (error) {
      if (mounted) setState(() => _errorMessage = error.toString());
    } finally {
      if (mounted) setState(() => _isReinstating = false);
    }
  }

  Future<void> _reinstatePaper() async {
    if (_isReinstating || _activePaperId.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Reinstate / resume ${_paperLabel.toLowerCase()}'),
        content: const Text(
          'Keep this paper available until you unpublish it. Saved answers are kept and timed papers get a fresh timer when the student returns. Completed results stay on record in a previous attempt.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Reinstate / resume'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _isReinstating = true);
    try {
      await _api.reinstateStandalonePaper(
        token: widget.session.token,
        paperId: _activePaperId,
      );
      await _refreshLatestSession();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Paper reinstated. The student can resume from their dashboard.',
          ),
        ),
      );
    } catch (error) {
      if (mounted) setState(() => _errorMessage = error.toString());
    } finally {
      if (mounted) setState(() => _isReinstating = false);
    }
  }

  Future<void> _resetLatestSession() async {
    final session = _latestSession;
    if (session == null || session.id.trim().isEmpty || _isResettingSession) {
      return;
    }

    setState(() {
      _isResettingSession = true;
      _errorMessage = null;
    });

    try {
      final resetSession = await _api.resetStandalonePaperSession(
        token: widget.session.token,
        sessionId: session.id,
      );

      if (!mounted) {
        return;
      }

      setState(() {
        _latestSession = resetSession;
      });
      _syncTheoryReviewControllers();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Student sitting reset for another try.')),
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _errorMessage = error.toString());
    } finally {
      if (mounted) {
        setState(() => _isResettingSession = false);
      }
    }
  }

  Future<void> _scoreLatestSession() async {
    final session = _latestSession;
    if (session == null || _isScoringSession) {
      return;
    }

    final reviews = <Map<String, dynamic>>[];
    for (final response in session.responses) {
      if (response.itemType.trim().toUpperCase() != 'THEORY') {
        continue;
      }
      final controller = _theoryReviewControllers[response.itemIndex];
      final rawScore = controller?.scoreController.text.trim() ?? '';
      final parsedScore = int.tryParse(rawScore);
      if (parsedScore == null || parsedScore < 0 || parsedScore > 100) {
        setState(() {
          _errorMessage =
              'Each theory response needs a score between 0 and 100 before review can be saved.';
        });
        return;
      }
      reviews.add({
        'itemIndex': response.itemIndex,
        'scorePercent': parsedScore,
        'feedback': controller?.feedbackController.text.trim() ?? '',
      });
    }

    if (reviews.isEmpty) {
      setState(() {
        _errorMessage =
            'No theory responses are waiting for review in this $_paperLabel.';
      });
      return;
    }

    setState(() {
      _isScoringSession = true;
      _errorMessage = null;
    });

    try {
      final reviewed = await _api.scoreStandalonePaperSession(
        token: widget.session.token,
        sessionId: session.id,
        reviews: reviews,
      );

      if (!mounted) {
        return;
      }

      setState(() {
        _latestSession = reviewed;
      });
      _syncTheoryReviewControllers();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Theory review saved.')));
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _errorMessage = error.toString());
    } finally {
      if (mounted) {
        setState(() => _isScoringSession = false);
      }
    }
  }

  Future<void> _downloadCopy({required bool includeAnswers}) async {
    final validationError = _validateDraft();
    if (validationError != null) {
      setState(() => _errorMessage = validationError);
      return;
    }

    final fileName = _buildFileName(includeAnswers: includeAnswers);
    final html = _buildHtmlExport(includeAnswers: includeAnswers);
    final downloaded = await downloadTextFile(
      fileName: fileName,
      mimeType: 'text/html;charset=utf-8',
      content: html,
    );

    if (!mounted) {
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          downloaded
              ? '${includeAnswers ? 'Teacher' : 'Student'} copy downloaded.'
              : 'Downloads are not available on this device.',
        ),
      ),
    );
  }

  String _buildFileName({required bool includeAnswers}) {
    final studentSlug = _sanitizeFileNameSegment(
      _isBulkMode
          ? (_sharedYearGroup?.replaceAll(' ', '_') ??
                '${_selectedStudents.length}_students')
          : _primaryStudent.name,
    );
    final subjectSlug = _sanitizeFileNameSegment(widget.subject.name);
    final kindSlug = _sanitizeFileNameSegment(_paperLabel);
    final dateSlug = _sanitizeFileNameSegment(_targetDateKey);
    final audienceSlug = includeAnswers ? 'teacher-copy' : 'student-copy';
    return '${studentSlug}_${subjectSlug}_${kindSlug}_${dateSlug}_$audienceSlug.html';
  }

  String _buildHtmlExport({required bool includeAnswers}) {
    final audienceLabel = includeAnswers ? 'Teacher Copy' : 'Student Copy';
    final buffer = StringBuffer()
      ..writeln('<!DOCTYPE html>')
      ..writeln('<html lang="en">')
      ..writeln('<head>')
      ..writeln('<meta charset="utf-8" />')
      ..writeln(
        '<meta name="viewport" content="width=device-width, initial-scale=1" />',
      )
      ..writeln(
        '<title>${_escapeHtml(_titleController.text.trim())} · $audienceLabel</title>',
      )
      ..writeln('<style>${_buildExportStyles()}</style>')
      ..writeln('</head>')
      ..writeln('<body>')
      ..writeln('<main class="page">')
      ..writeln('<section class="hero">')
      ..writeln('<span class="copy-chip">${_escapeHtml(audienceLabel)}</span>')
      ..writeln('<h1>${_escapeHtml(_titleController.text.trim())}</h1>')
      ..writeln(
        '<p class="hero-summary">${_escapeHtml(includeAnswers ? 'Teacher-ready standalone $_paperLabel draft with answer keys.' : 'Student-ready standalone $_paperLabel copy without answers.')}</p>',
      )
      ..writeln('<div class="pill-row">')
      ..writeln(
        '<span class="soft-pill">${_escapeHtml(_targetStudentLabel)}</span>',
      )
      ..writeln(
        '<span class="soft-pill">${_escapeHtml(widget.subject.name)}</span>',
      )
      ..writeln('<span class="soft-pill">${_escapeHtml(_paperLabel)}</span>')
      ..writeln('<span class="soft-pill">${_escapeHtml(_targetDateKey)}</span>')
      ..writeln(
        '<span class="soft-pill">${_escapeHtml('${_itemEditors.length} items')}</span>',
      )
      ..writeln('</div>');

    if (_sharedYearGroup != null) {
      buffer.writeln(
        '<div class="pill-row"><span class="soft-pill">${_escapeHtml(_sharedYearGroup!)}</span></div>',
      );
    }

    buffer.writeln('</section>');

    if (_isBulkMode) {
      buffer
        ..writeln('<section class="section-card">')
        ..writeln('<h2>Assigned Students</h2>')
        ..writeln('<div class="pill-row">');
      for (final student in _selectedStudents) {
        final label = student.yearGroup.trim().isEmpty
            ? student.name
            : '${student.name} · ${student.yearGroup.trim()}';
        buffer.writeln('<span class="soft-pill">${_escapeHtml(label)}</span>');
      }
      buffer
        ..writeln('</div>')
        ..writeln('</section>');
    }

    if (_teacherNoteController.text.trim().isNotEmpty && includeAnswers) {
      buffer
        ..writeln('<section class="section-card">')
        ..writeln('<h2>Teacher Note</h2>')
        ..writeln(_buildRichTextHtml(_teacherNoteController.text.trim()))
        ..writeln('</section>');
    }

    if (_unitTextController.text.trim().isNotEmpty) {
      buffer
        ..writeln('<section class="section-card">')
        ..writeln('<h2>Unit Text</h2>')
        ..writeln(
          '<p class="section-kicker">Reviewed unit text saved with this standalone $_paperLabel.</p>',
        )
        ..writeln(_buildRichTextHtml(_unitTextController.text.trim()))
        ..writeln('</section>');
    }

    buffer
      ..writeln('<section class="section-card">')
      ..writeln('<h2>${_escapeHtml(_paperLabel)} Items</h2>')
      ..writeln('</section>');

    for (var index = 0; index < _itemEditors.length; index += 1) {
      final item = _itemEditors[index].toItem();
      buffer
        ..writeln('<section class="section-card">')
        ..writeln('<div class="question-top">')
        ..writeln(
          '<span class="question-pill">Item ${index + 1}</span><span class="copy-pill">${_escapeHtml(item.itemType.replaceAll('_', ' '))}</span>',
        )
        ..writeln('</div>');
      if (item.imageDataUrl.isNotEmpty) {
        buffer.writeln(
          '<img src="${_escapeHtml(item.imageDataUrl)}" alt="${_escapeHtml(item.imageDescription)}" style="max-width:100%;height:auto" />',
        );
      }
      if (item.learningText.trim().isNotEmpty) {
        buffer
          ..writeln('<div class="field-label">Learn First</div>')
          ..writeln(_buildRichTextHtml(item.learningText.trim()));
      }
      buffer
        ..writeln('<div class="field-label">Prompt</div>')
        ..writeln(_buildRichTextHtml(item.prompt.trim()));

      if (item.itemType == 'OBJECTIVE') {
        buffer
          ..writeln('<div class="field-label">Options</div>')
          ..writeln('<ul class="option-list">');
        for (
          var optionIndex = 0;
          optionIndex < item.options.length;
          optionIndex += 1
        ) {
          final label = String.fromCharCode(65 + optionIndex);
          final isCorrect = includeAnswers && item.correctIndex == optionIndex;
          buffer.writeln(
            '<li class="option-row ${isCorrect ? 'correct-option' : ''}"><span class="option-badge">$label</span><span>${_escapeHtml(item.options[optionIndex])}</span></li>',
          );
        }
        buffer.writeln('</ul>');
        if (includeAnswers) {
          final correctLabel = String.fromCharCode(
            65 + item.correctIndex.clamp(0, 3),
          );
          final correctAnswer = item.options[item.correctIndex.clamp(0, 3)];
          buffer
            ..writeln('<div class="answer-card">')
            ..writeln(
              '<p class="answer-inline"><strong>Correct Answer:</strong> ${_escapeHtml('$correctLabel) $correctAnswer')}</p>',
            );
          if (item.explanation.trim().isNotEmpty) {
            buffer
              ..writeln('<div class="field-label">Explanation</div>')
              ..writeln(_buildRichTextHtml(item.explanation.trim()));
          }
          buffer.writeln('</div>');
        }
      } else if (item.itemType == 'FILL_GAP') {
        if (item.options.length == 4) {
          buffer.writeln(
            '<div class="field-label">Multiple-choice support</div><ol type="A">',
          );
          for (final option in item.options) {
            buffer.writeln('<li>${_buildRichTextHtml(option)}</li>');
          }
          buffer.writeln('</ol>');
        }

        if (includeAnswers) {
          buffer
            ..writeln('<div class="answer-card">')
            ..writeln(
              '<p class="answer-inline"><strong>Expected Answer:</strong> ${_escapeHtml(item.expectedAnswer.trim())}</p>',
            );
          if (item.acceptedAnswers.isNotEmpty) {
            buffer.writeln(
              '<p class="answer-inline"><strong>Accepted Answers:</strong> ${_escapeHtml(item.acceptedAnswers.join(', '))}</p>',
            );
          }
          if (item.explanation.trim().isNotEmpty) {
            buffer
              ..writeln('<div class="field-label">Explanation</div>')
              ..writeln(_buildRichTextHtml(item.explanation.trim()));
          }
          buffer.writeln('</div>');
        }
      } else {
        buffer.writeln(
          '<div class="pill-row"><span class="soft-pill">Minimum Words: ${_escapeHtml('${item.minWordCount}')}</span></div>',
        );
        if (includeAnswers) {
          buffer
            ..writeln('<div class="answer-card">')
            ..writeln('<div class="field-label">Expected Answer</div>')
            ..writeln(_buildRichTextHtml(item.expectedAnswer.trim()));
          if (item.explanation.trim().isNotEmpty) {
            buffer
              ..writeln('<div class="field-label">Teacher Guidance</div>')
              ..writeln(_buildRichTextHtml(item.explanation.trim()));
          }
          buffer.writeln('</div>');
        }
      }
      buffer.writeln('</section>');
    }

    buffer
      ..writeln('</main>')
      ..writeln('</body>')
      ..writeln('</html>');

    return buffer.toString();
  }

  Widget _buildReviewNavigation(
    BuildContext context, {
    required bool isPublished,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Question types', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final entry in const {
              '': 'All Questions',
              'OBJECTIVE': 'Multiple choice',
              'WRITTEN': 'Essay / Written',
            }.entries)
              ChoiceChip(
                key: ValueKey('review-type-${entry.key}'),
                label: Text(entry.value),
                selected: _questionFilter == entry.key,
                // WHY: Navigate existing controllers without converting the
                // paper's questions or discarding unsaved teacher edits.
                onSelected: (_) => setState(() {
                  _questionFilter = entry.key;
                  final first = _itemEditors.indexWhere(
                    (editor) => _matchesQuestionFilter(editor),
                  );
                  if (first >= 0 &&
                      (_itemEditors.isEmpty ||
                          !_matchesQuestionFilter(
                            _itemEditors[_reviewIndex],
                          ))) {
                    _reviewIndex = first;
                  }
                }),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          _itemEditors.isEmpty
              ? 'No questions saved in this paper'
              : 'Question ${_reviewIndex + 1} of ${_itemEditors.length}',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (index, editor) in _itemEditors.indexed)
              if (_matchesQuestionFilter(editor))
                ChoiceChip(
                  key: ValueKey('review-question-$index'),
                  label: Text('${index + 1}'),
                  selected: index == _reviewIndex,
                  tooltip: 'Question ${index + 1} · ${editor.itemType}',
                  onSelected: (_) => setState(() => _reviewIndex = index),
                ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            if (!isPublished)
              FilledButton.icon(
                onPressed: _isSaving || _isLoading ? null : _saveDraft,
                icon: const Icon(Icons.save_outlined),
                label: Text(
                  _isSaving ? 'Saving draft...' : 'Save $_paperLabel draft',
                ),
              ),
            if (isPublished)
              FilledButton(
                onPressed: _isPublishing ? null : _unpublishDraft,
                child: Text('Unpublish $_paperLabel to edit'),
              ),
            if (!widget.embedded)
              TextButton(
                onPressed: _requestLibraryClose,
                child: const Text('Back to papers'),
              ),
          ],
        ),
      ],
    );
  }

  bool _matchesQuestionFilter(_StandalonePaperItemController editor) =>
      _questionFilter.isEmpty ||
      (_questionFilter == 'WRITTEN'
          ? editor.itemType != 'OBJECTIVE'
          : editor.itemType == 'OBJECTIVE');

  Widget _buildCopyControls() => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final entry in const {
        'edit': 'Edit draft',
        'teacher': 'Teacher copy',
        'student': 'Student copy',
      }.entries)
        ChoiceChip(
          key: ValueKey('paper-copy-${entry.key}'),
          label: Text(entry.value),
          selected: _reviewTab == entry.key,
          onSelected: (_) => setState(() => _reviewTab = entry.key),
        ),
    ],
  );

  Widget _buildLiveQuestionPreview(
    BuildContext context, {
    required bool teacher,
  }) {
    // WHY: Preview the current controllers, including unsaved edits, without
    // starting a student sitting or exposing teacher answer keys in student view.
    if (_itemEditors.isEmpty) {
      return const Text('No questions saved in this paper.');
    }
    final item = _itemEditors[_reviewIndex].toItem();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_unitTextController.text.trim().isNotEmpty)
          ExpansionTile(
            title: const Text('Unit text'),
            children: [SelectableText(_unitTextController.text)],
          ),
        LearningActivityStrip(
          label: 'Question ${_reviewIndex + 1}',
          details: [
            item.itemType == 'OBJECTIVE'
                ? 'Multiple choice'
                : item.itemType == 'THEORY'
                ? 'Written answer'
                : 'Fill the gap',
            teacher ? 'Teacher copy' : 'Student copy',
            ?widget.assignmentLabel,
          ],
        ),
        if (item.learningText.isNotEmpty) ...[
          SoftPanel(
            colors: [LearningColors.cream(context)],
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Learn First',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                SafeLinkText(item.learningText),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        QuestionPicture(
          dataUrl: item.imageDataUrl,
          description: item.imageDescription,
        ),
        SafeLinkText(
          item.prompt,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 12),
        if (item.options.isNotEmpty)
          for (final (index, option) in item.options.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SoftPanel(
                padding: const EdgeInsets.all(16),
                child: SafeLinkText(
                  '${String.fromCharCode(65 + index)}) $option',
                ),
              ),
            ),
        if (item.itemType != 'OBJECTIVE') ...[
          SoftPanel(
            child: Text(
              item.itemType == 'THEORY'
                  ? 'Student writes their answer here.'
                  : 'Student fills the gap here.',
            ),
          ),
          if (item.minWordCount > 0) Text('Minimum ${item.minWordCount} words'),
        ],
        if (teacher) ...[
          const SizedBox(height: 12),
          Text(
            'Answer & marking notes',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (item.itemType == 'OBJECTIVE' &&
              item.correctIndex >= 0 &&
              item.correctIndex < item.options.length)
            SafeLinkText(
              'Correct answer: ${String.fromCharCode(65 + item.correctIndex)}) ${item.options[item.correctIndex]}',
            ),
          if (item.expectedAnswer.isNotEmpty)
            SafeLinkText('Expected answer: ${item.expectedAnswer}'),
          if (item.acceptedAnswers.isNotEmpty)
            SafeLinkText(
              'Accepted answers: ${item.acceptedAnswers.join('; ')}',
            ),
          if (item.explanation.isNotEmpty) SafeLinkText(item.explanation),
        ],
      ],
    );
  }

  Widget _buildPaperItems(
    BuildContext context, {
    required bool isPublished,
    Widget? paperSetup,
  }) {
    final questions = SoftPanel(
      colors: const [Color(0xFFF7FBFF), Color(0xFFE7F2FF)],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Paper items',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              PopupMenuButton<String>(
                // WHY: Published question content stays protected until the
                // existing server-owned unpublish operation succeeds.
                enabled: widget.onReturnToLibrary == null || !isPublished,
                onSelected: _addItem,
                itemBuilder: (context) => const [
                  PopupMenuItem(
                    value: 'OBJECTIVE',
                    child: Text('Add objective'),
                  ),
                  PopupMenuItem(value: 'FILL_GAP', child: Text('Add fill gap')),
                  PopupMenuItem(value: 'THEORY', child: Text('Add theory')),
                ],
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.add_circle_outline_rounded, size: 18),
                      SizedBox(width: 6),
                      Text('Add item'),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Mix objective, fill gap, and theory items in one standalone $_paperLabel.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: LearningColors.muted(context),
            ),
          ),
          const SizedBox(height: AppSpacing.item),
          if (!_itemEditors.any(_matchesQuestionFilter))
            const Text('No questions match this question type.'),
          if (widget.onReturnToLibrary != null &&
              _reviewTab != 'edit' &&
              _itemEditors.any(_matchesQuestionFilter))
            _buildLiveQuestionPreview(
              context,
              teacher: _reviewTab == 'teacher',
            ),
          if (widget.onReturnToLibrary != null &&
              _reviewTab == 'edit' &&
              isPublished)
            Text(
              'Unpublish this paper before editing its questions. Picture updates are still available.',
            ),
          if ((widget.onReturnToLibrary == null || _reviewTab == 'edit') &&
              _itemEditors.any(_matchesQuestionFilter))
            ..._itemEditors
                .asMap()
                .entries
                .where(
                  (entry) =>
                      widget.onReturnToLibrary == null ||
                      entry.key == _reviewIndex,
                )
                .map(
                  (entry) => Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.item),
                    child: _StandalonePaperItemCard(
                      key: ObjectKey(entry.value),
                      readOnlyContent:
                          widget.onReturnToLibrary != null && isPublished,
                      index: entry.key,
                      editor: entry.value,
                      onSavePicture: isPublished && !_isBulkMode
                          ? () async {
                              try {
                                final updatedPaper = await _api
                                    .updateStandalonePaperImage(
                                      token: widget.session.token,
                                      paperId: _activePaperId,
                                      itemIndex: entry.key,
                                      imageDataUrl: entry.value.imageDataUrl,
                                      imageDescription:
                                          entry.value.imageDescription,
                                    );
                                if (!context.mounted) return;
                                setState(() {
                                  // WHY: Saving a published picture updates only
                                  // its baseline; unrelated unsaved edits still
                                  // require the leave-review confirmation.
                                  if (widget.onReturnToLibrary != null &&
                                      _savedReviewSignature != null) {
                                    final baseline =
                                        jsonDecode(_savedReviewSignature!)
                                            as Map<String, dynamic>;
                                    final savedItem =
                                        updatedPaper.items[entry.key];
                                    final item =
                                        (baseline['items'] as List)[entry.key]
                                            as Map<String, dynamic>;
                                    item['imageDataUrl'] =
                                        savedItem.imageDataUrl;
                                    item['imageDescription'] =
                                        savedItem.imageDescription;
                                    _savedReviewSignature = jsonEncode(
                                      baseline,
                                    );
                                  }
                                  _papers = _papers
                                      .map(
                                        (paper) => paper.id == updatedPaper.id
                                            ? updatedPaper
                                            : paper,
                                      )
                                      .toList();
                                });
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Picture saved. Students see it when they open or resume the paper.',
                                    ),
                                  ),
                                );
                              } catch (error) {
                                if (!mounted) return;
                                setState(
                                  () => _errorMessage = error.toString(),
                                );
                              }
                            }
                          : null,
                      onChanged: () => setState(() {}),
                      onRemove: isPublished || _itemEditors.length <= 1
                          ? null
                          : () => _removeItem(entry.key),
                    ),
                  ),
                ),
        ],
      ),
    );
    if (widget.onReturnToLibrary == null) return questions;
    final navigation = SoftPanel(
      child: _buildReviewNavigation(context, isPublished: isPublished),
    );
    final setup = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        navigation,
        if (paperSetup != null && _reviewTab == 'edit') ...[
          const SizedBox(height: 16),
          paperSetup,
        ],
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SoftPanel(
          key: widget.questionsKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildCopyControls(),
              const SizedBox(height: 12),
              Text(
                isPublished ? 'Review paper' : 'Review Draft',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              Text(
                isPublished
                    ? 'Review the published questions. Unpublish before changing question content.'
                    : 'Review the draft, tune the questions, then save and publish when it is ready.',
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, constraints) => constraints.maxWidth < 1000
              // WHY: Keep the type and preview controls before the long editor on phones.
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    navigation,
                    const SizedBox(height: 16),
                    questions,
                    if (paperSetup != null && _reviewTab == 'edit') ...[
                      const SizedBox(height: 16),
                      paperSetup,
                    ],
                  ],
                )
              : LearningSplitView(main: questions, aside: setup),
        ),
      ],
    );
  }

  Widget _buildPaperActions(bool isBusy, bool isPublished) => AbsorbPointer(
    // WHY: Session and assignment writes must not race with another paper action.
    absorbing: isBusy,
    child: _ActionPanel(
      header: widget.paperControls,
      footer: !_isBulkMode && _activePaperId.isNotEmpty
          ? _buildSessionActions(isBusy, isPublished)
          : null,
      paperLabel: _paperLabel,
      isSaving: _isSaving,
      isDeleting: _isDeleting,
      isImporting: _isImporting,
      pendingImportKind: _pendingImportKind ?? '',
      isPublishing: _isPublishing,
      hasSavedDraft: _hasSavedDraft,
      isPublished: isPublished,
      onPopulateObjective: () => _pickAndPopulateDraftForKind('OBJECTIVE'),
      onPopulateTheory: () => _pickAndPopulateDraftForKind('THEORY'),
      onPopulateEssay: () => _pickAndPopulateDraftForKind('ESSAY'),
      showSave: widget.onReturnToLibrary == null,
      onSave: _saveDraft,
      onPublish: _publishDraft,
      onUnpublish: _unpublishDraft,
      onDelete: _deleteDraft,
      onDownloadTeacher: () => _downloadCopy(includeAnswers: true),
      onDownloadStudent: () => _downloadCopy(includeAnswers: false),
    ),
  );

  Widget _buildSessionActions(bool isBusy, bool isPublished) => Wrap(
    spacing: 12,
    runSpacing: 12,
    children: [
      FilterChip(
        label: const Text('Allow exit and resume'),
        tooltip:
            'This student can leave and resume saved work. Timers keep running.',
        selected: _allowExitAndResume,
        onSelected: isBusy ? null : _setExitAndResume,
      ),
      FilledButton.icon(
        onPressed: isBusy || !isPublished ? null : _reinstatePaper,
        icon: const Icon(Icons.play_arrow_rounded),
        label: const Text('Reinstate / resume'),
      ),
      OutlinedButton.icon(
        onPressed: isBusy ? null : _refreshLatestSession,
        icon: const Icon(Icons.refresh_rounded),
        label: Text(_isRefreshingSession ? 'Refreshing...' : 'Refresh session'),
      ),
      OutlinedButton.icon(
        // WHY: Reset applies only to a saved sitting; viewing a paper never resets it.
        onPressed: isBusy || _latestSession == null
            ? null
            : _resetLatestSession,
        icon: const Icon(Icons.restart_alt_rounded),
        label: Text(_isResettingSession ? 'Resetting...' : 'Reset session'),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => widget.embedded
      ? _buildWorkspace(context)
      : PopScope(
          canPop: widget.onReturnToLibrary == null,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && widget.onReturnToLibrary != null) {
              _requestLibraryClose();
            }
          },
          child: LearningWorkspace(child: Builder(builder: _buildWorkspace)),
        );

  Widget _buildWorkspace(BuildContext context) {
    if (widget.onReturnToLibrary != null && _savedReviewSignature == null) {
      if (widget.embedded) {
        return SoftPanel(
          child: _isLoading
              ? const Center(child: CircularProgressIndicator())
              : Column(
                  children: [
                    Text(
                      _errorMessage ?? 'The saved paper could not be opened.',
                    ),
                    TextButton(
                      onPressed: _loadPapers,
                      child: const Text('Retry'),
                    ),
                  ],
                ),
        );
      }
      return FocusScaffold(
        onBack: _requestLibraryClose,
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.screen),
            child: SoftPanel(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_isLoading)
                    const CircularProgressIndicator()
                  else ...[
                    Text(
                      _errorMessage ?? 'The saved paper could not be opened.',
                    ),
                    TextButton(
                      onPressed: _loadPapers,
                      child: const Text('Retry'),
                    ),
                    TextButton(
                      onPressed: _requestLibraryClose,
                      child: const Text('Back to papers'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    }
    final isBusy = _isWorking;
    StandalonePaperDraft? activePaper;
    for (final paper in _papers) {
      if (paper.id == _activePaperId) {
        activePaper = paper;
        break;
      }
    }
    final isPublished = _isBulkMode
        ? _bulkPublished
        : activePaper?.status.trim().toLowerCase() == 'published';
    final latestSession = _latestSession;
    final paperSetup = SoftPanel(
      colors: const [Color(0xFFFFFCF7), Color(0xFFFFF4E4)],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$_paperLabel setup',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _titleController,
            decoration: InputDecoration(labelText: '$_paperLabel title'),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _teacherNoteController,
            minLines: 2,
            maxLines: 4,
            decoration: const InputDecoration(
              labelText: 'Teacher note',
              hintText: 'Any invigilation or marking notes...',
            ),
          ),
          const SizedBox(height: 12),
          // WHY: Paper settings stack on phones and with large text;
          // every existing control keeps its controller and callback.
          LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth < 650
                  ? constraints.maxWidth
                  : (constraints.maxWidth - 24) / 3;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  SizedBox(
                    width: width,
                    child: _MetaActionCard(
                      label: 'Target date',
                      value: _targetDateKey,
                      onTap: _pickTargetDate,
                    ),
                  ),
                  SizedBox(
                    width: width,
                    child: DropdownButtonFormField<String>(
                      initialValue: _sessionType,
                      decoration: const InputDecoration(
                        labelText: 'Lesson slot',
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'morning',
                          child: Text('Morning'),
                        ),
                        DropdownMenuItem(
                          value: 'afternoon',
                          child: Text('Afternoon'),
                        ),
                      ],
                      onChanged: (value) {
                        if (value == null) {
                          return;
                        }
                        setState(
                          () => _sessionType = _normalizeStandaloneSessionType(
                            value,
                          ),
                        );
                      },
                    ),
                  ),
                  SizedBox(
                    width: width,
                    child: TextFormField(
                      controller: _durationController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Duration (minutes)',
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          Text(
            _selectedSourceFileName.trim().isEmpty
                ? 'Populate draft reads the uploaded file directly. Unit text stays teacher-reviewed here, and this paper will open in the ${_sessionTypeLabel(_sessionType).toLowerCase()} slot.'
                : 'Imported from $_selectedSourceFileName${_selectedSourceFileType.trim().isEmpty ? '' : ' · $_selectedSourceFileType'} for the ${_sessionTypeLabel(_sessionType).toLowerCase()} slot.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: LearningColors.muted(context),
            ),
          ),
          if (isPublished) ...[
            const SizedBox(height: 8),
            Text(
              'This $_paperLabel is published. Unpublish it before changing the saved content.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: const Color(0xFF9A5C00),
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          const SizedBox(height: 8),
          TextFormField(
            controller: _unitTextController,
            minLines: 8,
            maxLines: 12,
            decoration: const InputDecoration(
              labelText: 'Unit text',
              hintText:
                  'Paste the reading passage or teaching text for this standalone paper...',
            ),
          ),
        ],
      ),
    );

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!widget.embedded) ...[
          LearningPageHeading(
            teacher: true,
            title: '$_paperLabel builder',
            subtitle: 'Create, review and publish your $_paperLabel questions.',
            objectiveLabel: 'Learner',
            objective: _targetStudentLabel,
          ),
          LearningActivityStrip(
            label: _paperLabel,
            details: [
              widget.subject.name,
              ?_sharedYearGroup,
              _sessionTypeLabel(_sessionType),
              _targetDateKey,
            ],
          ),
        ],
        if (_errorMessage != null && _errorMessage!.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.item),
            child: SoftPanel(
              colors: const [Color(0xFFFFF7F2), Color(0xFFFFECE1)],
              child: Text(_errorMessage!),
            ),
          ),
        if (widget.onReturnToLibrary != null && !_isLoading) ...[
          _buildPaperActions(isBusy, isPublished),
          const SizedBox(height: AppSpacing.section),
          _buildPaperItems(
            context,
            isPublished: isPublished,
            paperSetup: paperSetup,
          ),
          const SizedBox(height: AppSpacing.section),
        ],
        if (_isBulkMode) ...[
          const SizedBox(height: AppSpacing.compact),
          Text(
            'Targets: ${_selectedStudents.map((student) => student.name).join(', ')}',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: LearningColors.canvasMuted(context),
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.section),
        if (!_isBulkMode && widget.onReturnToLibrary == null) ...[
          _DraftListPanel(
            title: 'Saved $_paperLabel papers',
            isLoading: _isLoading,
            papers: _papers,
            activePaperId: _activePaperId,
            emptyMessage:
                'No standalone $_paperLabel drafts yet. Populate one from PDF or build it manually below.',
            onOpenPaper: _applyPaper,
            onCreateNew: () =>
                setState(() => _resetDraft(keepTargetDate: true)),
          ),
          const SizedBox(height: AppSpacing.section),
        ],
        if (widget.onReturnToLibrary == null) ...[
          _buildPaperActions(isBusy, isPublished),
        ],
        const SizedBox(height: AppSpacing.section),
        if (!_isBulkMode && _activePaperId.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.section),
            child: _StandaloneSessionPanel(
              paperLabel: _paperLabel,
              sessionTypeLabel: _sessionTypeLabel(_sessionType),
              isPublished: isPublished,
              isSavingReview: _isScoringSession,
              session: latestSession,
              itemEditors: _itemEditors,
              reviewControllers: _theoryReviewControllers,
              onSaveReview: _scoreLatestSession,
              onDownload: _isDownloadingResult || _isRefreshingSession
                  ? null
                  : _downloadStudentResult,
              onPrintProgress: _isDownloadingResult || _isRefreshingSession
                  ? null
                  : () => _downloadStudentResult(progress: true),
              onBlank: _isDownloadingResult || _isRefreshingSession
                  ? null
                  : () => _downloadStudentResult(progress: true, blank: true),
            ),
          ),
        if (_importReadiness != null)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.section),
            child: _ImportReadinessCard(
              readiness: _importReadiness!,
              hasPrefilledPaper: _uploadedDraft?.prefilledPaper != null,
            ),
          ),
        if (widget.onReturnToLibrary == null) paperSetup,
        const SizedBox(height: AppSpacing.section),
        if (widget.onReturnToLibrary == null)
          _buildPaperItems(context, isPublished: isPublished),
        if (isBusy) ...[
          const SizedBox(height: AppSpacing.section),
          Center(
            child: Text(
              _isImporting
                  ? 'Populating $_paperLabel draft...'
                  : _isSaving
                  ? 'Saving $_paperLabel draft...'
                  : _isPublishing
                  ? '${isPublished ? 'Unpublishing' : 'Publishing'} $_paperLabel...'
                  : _isRefreshingSession
                  ? 'Refreshing student session...'
                  : _isResettingSession
                  ? 'Resetting student session...'
                  : _isScoringSession
                  ? 'Saving theory review...'
                  : _isDeleting
                  ? 'Deleting $_paperLabel draft...'
                  : 'Loading $_paperLabel drafts...',
            ),
          ),
        ],
      ],
    );
    if (widget.embedded) return content;
    return FocusScaffold(
      onBack: widget.onReturnToLibrary == null
          ? () => Navigator.of(context).pop()
          : _requestLibraryClose,
      child: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(
            MediaQuery.sizeOf(context).width < 700 ? 12 : 60,
          ),
          child: content,
        ),
      ),
    );
  }
}

class _StandalonePaperItemController {
  _StandalonePaperItemController({
    this.imageDataUrl = '',
    this.imageDescription = '',
    required this.itemType,
    required this.learningTextController,
    required this.promptController,
    required this.optionControllers,
    required this.correctIndex,
    required this.expectedAnswerController,
    required this.acceptedAnswersController,
    required this.explanationController,
    required this.minWordCountController,
  });

  factory _StandalonePaperItemController.empty(String itemType) {
    return _StandalonePaperItemController(
      itemType: itemType,
      learningTextController: TextEditingController(),
      promptController: TextEditingController(),
      optionControllers: List<TextEditingController>.generate(
        4,
        (_) => TextEditingController(),
      ),
      correctIndex: 0,
      expectedAnswerController: TextEditingController(),
      acceptedAnswersController: TextEditingController(),
      explanationController: TextEditingController(),
      minWordCountController: TextEditingController(text: '0'),
    );
  }

  factory _StandalonePaperItemController.fromItem(StandalonePaperItem item) {
    final editor = _StandalonePaperItemController(
      imageDataUrl: item.imageDataUrl,
      imageDescription: item.imageDescription,
      itemType: item.itemType,
      learningTextController: TextEditingController(text: item.learningText),
      promptController: TextEditingController(text: item.prompt),
      optionControllers: List<TextEditingController>.generate(
        4,
        (index) => TextEditingController(
          text: index < item.options.length ? item.options[index] : '',
        ),
      ),
      correctIndex: item.correctIndex.clamp(0, 3),
      expectedAnswerController: TextEditingController(
        text: item.expectedAnswer,
      ),
      acceptedAnswersController: TextEditingController(
        text: item.acceptedAnswers.join(', '),
      ),
      explanationController: TextEditingController(text: item.explanation),
      minWordCountController: TextEditingController(
        text: item.minWordCount.toString(),
      ),
    );
    editor.choiceOptionsEnabled =
        item.itemType == 'FILL_GAP' && item.options.isNotEmpty;
    return editor;
  }

  String imageDataUrl;
  String imageDescription;
  String itemType;
  bool choiceOptionsEnabled = false;
  final TextEditingController learningTextController;
  final TextEditingController promptController;
  final List<TextEditingController> optionControllers;
  int correctIndex;
  final TextEditingController expectedAnswerController;
  final TextEditingController acceptedAnswersController;
  final TextEditingController explanationController;
  final TextEditingController minWordCountController;

  StandalonePaperItem toItem() {
    final expectedAnswer = expectedAnswerController.text.trim();
    final acceptedAnswers = acceptedAnswersController.text
        .split(RegExp(r'[,;\n]'))
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty)
        .toSet()
        .toList(growable: false);

    return StandalonePaperItem(
      itemType: itemType,
      imageDataUrl: imageDataUrl,
      imageDescription: imageDescription,
      learningText: learningTextController.text.trim(),
      prompt: promptController.text.trim(),
      options:
          itemType == 'OBJECTIVE' ||
              (itemType == 'FILL_GAP' && choiceOptionsEnabled)
          ? optionControllers
                .map((controller) => controller.text.trim())
                .toList(growable: false)
          : const <String>[],
      correctIndex: itemType == 'OBJECTIVE' ? correctIndex : -1,
      expectedAnswer: itemType == 'OBJECTIVE' ? '' : expectedAnswer,
      acceptedAnswers: itemType == 'FILL_GAP'
          ? (acceptedAnswers.isNotEmpty
                ? acceptedAnswers
                : expectedAnswer.isEmpty
                ? const <String>[]
                : <String>[expectedAnswer])
          : const <String>[],
      explanation: explanationController.text.trim(),
      minWordCount: itemType == 'THEORY'
          ? int.tryParse(minWordCountController.text.trim()) ?? 0
          : 0,
    );
  }

  String? validate(int itemNumber) {
    final label = 'Item $itemNumber';

    if (promptController.text.trim().isEmpty) {
      return '$label prompt is required.';
    }

    if (itemType == 'OBJECTIVE') {
      if (optionControllers.any(
        (controller) => controller.text.trim().isEmpty,
      )) {
        return '$label objective items need four options.';
      }
      if (correctIndex < 0 || correctIndex > 3) {
        return '$label objective items need one correct answer.';
      }
      return null;
    }

    if (expectedAnswerController.text.trim().isEmpty) {
      return '$label ${itemType == 'THEORY' ? 'theory' : 'fill gap'} items need an expected answer.';
    }

    if (itemType == 'FILL_GAP' &&
        acceptedAnswersController.text.trim().isEmpty &&
        expectedAnswerController.text.trim().isEmpty) {
      return '$label fill gap items need an accepted answer.';
    }

    if (itemType == 'FILL_GAP' &&
        choiceOptionsEnabled &&
        optionControllers.any((c) => c.text.trim().isEmpty)) {
      return '$label essay choices need four options.';
    }
    if (itemType == 'THEORY') {
      final minWordCount =
          int.tryParse(minWordCountController.text.trim()) ?? -1;
      if (minWordCount < 0 || minWordCount > 1000) {
        return '$label theory min word count must be between 0 and 1000.';
      }
    }

    return null;
  }

  void dispose() {
    learningTextController.dispose();
    promptController.dispose();
    for (final controller in optionControllers) {
      controller.dispose();
    }
    expectedAnswerController.dispose();
    acceptedAnswersController.dispose();
    explanationController.dispose();
    minWordCountController.dispose();
  }
}

class _StandalonePaperItemCard extends StatelessWidget {
  const _StandalonePaperItemCard({
    super.key,
    this.readOnlyContent = false,
    this.onSavePicture,
    required this.index,
    required this.editor,
    required this.onChanged,
    required this.onRemove,
  });

  final int index;
  final bool readOnlyContent;
  final Future<void> Function()? onSavePicture;
  final _StandalonePaperItemController editor;
  final VoidCallback onChanged;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.item),
      decoration: BoxDecoration(
        color: LearningColors.surface(context),
        borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
        border: Border.all(color: LearningColors.border(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _InfoPill(label: 'Item ${index + 1}'),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 220),
                      child: DropdownButtonFormField<String>(
                        // Keep the selected label within the compact item card.
                        isExpanded: true,
                        initialValue: editor.itemType,
                        items: const [
                          DropdownMenuItem(
                            value: 'OBJECTIVE',
                            child: Text('Objective'),
                          ),
                          DropdownMenuItem(
                            value: 'FILL_GAP',
                            child: Text('Fill Gap'),
                          ),
                          DropdownMenuItem(
                            value: 'THEORY',
                            child: Text('Theory'),
                          ),
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Item type',
                        ),
                        onChanged: readOnlyContent
                            ? null
                            : (value) {
                                if (value == null) {
                                  return;
                                }
                                editor.itemType = value;
                                onChanged();
                              },
                      ),
                    ),
                  ],
                ),
              ),
              if (onRemove != null)
                IconButton(
                  onPressed: onRemove,
                  icon: const Icon(Icons.delete_outline_rounded),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            children: [
              OutlinedButton.icon(
                icon: const Icon(Icons.add_photo_alternate_outlined),
                label: Text(
                  editor.imageDataUrl.isEmpty
                      ? 'Add picture'
                      : 'Replace picture',
                ),
                onPressed: () async {
                  final result = await FilePicker.platform.pickFiles(
                    type: FileType.custom,
                    allowedExtensions: ['png', 'jpg', 'jpeg'],
                    withData: true,
                  );
                  if (result == null || !context.mounted) return;
                  final file = result.files.single;
                  final bytes = file.bytes;
                  // WHY: Keep authored papers bounded and decode only raster types.
                  if (bytes == null ||
                      bytes.isEmpty ||
                      bytes.length > 512 * 1024) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Choose a PNG or JPEG up to 512 KB.'),
                      ),
                    );
                    return;
                  }
                  final png =
                      bytes.length > 8 &&
                      bytes[0] == 137 &&
                      bytes[1] == 80 &&
                      bytes[2] == 78 &&
                      bytes[3] == 71;
                  final jpeg =
                      bytes.length > 3 &&
                      bytes[0] == 255 &&
                      bytes[1] == 216 &&
                      bytes[2] == 255;
                  if (!png && !jpeg) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Choose a valid PNG or JPEG picture.'),
                      ),
                    );
                    return;
                  }
                  editor.imageDataUrl =
                      'data:image/${png ? 'png' : 'jpeg'};base64,${base64Encode(bytes)}';
                  // WHY: Replacing a picture must keep the teacher's accessible description.
                  if (editor.imageDescription.trim().isEmpty) {
                    editor.imageDescription = file.name;
                  }
                  onChanged();
                },
              ),
              if (editor.imageDataUrl.isNotEmpty)
                TextButton(
                  onPressed: () {
                    editor.imageDataUrl = '';
                    editor.imageDescription = '';
                    onChanged();
                  },
                  child: const Text('Remove picture'),
                ),
            ],
          ),
          if (editor.imageDataUrl.isNotEmpty) ...[
            QuestionPicture(
              dataUrl: editor.imageDataUrl,
              description: editor.imageDescription,
            ),
            TextFormField(
              initialValue: editor.imageDescription,
              key: ValueKey(
                'picture-description-${editor.imageDataUrl.hashCode}',
              ),
              maxLength: 6000,
              minLines: 1,
              maxLines: 5,
              decoration: const InputDecoration(
                labelText: 'Picture description',
                hintText:
                    'Describe the picture or paste its code for screen readers.',
              ),
              onChanged: (value) {
                editor.imageDescription = value;
              },
            ),
            if (onSavePicture == null)
              const Text('Save the draft to keep picture changes.'),
          ],
          if (onSavePicture != null)
            OutlinedButton(
              onPressed: onSavePicture,
              child: const Text('Save picture'),
            ),
          const SizedBox(height: 12),
          // WHY: The same golden reading cue distinguishes teaching text
          // from the prompt while retaining the teacher's original controller.
          SoftPanel(
            colors: [LearningColors.cream(context)],
            padding: const EdgeInsets.all(14),
            child: TextFormField(
              readOnly: readOnlyContent,
              controller: editor.learningTextController,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Learn First',
                hintText: 'Optional teaching cue for this item...',
              ),
              onChanged: (_) => onChanged(),
            ),
          ),
          const SizedBox(height: 12),
          TextFormField(
            readOnly: readOnlyContent,
            controller: editor.promptController,
            minLines: 2,
            maxLines: 4,
            decoration: InputDecoration(
              labelText: editor.itemType == 'FILL_GAP'
                  ? 'Prompt with blank'
                  : 'Prompt',
            ),
            onChanged: (_) => onChanged(),
          ),
          if (editor.itemType == 'OBJECTIVE') ...[
            const SizedBox(height: 12),
            ...editor.optionControllers.asMap().entries.map(
              (entry) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: TextFormField(
                  readOnly: readOnlyContent,
                  controller: entry.value,
                  decoration: InputDecoration(
                    labelText: 'Option ${String.fromCharCode(65 + entry.key)}',
                  ),
                  onChanged: (_) => onChanged(),
                ),
              ),
            ),
            DropdownButtonFormField<int>(
              isExpanded: true,
              // WHY: Short selected labels stay readable with enlarged text;
              // the menu still lists the full correct-answer choices.
              selectedItemBuilder: (_) => const [
                Text('A'),
                Text('B'),
                Text('C'),
                Text('D'),
              ],
              initialValue: editor.correctIndex.clamp(0, 3),
              items: const [
                DropdownMenuItem(value: 0, child: Text('Correct answer: A')),
                DropdownMenuItem(value: 1, child: Text('Correct answer: B')),
                DropdownMenuItem(value: 2, child: Text('Correct answer: C')),
                DropdownMenuItem(value: 3, child: Text('Correct answer: D')),
              ],
              decoration: const InputDecoration(labelText: 'Correct answer'),
              onChanged: readOnlyContent
                  ? null
                  : (value) {
                      editor.correctIndex = value ?? 0;
                      onChanged();
                    },
            ),
            const SizedBox(height: 10),
            TextFormField(
              readOnly: readOnlyContent,
              controller: editor.explanationController,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(labelText: 'Explanation'),
              onChanged: (_) => onChanged(),
            ),
          ] else ...[
            if (editor.itemType == 'FILL_GAP') ...[
              const SizedBox(height: 12),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Multiple-choice support'),
                subtitle: const Text(
                  'Offer A–D options alongside the written answer.',
                ),
                value: editor.choiceOptionsEnabled,
                // WHY: Only a teacher editing a draft may add or remove choices.
                onChanged: readOnlyContent
                    ? null
                    : (value) {
                        editor.choiceOptionsEnabled = value == true;
                        onChanged();
                      },
              ),
              if (editor.choiceOptionsEnabled)
                for (final entry in editor.optionControllers.asMap().entries)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: TextFormField(
                      readOnly: readOnlyContent,
                      controller: entry.value,
                      decoration: InputDecoration(
                        labelText:
                            'Essay option ${String.fromCharCode(65 + entry.key)}',
                      ),
                      onChanged: (_) => onChanged(),
                    ),
                  ),
            ],
            const SizedBox(height: 12),
            TextFormField(
              readOnly: readOnlyContent,
              controller: editor.expectedAnswerController,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(labelText: 'Expected answer'),
              onChanged: (_) => onChanged(),
            ),
            if (editor.itemType == 'FILL_GAP') ...[
              const SizedBox(height: 10),
              TextFormField(
                readOnly: readOnlyContent,
                controller: editor.acceptedAnswersController,
                minLines: 1,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Accepted answers',
                  hintText: 'Comma-separated accepted answer list',
                ),
                onChanged: (_) => onChanged(),
              ),
            ],
            if (editor.itemType == 'THEORY') ...[
              const SizedBox(height: 10),
              TextFormField(
                readOnly: readOnlyContent,
                controller: editor.minWordCountController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Minimum word count',
                ),
                onChanged: (_) => onChanged(),
              ),
            ],
            const SizedBox(height: 10),
            TextFormField(
              readOnly: readOnlyContent,
              controller: editor.explanationController,
              minLines: 2,
              maxLines: 4,
              decoration: InputDecoration(
                labelText: editor.itemType == 'THEORY'
                    ? 'Teacher guidance'
                    : 'Explanation',
              ),
              onChanged: (_) => onChanged(),
            ),
          ],
        ],
      ),
    );
  }
}

class _ActionPanel extends StatelessWidget {
  const _ActionPanel({
    this.header,
    this.footer,
    required this.paperLabel,
    required this.isSaving,
    required this.isDeleting,
    required this.isImporting,
    required this.pendingImportKind,
    required this.isPublishing,
    required this.hasSavedDraft,
    required this.isPublished,
    required this.onPopulateObjective,
    required this.onPopulateTheory,
    required this.onPopulateEssay,
    required this.onSave,
    this.showSave = true,
    required this.onPublish,
    required this.onUnpublish,
    required this.onDelete,
    required this.onDownloadTeacher,
    required this.onDownloadStudent,
  });

  final Widget? header;
  final Widget? footer;
  final String paperLabel;
  final bool isSaving;
  final bool isDeleting;
  final bool isImporting;
  final String pendingImportKind;
  final bool isPublishing;
  final bool hasSavedDraft;
  final bool isPublished;
  final VoidCallback onPopulateObjective;
  final VoidCallback onPopulateTheory;
  final VoidCallback onPopulateEssay;
  final VoidCallback onSave;
  final bool showSave;
  final VoidCallback onPublish;
  final VoidCallback onUnpublish;
  final VoidCallback onDelete;
  final VoidCallback onDownloadTeacher;
  final VoidCallback onDownloadStudent;

  @override
  Widget build(BuildContext context) {
    return SoftPanel(
      key: const ValueKey('paper-actions'),
      colors: const [Color(0xFFF7FBFF), Color(0xFFE6F3FF)],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (header != null) ...[header!, const SizedBox(height: 20)],
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _ImportActionCard(
                title: isImporting && pendingImportKind == 'OBJECTIVE'
                    ? 'Importing...'
                    : 'Populate objective',
                subtitle: 'Append structured A/B/C/D items to this draft.',
                icon: Icons.quiz_outlined,
                colors: const [AppPalette.primaryBlue, AppPalette.aqua],
                active: isImporting && pendingImportKind == 'OBJECTIVE',
                onTap: isImporting ? null : onPopulateObjective,
              ),
              _ImportActionCard(
                title: isImporting && pendingImportKind == 'THEORY'
                    ? 'Importing...'
                    : 'Populate theory',
                subtitle: 'Append written theory items to this draft.',
                icon: Icons.short_text_rounded,
                colors: const [AppPalette.mint, AppPalette.aqua],
                active: isImporting && pendingImportKind == 'THEORY',
                onTap: isImporting ? null : onPopulateTheory,
              ),
              _ImportActionCard(
                title: isImporting && pendingImportKind == 'FILL_GAP'
                    ? 'Importing...'
                    : 'Populate essay',
                subtitle: 'Append essay/fill-gap items to this draft.',
                icon: Icons.edit_note_rounded,
                colors: const [AppPalette.sun, AppPalette.orange],
                active: isImporting && pendingImportKind == 'FILL_GAP',
                onTap: isImporting ? null : onPopulateEssay,
              ),
              if (showSave)
                GradientButton(
                  label: isSaving
                      ? 'Saving draft...'
                      : 'Save $paperLabel draft',
                  colors: const [Color(0xFF5BB87D), Color(0xFF3D9970)],
                  onPressed: isSaving ? () {} : onSave,
                ),
              if (hasSavedDraft)
                GradientButton(
                  label: isPublishing
                      ? (isPublished ? 'Unpublishing...' : 'Publishing...')
                      : (isPublished
                            ? 'Unpublish $paperLabel'
                            : 'Publish $paperLabel'),
                  colors: isPublished
                      ? const [Color(0xFFE7A34B), Color(0xFFD47C2C)]
                      : const [Color(0xFF7D8CFF), Color(0xFF5066E4)],
                  onPressed: isPublishing
                      ? () {}
                      : (isPublished ? onUnpublish : onPublish),
                ),
              OutlinedButton.icon(
                onPressed: onDownloadTeacher,
                icon: const Icon(Icons.download_rounded),
                label: const Text('Download teacher copy'),
              ),
              OutlinedButton.icon(
                onPressed: onDownloadStudent,
                icon: const Icon(Icons.download_rounded),
                label: const Text('Download student copy'),
              ),
              if (hasSavedDraft)
                OutlinedButton.icon(
                  onPressed: isDeleting ? () {} : onDelete,
                  icon: Icon(
                    isDeleting
                        ? Icons.hourglass_top_rounded
                        : Icons.delete_outline_rounded,
                  ),
                  label: Text(isDeleting ? 'Deleting...' : 'Delete draft'),
                ),
            ],
          ),
          if (footer != null) ...[
            const Divider(height: 32),
            Text(
              'Session controls',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            footer!,
          ],
        ],
      ),
    );
  }
}

class _ImportActionCard extends StatelessWidget {
  const _ImportActionCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.colors,
    required this.active,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final List<Color> colors;
  final bool active;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          constraints: const BoxConstraints(
            minWidth: 248,
            maxWidth: 320,
            minHeight: 92,
          ),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            gradient: enabled
                ? LinearGradient(
                    colors: active
                        ? colors
                        : [
                            Colors.white.withValues(alpha: 0.9),
                            Colors.white.withValues(alpha: 0.78),
                          ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  )
                : LinearGradient(
                    colors: [
                      AppPalette.sky.withValues(alpha: 0.28),
                      Colors.white.withValues(alpha: 0.68),
                    ],
                  ),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: active
                  ? colors.first.withValues(alpha: 0.44)
                  : AppPalette.sky.withValues(alpha: 0.32),
            ),
            boxShadow: [
              BoxShadow(
                color: (active ? colors.first : AppPalette.primaryBlue)
                    .withValues(alpha: enabled ? 0.14 : 0.08),
                blurRadius: 18,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: active
                      ? Colors.white.withValues(alpha: 0.2)
                      : AppPalette.sky.withValues(alpha: enabled ? 0.24 : 0.16),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  icon,
                  color: active
                      ? Colors.white
                      : enabled
                      ? LearningColors.ink(context)
                      : LearningColors.muted(context),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: active
                            ? Colors.white
                            : enabled
                            ? LearningColors.ink(context)
                            : LearningColors.muted(context),
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: active
                            ? Colors.white.withValues(alpha: 0.92)
                            : LearningColors.muted(context),
                        height: 1.3,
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

class _TheoryReviewController {
  _TheoryReviewController({String scoreText = '', String feedbackText = ''})
    : scoreController = TextEditingController(text: scoreText),
      feedbackController = TextEditingController(text: feedbackText);

  final TextEditingController scoreController;
  final TextEditingController feedbackController;

  void dispose() {
    scoreController.dispose();
    feedbackController.dispose();
  }
}

class _StandaloneSessionPanel extends StatelessWidget {
  const _StandaloneSessionPanel({
    required this.paperLabel,
    required this.sessionTypeLabel,
    required this.isPublished,
    required this.isSavingReview,
    required this.session,
    required this.itemEditors,
    required this.reviewControllers,
    required this.onSaveReview,
    required this.onDownload,
    required this.onPrintProgress,
    required this.onBlank,
  });

  final String paperLabel;
  final String sessionTypeLabel;
  final bool isPublished;
  final bool isSavingReview;
  final StandalonePaperSessionState? session;
  final List<_StandalonePaperItemController> itemEditors;
  final Map<int, _TheoryReviewController> reviewControllers;
  final VoidCallback onSaveReview;
  final VoidCallback? onDownload;
  final VoidCallback? onPrintProgress;
  final VoidCallback? onBlank;

  @override
  Widget build(BuildContext context) {
    final latestSession = session;
    final byIndex = {
      for (final response
          in latestSession?.responses ??
              const <StandalonePaperSessionResponse>[])
        response.itemIndex: response,
    };
    final statuses = List.generate(latestSession?.totalItems ?? 0, (index) {
      final response = byIndex[index];
      if (response?.isCorrect == true) {
        return (label: 'correct', color: const Color(0xFFE8FFF0));
      }
      if (response?.isCorrect == false) {
        return (label: 'incorrect', color: const Color(0xFFFFDAD6));
      }
      final answered =
          response != null &&
          (response.selectedOptionIndex >= 0 ||
              response.textAnswer.trim().isNotEmpty);
      if (answered) {
        return (
          label: response.teacherScorePercent == null
              ? 'saved, not marked'
              : 'written, marked',
          color: const Color(0xFFE3ECFF),
        );
      }
      return (label: 'unanswered', color: Colors.white.withValues(alpha: 0.92));
    });
    final correct = statuses
        .where((status) => status.label == 'correct')
        .length;
    final incorrect = statuses
        .where((status) => status.label == 'incorrect')
        .length;
    final unanswered = statuses
        .where((status) => status.label == 'unanswered')
        .length;
    final theoryResponses =
        (latestSession?.responses ?? const <StandalonePaperSessionResponse>[])
            .where(
              (response) => response.itemType.trim().toUpperCase() == 'THEORY',
            )
            .toList(growable: false);

    return SoftPanel(
      colors: const [Color(0xFFF5FBFF), Color(0xFFE8F3FF)],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Student delivery',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Text(
            latestSession == null
                ? isPublished
                      ? 'This $paperLabel is published for the $sessionTypeLabel slot. A live session summary will appear once the student begins.'
                      : 'Save and publish this $paperLabel to let the student begin in the $sessionTypeLabel slot.'
                : 'Resume saved answers, track the sitting, and review theory answers here.',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: LearningColors.muted(context),
            ),
          ),
          const SizedBox(height: AppSpacing.item),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              if (latestSession == null && isPublished)
                OutlinedButton.icon(
                  onPressed: onBlank,
                  icon: const Icon(Icons.print_outlined),
                  label: const Text('Print blank worksheet (not started)'),
                ),
              _InfoPill(label: isPublished ? 'Published' : 'Draft only'),
              _InfoPill(label: sessionTypeLabel),
              if (latestSession != null) ...[
                _InfoPill(
                  label: 'Status: ${_sessionStatusLabel(latestSession.status)}',
                ),
                _InfoPill(
                  label:
                      'Answered ${latestSession.answeredCount}/${latestSession.totalItems}',
                ),
                _InfoPill(label: 'Warnings ${latestSession.warningCount}'),
                _InfoPill(label: 'Leaves ${latestSession.leaveCount}'),
                _InfoPill(
                  label: latestSession.secondsRemaining == null
                      ? 'Untimed'
                      : '${latestSession.secondsRemaining}s left',
                ),
                if (latestSession.resultPackageId.trim().isNotEmpty)
                  _InfoPill(label: 'Result saved'),
              ],
            ],
          ),
          if (latestSession != null) ...[
            const SizedBox(height: AppSpacing.item),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                OutlinedButton.icon(
                  onPressed: onPrintProgress,
                  icon: const Icon(Icons.print_outlined),
                  label: const Text('Print student progress'),
                ),
                if ([
                      'submitted',
                      'time_expired',
                    ].contains(latestSession.status) &&
                    latestSession.submittedAt != null)
                  FilledButton.icon(
                    onPressed: onDownload,
                    icon: const Icon(Icons.download_rounded),
                    label: const Text('Download student result'),
                  ),
              ],
            ),
            if (statuses.isNotEmpty) ...[
              Text(
                'Objective answers: $correct correct · $incorrect incorrect. '
                '$unanswered unanswered across the paper.',
                key: const ValueKey('teacher-paper-answer-counts'),
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              LearningProgressStrip(
                label: 'Question',
                completed: latestSession.answeredCount,
                total: statuses.length,
                current: latestSession.currentItemIndex,
                questionStatuses: statuses,
              ),
            ],
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppSpacing.item),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.84),
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
              ),
              child: Text(
                'Latest attempt ${latestSession.attemptNumber} | ${latestSession.id}\n'
                'Started: ${_formatStandaloneDateTime(latestSession.startedAt)}\n'
                'Submitted: ${_formatStandaloneDateTime(latestSession.submittedAt)}\n'
                'Last heartbeat: ${_formatStandaloneDateTime(latestSession.lastHeartbeatAt)}',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: LearningColors.ink(context),
                ),
              ),
            ),
          ],
          if (theoryResponses.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.section),
            Text(
              'Theory review',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              latestSession?.reviewStatus == 'scored'
                  ? 'These written answers are already scored. You can still adjust the marks and save again.'
                  : 'Score each written response from 0 to 100 before saving the review.',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: LearningColors.muted(context),
              ),
            ),
            const SizedBox(height: AppSpacing.item),
            ...theoryResponses.map((response) {
              final itemIndex = response.itemIndex;
              final item = itemIndex >= 0 && itemIndex < itemEditors.length
                  ? itemEditors[itemIndex].toItem()
                  : const StandalonePaperItem(
                      itemType: 'THEORY',
                      learningText: '',
                      prompt: '',
                      options: <String>[],
                      correctIndex: -1,
                      expectedAnswer: '',
                      acceptedAnswers: <String>[],
                      explanation: '',
                      minWordCount: 0,
                    );
              final controller = reviewControllers.putIfAbsent(
                itemIndex,
                _TheoryReviewController.new,
              );

              return Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.item),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(AppSpacing.item),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.9),
                    borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                    border: Border.all(
                      color: AppPalette.primaryBlue.withValues(alpha: 0.18),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Theory item ${itemIndex + 1}',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 8),
                      if (item.learningText.trim().isNotEmpty) ...[
                        Text(
                          'Learn First',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: LearningColors.muted(context),
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                        const SizedBox(height: 4),
                        Text(item.learningText),
                        const SizedBox(height: 10),
                      ],
                      Text(
                        item.prompt.trim().isEmpty
                            ? 'Prompt not saved.'
                            : item.prompt,
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Student answer',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: LearningColors.muted(context),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FBFF),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: SafeLinkText(
                          response.textAnswer.trim().isEmpty
                              ? 'No written answer recorded.'
                              : response.textAnswer,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          _InfoPill(
                            label:
                                'Words ${response.textAnswer.trim().isEmpty ? 0 : response.textAnswer.trim().split(RegExp(r"\\s+")).where((word) => word.trim().isNotEmpty).length}',
                          ),
                          _InfoPill(label: 'Minimum ${item.minWordCount}'),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (item.expectedAnswer.trim().isNotEmpty) ...[
                        Text(
                          'Expected answer',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: LearningColors.muted(context),
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                        const SizedBox(height: 4),
                        Text(item.expectedAnswer),
                        const SizedBox(height: 10),
                      ],
                      TextFormField(
                        controller: controller.scoreController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Score percent',
                          hintText: '0 to 100',
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: controller.feedbackController,
                        minLines: 2,
                        maxLines: 4,
                        decoration: const InputDecoration(
                          labelText: 'Teacher feedback',
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
            GradientButton(
              label: isSavingReview ? 'Saving review...' : 'Save theory review',
              colors: const [Color(0xFF7D8CFF), Color(0xFF5066E4)],
              onPressed: isSavingReview ? () {} : onSaveReview,
            ),
          ],
        ],
      ),
    );
  }
}

class _DraftListPanel extends StatelessWidget {
  const _DraftListPanel({
    required this.title,
    required this.isLoading,
    required this.papers,
    required this.activePaperId,
    required this.emptyMessage,
    required this.onOpenPaper,
    required this.onCreateNew,
  });

  final String title;
  final bool isLoading;
  final List<StandalonePaperDraft> papers;
  final String activePaperId;
  final String emptyMessage;
  final ValueChanged<StandalonePaperDraft> onOpenPaper;
  final VoidCallback onCreateNew;

  @override
  Widget build(BuildContext context) {
    return SoftPanel(
      colors: const [Color(0xFFF7FBFF), Color(0xFFE6F3FF)],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              TextButton.icon(
                onPressed: onCreateNew,
                icon: const Icon(Icons.add_circle_outline_rounded, size: 18),
                label: const Text('New draft'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (isLoading)
            const Text('Loading drafts...')
          else if (papers.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppSpacing.item),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.76),
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
              ),
              child: Text(emptyMessage),
            )
          else
            ...papers.map(
              (paper) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: InkWell(
                  onTap: () => onOpenPaper(paper),
                  borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(AppSpacing.item),
                    decoration: BoxDecoration(
                      color: paper.id == activePaperId
                          ? const Color(0xFFE9F4FF)
                          : Colors.white.withValues(alpha: 0.78),
                      borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                      border: Border.all(
                        color: paper.id == activePaperId
                            ? AppPalette.primaryBlue
                            : Colors.transparent,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          paper.title,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            _InfoPill(
                              label: paper.isDraft ? 'Draft' : 'Published',
                            ),
                            if (paper.subject != null)
                              _InfoPill(label: paper.subject!.name),
                            _InfoPill(
                              label: paper.targetDate.isEmpty
                                  ? 'No date'
                                  : paper.targetDate,
                            ),
                            _InfoPill(label: '${paper.itemCount} items'),
                            _InfoPill(label: '${paper.durationMinutes} min'),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ImportReadinessCard extends StatelessWidget {
  const _ImportReadinessCard({
    required this.readiness,
    required this.hasPrefilledPaper,
  });

  final StandalonePaperImportReadiness readiness;
  final bool hasPrefilledPaper;

  @override
  Widget build(BuildContext context) {
    final needsAttention = readiness.needsAttention;

    return SoftPanel(
      colors: needsAttention
          ? const [Color(0xFFFFF7F2), Color(0xFFFFECE1)]
          : const [Color(0xFFF3FBFF), Color(0xFFE6F4FF)],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            hasPrefilledPaper ? 'Draft populated from upload' : 'Import review',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          Text(
            readiness.summary,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: LearningColors.muted(context),
            ),
          ),
          if (readiness.detectedSignals.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: readiness.detectedSignals
                  .map((item) => _InfoPill(label: item))
                  .toList(growable: false),
            ),
          ],
          if (readiness.missingRequirements.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              'Missing from the upload',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            ...readiness.missingRequirements.map((item) => Text('• $item')),
          ],
          if (readiness.warningNotes.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('Review notes', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            ...readiness.warningNotes.map((item) => Text('• $item')),
          ],
        ],
      ),
    );
  }
}

class _MetaActionCard extends StatelessWidget {
  const _MetaActionCard({
    required this.label,
    required this.value,
    required this.onTap,
  });

  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(AppSpacing.item),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.8),
          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 6),
            Text(value, style: Theme.of(context).textTheme.titleSmall),
          ],
        ),
      ),
    );
  }
}

class _InfoPill extends StatelessWidget {
  const _InfoPill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(label, style: Theme.of(context).textTheme.bodySmall),
    );
  }
}

DateTime _dateOnly(DateTime value) =>
    DateTime(value.year, value.month, value.day);

String _normalizeStandaloneSessionType(String value) {
  return value.trim().toLowerCase() == 'afternoon' ? 'afternoon' : 'morning';
}

String _sessionTypeLabel(String value) {
  return _normalizeStandaloneSessionType(value) == 'afternoon'
      ? 'Afternoon'
      : 'Morning';
}

String _sessionStatusLabel(String value) {
  switch (value.trim().toLowerCase()) {
    case 'active':
      return 'Active';
    case 'locked':
      return 'Locked';
    case 'submitted':
      return 'Submitted';
    case 'time_expired':
      return 'Time expired';
    case 'reset_by_teacher':
      return 'Reset';
    default:
      return value.trim().isEmpty ? 'Not started' : value.trim();
  }
}

String _formatStandaloneDateTime(String? value) {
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

String _sanitizeFileNameSegment(String value) {
  final normalized = value
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'-+'), '-')
      .replaceAll(RegExp(r'^-|-$'), '');
  return normalized.isEmpty ? 'draft' : normalized;
}

String _escapeHtml(String value) {
  return value
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&#39;');
}

String _buildInlineHtml(String value) {
  final escaped = _escapeHtml(value);
  return escaped.replaceAllMapped(
    RegExp(r'\*\*(.+?)\*\*'),
    (match) => '<strong>${match.group(1)}</strong>',
  );
}

String _buildRichTextHtml(String value) {
  final normalized = value
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .trim();
  if (normalized.isEmpty) {
    return '<p class="section-kicker">Not added yet.</p>';
  }

  final buffer = StringBuffer();
  final paragraphLines = <String>[];
  var inList = false;

  void flushParagraph() {
    if (paragraphLines.isEmpty) {
      return;
    }
    buffer.writeln('<p>${_buildInlineHtml(paragraphLines.join(' '))}</p>');
    paragraphLines.clear();
  }

  void closeList() {
    if (!inList) {
      return;
    }
    buffer.writeln('</ul>');
    inList = false;
  }

  for (final rawLine in normalized.split('\n')) {
    final line = rawLine.trim();
    if (line.isEmpty) {
      flushParagraph();
      closeList();
      continue;
    }

    final bulletMatch = RegExp(r'^[-*]\s+(.+)$').firstMatch(line);
    if (bulletMatch != null) {
      flushParagraph();
      if (!inList) {
        buffer.writeln('<ul class="bullet-list">');
        inList = true;
      }
      buffer.writeln(
        '<li>${_buildInlineHtml(bulletMatch.group(1)!.trim())}</li>',
      );
      continue;
    }

    closeList();
    paragraphLines.add(line);
  }

  flushParagraph();
  closeList();
  return buffer.toString();
}

String _buildExportStyles() {
  return '''
    :root { color-scheme: light; }
    * { box-sizing: border-box; }
    body {
      margin: 0;
      font-family: "Avenir Next", "Segoe UI", Arial, sans-serif;
      background: linear-gradient(180deg, #f6fbff 0%, #eef4ff 52%, #f9f4ea 100%);
      color: #263854;
    }
    .page { max-width: 980px; margin: 0 auto; padding: 32px 20px 48px; }
    .hero, .section-card {
      background: rgba(255, 252, 246, 0.94);
      border: 1px solid #e8decb;
      border-radius: 28px;
      box-shadow: 0 18px 40px rgba(83, 108, 152, 0.12);
      padding: 24px;
      margin-bottom: 18px;
    }
    .copy-chip, .question-pill, .copy-pill, .soft-pill {
      display: inline-flex;
      align-items: center;
      border-radius: 999px;
      font-weight: 700;
    }
    .copy-chip {
      padding: 8px 14px;
      background: linear-gradient(135deg, #7fddeb, #6b8cff);
      color: white;
      margin-bottom: 14px;
    }
    .hero-summary, .section-kicker, p, li, .answer-inline {
      font-size: 16px;
      line-height: 1.65;
    }
    .hero h1, .section-card h2 { margin: 0; color: #23334d; }
    .field-label {
      margin-top: 18px;
      margin-bottom: 10px;
      font-size: 13px;
      font-weight: 800;
      letter-spacing: 0.08em;
      text-transform: uppercase;
      color: #6a7287;
    }
    .pill-row { display: flex; flex-wrap: wrap; gap: 10px; align-items: center; }
    .soft-pill { padding: 8px 12px; background: #f2eee1; color: #5b6580; }
    .question-top { display: flex; flex-wrap: wrap; gap: 10px; align-items: center; }
    .question-pill { padding: 7px 12px; background: #eaf3ff; color: #36507d; }
    .copy-pill { padding: 7px 12px; background: #fff4d5; color: #8d6418; }
    .option-list, .bullet-list { margin: 0; padding: 0; list-style: none; }
    .bullet-list li {
      position: relative;
      padding-left: 20px;
      margin-bottom: 10px;
    }
    .bullet-list li::before { content: "•"; position: absolute; left: 0; color: #5b7fd8; }
    .option-row {
      display: flex;
      gap: 12px;
      align-items: flex-start;
      padding: 12px 14px;
      margin-bottom: 10px;
      border: 1px solid #ece3d2;
      border-radius: 16px;
      background: #fffdfa;
    }
    .option-row.correct-option { background: #eef9ea; border-color: #b7ddb1; }
    .option-badge {
      min-width: 30px;
      height: 30px;
      display: inline-flex;
      align-items: center;
      justify-content: center;
      border-radius: 999px;
      background: #eaf1ff;
      color: #36507d;
      font-weight: 800;
    }
    .answer-card {
      margin-top: 16px;
      padding: 16px;
      background: #f2f7ff;
      border-left: 4px solid #7d9cff;
    }
    @media print {
      body { background: white; }
      .page { max-width: none; padding: 0; }
      .hero, .section-card, .option-row { box-shadow: none; }
    }
  ''';
}
