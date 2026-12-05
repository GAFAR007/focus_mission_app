/**
 * WHAT:
 * CriterionDraftReportScreen renders one live student/subject/Task Focus report
 * with an editable learning objective, copyable evidence, compact scoring, and
 * separate PDF exports plus an editable student PowerPoint copy.
 * WHY:
 * Teachers need a criterion-specific working report while original submitted
 * ResultPackage evidence remains unchanged and incomplete evidence stays clear.
 * HOW:
 * Load the backend-composed report, bind only comment overrides to controllers,
 * render student evidence as selectable text, request explicit PDF copy types,
 * and refresh after marking work.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/constants/app_palette.dart';
import '../../../core/constants/app_spacing.dart';
import '../../../core/utils/download_binary_file.dart';
import '../../../core/utils/focus_mission_api.dart';
import '../../../shared/models/focus_mission_models.dart';
import '../../../shared/widgets/gradient_button.dart';
import '../../../shared/widgets/question_evidence_panel.dart';
import '../../../shared/widgets/question_reference_panel.dart';
import '../../../shared/widgets/safe_link_text.dart';
import '../../../shared/widgets/soft_panel.dart';
import 'result_report_screen.dart';

class CriterionDraftReportScreen extends StatefulWidget {
  const CriterionDraftReportScreen({
    super.key,
    required this.session,
    required this.student,
    required this.subjectId,
    required this.taskCode,
    required this.missions,
    required this.api,
  });

  final AuthSession session;
  final StudentSummary student;
  final String subjectId;
  final String taskCode;
  final List<MissionPayload> missions;
  final FocusMissionApi api;

  @override
  State<CriterionDraftReportScreen> createState() =>
      _CriterionDraftReportScreenState();
}

class _CriterionDraftReportScreenState
    extends State<CriterionDraftReportScreen> {
  final TextEditingController _criterionWordingController =
      TextEditingController();
  final TextEditingController _essayCommentController = TextEditingController();
  final TextEditingController _essayNextTimeController =
      TextEditingController();
  final Map<int, TextEditingController> _theoryCommentControllers = {};
  Set<int> _activeTheoryIndices = {};
  late Future<CriterionDraftReportData> _future;
  bool _controllersSeeded = false;
  CriterionReportNavigation? _navigation;
  late String _taskCode;
  String _unitId = '';
  bool _savingUnit = false;
  int _navigationGeneration = 0;
  final Map<String, _ReportEdits> _drafts = {};
  _ReportEdits? _savedEdits;
  String get _scopeKey => '$_unitId/$_taskCode';
  bool get _busy => _saving || _savingUnit || _exportingCopies.isNotEmpty;
  ReportUnitOption? get _unit {
    for (final unit in _navigation?.units ?? <ReportUnitOption>[]) {
      if (unit.id == _unitId) return unit;
    }
    return null;
  }

  String get _heading => _navigation == null
      ? 'Student report'
      : '${_navigation!.subjectName} – ${_unit?.title ?? 'Unit not assigned'}';
  bool _saving = false;
  final Set<String> _exportingCopies = <String>{};

  @override
  void initState() {
    super.initState();
    _taskCode = widget.taskCode;
    _future = _initialLoad();
  }

  @override
  void dispose() {
    _criterionWordingController.dispose();
    _essayCommentController.dispose();
    _essayNextTimeController.dispose();
    for (final controller in _theoryCommentControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<CriterionDraftReportData> _initialLoad() async {
    final generation = ++_navigationGeneration;
    final navigation = await widget.api.fetchReportNavigation(
      token: widget.session.token,
      studentId: widget.student.id,
      subjectId: widget.subjectId,
    );
    if (!mounted || generation != _navigationGeneration) {
      throw StateError('Report request superseded.');
    }
    _navigation = navigation;
    final candidates = navigation.units
        .where((unit) => unit.criteria.any((item) => item.code == _taskCode))
        .toList();
    if (candidates.isNotEmpty) {
      candidates.sort((a, b) => b.workCount.compareTo(a.workCount));
      _unitId = candidates.first.id;
    } else if (navigation.units.isNotEmpty) {
      _unitId = navigation.units.first.id;
      _taskCode = navigation.units.first.criteria.firstOrNull?.code ?? '';
    }
    setState(() {});
    if (_taskCode.isEmpty) {
      throw StateError('No assessment criteria are configured for this unit.');
    }
    return _load();
  }

  void _rememberEdits() {
    if (!_controllersSeeded) return;
    final edits = _currentEdits();
    if (edits.sameAs(_savedEdits)) {
      _drafts.remove(_scopeKey);
    } else {
      _drafts[_scopeKey] = edits;
    }
  }

  _ReportEdits _currentEdits() => _ReportEdits(
    _criterionWordingController.text,
    _essayCommentController.text,
    _essayNextTimeController.text,
    {
      for (final index in _activeTheoryIndices)
        index: _theoryCommentControllers[index]!.text,
    },
  );

  void _selectScope(String unitId, String taskCode) {
    if (_busy || (unitId == _unitId && taskCode == _taskCode)) return;
    // WHY: Unsaved teacher edits belong to one exact unit and criterion.
    _rememberEdits();
    setState(() {
      _unitId = unitId;
      _taskCode = taskCode;
      _controllersSeeded = false;
      _future = taskCode.isEmpty
          ? Future.error(
              StateError(
                'No assessment criteria are configured for this unit.',
              ),
            )
          : _load();
    });
  }

  Future<void> _addUnitNumber() async {
    if (_busy) return;
    var linkUnassigned = _unitId.isEmpty;
    final input = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final route = DialogRoute<int>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Save unit number'),
          scrollable: true,
          content: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  key: const Key('report_unit_number'),
                  controller: input,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Unit number',
                    helperText: 'Selected subject only.',
                    helperMaxLines: 2,
                  ),
                  validator: (value) {
                    final n = int.tryParse(value ?? '');
                    return n == null || n < 1 || n > 9999
                        ? 'Enter a number from 1 to 9999.'
                        : null;
                  },
                ),
                const SizedBox(height: 12),
                CheckboxListTile(
                  key: const Key('report_link_unassigned'),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  titleAlignment: ListTileTitleAlignment.top,
                  value: linkUnassigned,
                  title: const Text('Link unassigned work'),
                  subtitle: const Text(
                    'For this student only. Assigned work stays in its unit.',
                  ),
                  onChanged: (value) =>
                      setDialogState(() => linkUnassigned = value ?? false),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (formKey.currentState!.validate()) {
                  Navigator.pop(context, int.parse(input.text));
                }
              },
              child: const Text('Save unit'),
            ),
          ],
        ),
      ),
    );
    final number = await Navigator.of(context).push(route);
    await route.completed;
    input.dispose();
    if (number == null || !mounted) return;
    _rememberEdits();
    final existing = _navigation?.units
        .where(
          (unit) => unit.unitNumber == number || unit.title == 'Unit $number',
        )
        .firstOrNull;
    if (linkUnassigned &&
        existing != null &&
        _drafts.keys
            .where((key) => key.startsWith('/'))
            .any((key) => _drafts.containsKey('${existing.id}$key'))) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Save the edited reports in ${existing.title} before linking unassigned work. Your drafts are kept.',
          ),
        ),
      );
      return;
    }
    setState(() => _savingUnit = true);
    try {
      final navigation = await widget.api.saveReportUnitNumber(
        token: widget.session.token,
        studentId: widget.student.id,
        subjectId: widget.subjectId,
        unitNumber: number,
        assignUnassigned: linkUnassigned,
      );
      if (!mounted) return;
      if (linkUnassigned) {
        for (final key
            in _drafts.keys.where((key) => key.startsWith('/')).toList()) {
          _drafts['${navigation.selectedUnitId}$key'] = _drafts.remove(key)!;
        }
      }
      final saved = navigation.units
          .where((unit) => unit.id == navigation.selectedUnitId)
          .firstOrNull;
      setState(() {
        _navigation = navigation;
        _unitId = saved?.id ?? _unitId;
        _taskCode =
            saved?.criteria.any((item) => item.code == _taskCode) == true
            ? _taskCode
            : saved?.criteria.firstOrNull?.code ?? '';
        _controllersSeeded = false;
        _future = _taskCode.isEmpty
            ? Future.error(
                StateError(
                  'No assessment criteria are configured for this unit.',
                ),
              )
            : _load();
      });
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) setState(() => _savingUnit = false);
    }
  }

  Widget _navigationPanel() {
    final unit = _unit;
    return _ReportSection(
      title: _heading,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Student: ${widget.student.name}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            key: ValueKey('report_unit_$_unitId'),
            itemHeight: null,
            initialValue: unit?.id,
            isExpanded: true,
            menuMaxHeight: 400,
            decoration: const InputDecoration(
              labelText: 'Unit',
              border: OutlineInputBorder(),
            ),
            items: (_navigation?.units ?? <ReportUnitOption>[])
                .map(
                  (item) => DropdownMenuItem(
                    value: item.id,
                    child: Text(
                      item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                )
                .toList(),
            onChanged: _busy
                ? null
                : (value) {
                    final next = _navigation!.units.firstWhere(
                      (item) => item.id == value,
                    );
                    _selectScope(
                      next.id,
                      next.criteria.any((item) => item.code == _taskCode)
                          ? _taskCode
                          : next.criteria.firstOrNull?.code ?? '',
                    );
                  },
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            key: ValueKey('report_criterion_$_scopeKey'),
            initialValue:
                unit?.criteria.any((item) => item.code == _taskCode) == true
                ? _taskCode
                : null,
            isExpanded: true,
            itemHeight: null,
            menuMaxHeight: 440,
            decoration: const InputDecoration(
              labelText: 'Learning objective / criterion',
              border: OutlineInputBorder(),
            ),
            selectedItemBuilder: (context) => _criterionMenuItems()
                .map(
                  (item) => Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      item.value == null ? '' : _criterionLabel(item.value!),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                )
                .toList(),
            items: _criterionMenuItems(),
            onChanged: _busy
                ? null
                : (value) {
                    if (value != null) _selectScope(_unitId, value);
                  },
          ),
          if (_unitId.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text(
                'This historical work has no saved unit link. It is kept separate from named units.',
              ),
            ),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: _busy ? null : _addUnitNumber,
            icon: const Icon(Icons.add_rounded),
            label: Text(_savingUnit ? 'Saving unit…' : 'Save a unit number'),
          ),
        ],
      ),
    );
  }

  String _criterionLabel(String code) {
    final criterion = _unit?.criteria
        .where((item) => item.code == code)
        .firstOrNull;
    return criterion == null || criterion.description.isEmpty
        ? code
        : '$code — ${criterion.description}';
  }

  Widget _savedWordingPicker() {
    final options =
        _unit?.criteria
            .where((item) => item.code == _taskCode)
            .firstOrNull
            ?.wordingOptions ??
        <String>[];
    if (options.length < 2) return const SizedBox.shrink();
    // WHY: Several teacher-saved versions may exist. Choosing one changes only
    // this report's draft; it never replaces another learner's saved wording.
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: ValueListenableBuilder<TextEditingValue>(
        valueListenable: _criterionWordingController,
        builder: (context, value, child) => DropdownButtonFormField<String>(
          key: ValueKey('report_wording_$_scopeKey/${value.text}'),
          initialValue: options.contains(value.text) ? value.text : null,
          isExpanded: true,
          itemHeight: null,
          menuMaxHeight: 440,
          decoration: const InputDecoration(
            labelText: 'Saved learning objectives',
            helperText:
                'Choose existing wording or edit below. Save to keep your changes.',
            helperMaxLines: 3,
            border: OutlineInputBorder(),
          ),
          hint: const Text('Choose saved wording'),
          selectedItemBuilder: (context) => options
              .map(
                (wording) =>
                    Text(wording, maxLines: 2, overflow: TextOverflow.ellipsis),
              )
              .toList(),
          items: options
              .map(
                (wording) => DropdownMenuItem(
                  value: wording,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(wording, softWrap: true),
                  ),
                ),
              )
              .toList(),
          onChanged: _busy
              ? null
              : (wording) {
                  if (wording != null) {
                    _criterionWordingController.text = wording;
                  }
                },
        ),
      ),
    );
  }

  List<DropdownMenuItem<String>> _criterionMenuItems() {
    final items = <DropdownMenuItem<String>>[];
    for (final group in ['Pass', 'Merit', 'Distinction']) {
      final criteria =
          _unit?.criteria.where((item) => item.group == group).toList() ?? [];
      if (criteria.isEmpty) continue;
      items.add(
        DropdownMenuItem<String>(
          enabled: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              group,
              style: Theme.of(
                context,
              ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
            ),
          ),
        ),
      );
      for (final criterion in criteria) {
        items.add(
          DropdownMenuItem(
            value: criterion.code,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(_criterionLabel(criterion.code), softWrap: true),
                ),
              ),
            ),
          ),
        );
      }
    }
    return items;
  }

  Future<CriterionDraftReportData> _load() {
    return widget.api.fetchCriterionDraftReport(
      token: widget.session.token,
      studentId: widget.student.id,
      subjectId: widget.subjectId,
      taskCode: _taskCode,
      unitId: _unitId,
    );
  }

  void _seedControllers(CriterionDraftReportData report) {
    _activeTheoryIndices = report.theory.questions
        .map((question) => question.questionIndex)
        .toSet();
    if (_controllersSeeded) {
      for (final question in report.theory.questions) {
        _theoryCommentControllers.putIfAbsent(
          question.questionIndex,
          () => TextEditingController(text: question.teacherComment),
        );
      }
      return;
    }
    final edits = _drafts[_scopeKey];
    _savedEdits = _ReportEdits(
      report.criterionWordingAvailable ? report.criterionWording : '',
      report.essay.teacherComment,
      report.essay.nextTime,
      {
        for (final question in report.theory.questions)
          question.questionIndex: question.teacherComment,
      },
    );
    _criterionWordingController.text =
        edits?.wording ??
        (report.criterionWordingAvailable ? report.criterionWording : '');
    _essayCommentController.text =
        edits?.essayComment ?? report.essay.teacherComment;
    _essayNextTimeController.text = edits?.nextTime ?? report.essay.nextTime;
    for (final controller in _theoryCommentControllers.values) {
      controller.clear();
    }
    for (final question in report.theory.questions) {
      _theoryCommentControllers
              .putIfAbsent(question.questionIndex, TextEditingController.new)
              .text =
          edits?.theory[question.questionIndex] ?? question.teacherComment;
    }
    _controllersSeeded = true;
  }

  void _refresh() {
    if (_busy) return;
    setState(() {
      _future = _navigation == null ? _initialLoad() : _load();
    });
  }

  Future<void> _saveDraft(CriterionDraftReportData report) async {
    if (_busy) return;
    final scope = _scopeKey;
    setState(() => _saving = true);
    try {
      final updated = await widget.api.saveCriterionDraftReport(
        token: widget.session.token,
        studentId: widget.student.id,
        subjectId: widget.subjectId,
        taskCode: _taskCode,
        unitId: _unitId,
        criterionWording: _criterionWordingController.text,
        essayTeacherComment: _essayCommentController.text,
        essayNextTime: _essayNextTimeController.text,
        theoryQuestionComments: report.theory.questions
            .map(
              (question) => {
                'questionIndex': question.questionIndex,
                'comment':
                    _theoryCommentControllers[question.questionIndex]?.text ??
                    '',
              },
            )
            .toList(growable: false),
      );
      if (!mounted) {
        return;
      }
      if (scope != _scopeKey) return;
      _savedEdits = _currentEdits();
      _drafts.remove(scope);
      setState(() {
        _future = Future.value(updated);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Learning objective and report comments saved.'),
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  Future<void> _exportEditableStudentCopy() async {
    if (_busy) return;
    // WHY: Export the saved server report, matching PDF behavior. The existing
    // Save report updates action remains the explicit teacher write boundary.
    setState(() => _exportingCopies.add('student-pptx'));
    try {
      final bytes = await widget.api.exportCriterionStudentPowerpoint(
        token: widget.session.token,
        studentId: widget.student.id,
        subjectId: widget.subjectId,
        taskCode: _taskCode,
        unitId: _unitId,
      );
      if (!mounted) return;
      final saved = await downloadBinaryFile(
        fileName:
            '${widget.student.name}-${_unit?.title ?? "Unassigned"}-$_taskCode-Student-copy.pptx'
                .replaceAll(RegExp(r'[^A-Za-z0-9.-]+'), '-'),
        bytes: bytes,
        mimeType:
            'application/vnd.openxmlformats-officedocument.presentationml.presentation',
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            saved
                ? 'Editable student PowerPoint downloaded.'
                : 'PowerPoint download is available in the web app.',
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
      if (mounted) setState(() => _exportingCopies.remove('student-pptx'));
    }
  }

  Future<void> _exportPdf(String copy) async {
    final copyLabel = copy == 'student' ? 'Student Copy' : 'Teacher Copy';
    setState(() => _exportingCopies.add(copy));
    try {
      final bytes = await widget.api.exportCriterionDraftReportPdf(
        token: widget.session.token,
        studentId: widget.student.id,
        subjectId: widget.subjectId,
        taskCode: _taskCode,
        unitId: _unitId,
        copy: copy,
      );
      final downloaded = await downloadBinaryFile(
        fileName:
            '${widget.student.name}-${_unit?.title ?? "unassigned"}-$_taskCode-$copy-copy.pdf'
                .replaceAll(RegExp(r'[^A-Za-z0-9.-]+'), '-'),
        bytes: bytes,
        mimeType: 'application/pdf',
      );
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            downloaded
                ? '$copyLabel PDF downloaded.'
                : '$copyLabel download is available in the web app.',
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
      if (mounted) {
        setState(() => _exportingCopies.remove(copy));
      }
    }
  }

  Future<void> _copyText(String value, String label) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('$label copied.')));
    }
  }

  Future<void> _downloadEvidence(QuestionEvidenceFileData file) async {
    try {
      final bytes = await widget.api.downloadQuestionEvidence(
        token: widget.session.token,
        evidenceId: file.id,
        asTeacher: true,
      );
      await FilePicker.platform.saveFile(
        dialogTitle: 'Save original evidence',
        fileName: file.originalFileName,
        bytes: Uint8List.fromList(bytes),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  Future<void> _openMarking(String resultPackageId) async {
    if (_busy) return;
    final scope = _scopeKey;
    if (resultPackageId.trim().isEmpty) {
      return;
    }
    MissionPayload? mission;
    for (final candidate in widget.missions) {
      if (candidate.latestResultPackageId == resultPackageId) {
        mission = candidate;
        break;
      }
    }
    if (mission == null) {
      try {
        final pathway = await widget.api.fetchTeacherMissionPathway(
          token: widget.session.token,
          studentId: widget.student.id,
          subjectId: widget.subjectId,
        );
        mission = pathway.missions
            .where((item) => item.latestResultPackageId == resultPackageId)
            .firstOrNull;
      } catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(error.toString())));
        }
        return;
      }
    }
    if (!mounted || scope != _scopeKey) return;
    if (mission == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'This evidence is no longer current. Refresh the report.',
          ),
        ),
      );
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ResultReportScreen(
          session: widget.session,
          mission: mission!,
          student: widget.student,
          resultPackageId: resultPackageId,
          api: widget.api,
        ),
      ),
    );
    if (mounted) {
      // WHY: Returning from the existing scoring flow rebuilds the report from
      // backend evidence so contributions and overall status cannot stay stale.
      _refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).brightness == Brightness.dark
          ? Theme.of(context).scaffoldBackgroundColor
          : AppPalette.backgroundTop,
      appBar: AppBar(
        title: Text(_heading, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: 'Refresh report',
            onPressed: _busy ? null : _refresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: FutureBuilder<CriterionDraftReportData>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return ListView(
              padding: const EdgeInsets.all(AppSpacing.screen),
              children: [
                if (_navigation != null) _navigationPanel(),
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()),
                ),
              ],
            );
          }
          if (snapshot.hasError || snapshot.data == null) {
            return ListView(
              children: [
                if (_navigation != null)
                  Padding(
                    padding: const EdgeInsets.all(AppSpacing.screen),
                    child: _navigationPanel(),
                  ),
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.screen),
                  child: SoftPanel(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          snapshot.error?.toString() ?? 'Report unavailable.',
                        ),
                        const SizedBox(height: AppSpacing.item),
                        TextButton(
                          onPressed: _busy ? null : _refresh,
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          }
          final report = snapshot.data!;
          _seedControllers(report);
          return ListView(
            padding: const EdgeInsets.all(AppSpacing.screen),
            children: [
              _navigationPanel(),
              if (!report.hasSubmittedEvidence)
                const Padding(
                  padding: EdgeInsets.only(bottom: 16),
                  child: Text(
                    'No evidence submitted',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              const SizedBox(height: AppSpacing.item),
              _ReportSection(
                title: 'Learning objective',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _savedWordingPicker(),
                    TextField(
                      key: const Key('criterion_wording_field'),
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                      controller: _criterionWordingController,
                      minLines: 3,
                      maxLines: 8,
                      maxLength: 5000,
                      decoration: InputDecoration(
                        labelText: 'Criterion wording / learning objective',
                        hintText:
                            'Add the qualification wording or learning objective.',
                        helperText:
                            'This wording appears on both exported report copies.',
                        alignLabelWithHint: true,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                    ),
                    if (!report.criterionWordingAvailable)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          'No learning objective is saved yet.',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: AppPalette.textMuted),
                        ),
                      ),
                  ],
                ),
              ),
              _ReportSection(
                title: 'Results overview',
                child: Column(
                  children: [
                    _ObjectiveResultRow(evidence: report.q5),
                    const SizedBox(height: 8),
                    _ObjectiveResultRow(evidence: report.q8),
                  ],
                ),
              ),
              _ReportSection(
                title: 'Essay evidence',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _LabelledSelectableText(
                      label: 'Exact question / Teacher Note',
                      text: report.essay.question,
                    ),
                    _CopyableEvidence(
                      label: 'Student final Essay — exactly as submitted',
                      text: report.essay.finalEssayText,
                      onCopy: () => _copyText(
                        report.essay.finalEssayText,
                        'Student Essay',
                      ),
                    ),
                    Text(
                      report.essay.status == 'scored'
                          ? 'Original score: ${report.essay.scoreCorrect}/${report.essay.scoreTotal} — ${_percent(report.essay.percent)}'
                          : 'Original score: Pending',
                    ),
                    if (report.essay.missionId.isNotEmpty)
                      QuestionReferencePanel(
                        api: widget.api,
                        token: widget.session.token,
                        missionId: report.essay.missionId,
                        questionIndex: 0,
                        actorId: widget.session.user.id,
                        asTeacher: true,
                        allowEdit: !_busy,
                      ),
                    if (report.essay.history != null)
                      _EvidenceHistoryNote(note: report.essay.history!),
                    if (report.essay.resultPackageId.isNotEmpty)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          onPressed: () =>
                              _openMarking(report.essay.resultPackageId),
                          child: const Text('Review marking'),
                        ),
                      ),
                    TextField(
                      key: const Key('essay_report_comment'),
                      controller: _essayCommentController,
                      minLines: 3,
                      maxLines: 6,
                      decoration: const InputDecoration(
                        labelText: 'Teacher Comment',
                      ),
                    ),
                    const SizedBox(height: AppSpacing.item),
                    TextField(
                      controller: _essayNextTimeController,
                      minLines: 2,
                      maxLines: 5,
                      decoration: const InputDecoration(labelText: 'Next time'),
                    ),
                  ],
                ),
              ),
              _ReportSection(
                title: 'Theory evidence',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      report.theory.status == 'scored'
                          ? '${_percent(report.theory.percent)} — ${report.theory.passed ? 'Passed' : 'Not yet passed'}'
                          : 'Pending',
                    ),
                    if (report.theory.history != null)
                      _EvidenceHistoryNote(note: report.theory.history!),
                    if (report.theory.resultPackageId.isNotEmpty)
                      TextButton(
                        onPressed: () =>
                            _openMarking(report.theory.resultPackageId),
                        child: const Text('Review marking'),
                      ),
                    ...report.theory.questions.map(
                      (question) => Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.item),
                        child: SoftPanel(
                          colors:
                              Theme.of(context).brightness == Brightness.dark
                              ? [
                                  Theme.of(
                                    context,
                                  ).colorScheme.surfaceContainerLow,
                                  Theme.of(
                                    context,
                                  ).colorScheme.surfaceContainerLow,
                                ]
                              : const [Color(0xFFF8FBFF), Color(0xFFEEF5FF)],
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Theory Question ${question.questionIndex + 1}',
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                              _LabelledSelectableText(
                                label: 'Exact question asked',
                                text: question.prompt,
                              ),
                              _CopyableEvidence(
                                label: 'Student answer — exactly as submitted',
                                text: question.studentAnswer,
                                onCopy: () => _copyText(
                                  question.studentAnswer,
                                  'Theory answer',
                                ),
                              ),
                              if (report.theory.missionId.isNotEmpty)
                                QuestionReferencePanel(
                                  api: widget.api,
                                  token: widget.session.token,
                                  missionId: report.theory.missionId,
                                  questionIndex: question.questionIndex,
                                  actorId: widget.session.user.id,
                                  asTeacher: true,
                                  allowEdit: !_busy,
                                ),
                              ...question.evidenceFiles.map(
                                (file) => Padding(
                                  padding: const EdgeInsets.only(
                                    bottom: AppSpacing.item,
                                  ),
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.surface,
                                      borderRadius: BorderRadius.circular(18),
                                      border: Border.all(
                                        color: const Color(0xFFD7E2F0),
                                      ),
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.all(12),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              const Icon(
                                                Icons.description_outlined,
                                              ),
                                              const SizedBox(width: 8),
                                              Expanded(
                                                child: Text(
                                                  file.originalFileName,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ),
                                              IconButton(
                                                tooltip: 'Download original',
                                                onPressed: () =>
                                                    _downloadEvidence(file),
                                                icon: const Icon(
                                                  Icons.download_rounded,
                                                ),
                                              ),
                                            ],
                                          ),
                                          Text(
                                            '${file.detectedType.toUpperCase()} · ${file.previewAvailable ? 'Preview available' : 'Preview unavailable'}',
                                            style: Theme.of(
                                              context,
                                            ).textTheme.bodySmall,
                                          ),
                                          if (file.previewAvailable)
                                            ExpansionTile(
                                              tilePadding: EdgeInsets.zero,
                                              title: const Text(
                                                'Open extracted evidence',
                                              ),
                                              children: [
                                                StructuredEvidencePreview(
                                                  file: file,
                                                ),
                                              ],
                                            )
                                          else
                                            Padding(
                                              padding: const EdgeInsets.only(
                                                top: 6,
                                              ),
                                              child: Text(
                                                file.extractionError,
                                                style: Theme.of(
                                                  context,
                                                ).textTheme.bodySmall,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              Text(
                                'Original teacher score: ${question.originalTeacherScore == null ? 'Pending' : '${_number(question.originalTeacherScore!)}/100'}',
                              ),
                              const SizedBox(height: AppSpacing.item),
                              TextField(
                                key: Key(
                                  'theory_report_comment_${question.questionIndex}',
                                ),
                                controller:
                                    _theoryCommentControllers[question
                                        .questionIndex],
                                minLines: 2,
                                maxLines: 5,
                                decoration: const InputDecoration(
                                  labelText: 'Teacher Comment',
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              _ReportSection(
                title: 'Assessment evidence',
                child: Column(
                  children: [
                    _ObjectiveResultRow(evidence: report.assessmentA),
                    const SizedBox(height: 8),
                    _ObjectiveResultRow(
                      evidence: report.assessmentB,
                      optional: true,
                    ),
                  ],
                ),
              ),
              _ReportSection(
                title: '${report.taskCode} Score calculation',
                child: CriterionReportCalculationPanel(report: report),
              ),
              _ReportSection(
                title: 'Final ${report.taskCode} Status',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      report.criterionPassed ? 'PASSED' : 'Not yet achieved',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: report.criterionPassed
                            ? AppPalette.aqua
                            : AppPalette.navy,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(report.criterionReason),
                  ],
                ),
              ),
              GradientButton(
                label: _saving ? 'Saving report...' : 'Save report updates',
                colors: AppPalette.teacherGradient,
                onPressed: _busy ? () {} : () => _saveDraft(report),
              ),
              const SizedBox(height: AppSpacing.compact),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  key: const Key('download_editable_student_copy'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(48, 48),
                  ),
                  onPressed: _busy ? null : _exportEditableStudentCopy,
                  icon: const Icon(Icons.slideshow_rounded),
                  label: Text(
                    _exportingCopies.contains('student-pptx')
                        ? 'Preparing student copy…'
                        : 'Download student copy (.pptx)',
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.compact),
              LayoutBuilder(
                builder: (context, constraints) {
                  final buttonWidth = constraints.maxWidth < 620
                      ? constraints.maxWidth
                      : (constraints.maxWidth - AppSpacing.compact) / 2;
                  return Wrap(
                    spacing: AppSpacing.compact,
                    runSpacing: AppSpacing.compact,
                    children: [
                      SizedBox(
                        width: buttonWidth,
                        child: OutlinedButton.icon(
                          key: const Key('export_student_report_copy'),
                          onPressed: _busy ? null : () => _exportPdf('student'),
                          icon: const Icon(Icons.school_rounded),
                          label: Text(
                            _exportingCopies.contains('student')
                                ? 'Preparing Student Copy...'
                                : 'Export Student Copy',
                          ),
                        ),
                      ),
                      SizedBox(
                        width: buttonWidth,
                        child: OutlinedButton.icon(
                          key: const Key('export_teacher_report_copy'),
                          onPressed: _busy ? null : () => _exportPdf('teacher'),
                          icon: const Icon(Icons.picture_as_pdf_rounded),
                          label: Text(
                            _exportingCopies.contains('teacher')
                                ? 'Preparing Teacher Copy...'
                                : 'Export Teacher Copy',
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: AppSpacing.section),
            ],
          );
        },
      ),
    );
  }
}

String _number(double value) {
  return value == value.roundToDouble()
      ? value.toInt().toString()
      : value.toStringAsFixed(2);
}

String _percent(double? value) =>
    value == null ? 'Pending' : '${_number(value)}%';

class _ReportSection extends StatelessWidget {
  const _ReportSection({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.item),
      child: SoftPanel(
        colors: Theme.of(context).brightness == Brightness.dark
            ? [
                Theme.of(context).colorScheme.surface,
                Theme.of(context).colorScheme.surface,
              ]
            : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: AppSpacing.item),
            child,
          ],
        ),
      ),
    );
  }
}

class _ObjectiveResultRow extends StatelessWidget {
  const _ObjectiveResultRow({required this.evidence, this.optional = false});

  final CriterionReportObjectiveEvidence evidence;
  final bool optional;

  @override
  Widget build(BuildContext context) {
    final result = evidence.status == 'scored'
        ? '${evidence.correct}/${evidence.total} — ${_percent(evidence.percent)} — ${evidence.passed ? 'Passed' : 'Not yet passed'}'
        : evidence.status == 'not_created'
        ? 'Not created'
        : 'Pending';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.item),
      decoration: BoxDecoration(
        color: Theme.of(context).brightness == Brightness.dark
            ? Theme.of(context).colorScheme.surfaceContainerLow
            : const Color(0xFFF7FAFF),
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            optional ? '${evidence.label} · Optional' : evidence.label,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 4),
          Text(result),
          ...evidence.questionEvidenceFiles.map(
            (file) => Padding(
              padding: const EdgeInsets.only(top: 10),
              child: StructuredEvidencePreview(file: file),
            ),
          ),
        ],
      ),
    );
  }
}

class _LabelledSelectableText extends StatelessWidget {
  const _LabelledSelectableText({required this.label, required this.text});

  final String label;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.item),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 4),
          SafeLinkText(text.trim().isEmpty ? 'Pending' : text),
        ],
      ),
    );
  }
}

class _CopyableEvidence extends StatelessWidget {
  const _CopyableEvidence({
    required this.label,
    required this.text,
    required this.onCopy,
  });

  final String label;
  final String text;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.item),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: text.trim().isEmpty ? null : onCopy,
                icon: const Icon(Icons.copy_rounded, size: 18),
                label: const Text('Copy'),
              ),
            ],
          ),
          SafeLinkText(text.trim().isEmpty ? 'Pending' : text),
        ],
      ),
    );
  }
}

class _EvidenceHistoryNote extends StatelessWidget {
  const _EvidenceHistoryNote({required this.note});

  final CriterionReportHistoryNote note;

  @override
  Widget build(BuildContext context) {
    final parsed = note.at == null
        ? null
        : DateTime.tryParse(note.at!)?.toLocal();
    final timestamp = parsed == null
        ? ''
        : '${parsed.year}-${parsed.month.toString().padLeft(2, '0')}-${parsed.day.toString().padLeft(2, '0')} '
              '${parsed.hour.toString().padLeft(2, '0')}:${parsed.minute.toString().padLeft(2, '0')}';
    return Container(
      key: Key('evidence_history_${note.kind}'),
      width: double.infinity,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).brightness == Brightness.dark
            ? Theme.of(context).colorScheme.surfaceContainerLow
            : const Color(0xFFF6F8FB),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFDCE3EC)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            note.title,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          Text(
            [
              note.detail,
              timestamp,
            ].where((value) => value.isNotEmpty).join(' · '),
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: AppPalette.textMuted),
          ),
        ],
      ),
    );
  }
}

class CriterionReportCalculationPanel extends StatelessWidget {
  const CriterionReportCalculationPanel({super.key, required this.report});

  final CriterionDraftReportData report;

  @override
  Widget build(BuildContext context) {
    final secured = report.securedContribution.clamp(0, 100).toDouble();
    final isPending = report.calculationStatus == 'pending';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: AppSpacing.compact,
          runSpacing: AppSpacing.compact,
          children: [
            _CalculationMetric(
              label: 'Current secured',
              value: '${secured.toStringAsFixed(2)} / 100',
              color: AppPalette.primaryBlue,
            ),
            _CalculationMetric(
              label: 'Overall ${report.taskCode} score',
              value: isPending ? 'Pending' : _percent(report.overallPercent),
              color: isPending ? AppPalette.sun : AppPalette.mint,
              valueKey: const Key('criterion_report_overall_score'),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.compact),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            key: const Key('criterion_report_secured_progress'),
            minHeight: 8,
            value: secured / 100,
            backgroundColor: const Color(0xFFE8EDF6),
            valueColor: const AlwaysStoppedAnimation<Color>(
              AppPalette.primaryBlue,
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          isPending
              ? 'The overall score will appear when every required result is available.'
              : 'All required results are included in the overall score.',
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: AppPalette.textMuted),
        ),
        const SizedBox(height: AppSpacing.item),
        LayoutBuilder(
          builder: (context, constraints) {
            final useTable = constraints.maxWidth >= 680;
            return Column(
              children: [
                if (useTable) const _CalculationHeader(),
                ...report.calculationRows.map(
                  (row) => _CalculationRow(row: row, useTable: useTable),
                ),
                _CalculationTotalRow(useTable: useTable),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _CalculationMetric extends StatelessWidget {
  const _CalculationMetric({
    required this.label,
    required this.value,
    required this.color,
    this.valueKey,
  });

  final String label;
  final String value;
  final Color color;
  final Key? valueKey;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 190),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: AppPalette.textMuted),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            key: valueKey,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurface,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _CalculationHeader extends StatelessWidget {
  const _CalculationHeader();

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelMedium?.copyWith(
      color: AppPalette.textMuted,
      fontWeight: FontWeight.w700,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 7),
      child: Row(
        children: [
          Expanded(flex: 4, child: Text('Evidence', style: style)),
          Expanded(flex: 2, child: Text('Result', style: style)),
          Expanded(flex: 2, child: Text('Weight', style: style)),
          Expanded(flex: 2, child: Text('Contribution', style: style)),
        ],
      ),
    );
  }
}

class _CalculationRow extends StatelessWidget {
  const _CalculationRow({required this.row, required this.useTable});

  final CriterionReportCalculationRow row;
  final bool useTable;

  @override
  Widget build(BuildContext context) {
    final result = _percent(row.percent);
    final weight = '${_number(row.weightPercent)}%';
    final contribution = row.contribution == null
        ? 'Pending'
        : row.contribution!.toStringAsFixed(2);
    final resultStyle = Theme.of(context).textTheme.bodyMedium?.copyWith(
      color: row.contribution == null
          ? Theme.of(context).colorScheme.onSurfaceVariant
          : Theme.of(context).colorScheme.onSurface,
      fontWeight: FontWeight.w700,
    );

    return Container(
      key: Key('criterion_calculation_${row.key}'),
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Theme.of(context).brightness == Brightness.dark
            ? Theme.of(context).colorScheme.surfaceContainerLow
            : const Color(0xFFF7FAFF),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E9F4)),
      ),
      child: useTable
          ? Row(
              children: [
                Expanded(
                  flex: 4,
                  child: Text(
                    row.label,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Expanded(flex: 2, child: Text(result, style: resultStyle)),
                Expanded(flex: 2, child: Text(weight)),
                Expanded(
                  flex: 2,
                  child: Text(contribution, style: resultStyle),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  row.label,
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text('$result × $weight = $contribution', style: resultStyle),
              ],
            ),
    );
  }
}

class _CalculationTotalRow extends StatelessWidget {
  const _CalculationTotalRow({required this.useTable});

  final bool useTable;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
      child: useTable
          ? Row(
              children: [
                Expanded(
                  flex: 6,
                  child: Text(
                    'Total weight',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Expanded(
                  flex: 4,
                  child: Text(
                    '100%',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            )
          : Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Total weight',
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w800),
                ),
                Text(
                  '100%',
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w800),
                ),
              ],
            ),
    );
  }
}

// WHAT: In-memory edits for one report scope. WHY: Switching must not lose or
// cross-fill unsaved comments. HOW: Restore by exact unit ID and criterion code.
class _ReportEdits {
  const _ReportEdits(
    this.wording,
    this.essayComment,
    this.nextTime,
    this.theory,
  );
  final String wording;
  final String essayComment;
  final String nextTime;
  final Map<int, String> theory;

  bool sameAs(_ReportEdits? other) =>
      other != null &&
      wording == other.wording &&
      essayComment == other.essayComment &&
      nextTime == other.nextTime &&
      theory.length == other.theory.length &&
      theory.entries.every((entry) => other.theory[entry.key] == entry.value);
}
