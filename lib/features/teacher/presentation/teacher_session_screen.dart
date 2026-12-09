/**
 * WHAT:
 * TeacherSessionScreen lets a teacher review the timetable, prepare AI mission
 * drafts, publish missions, review result history, and upload paper
 * assessments.
 * WHY:
 * Teachers need a date-aware authoring surface that respects timetable
 * ownership, lesson-slot boundaries, and review-before-publish rules.
 * HOW:
 * Load the selected student's timetable and derive the active lesson slot from
 * the selected date plus the current teacher's ownership of that slot, then
 * keep mission and paper-result actions separated inside one workspace. Mission
 * results use local search, sorting, and eight-item pages without changing data.
 * Saved results combine subject/date filters with task-focus and type filters.
 * Tests & Exams opens the selected learner's saved draft and published papers.
 * View All Students lists assigned learners and their server-backed certification
 * evidence using the same status chips as the selected learner. Saved profile
 * avatars identify each row; ordered bar steps show each completed criterion.
 * Each learner can download a section-editable consolidation PowerPoint.
 * Each student row offers a static teacher PDF, editable student PowerPoint,
 * and PDF ZIP of current Task Focus reports and evidence grouped by unit.
 * Teacher list buttons use saved-work dates and the school’s configured half-terms.
 * Task Focus ZIP selection uses school-configured half-terms and marked work.
 * A local appearance toggle changes the home canvas while preserving dashboard colours.
 * Temporary student-device access skips session persistence and pops on sign-out.
 * Owner-approved Christmas controls default to Interactive with free voices and
 * effects; presentation never changes the selected student settings.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments

import 'dart:async';

import 'package:flutter/material.dart';
import '../../../shared/widgets/student_seasonal_theme_panel.dart';
import '../../../shared/widgets/pong_access_panel.dart';
import '../../student/presentation/student_christmas_decorations.dart';
import '../../../shared/models/christmas_voice_pack.dart';

import '../../../core/constants/app_palette.dart';
import '../../../core/constants/app_spacing.dart';
import '../../../core/constants/student_year_groups.dart';
import '../../../core/constants/task_focus_codes.dart';
import '../../../core/utils/auth_session_store.dart';
import '../../../core/utils/download_text_file.dart';
import '../../../core/utils/download_binary_file.dart';
import '../../../core/utils/focus_mission_api.dart';
import '../../../shared/models/focus_mission_models.dart';
import '../../../shared/widgets/focus_scaffold.dart';
import '../../../shared/widgets/avatar_badge.dart';
import '../../../shared/widgets/criterion_filter_bar.dart';
import '../../../shared/widgets/gradient_button.dart';
import '../../../shared/widgets/notification_panel.dart';
import '../../../shared/widgets/profile_avatar_button.dart';
import '../../../shared/widgets/profile_sheet.dart';
import '../../../shared/widgets/soft_panel.dart';
import '../../../shared/widgets/result_history_filter_bar.dart';
import '../../../shared/widgets/student_year_group_filter.dart';
import '../../../shared/widgets/student_year_group_panel.dart';
import '../../../shared/widgets/weekly_timetable_calendar.dart';
import '../../auth/presentation/role_selection_screen.dart';
import '../models/result_report_presentation.dart';
import 'assessment_mode_screen.dart';
import 'criterion_review_sheet.dart';
import 'mission_builder_sheet.dart';
import 'mission_reuse_sheet.dart';
import 'result_report_screen.dart';
import 'standalone_paper_screen.dart';
import 'student_criterion_missions_screen.dart';
import 'teacher_analytics_screen.dart';

const String _allTeacherResultSubjectsFilterLabel = 'My subjects';
const String _allTeacherResultDatesFilterLabel = 'All dates';
const List<String> _teacherTimetableRoomOptions = <String>[
  'Room 1',
  'Room 2',
  'Room 3',
  'Room 4',
  'Room 5',
  'Room 6',
  'Room 7',
  'Room 8',
];
const String _noTeacherStudentsMessage =
    'No students are assigned to this teacher yet.';

bool canShowTeacherEvidenceActions(MissionPayload mission) {
  final format = (mission.namingDraftFormat ?? mission.draftFormat)
      .trim()
      .toUpperCase();
  return mission.latestResultPackageId.trim().isNotEmpty &&
      mission.evidenceCurrentExcluded == false &&
      (format == 'THEORY' || format == 'ESSAY_BUILDER');
}

String _formatTeacherMissionDate(String? value) {
  if (value == null || value.trim().isEmpty) {
    return 'No date';
  }
  final parsed = DateTime.tryParse(value)?.toLocal();
  if (parsed == null) {
    return value;
  }
  final month = parsed.month.toString().padLeft(2, '0');
  final day = parsed.day.toString().padLeft(2, '0');
  return '$day/$month/${parsed.year}';
}

class TeacherSessionScreen extends StatefulWidget {
  const TeacherSessionScreen({
    super.key,
    required this.session,
    this.api,
    this.persistSession = true,
  });

  final AuthSession session;
  final FocusMissionApi? api;
  final bool persistSession;

  @override
  State<TeacherSessionScreen> createState() => _TeacherSessionScreenState();
}

class _TeacherSessionScreenState extends State<TeacherSessionScreen> {
  Brightness? _homeAppearance;

  void _toggleHomeAppearance() {
    // WHY: Rebuild presentation only; keep the selected learner, unsaved lesson
    // notes and loaded workspace intact when changing the background.
    setState(() {
      _homeAppearance =
          (_homeAppearance ?? MediaQuery.platformBrightnessOf(context)) ==
              Brightness.dark
          ? Brightness.light
          : Brightness.dark;
    });
  }

  Widget get _appearanceAction => AppearanceToggleButton(
    isDark:
        (_homeAppearance ?? MediaQuery.platformBrightnessOf(context)) ==
        Brightness.dark,
    onPressed: _toggleHomeAppearance,
  );
  late final FocusMissionApi _api;
  final AuthSessionStore _sessionStore = AuthSessionStore();
  final GlobalKey<FormState> _createStudentFormKey = GlobalKey<FormState>();
  final TextEditingController _notesController = TextEditingController();
  final TextEditingController _studentNameController = TextEditingController();
  final TextEditingController _studentEmailController = TextEditingController();
  final TextEditingController _studentPasswordController =
      TextEditingController();

  late AuthSession _session;
  late Future<TeacherWorkspaceData> _future;
  String _selectedStudentId = '';
  String _selectedResultSubject = _allTeacherResultSubjectsFilterLabel;
  String _selectedResultDate = _allTeacherResultDatesFilterLabel;
  String _selectedResultTaskCode = 'All';
  ResultHistoryTypeFilter _selectedResultType = ResultHistoryTypeFilter.all;
  String _createStudentYearGroup = '';
  String _selectedStudentYearGroup = '';

  String _selectedLesson = 'Morning';
  String _selectedBehaviour = 'No Issues';
  late DateTime _selectedLessonDate;
  bool _isSaving = false;
  List<MissionPayload>? _draftMissions;
  List<MissionPayload>? _recentMissions;
  List<ResultHistoryItem>? _studentResults;
  List<SessionSummary>? _recentSessions;
  List<CriterionOverview>? _criteria;
  NotificationInboxData? _notificationInbox;
  List<TargetSummary>? _targets;
  final Map<String, _TeacherSessionCommentPreview>
  _savedTeacherSessionCommentOverrides =
      <String, _TeacherSessionCommentPreview>{};
  bool _isUpdatingTargets = false;
  bool _isRefreshingTargets = false;
  bool _isSelectingDraftMissions = false;
  bool _isArchivingDraftMissions = false;
  bool _isDeletingDraftMissions = false;
  final Set<String> _selectedDraftMissionIds = <String>{};
  final Set<String> _sendingResultMissionIds = <String>{};
  final Set<String> _resultEvidenceActionMissionIds = <String>{};
  bool _showCreateStudentPanel = false;
  bool _isCreatingStudent = false;
  bool _isSavingStudentYearGroup = false;
  bool _isSavingTeacherTimetable = false;
  bool _showTeacherTimetableEditor = false;
  bool _isAssignedMissionsExpanded = false;
  bool _isStudentResultsExpanded = false;
  bool _isQualificationReviewExpanded = false;
  bool _isLessonPanelExpanded = false;
  bool _isDownloadingDayResults = false;
  String _downloadingResultPackageId = '';
  String _selectedTeacherTimetableSessionType = 'morning';
  String _selectedTeacherTimetableSubjectId = '';
  String _selectedTeacherTimetableRoom = _teacherTimetableRoomOptions.first;
  AppUser? _lastCreatedStudent;
  int _workspaceLoadGeneration = 0;
  bool _isLoadingSupplementalWorkspace = false;
  Object? _supplementalWorkspaceError;

  @override
  void initState() {
    super.initState();
    _api = widget.api ?? FocusMissionApi();
    _session = widget.session;
    _persistSessionSnapshot();
    final now = DateTime.now();
    _selectedLessonDate = DateTime(now.year, now.month, now.day);
    final generation = ++_workspaceLoadGeneration;
    _future = _loadWorkspace(
      generation: generation,
      requestedStudentId: _selectedStudentId,
    );
  }

  Future<void> _persistSessionSnapshot() async {
    // WHY: Temporary teacher access must preserve the student login on disk.
    if (!widget.persistSession) return;
    try {
      await _sessionStore.saveSession(_session);
    } catch (_) {}
  }

  Future<TeacherWorkspaceData> _loadWorkspace({
    required int generation,
    required String requestedStudentId,
  }) async {
    final requestedDateKey = _dateKey(_selectedLessonDate);
    final workspace = await _api.loadTeacherWorkspace(
      session: _session,
      selectedStudentId: requestedStudentId,
      dateKey: requestedDateKey,
      includeSupplementalData: false,
    );

    if (generation != _workspaceLoadGeneration) {
      // WHY: A slower response from a previous student selection must never
      // mutate the currently selected learner's visible workspace state.
      return workspace;
    }

    _selectedStudentId = workspace.selectedStudent.id;
    _selectedStudentYearGroup = workspace.selectedStudent.yearGroup.trim();
    _recentSessions ??= workspace.selectedDashboard.recentSessions;
    _syncTeacherTimetableEditor(workspace, _selectedLessonDate);
    _isLoadingSupplementalWorkspace = true;
    _supplementalWorkspaceError = null;
    unawaited(
      _loadSupplementalWorkspace(workspace, generation, requestedDateKey),
    );
    return workspace;
  }

  Future<void> _loadSupplementalWorkspace(
    TeacherWorkspaceData workspace,
    int generation,
    String requestedDateKey,
  ) async {
    try {
      final supplemental = await _api.loadTeacherWorkspaceSupplemental(
        session: workspace.session,
        studentId: workspace.selectedStudent.id,
        dateKey: requestedDateKey,
      );
      if (!mounted ||
          generation != _workspaceLoadGeneration ||
          workspace.selectedStudent.id != _selectedStudentId) {
        // WHY: Student switching can finish before an earlier background batch;
        // discarding that batch prevents cross-student data from flashing.
        return;
      }

      setState(() {
        _criteria = supplemental.criteria;
        _draftMissions = supplemental.draftMissions;
        _recentMissions = supplemental.recentMissions;
        _studentResults = supplemental.studentResults;
        _notificationInbox = supplemental.notificationInbox;
        if (_dateKey(_selectedLessonDate) == requestedDateKey) {
          // WHY: A teacher may change lesson date while secondary data loads;
          // only the batch for the still-selected date may replace its targets.
          _targets = _sortTargets(supplemental.targets);
        }
        final resultSubjectFilters = _buildStudentResultSubjectFilters(
          supplemental.studentResults,
        );
        if (!resultSubjectFilters.contains(_selectedResultSubject)) {
          _selectedResultSubject = _allTeacherResultSubjectsFilterLabel;
        }
        final resultDateFilters = _buildStudentResultDateFilters(
          supplemental.studentResults,
        );
        if (!resultDateFilters.contains(_selectedResultDate)) {
          _selectedResultDate = _allTeacherResultDatesFilterLabel;
        }
        _isLoadingSupplementalWorkspace = false;
        _supplementalWorkspaceError = null;
      });
    } catch (error) {
      if (!mounted ||
          generation != _workspaceLoadGeneration ||
          workspace.selectedStudent.id != _selectedStudentId) {
        return;
      }
      setState(() {
        // WHY: Secondary panel failures stay recoverable and must not replace
        // the already usable timetable and student controls with a full loader.
        _isLoadingSupplementalWorkspace = false;
        _supplementalWorkspaceError = error;
      });
    }
  }

  void _retrySupplementalWorkspace(TeacherWorkspaceData workspace) {
    if (_isLoadingSupplementalWorkspace) {
      return;
    }
    setState(() {
      _isLoadingSupplementalWorkspace = true;
      _supplementalWorkspaceError = null;
    });
    unawaited(
      _loadSupplementalWorkspace(
        workspace,
        _workspaceLoadGeneration,
        _dateKey(_selectedLessonDate),
      ),
    );
  }

  Future<void> _refreshTargetsForSelectedLessonDate(
    TeacherWorkspaceData workspace,
    DateTime date,
  ) async {
    if (_isRefreshingTargets) {
      return;
    }

    final generation = _workspaceLoadGeneration;
    final studentId = workspace.selectedStudent.id;
    final requestedDateKey = _dateKey(date);
    setState(() => _isRefreshingTargets = true);
    try {
      final overview = await _api.fetchMentorOverview(
        token: workspace.session.token,
        studentId: studentId,
        dateKey: requestedDateKey,
      );
      if (!mounted ||
          generation != _workspaceLoadGeneration ||
          studentId != _selectedStudentId ||
          requestedDateKey != _dateKey(_selectedLessonDate)) {
        // WHY: Date and student changes invalidate target responses from the
        // previous selection, even when that older request finishes later.
        return;
      }
      setState(() => _targets = _sortTargets(overview.targets));
    } catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      if (mounted) {
        setState(() => _isRefreshingTargets = false);
      }
    }
  }

  bool _isNoAssignedStudentsError(Object? error) =>
      error.toString().contains(_noTeacherStudentsMessage);

  String _buildCreateStudentSummary() {
    if (_lastCreatedStudent != null) {
      return 'Last created: ${_lastCreatedStudent!.name}';
    }
    return 'Create a student account and assign that learner to your teacher workspace immediately.';
  }

  void _toggleAssignedMissionsExpanded() {
    setState(() {
      // WHY: Large review panels stay collapsed by default so the teacher can
      // scan the workspace quickly on laptop-height screens.
      _isAssignedMissionsExpanded = !_isAssignedMissionsExpanded;
    });
  }

  void _toggleQualificationReview() {
    setState(() {
      // WHY: Review remains available without occupying dashboard space until
      // the teacher opens the utility for the selected learner.
      _isQualificationReviewExpanded = !_isQualificationReviewExpanded;
    });
  }

  void _toggleStudentResultsExpanded() {
    setState(() {
      // WHY: Result history grows fast, so opening it on demand prevents it
      // from pushing the lesson controls too far below the fold.
      _isStudentResultsExpanded = !_isStudentResultsExpanded;
    });
  }

  void _toggleLessonPanelExpanded() {
    setState(() {
      // WHY: Lesson notes and target tracking are still needed, but they should
      // not consume space until the teacher is ready to review them.
      _isLessonPanelExpanded = !_isLessonPanelExpanded;
    });
  }

  Widget _buildSupplementalWorkspaceStatus(TeacherWorkspaceData workspace) {
    final failed = _supplementalWorkspaceError != null;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: failed
            ? AppPalette.orange.withValues(alpha: 0.1)
            : AppPalette.primaryBlue.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(
          color: failed
              ? AppPalette.orange.withValues(alpha: 0.28)
              : AppPalette.primaryBlue.withValues(alpha: 0.16),
        ),
      ),
      child: Row(
        children: [
          if (_isLoadingSupplementalWorkspace)
            const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else
            const Icon(
              Icons.info_outline_rounded,
              size: 20,
              color: AppPalette.orange,
            ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              failed
                  ? 'The core workspace is ready. Some supporting panels could not load.'
                  : 'Workspace ready. Loading reviews and history in the background...',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: AppPalette.navy,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (failed)
            TextButton(
              onPressed: () => _retrySupplementalWorkspace(workspace),
              child: const Text('Retry'),
            ),
        ],
      ),
    );
  }

  void _reloadTeacherWorkspaceForStudent(String studentId) {
    // WHY: Student selection drives every teacher-owned section on this screen,
    // so switching or creating a student must clear learner-specific caches
    // before reloading the workspace.
    _selectedStudentId = studentId;
    _draftMissions = null;
    _recentMissions = null;
    _studentResults = null;
    _recentSessions = null;
    _criteria = null;
    _targets = null;
    _notificationInbox = null;
    _savedTeacherSessionCommentOverrides.clear();
    _selectedResultSubject = _allTeacherResultSubjectsFilterLabel;
    _selectedResultDate = _allTeacherResultDatesFilterLabel;
    _selectedResultTaskCode = 'All';
    _selectedResultType = ResultHistoryTypeFilter.all;
    _isSelectingDraftMissions = false;
    _isDeletingDraftMissions = false;
    _selectedDraftMissionIds.clear();
    _isAssignedMissionsExpanded = false;
    _isStudentResultsExpanded = false;
    _isQualificationReviewExpanded = false;
    _isLessonPanelExpanded = false;
    _isLoadingSupplementalWorkspace = false;
    _supplementalWorkspaceError = null;
    final generation = ++_workspaceLoadGeneration;
    _future = _loadWorkspace(
      generation: generation,
      requestedStudentId: studentId,
    );
  }

  @override
  void dispose() {
    _notesController.dispose();
    _studentNameController.dispose();
    _studentEmailController.dispose();
    _studentPasswordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => StudentChristmasDecorations(
    theme: 'christmas',
    animationLevel: 'interactive',
    approvedVoicePack: ChristmasVoicePack.version,
    session: _session,
    // WHY: The owner approved this free presentation for all teachers. Explicit
    // staff settings never query or modify the selected learner's preference.
    builder: (context, ornaments, santa) => _buildWorkspace(context, ornaments),
  );

  Widget _buildWorkspace(BuildContext context, Widget ornaments) {
    return FocusScaffold(
      canvasBrightness:
          _homeAppearance ?? MediaQuery.platformBrightnessOf(context),
      child: FutureBuilder<TeacherWorkspaceData>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const _LoadingState(label: 'Loading teacher workspace...');
          }

          if (snapshot.hasError) {
            if (_isNoAssignedStudentsError(snapshot.error)) {
              return SingleChildScrollView(
                padding: const EdgeInsets.all(AppSpacing.screen),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _Header(
                      onBack: () => Navigator.of(context).pop(),
                      title: _session.user.name,
                      user: _session.user,
                      onLogout: _signOut,
                      onProfileTap: _openProfile,
                      appearanceAction: _appearanceAction,
                    ),
                    ornaments,
                    const SizedBox(height: AppSpacing.section),
                    SoftPanel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'No Students Yet',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Create the first student account here and that learner will be assigned to you immediately.',
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(color: AppPalette.textMuted),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.item),
                    _buildCreateStudentPanel(
                      title: 'Add Your First Student',
                      subtitle:
                          'Create a student account and open that learner in your teacher workspace immediately.',
                      allowCollapse: false,
                    ),
                  ],
                ),
              );
            }

            return _ErrorState(
              message: snapshot.error.toString(),
              onBack: () => Navigator.of(context).pop(),
            );
          }

          final workspace = snapshot.data!;
          final criteria = _criteria ?? workspace.criteria;
          final draftMissions = _draftMissions ?? workspace.draftMissions;
          final assessmentDraftMissions = draftMissions
              .where(_isAssessmentDraft)
              .toList(growable: false);
          final dailyDraftMissions = draftMissions
              .where((mission) => !_isAssessmentDraft(mission))
              .toList(growable: false);
          final recentMissions = _recentMissions ?? workspace.recentMissions;
          final studentResults = _studentResults ?? workspace.studentResults;
          final resultSubjectFilters = _buildStudentResultSubjectFilters(
            studentResults,
          );
          final resultDateFilters = _buildStudentResultDateFilters(
            studentResults,
          );
          final resultFilterBase = _filterStudentResults(
            studentResults,
            subject: _selectedResultSubject,
            dateKey: _selectedResultDate,
          );
          // WHY: All result filters compose locally inside the existing
          // authorised history; no score or qualification state is changed.
          final filteredStudentResults = filterResultHistory(
            resultFilterBase,
            taskCode: _selectedResultTaskCode,
            type: _selectedResultType,
          );
          final downloadDayResults = _resultsForSelectedDownloadDay(
            filteredStudentResults,
          );
          final targets = _targets ?? workspace.targets;
          final studentCertification =
              workspace.selectedDashboard.subjectCertification;
          final teacherCertificationSubjects =
              _teacherOwnedCertificationSubjects(
                timetable: workspace.timetable,
                certifications: studentCertification,
              );
          final notificationInbox =
              _notificationInbox ?? workspace.notificationInbox;
          final teacherCriteria = criteria
              .where(
                (criterion) => _teacherSubjectMatches(criterion.subject?.name),
              )
              .toList(growable: false);
          final schedule = _scheduleForDate(
            workspace.timetable,
            _selectedLessonDate,
          );
          final activeLesson = _resolvedLessonForTeacher(schedule);
          final selectedSubject = activeLesson == 'Morning'
              ? schedule?.morningMission
              : schedule?.afternoonMission;
          final paperActions = <Widget>[
            // WHY: Saved papers need a visible entry separate from creation,
            // without adding another row to the compact student context card.
            OutlinedButton.icon(
              key: const Key('open_tests_exams'),
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => StandalonePaperLibraryScreen(
                    session: _session,
                    student: workspace.selectedStudent,
                    students: workspace.students,
                    api: _api,
                  ),
                ),
              ),
              style: _missionOutlinedActionStyle(
                foregroundColor: _draftMissionAccent,
              ),
              icon: const Icon(Icons.folder_open_rounded, size: 16),
              label: const Text('Tests & Exams'),
            ),
            for (final preset in const [
              (DailyMissionFormat.objective, 'Objective', Icons.quiz_outlined),
              (DailyMissionFormat.theory, 'Theory', Icons.short_text_rounded),
              (DailyMissionFormat.essay, 'Essay', Icons.edit_note_rounded),
            ])
              OutlinedButton.icon(
                key: ValueKey('create-daily-${preset.$1.name}'),
                onPressed: () => _openQuickDailyDraft(
                  workspace: workspace,
                  subject: selectedSubject,
                  lessonLabel: activeLesson,
                  format: preset.$1,
                ),
                style: _missionOutlinedActionStyle(
                  foregroundColor: _draftMissionAccent,
                ),
                icon: Icon(preset.$3, size: 16),
                label: Text('Create ${preset.$2}'),
              ),
            OutlinedButton.icon(
              onPressed: () => _openStandalonePaperScreen(
                workspace: workspace,
                selectedSubject: selectedSubject,
                paperKind: 'TEST',
              ),
              style: _missionOutlinedActionStyle(
                foregroundColor: _draftMissionAccent,
              ),
              icon: const Icon(Icons.quiz_outlined, size: 16),
              label: const Text('Create Test'),
            ),
            OutlinedButton.icon(
              onPressed: () => _openStandalonePaperScreen(
                workspace: workspace,
                selectedSubject: selectedSubject,
                paperKind: 'EXAM',
              ),
              style: _missionOutlinedActionStyle(
                foregroundColor: _draftMissionAccent,
              ),
              icon: const Icon(Icons.fact_check_outlined, size: 16),
              label: const Text('Create Exam'),
            ),
          ];
          final selectedTeacher = activeLesson == 'Morning'
              ? schedule?.morningTeacher
              : schedule?.afternoonTeacher;
          final recentSessions =
              _recentSessions ?? workspace.selectedDashboard.recentSessions;
          final teacherOwnsSelectedSlot = _teacherMatchesLessonSlot(
            subject: selectedSubject,
            teacher: selectedTeacher,
          );
          final lessonSummaryChips = <String>[
            activeLesson,
            selectedSubject?.name ?? 'No subject assigned',
            '${targets.length} target${targets.length == 1 ? '' : 's'}',
          ];
          final canCreateFallbackResultUpload = _canCreateFallbackResultUpload(
            selectedSubject,
          );
          final selectedDateIsFuture = _dateOnly(
            _selectedLessonDate,
          ).isAfter(_dateOnly(DateTime.now()));
          final canManageTargetsForSelectedLesson =
              selectedSubject != null &&
              teacherOwnsSelectedSlot &&
              !selectedDateIsFuture;
          final uploadResultHelperText = canCreateFallbackResultUpload
              ? 'Upload Result creates a standalone paper assessment for ${selectedSubject?.name ?? 'this lesson'} on ${_dateKey(_selectedLessonDate)} using the selected timetable date above.'
              : selectedDateIsFuture
              ? 'Select today or a past timetable date before uploading a result.'
              : 'Pick a valid lesson subject before uploading a paper result.';
          final savedLessonComment = _resolveSavedTeacherComment(
            studentId: workspace.selectedStudent.id,
            subject: selectedSubject,
            lessonLabel: activeLesson,
            selectedDate: _selectedLessonDate,
            recentSessions: recentSessions,
          );

          return SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.screen),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Header(
                  onBack: () => Navigator.of(context).pop(),
                  title: _session.user.name,
                  user: _session.user,
                  onLogout: _signOut,
                  onProfileTap: _openProfile,
                  appearanceAction: _appearanceAction,
                ),
                ornaments,
                const SizedBox(height: AppSpacing.section),
                _StudentContextCard(
                  student: workspace.selectedStudent,
                  date: _selectedLessonDate,
                  onStudentTap: () => _openStudentPicker(workspace),
                  actions: [
                    OutlinedButton.icon(
                      onPressed: () => _openStudentPicker(workspace),
                      style: _missionOutlinedActionStyle(),
                      icon: const Icon(Icons.swap_horiz_rounded, size: 16),
                      label: const Text('Switch student'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => setState(
                        () =>
                            _showCreateStudentPanel = !_showCreateStudentPanel,
                      ),
                      style: _missionOutlinedActionStyle(),
                      icon: Icon(
                        _showCreateStudentPanel
                            ? Icons.keyboard_arrow_up_rounded
                            : Icons.person_add_alt_1_rounded,
                        size: 16,
                      ),
                      label: Text(
                        _showCreateStudentPanel
                            ? 'Hide new student'
                            : 'Add student',
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _openTeacherAnalytics(workspace),
                      style: _missionOutlinedActionStyle(),
                      icon: const Icon(Icons.insights_rounded, size: 16),
                      label: const Text('Open analytics'),
                    ),
                    OutlinedButton.icon(
                      onPressed: workspace.teacherSubjects.isEmpty
                          ? null
                          : () => _openStudentMissionPathway(
                              workspace,
                              selectedSubject,
                            ),
                      style: _missionOutlinedActionStyle(),
                      icon: const Icon(Icons.account_tree_rounded, size: 16),
                      label: const Text('Task Focus work'),
                    ),
                    OutlinedButton.icon(
                      key: const Key('open_qualification_review'),
                      onPressed:
                          _isLoadingSupplementalWorkspace ||
                              _supplementalWorkspaceError != null
                          ? null
                          : _toggleQualificationReview,
                      style: _missionOutlinedActionStyle(
                        foregroundColor: _isQualificationReviewExpanded
                            ? Colors.white
                            : AppPalette.navy,
                        backgroundColor: _isQualificationReviewExpanded
                            ? AppPalette.navy
                            : Colors.white,
                      ),
                      icon: const Icon(Icons.fact_check_outlined, size: 16),
                      label: const Text('Qualification Review'),
                    ),
                    OutlinedButton.icon(
                      key: const Key('open_student_results'),
                      onPressed:
                          _isLoadingSupplementalWorkspace ||
                              _supplementalWorkspaceError != null
                          ? null
                          : _toggleStudentResultsExpanded,
                      style: _missionOutlinedActionStyle(
                        foregroundColor: _isStudentResultsExpanded
                            ? Colors.white
                            : AppPalette.navy,
                        backgroundColor: _isStudentResultsExpanded
                            ? AppPalette.navy
                            : Colors.white,
                      ),
                      icon: const Icon(Icons.assessment_outlined, size: 16),
                      label: const Text('Student Results'),
                    ),
                  ],
                  yearGroupEditor: StudentYearGroupPanel(
                    title: 'Student year group',
                    subtitle: '',
                    compact: true,
                    selectedYearGroup: _selectedStudentYearGroup,
                    onChanged: (value) => setState(
                      () => _selectedStudentYearGroup = (value ?? '').trim(),
                    ),
                    onSave: () => _saveSelectedStudentYearGroup(workspace),
                    isSaving: _isSavingStudentYearGroup,
                    saveLabel: 'Save',
                  ),
                  status:
                      _isLoadingSupplementalWorkspace ||
                          _supplementalWorkspaceError != null
                      ? _buildSupplementalWorkspaceStatus(workspace)
                      : null,
                ),
                StudentSeasonalThemePanel(
                  token: _session.token,
                  studentId: workspace.selectedStudent.id,
                  api: _api,
                ),
                PongAccessPanel(
                  token: _session.token,
                  studentId: workspace.selectedStudent.id,
                ),
                if (!_isLoadingSupplementalWorkspace &&
                    _supplementalWorkspaceError == null) ...[
                  if (_isQualificationReviewExpanded) ...[
                    const SizedBox(height: AppSpacing.item),
                    _TeacherCriterionPanel(
                      criteria: teacherCriteria,
                      onClose: _toggleQualificationReview,
                      onTap: (criterion) =>
                          _openCriterionReview(workspace, criterion),
                    ),
                  ],
                  if (_isStudentResultsExpanded) ...[
                    const SizedBox(height: AppSpacing.item),
                    _TeacherStudentResultsPanel(
                      studentName: workspace.selectedStudent.name,
                      subjectFilters: resultSubjectFilters,
                      selectedSubject: _selectedResultSubject,
                      dateFilters: resultDateFilters,
                      selectedDate: _selectedResultDate,
                      resultFilterBase: resultFilterBase,
                      selectedTaskCode: _selectedResultTaskCode,
                      selectedType: _selectedResultType,
                      onSelectTaskCode: (value) =>
                          setState(() => _selectedResultTaskCode = value),
                      onSelectType: (value) =>
                          setState(() => _selectedResultType = value),
                      filteredResults: filteredStudentResults,
                      allResults: studentResults,
                      isExpanded: _isStudentResultsExpanded,
                      onToggleExpanded: _toggleStudentResultsExpanded,
                      onSelectSubject: (value) => setState(() {
                        _selectedResultSubject = value;
                        _selectedResultTaskCode = 'All';
                        _selectedResultType = ResultHistoryTypeFilter.all;
                      }),
                      onSelectDate: (value) =>
                          setState(() => _selectedResultDate = value),
                      onOpenResult: (mission) =>
                          _openStudentResultHistory(workspace, mission),
                      onDownloadResult: (result) => _downloadStudentResult(
                        workspace: workspace,
                        result: result,
                      ),
                      onUploadResult: () => _openUploadResultFromStudentResults(
                        workspace,
                        lessonLabel: activeLesson,
                        selectedSubject: selectedSubject,
                      ),
                      onDownloadDayResults: () => _downloadSelectedDayResults(
                        workspace: workspace,
                        results: downloadDayResults,
                      ),
                      canUploadResult:
                          canCreateFallbackResultUpload &&
                          !selectedDateIsFuture,
                      canDownloadDayResults:
                          _selectedResultDate !=
                              _allTeacherResultDatesFilterLabel &&
                          downloadDayResults.isNotEmpty,
                      isDownloadingDayResults: _isDownloadingDayResults,
                      downloadsLocked: _teacherResultDownloadsLocked,
                      downloadingResultPackageId: _downloadingResultPackageId,
                      uploadResultHelperText: uploadResultHelperText,
                    ),
                  ],
                ],
                AnimatedSize(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  child: !_showCreateStudentPanel
                      ? const SizedBox.shrink()
                      : Padding(
                          padding: const EdgeInsets.only(
                            top: AppSpacing.compact,
                          ),
                          child: _buildCreateStudentPanel(
                            title: 'Add New Student',
                            subtitle:
                                'Create a student account and assign that learner to yourself immediately.',
                          ),
                        ),
                ),
                const SizedBox(height: AppSpacing.item),
                _TeacherCertificationPanel(
                  workspace: workspace,
                  subjects: teacherCertificationSubjects,
                  certifications: studentCertification,
                  studentName: workspace.selectedStudent.name,
                  onEditPlan: _openCertificationPlanEditor,
                  onViewAllStudents: () =>
                      _openAllStudentCertification(workspace),
                ),
                if (!_isLoadingSupplementalWorkspace &&
                    _supplementalWorkspaceError == null) ...[
                  const SizedBox(height: AppSpacing.item),
                  NotificationPanel(
                    compact: true,
                    title: 'Teacher Inbox',
                    subtitle:
                        'Review submission alerts and locked learning checks.',
                    notifications: notificationInbox.notifications,
                    unreadCount: notificationInbox.unreadCount,
                    emptyMessage: 'No review alerts right now.',
                    onTapNotification: (notification) =>
                        _openNotification(workspace, notification),
                  ),
                ],
                const SizedBox(height: AppSpacing.item),
                ChristmasScatter(
                  seed: 510,
                  label: 'Teacher timetable',
                  child: WeeklyTimetableCalendar(
                    solidPanel: true,
                    title: 'Teacher Timetable',
                    subtitle:
                        '${workspace.selectedStudent.name}\'s Monday to Sunday planner with a full month view.',
                    entries: workspace.timetable,
                    date: _selectedLessonDate,
                    actionLabel: _showTeacherTimetableEditor
                        ? 'Hide subject editor'
                        : 'Add subject to timetable',
                    actionIcon: _showTeacherTimetableEditor
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.add_circle_outline_rounded,
                    onActionPressed: () =>
                        _toggleTeacherTimetableEditor(workspace),
                    inlineEditor: _showTeacherTimetableEditor
                        ? _TeacherTimetableInlineEditor(
                            selectedDate: _selectedLessonDate,
                            isWeekend: _isWeekendDate(_selectedLessonDate),
                            hasSchedule:
                                _scheduleForDate(
                                  workspace.timetable,
                                  _selectedLessonDate,
                                ) !=
                                null,
                            hasTeacherSubjects:
                                workspace.teacherSubjects.isNotEmpty,
                            hasEditableSlot: _teacherAllowedTimetableSlots(
                              workspace,
                              _selectedLessonDate,
                            ).isNotEmpty,
                            selectedRoom: _selectedTeacherTimetableRoom,
                            roomOptions: _teacherTimetableRoomOptions,
                            selectedSessionType:
                                _selectedTeacherTimetableSessionType,
                            selectedSubjectId:
                                _selectedTeacherTimetableSubjectId,
                            isSaving: _isSavingTeacherTimetable,
                            slotOptions: _teacherAllowedTimetableSlots(
                              workspace,
                              _selectedLessonDate,
                            ),
                            subjectOptions: workspace.teacherSubjects,
                            onSessionChanged: (value) => setState(() {
                              _selectedTeacherTimetableSessionType = value;
                              final schedule = _scheduleForDate(
                                workspace.timetable,
                                _selectedLessonDate,
                              );
                              final currentSubject = value == 'afternoon'
                                  ? schedule?.afternoonMission
                                  : schedule?.morningMission;
                              if (currentSubject != null &&
                                  workspace.teacherSubjects.any(
                                    (subject) =>
                                        subject.id == currentSubject.id,
                                  )) {
                                _selectedTeacherTimetableSubjectId =
                                    currentSubject.id;
                              } else if (workspace.teacherSubjects.isNotEmpty) {
                                _selectedTeacherTimetableSubjectId =
                                    workspace.teacherSubjects.first.id;
                              }
                              _selectedTeacherTimetableRoom =
                                  _teacherTimetableRoomForSession(
                                    schedule: schedule,
                                    sessionType: value,
                                  );
                            }),
                            onSubjectChanged: (value) => setState(
                              () => _selectedTeacherTimetableSubjectId = value,
                            ),
                            onRoomChanged: (value) => setState(
                              () => _selectedTeacherTimetableRoom = value,
                            ),
                            onSave: () => _saveTeacherTimetableEntry(workspace),
                          )
                        : null,
                    onDateChanged: (date) {
                      setState(() {
                        _selectedLessonDate = date;
                        _syncTeacherTimetableEditor(workspace, date);
                      });
                      _refreshTargetsForSelectedLessonDate(workspace, date);
                    },
                  ),
                ),
                if (!_isLoadingSupplementalWorkspace &&
                    _supplementalWorkspaceError == null) ...[
                  const SizedBox(height: AppSpacing.item),
                  _DraftMissionsPanel(
                    paperActions: paperActions,
                    missions: dailyDraftMissions,
                    dailyDraftCount: dailyDraftMissions.length,
                    assessmentDraftCount: assessmentDraftMissions.length,
                    isSelectingDrafts: _isSelectingDraftMissions,
                    isArchivingDrafts: _isArchivingDraftMissions,
                    isDeletingDrafts: _isDeletingDraftMissions,
                    selectedDraftMissionIds: _selectedDraftMissionIds,
                    onOpenDailyDrafts: () => _openDailyDraftsList(
                      workspace,
                      dailyDraftMissions,
                      selectedSubject: selectedSubject,
                      lessonLabel: activeLesson,
                    ),
                    onOpenAssessmentDrafts: () => _openAssessmentDraftsList(
                      workspace,
                      assessmentDraftMissions,
                      selectedSubject: selectedSubject,
                      lessonLabel: activeLesson,
                    ),
                    onToggleDraftSelectionMode: () =>
                        _toggleDraftSelectionMode(dailyDraftMissions),
                    onCancelDraftSelection: _clearDraftSelection,
                    onToggleDraftSelection: _toggleDraftSelection,
                    onArchiveSelectedDrafts: () =>
                        _archiveSelectedDraftMissions(workspace),
                    onDeleteSelectedDrafts: () =>
                        _deleteSelectedDraftMissions(workspace),
                    onEdit: (mission) => _openMissionBuilder(
                      workspace: workspace,
                      subject: SubjectSummary(
                        id: mission.subject?.id ?? selectedSubject?.id ?? '',
                        name:
                            mission.subject?.name ??
                            selectedSubject?.name ??
                            'Mission',
                      ),
                      lessonLabel: mission.sessionType == 'afternoon'
                          ? 'Afternoon'
                          : 'Morning',
                      initialDraft: mission,
                    ),
                    onReuse: (mission) =>
                        _reuseMissionDraft(workspace, mission),
                  ),
                ],
                // WHY: Paper creation only needs the core workspace, so keep
                // it available while draft/history data loads or fails.
                if (_isLoadingSupplementalWorkspace ||
                    _supplementalWorkspaceError != null) ...[
                  const SizedBox(height: AppSpacing.item),
                  Wrap(spacing: 8, runSpacing: 8, children: paperActions),
                ],
                if (!_isLoadingSupplementalWorkspace &&
                    _supplementalWorkspaceError == null) ...[
                  const SizedBox(height: AppSpacing.item),
                  TeacherAssignedMissionsPanel(
                    missions: recentMissions,
                    sendingResultMissionIds: _sendingResultMissionIds,
                    isExpanded: _isAssignedMissionsExpanded,
                    onToggleExpanded: _toggleAssignedMissionsExpanded,
                    onEdit: (mission) => _openMissionBuilder(
                      workspace: workspace,
                      subject: SubjectSummary(
                        id: mission.subject?.id ?? '',
                        name: mission.subject?.name ?? 'Mission',
                      ),
                      lessonLabel: mission.sessionType == 'afternoon'
                          ? 'Afternoon'
                          : 'Morning',
                      initialDraft: mission,
                    ),
                    onMoveBackToDraft: (mission) =>
                        _moveMissionBackToDraft(workspace, mission),
                    onSendResult: (mission) =>
                        _sendMissionResult(workspace, mission),
                    onViewResult: (mission) =>
                        _openResultReport(workspace, mission),
                    onRedoResult: (mission) =>
                        _createMissionRedo(workspace, mission),
                    onMoveResult: (mission) =>
                        _moveMissionEvidence(workspace, mission),
                    resultEvidenceActionMissionIds:
                        _resultEvidenceActionMissionIds,
                  ),
                ],
                const SizedBox(height: AppSpacing.item),
                SoftPanel(
                  solid: true,
                  padding: const EdgeInsets.all(AppSpacing.item),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _ExpandablePanelHeader(
                        title: 'Lesson',
                        subtitle:
                            '${selectedDateIsFuture ? 'Future session' : 'Selected session'} · ${_selectedDateSummary(schedule)}',
                        summaryChips: lessonSummaryChips,
                        isExpanded: _isLessonPanelExpanded,
                        onTap: _toggleLessonPanelExpanded,
                      ),
                      if (_isLessonPanelExpanded) ...[
                        const SizedBox(height: AppSpacing.compact),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            _ChoicePill(
                              label: 'Morning',
                              selected: activeLesson == 'Morning',
                              colors: AppPalette.studentGradient,
                              onTap: () =>
                                  setState(() => _selectedLesson = 'Morning'),
                            ),
                            _ChoicePill(
                              label: 'Afternoon',
                              selected: activeLesson == 'Afternoon',
                              colors: const [
                                AppPalette.primaryBlue,
                                AppPalette.aqua,
                              ],
                              onTap: () =>
                                  setState(() => _selectedLesson = 'Afternoon'),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.section),
                        Text(
                          'Subject',
                          style: Theme.of(context).textTheme.bodyLarge
                              ?.copyWith(color: AppPalette.textMuted),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(AppSpacing.item),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.72),
                            borderRadius: BorderRadius.circular(
                              AppSpacing.radiusMd,
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  color: _assignedMissionAccent,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Icon(
                                  activeLesson == 'Morning'
                                      ? Icons.wb_sunny_rounded
                                      : Icons.nights_stay_rounded,
                                  color: Colors.white,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  selectedSubject == null
                                      ? 'No subject assigned'
                                      : '${selectedSubject.name} · ${schedule?.room ?? 'Room'} · ${selectedTeacher?.name ?? 'Teacher not set'}',
                                  style: Theme.of(context).textTheme.bodyLarge
                                      ?.copyWith(color: AppPalette.navy),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (savedLessonComment != null) ...[
                          const SizedBox(height: AppSpacing.compact),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(AppSpacing.item),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF5FAFF),
                              borderRadius: BorderRadius.circular(
                                AppSpacing.radiusMd,
                              ),
                              border: Border.all(
                                color: AppPalette.primaryBlue.withValues(
                                  alpha: 0.16,
                                ),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Saved teacher comment',
                                  style: Theme.of(context).textTheme.titleSmall
                                      ?.copyWith(color: AppPalette.navy),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  savedLessonComment.comment,
                                  style: Theme.of(context).textTheme.bodyMedium
                                      ?.copyWith(color: AppPalette.navy),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  savedLessonComment.metaLabel,
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.copyWith(
                                        color: AppPalette.textMuted,
                                        fontWeight: FontWeight.w600,
                                      ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: AppSpacing.section),
                        Text(
                          'Targets Met',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: AppSpacing.compact),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Targets for ${_dateKey(_selectedLessonDate)}',
                                style: Theme.of(context).textTheme.bodyMedium
                                    ?.copyWith(color: AppPalette.textMuted),
                              ),
                            ),
                            TextButton.icon(
                              onPressed:
                                  _isUpdatingTargets ||
                                      _isRefreshingTargets ||
                                      !canManageTargetsForSelectedLesson
                                  ? null
                                  : () => _createTarget(
                                      workspace,
                                      selectedSubject,
                                      activeLesson,
                                    ),
                              icon: const Icon(
                                Icons.add_circle_outline_rounded,
                              ),
                              label: const Text('Create new target'),
                            ),
                          ],
                        ),
                        if (_isRefreshingTargets)
                          const Padding(
                            padding: EdgeInsets.only(
                              bottom: AppSpacing.compact,
                            ),
                            child: Text(
                              'Loading targets for the selected date...',
                            ),
                          ),
                        if (!canManageTargetsForSelectedLesson)
                          Padding(
                            padding: const EdgeInsets.only(
                              bottom: AppSpacing.compact,
                            ),
                            child: Text(
                              selectedDateIsFuture
                                  ? 'Targets can be saved on today or a past lesson date only.'
                                  : 'Only the teacher assigned to this lesson slot can save targets for this date.',
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: AppPalette.textMuted),
                            ),
                          ),
                        if (targets.isEmpty)
                          const Padding(
                            padding: EdgeInsets.only(
                              bottom: AppSpacing.compact,
                            ),
                            child: Text('No targets available yet.'),
                          )
                        else
                          ...targets.map(
                            (target) => Padding(
                              padding: const EdgeInsets.only(
                                bottom: AppSpacing.compact,
                              ),
                              child: _TargetStarsRow(
                                target: target,
                                enabled:
                                    !_isUpdatingTargets &&
                                    !_isRefreshingTargets &&
                                    canManageTargetsForSelectedLesson,
                                onSetStars: (stars) => _setTargetStars(
                                  workspace: workspace,
                                  target: target,
                                  selectedSubject: selectedSubject,
                                  lessonLabel: activeLesson,
                                  stars: stars,
                                ),
                              ),
                            ),
                          ),
                        const SizedBox(height: AppSpacing.compact),
                        TextField(
                          controller: _notesController,
                          maxLines: 3,
                          decoration: const InputDecoration(
                            hintText: 'Enter comment...',
                          ),
                        ),
                        const SizedBox(height: AppSpacing.section),
                        Text(
                          'Behaviour',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: AppSpacing.compact),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            _ChoicePill(
                              label: 'No Issues',
                              selected: _selectedBehaviour == 'No Issues',
                              colors: AppPalette.studentGradient,
                              onTap: () => setState(
                                () => _selectedBehaviour = 'No Issues',
                              ),
                            ),
                            _ChoicePill(
                              label: 'Warning',
                              selected: _selectedBehaviour == 'Warning',
                              colors: const [AppPalette.sun, AppPalette.orange],
                              onTap: () => setState(
                                () => _selectedBehaviour = 'Warning',
                              ),
                            ),
                            _ChoicePill(
                              label: 'Penalty',
                              selected: _selectedBehaviour == 'Penalty',
                              colors: const [
                                Color(0xFFFF8DA1),
                                Color(0xFFFFC2A0),
                              ],
                              onTap: () => setState(
                                () => _selectedBehaviour = 'Penalty',
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.section),
                GradientButton(
                  label: _isSaving ? 'Saving...' : 'Save Session',
                  colors: AppPalette.progressGradient,
                  onPressed:
                      selectedSubject == null ||
                          _isSaving ||
                          selectedDateIsFuture ||
                          !teacherOwnsSelectedSlot
                      ? () {}
                      : () => _saveSession(workspace, selectedSubject),
                ),
                if (selectedDateIsFuture || !teacherOwnsSelectedSlot) ...[
                  const SizedBox(height: AppSpacing.compact),
                  Text(
                    selectedDateIsFuture
                        ? 'Session logs can be saved on today or a past lesson date. You can still prepare missions for this selected future class.'
                        : 'Only the teacher assigned to this lesson can save the session log for this slot.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppPalette.textMuted,
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildCreateStudentPanel({
    required String title,
    required String subtitle,
    bool allowCollapse = true,
  }) {
    return SoftPanel(
      colors: const [Color(0xFFFFFCF6), Color(0xFFFFF3E4)],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 6),
                    Text(
                      subtitle,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppPalette.textMuted,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.8),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        _buildCreateStudentSummary(),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppPalette.navy,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (allowCollapse)
                TextButton.icon(
                  onPressed: () => setState(
                    () => _showCreateStudentPanel = !_showCreateStudentPanel,
                  ),
                  icon: Icon(
                    _showCreateStudentPanel
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                  ),
                  label: Text(_showCreateStudentPanel ? 'Hide' : 'Show'),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.compact),
          Form(
            key: _createStudentFormKey,
            child: Column(
              children: [
                TextFormField(
                  controller: _studentNameController,
                  decoration: const InputDecoration(
                    labelText: 'Full name',
                    hintText: 'Enter full name',
                  ),
                  validator: (value) {
                    if ((value ?? '').trim().isEmpty) {
                      return 'Enter a name.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _studentEmailController,
                  decoration: const InputDecoration(
                    labelText: 'Email',
                    hintText: 'name@school.org',
                  ),
                  validator: (value) {
                    final email = (value ?? '').trim();
                    if (email.isEmpty || !email.contains('@')) {
                      return 'Enter a valid email.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _studentPasswordController,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Password',
                    hintText: 'At least 8 characters',
                  ),
                  validator: (value) {
                    if ((value ?? '').length < 8) {
                      return 'Use at least 8 characters.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _createStudentYearGroup,
                  decoration: const InputDecoration(labelText: 'Year group'),
                  items: <DropdownMenuItem<String>>[
                    const DropdownMenuItem<String>(
                      value: '',
                      child: Text('Not set yet'),
                    ),
                    ...kStudentYearGroupOptions.map(
                      (yearGroup) => DropdownMenuItem<String>(
                        value: yearGroup,
                        child: Text(yearGroup),
                      ),
                    ),
                  ],
                  onChanged: (value) {
                    setState(
                      () => _createStudentYearGroup = (value ?? '').trim(),
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.compact),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _isCreatingStudent ? null : _createTeacherStudent,
              icon: const Icon(Icons.person_add_alt_1_rounded),
              label: Text(
                _isCreatingStudent ? 'Creating student...' : 'Create Student',
              ),
            ),
          ),
          if (_lastCreatedStudent != null) ...[
            const SizedBox(height: AppSpacing.compact),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppSpacing.item),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.78),
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
              ),
              child: Text(
                'Created: ${_lastCreatedStudent!.name} · ${_lastCreatedStudent!.email ?? ''}',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _saveSession(
    TeacherWorkspaceData workspace,
    SubjectSummary selectedSubject,
  ) async {
    final schedule = _scheduleForDate(workspace.timetable, _selectedLessonDate);
    final lessonLabel = _resolvedLessonForTeacher(schedule);
    final sessionDateKey = _dateKey(_selectedLessonDate);
    final savedNotes = _notesController.text.trim();
    final publishedMission = _publishedMissionForLesson(
      _recentMissions ?? workspace.recentMissions,
      lessonLabel: lessonLabel,
      subjectId: selectedSubject.id,
    );
    final xpReward = publishedMission?.xpReward ?? 30;

    setState(() => _isSaving = true);

    try {
      await _api.createSessionLog(
        token: workspace.session.token,
        studentId: workspace.selectedStudent.id,
        subjectId: selectedSubject.id,
        sessionType: lessonLabel.toLowerCase(),
        dateKey: sessionDateKey,
        focusScore: _focusScoreForBehaviour(),
        completedQuestions: 5,
        behaviourStatus: _behaviourStatusForApi(),
        notes: savedNotes,
        xpAwarded: xpReward,
      );
      final refreshedDashboard = await _api.fetchStudentDashboard(
        token: workspace.session.token,
        studentId: workspace.selectedStudent.id,
      );
      final refreshedRecentMissions = await _api.fetchTeacherRecentMissions(
        token: workspace.session.token,
        studentId: workspace.selectedStudent.id,
      );
      final refreshedStudentResults = await _api.fetchTeacherStudentResults(
        token: workspace.session.token,
        studentId: workspace.selectedStudent.id,
      );

      _notesController.clear();

      if (!mounted) {
        return;
      }

      setState(() {
        // WHY: Saving a completed session can create fresh result evidence, so
        // the teacher workspace refreshes both mission and result history cards immediately.
        _recentSessions = refreshedDashboard.recentSessions;
        final commentKey = _teacherSessionCommentKey(
          studentId: workspace.selectedStudent.id,
          subjectId: selectedSubject.id,
          subjectName: selectedSubject.name,
          sessionType: lessonLabel,
          dateKey: sessionDateKey,
        );
        if (savedNotes.isEmpty) {
          _savedTeacherSessionCommentOverrides.remove(commentKey);
        } else {
          _savedTeacherSessionCommentOverrides[commentKey] =
              _TeacherSessionCommentPreview(
                comment: savedNotes,
                metaLabel:
                    'Saved by ${_session.user.name} · ${selectedSubject.name} · $lessonLabel · $sessionDateKey',
              );
        }
        _recentMissions = refreshedRecentMissions;
        _studentResults = refreshedStudentResults;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${workspace.selectedStudent.name}\'s $lessonLabel session saved for $xpReward XP.',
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
        setState(() => _isSaving = false);
      }
    }
  }

  _TeacherSessionCommentPreview? _resolveSavedTeacherComment({
    required String studentId,
    required SubjectSummary? subject,
    required String lessonLabel,
    required DateTime selectedDate,
    required List<SessionSummary> recentSessions,
  }) {
    if (subject == null) {
      return null;
    }

    final commentKey = _teacherSessionCommentKey(
      studentId: studentId,
      subjectId: subject.id,
      subjectName: subject.name,
      sessionType: lessonLabel,
      dateKey: _dateKey(selectedDate),
    );
    final recentMatch = recentSessions
        .where(
          (session) =>
              session.notes.trim().isNotEmpty &&
              _sessionSummaryMatchesSavedComment(
                session: session,
                subject: subject,
                lessonLabel: lessonLabel,
                selectedDate: selectedDate,
              ),
        )
        .toList(growable: false);
    if (recentMatch.isNotEmpty) {
      recentMatch.sort((a, b) {
        final left = _sessionSummaryTimestamp(a);
        final right = _sessionSummaryTimestamp(b);
        if (left == null && right == null) {
          return 0;
        }
        if (left == null) {
          return 1;
        }
        if (right == null) {
          return -1;
        }
        return right.compareTo(left);
      });
      final latest = recentMatch.first;
      final savedAt = _sessionSummaryTimestamp(latest);
      final savedAtLabel = savedAt == null
          ? (_dateKey(selectedDate))
          : _formatTeacherSessionCommentDateTime(savedAt);
      return _TeacherSessionCommentPreview(
        comment: latest.notes.trim(),
        metaLabel:
            'Saved by ${_session.user.name} · ${subject.name} · $lessonLabel · $savedAtLabel',
      );
    }

    return _savedTeacherSessionCommentOverrides[commentKey];
  }

  bool _sessionSummaryMatchesSavedComment({
    required SessionSummary session,
    required SubjectSummary subject,
    required String lessonLabel,
    required DateTime selectedDate,
  }) {
    final normalizedSubjectId = subject.id.trim();
    final normalizedSubjectName = _normalizeLessonValue(subject.name);
    final sessionSubjectId = session.subjectId.trim();
    final sessionSubjectName = _normalizeLessonValue(session.subjectName);
    final subjectMatches =
        (normalizedSubjectId.isNotEmpty &&
            sessionSubjectId.isNotEmpty &&
            normalizedSubjectId == sessionSubjectId) ||
        (normalizedSubjectName.isNotEmpty &&
            normalizedSubjectName == sessionSubjectName);
    if (!subjectMatches) {
      return false;
    }

    if (_normalizeLessonValue(session.sessionType) !=
        _normalizeLessonValue(lessonLabel)) {
      return false;
    }

    final sessionDateKey = session.dateKey.trim();
    if (sessionDateKey.isNotEmpty) {
      return sessionDateKey == _dateKey(selectedDate);
    }

    final savedAt = _sessionSummaryTimestamp(session);
    if (savedAt == null) {
      return false;
    }
    return _isSameDateOnly(savedAt, selectedDate);
  }

  DateTime? _sessionSummaryTimestamp(SessionSummary session) {
    final rawValue = session.updatedAt ?? session.createdAt ?? '';
    if (rawValue.trim().isEmpty) {
      return null;
    }
    return DateTime.tryParse(rawValue)?.toLocal();
  }

  String _teacherSessionCommentKey({
    required String studentId,
    required String subjectId,
    required String subjectName,
    required String sessionType,
    required String dateKey,
  }) {
    final normalizedSubject = subjectId.trim().isNotEmpty
        ? subjectId.trim()
        : _normalizeLessonValue(subjectName);
    return <String>[
      studentId.trim(),
      normalizedSubject,
      _normalizeLessonValue(sessionType),
      dateKey.trim(),
    ].join('::');
  }

  String _formatTeacherSessionCommentDateTime(DateTime value) {
    final month = value.month.toString().padLeft(2, '0');
    final day = value.day.toString().padLeft(2, '0');
    final hour = value.hour.toString().padLeft(2, '0');
    final minute = value.minute.toString().padLeft(2, '0');
    return '${value.year}-$month-$day $hour:$minute';
  }

  Future<void> _createTarget(
    TeacherWorkspaceData workspace,
    SubjectSummary? selectedSubject,
    String lessonLabel,
  ) async {
    if (selectedSubject == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pick a scheduled lesson before saving a target.'),
        ),
      );
      return;
    }

    final titleController = TextEditingController();
    final descriptionController = TextEditingController();
    String selectedDifficulty = 'medium';

    final shouldCreate = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Create New Target'),
          content: StatefulBuilder(
            builder: (context, setDialogState) {
              return SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: titleController,
                      decoration: const InputDecoration(
                        labelText: 'Target title',
                        hintText: 'e.g. Stay focused for 20 minutes',
                      ),
                    ),
                    const SizedBox(height: AppSpacing.compact),
                    TextField(
                      controller: descriptionController,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: 'Description (optional)',
                      ),
                    ),
                    const SizedBox(height: AppSpacing.compact),
                    DropdownButtonFormField<String>(
                      initialValue: selectedDifficulty,
                      items: const [
                        DropdownMenuItem(value: 'easy', child: Text('Easy')),
                        DropdownMenuItem(
                          value: 'medium',
                          child: Text('Medium'),
                        ),
                        DropdownMenuItem(value: 'hard', child: Text('Hard')),
                      ],
                      onChanged: (value) {
                        if (value == null) {
                          return;
                        }
                        setDialogState(() => selectedDifficulty = value);
                      },
                      decoration: const InputDecoration(
                        labelText: 'Difficulty',
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Create'),
            ),
          ],
        );
      },
    );

    if (!mounted) {
      return;
    }

    if (shouldCreate != true) {
      return;
    }

    final title = titleController.text.trim();
    final description = descriptionController.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Target title is required.')),
      );
      return;
    }

    setState(() => _isUpdatingTargets = true);
    try {
      final created = await _api.createTarget(
        token: workspace.session.token,
        studentId: workspace.selectedStudent.id,
        title: title,
        description: description,
        difficulty: selectedDifficulty,
        targetType: 'custom',
        stars: 0,
        awardDateKey: _dateKey(_selectedLessonDate),
        subjectId: selectedSubject.id,
        sessionType: lessonLabel.toLowerCase(),
      );

      if (!mounted) {
        return;
      }

      setState(() {
        final nextTargets = <TargetSummary>[
          ...(_targets ?? workspace.targets),
          created,
        ];
        _targets = _sortTargets(nextTargets);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Target created: ${created.title}')),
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
        setState(() => _isUpdatingTargets = false);
      }
    }
  }

  Future<void> _setTargetStars({
    required TeacherWorkspaceData workspace,
    required TargetSummary target,
    required SubjectSummary? selectedSubject,
    required String lessonLabel,
    required int stars,
  }) async {
    final nextStars = target.stars == stars ? 0 : stars;
    final targetSubjectId = target.targetType == 'custom'
        ? target.subjectId.trim().isNotEmpty
              ? target.subjectId.trim()
              : selectedSubject?.id ?? ''
        : '';
    final targetSessionType = target.targetType == 'custom'
        ? (target.sessionType.trim().isNotEmpty
              ? target.sessionType.trim().toLowerCase()
              : lessonLabel.toLowerCase())
        : '';
    setState(() => _isUpdatingTargets = true);
    try {
      final updated = await _api.updateTarget(
        token: workspace.session.token,
        targetId: target.id,
        stars: nextStars,
        awardDateKey: _dateKey(_selectedLessonDate),
        subjectId: targetSubjectId,
        sessionType: targetSessionType,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        final nextTargets = (_targets ?? workspace.targets)
            .map((item) => item.id == updated.id ? updated : item)
            .toList(growable: false);
        _targets = _sortTargets(nextTargets);
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      if (mounted) {
        setState(() => _isUpdatingTargets = false);
      }
    }
  }

  List<TargetSummary> _sortTargets(List<TargetSummary> targets) {
    final nextTargets = [...targets];
    nextTargets.sort((left, right) {
      final leftFixed = left.isFixedTarget ? 0 : 1;
      final rightFixed = right.isFixedTarget ? 0 : 1;
      if (leftFixed != rightFixed) {
        return leftFixed.compareTo(rightFixed);
      }
      return left.title.toLowerCase().compareTo(right.title.toLowerCase());
    });
    return nextTargets;
  }

  int _focusScoreForBehaviour() {
    switch (_selectedBehaviour) {
      case 'No Issues':
        return 88;
      case 'Warning':
        return 58;
      case 'Penalty':
        return 30;
      default:
        return 78;
    }
  }

  Future<void> _openTeacherAnalytics(TeacherWorkspaceData workspace) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => TeacherAnalyticsScreen(
          session: workspace.session,
          student: workspace.selectedStudent,
        ),
      ),
    );
  }

  String _behaviourStatusForApi() {
    switch (_selectedBehaviour) {
      case 'No Issues':
        return 'great';
      case 'Warning':
        return 'warning';
      case 'Penalty':
        return 'penalty';
      default:
        return 'steady';
    }
  }

  Future<void> _openProfile() async {
    final updatedUser = await showProfileSheet(
      context,
      session: _session,
      api: _api,
      onSignOut: _signOut,
    );

    if (updatedUser == null || !mounted) {
      return;
    }

    final nextSession = _session.copyWith(user: updatedUser);
    // WHY: Profile changes update temporary memory without remembering staff access.
    if (widget.persistSession) await _sessionStore.saveSession(nextSession);
    setState(() {
      _session = nextSession;
    });
  }

  Future<void> _signOut() async {
    // WHY: Closing temporary access returns to the existing student route.
    if (!widget.persistSession) {
      if (mounted) Navigator.of(context).pop();
      return;
    }
    await _sessionStore.clearSession();
    if (!mounted) {
      return;
    }
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const RoleSelectionScreen()),
      (_) => false,
    );
  }

  Future<void> _saveSelectedStudentYearGroup(
    TeacherWorkspaceData workspace,
  ) async {
    if (_isSavingStudentYearGroup) {
      return;
    }

    setState(() => _isSavingStudentYearGroup = true);
    try {
      await _api.updateTeacherStudentYearGroup(
        token: _session.token,
        studentId: workspace.selectedStudent.id,
        yearGroup: _selectedStudentYearGroup,
      );

      if (!mounted) {
        return;
      }

      setState(() {
        _reloadTeacherWorkspaceForStudent(workspace.selectedStudent.id);
      });

      final savedLabel = _selectedStudentYearGroup.trim().isEmpty
          ? 'Year group cleared.'
          : '${workspace.selectedStudent.name} is now in ${_selectedStudentYearGroup.trim()}.';
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(savedLabel)));
    } catch (error) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      if (mounted) {
        setState(() => _isSavingStudentYearGroup = false);
      }
    }
  }

  Future<void> _createTeacherStudent() async {
    if (!_createStudentFormKey.currentState!.validate() || _isCreatingStudent) {
      return;
    }

    setState(() => _isCreatingStudent = true);
    try {
      final createdUser = await _api.createTeacherStudent(
        token: _session.token,
        name: _studentNameController.text.trim(),
        email: _studentEmailController.text.trim(),
        password: _studentPasswordController.text,
        yearGroup: _createStudentYearGroup,
      );

      if (!mounted) {
        return;
      }

      setState(() {
        _lastCreatedStudent = createdUser;
        _showCreateStudentPanel = false;
        _studentNameController.clear();
        _studentEmailController.clear();
        _studentPasswordController.clear();
        _createStudentYearGroup = '';
        _session = _session.copyWith(
          user: _session.user.copyWith(
            assignedStudents: {
              ..._session.user.assignedStudents,
              createdUser.id,
            }.toList(growable: false),
          ),
        );
        _reloadTeacherWorkspaceForStudent(createdUser.id);
      });

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Student account created.')));
    } catch (error) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      if (mounted) {
        setState(() => _isCreatingStudent = false);
      }
    }
  }

  Future<void> _openAllStudentCertification(
    TeacherWorkspaceData workspace,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (context) => _AllStudentCertificationDialog(
        api: _api,
        session: _session,
        students: workspace.students,
      ),
    );
  }

  Future<void> _openStudentPicker(TeacherWorkspaceData workspace) async {
    final selectedStudentId = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => _StudentPickerSheet(
        students: workspace.students,
        selectedStudentId: workspace.selectedStudent.id,
      ),
    );

    if (!mounted ||
        selectedStudentId == null ||
        selectedStudentId == workspace.selectedStudent.id) {
      return;
    }

    setState(() {
      _reloadTeacherWorkspaceForStudent(selectedStudentId);
    });
  }

  Future<void> _openQuickDailyDraft({
    required TeacherWorkspaceData workspace,
    required SubjectSummary? subject,
    required String lessonLabel,
    required DailyMissionFormat format,
  }) async {
    // Use the selected timetable context exactly as the existing Daily flow.
    // The builder and API retain date, subject and teacher ownership validation.
    if (subject == null || subject.id.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Select a timetable subject slot first, then create a daily draft.',
          ),
        ),
      );
      return;
    }
    await _openMissionBuilder(
      workspace: workspace,
      subject: subject,
      lessonLabel: lessonLabel,
      initialFormat: format,
    );
  }

  Future<void> _openMissionBuilder({
    required TeacherWorkspaceData workspace,
    required SubjectSummary subject,
    required String lessonLabel,
    Map<String, int> assessmentDraftCounts = const {},
    bool openAssessmentOnStart = false,
    DailyMissionFormat initialFormat = DailyMissionFormat.objective,
    MissionPayload? initialDraft,
  }) async {
    final mission = await showMissionBuilderSheet(
      context,
      session: _session,
      student: workspace.selectedStudent,
      subject: subject,
      sessionType: initialDraft?.sessionType ?? lessonLabel.toLowerCase(),
      targetDate: _selectedLessonDate,
      timetableEntries: workspace.timetable,
      assessmentDraftCounts: assessmentDraftCounts,
      openAssessmentOnStart: openAssessmentOnStart,
      initialFormat: initialFormat,
      api: _api,
      initialDraft: initialDraft,
    );

    if (mission == null || !mounted) {
      return;
    }

    setState(() {
      final nextDrafts = [...(_draftMissions ?? workspace.draftMissions)];
      final nextRecent = [...(_recentMissions ?? workspace.recentMissions)];

      nextDrafts.removeWhere((item) => item.id == mission.id);
      nextRecent.removeWhere((item) => item.id == mission.id);

      if (mission.isDraft) {
        nextDrafts.insert(0, mission);
      } else {
        nextRecent.insert(0, mission);
      }

      // WHY: Criterion list screens need the full active draft collection;
      // only the compact dashboard preview is limited to five cards.
      _draftMissions = nextDrafts.toList(growable: false);
      // WHY: Assigned mission history should stay visible after edits/publish
      // so teachers can open older result reports and resend outcomes.
      _recentMissions = nextRecent.toList(growable: false);
      _pruneSelectedDraftMissions();
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          mission.isPublished
              ? '${mission.displayTitle} is now live for ${workspace.selectedStudent.name}.'
              : '${mission.displayTitle} was saved as a draft.',
        ),
      ),
    );
  }

  Future<void> _openStudentMissionPathway(
    TeacherWorkspaceData workspace,
    SubjectSummary? selectedSubject,
  ) async {
    final mission = await Navigator.of(context).push<MissionPayload>(
      MaterialPageRoute(
        builder: (_) => StudentCriterionMissionsScreen(
          session: _session,
          student: workspace.selectedStudent,
          subjects: workspace.teacherSubjects,
          initialSubject: selectedSubject,
          api: _api,
        ),
      ),
    );

    if (!mounted || mission == null) {
      return;
    }

    if (mission.latestResultPackageId.trim().isNotEmpty) {
      // WHY: Completed pathway rows represent evidence, so open their existing
      // result report instead of sending the teacher back into content editing.
      await _openResultReport(workspace, mission);
      return;
    }

    await _openMissionBuilder(
      workspace: workspace,
      subject: SubjectSummary(
        id: mission.subject?.id ?? '',
        name: mission.subject?.name ?? 'Mission',
      ),
      lessonLabel: mission.sessionType == 'afternoon' ? 'Afternoon' : 'Morning',
      initialDraft: mission,
    );
  }

  Future<void> _reuseMissionDraft(
    TeacherWorkspaceData workspace,
    MissionPayload sourceMission,
  ) async {
    final result = await showMissionReuseSheet(
      context,
      session: _session,
      sourceMission: sourceMission,
      sourceStudentId: workspace.selectedStudent.id,
      students: workspace.students,
      api: _api,
    );

    if (!mounted || result == null) {
      return;
    }

    setState(() {
      _reloadTeacherWorkspaceForStudent(result.targetStudentId);
    });

    if (!result.openDraft) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('The new student draft is ready.')),
      );
      return;
    }

    try {
      final targetWorkspace = await _future;
      if (!mounted) {
        return;
      }
      await _openMissionBuilder(
        workspace: targetWorkspace,
        subject: SubjectSummary(
          id: result.mission.subject?.id ?? '',
          name: result.mission.subject?.name ?? 'Mission',
        ),
        lessonLabel: result.mission.sessionType == 'afternoon'
            ? 'Afternoon'
            : 'Morning',
        initialDraft: result.mission,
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

  Future<void> _moveMissionBackToDraft(
    TeacherWorkspaceData workspace,
    MissionPayload mission,
  ) async {
    try {
      final updatedMission = await _api.updateTeacherMissionStatus(
        token: workspace.session.token,
        missionId: mission.id,
        status: 'draft',
      );

      if (!mounted) {
        return;
      }

      setState(() {
        final nextDrafts = [...(_draftMissions ?? workspace.draftMissions)];
        final nextRecent = [...(_recentMissions ?? workspace.recentMissions)];

        nextDrafts.removeWhere((item) => item.id == updatedMission.id);
        nextRecent.removeWhere((item) => item.id == updatedMission.id);
        nextDrafts.insert(0, updatedMission);

        // WHY: Moving a mission back must not hide older P/M/D drafts from
        // task-focus filtering; the dashboard paginates the complete draft list.
        _draftMissions = nextDrafts.toList(growable: false);
        _recentMissions = nextRecent.toList(growable: false);
        _pruneSelectedDraftMissions();
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${updatedMission.displayTitle} moved back to drafts.'),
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

  Future<void> _openResultReport(
    TeacherWorkspaceData workspace,
    MissionPayload mission,
  ) async {
    final resultPackageId = mission.latestResultPackageId.trim();

    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ResultReportScreen(
          session: _session,
          mission: mission,
          student: workspace.selectedStudent,
          resultPackageId: resultPackageId,
          api: _api,
          onSwitchStudentRequested: () => _openStudentPicker(workspace),
        ),
      ),
    );

    if (!mounted) {
      return;
    }

    _reloadTeacherWorkspaceForStudent(_selectedStudentId);
  }

  Future<void> _openStudentResultHistory(
    TeacherWorkspaceData workspace,
    ResultHistoryItem result,
  ) async {
    final resultPackageId = result.resultPackageId.trim();
    if (resultPackageId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No saved result package is available for this result yet.',
          ),
        ),
      );
      return;
    }

    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ResultReportScreen(
          session: _session,
          mission: result.toMissionContext(),
          student: workspace.selectedStudent,
          resultPackageId: resultPackageId,
          api: _api,
          readOnly: true,
        ),
      ),
    );
  }

  Future<void> _createMissionRedo(
    TeacherWorkspaceData workspace,
    MissionPayload mission,
  ) async {
    final stageLabel = mission.draftFormat == 'THEORY'
        ? 'Theory'
        : mission.draftFormat == 'ESSAY_BUILDER'
        ? 'Essay Builder'
        : 'mission';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Request $stageLabel redo'),
        content: const Text(
          "This opens a new attempt for the student. The previous attempt and its result stay in history. The new attempt locks after submission.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('confirm_create_redo'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Request redo'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }

    setState(() => _resultEvidenceActionMissionIds.add(mission.id));
    try {
      await _api.createTeacherResultRedo(
        token: workspace.session.token,
        resultPackageId: mission.latestResultPackageId,
      );
      if (!mounted) {
        return;
      }
      setState(() => _reloadTeacherWorkspaceForStudent(_selectedStudentId));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$stageLabel redo is ready for the student.')),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) {
        setState(() => _resultEvidenceActionMissionIds.remove(mission.id));
      }
    }
  }

  Future<String?> _chooseMoveTargetTaskCode(MissionPayload mission) async {
    final sourceTaskCode = mission.taskCodes.length == 1
        ? mission.taskCodes.first.trim().toUpperCase()
        : '';
    if (sourceTaskCode.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Move Evidence needs one Task Focus on the mission.'),
        ),
      );
      return null;
    }
    String selectedTaskCode = kTaskFocusCodes.firstWhere(
      (taskCode) => taskCode != sourceTaskCode,
    );
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Move Evidence'),
          content: DropdownButtonFormField<String>(
            key: const Key('move_evidence_target_selector'),
            initialValue: selectedTaskCode,
            decoration: const InputDecoration(labelText: 'Target task code'),
            items: kTaskFocusCodes
                .where((taskCode) => taskCode != sourceTaskCode)
                .map(
                  (taskCode) => DropdownMenuItem<String>(
                    value: taskCode,
                    child: Text(taskCode),
                  ),
                )
                .toList(growable: false),
            onChanged: (value) {
              if (value != null) {
                setDialogState(() => selectedTaskCode = value);
              }
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const Key('preview_move_evidence'),
              onPressed: () =>
                  Navigator.of(dialogContext).pop(selectedTaskCode),
              child: const Text('Preview'),
            ),
          ],
        ),
      ),
    );
  }

  Future<bool?> _confirmMovePreview(EvidenceMovePreview preview) {
    final sourceOutcome = preview.olderSourceEvidenceAvailable
        ? 'Restore older result'
        : 'Redo required';
    final targetConflict = preview.targetConflict
        ? 'Existing evidence found'
        : 'None';
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Move Evidence'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Source: ${preview.sourceLabel}'),
              Text('Target: ${preview.targetLabel}'),
              const SizedBox(height: 10),
              const Text('Student answer retained: Yes'),
              Text(
                'Older ${preview.sourceTaskCode} evidence available: ${preview.olderSourceEvidenceAvailable ? 'Yes' : 'No'}',
              ),
              Text('${preview.sourceTaskCode} outcome: $sourceOutcome'),
              Text(
                '${preview.targetTaskCode} outcome: Moved evidence becomes current',
              ),
              Text('Target conflict: $targetConflict'),
              if (preview.theoryPromptMismatchWarning) ...[
                const SizedBox(height: 12),
                const Text(
                  'Theory warning: the source and target prompts may differ. The original prompt and answer pairs will be retained.',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                if (preview.sourcePrompts.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text('Source prompts:\n${preview.sourcePrompts.join('\n')}'),
                ],
                if (preview.targetPrompts.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text('Target prompts:\n${preview.targetPrompts.join('\n')}'),
                ],
              ],
            ],
          ),
        ),
        actions: preview.targetConflict
            ? [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Cancel'),
                ),
                TextButton(
                  key: const Key('keep_existing_target_evidence'),
                  onPressed: () => Navigator.of(dialogContext).pop(false),
                  child: const Text('Keep existing / do not move'),
                ),
                FilledButton(
                  key: const Key('replace_target_evidence'),
                  onPressed: () => Navigator.of(dialogContext).pop(true),
                  child: const Text('Replace current target evidence'),
                ),
              ]
            : [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  key: const Key('confirm_move_evidence'),
                  onPressed: () => Navigator.of(dialogContext).pop(false),
                  child: const Text('Move Evidence'),
                ),
              ],
      ),
    );
  }

  Future<void> _moveMissionEvidence(
    TeacherWorkspaceData workspace,
    MissionPayload mission,
  ) async {
    final targetTaskCode = await _chooseMoveTargetTaskCode(mission);
    if (!mounted || targetTaskCode == null) {
      return;
    }
    setState(() => _resultEvidenceActionMissionIds.add(mission.id));
    try {
      final preview = await _api.previewTeacherResultMove(
        token: workspace.session.token,
        resultPackageId: mission.latestResultPackageId,
        targetTaskCode: targetTaskCode,
      );
      if (!mounted) {
        return;
      }
      final replaceTargetEvidence = await _confirmMovePreview(preview);
      if (!mounted || replaceTargetEvidence == null) {
        return;
      }
      if (preview.targetConflict && replaceTargetEvidence != true) {
        return;
      }
      await _api.moveTeacherResultEvidence(
        token: workspace.session.token,
        resultPackageId: mission.latestResultPackageId,
        targetTaskCode: targetTaskCode,
        replaceTargetEvidence: replaceTargetEvidence,
      );
      if (!mounted) {
        return;
      }
      setState(() => _reloadTeacherWorkspaceForStudent(_selectedStudentId));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Evidence moved to $targetTaskCode.')),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) {
        setState(() => _resultEvidenceActionMissionIds.remove(mission.id));
      }
    }
  }

  Future<void> _openUploadResultFromStudentResults(
    TeacherWorkspaceData workspace, {
    required String lessonLabel,
    SubjectSummary? selectedSubject,
  }) async {
    if (_dateOnly(_selectedLessonDate).isAfter(_dateOnly(DateTime.now()))) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Select today or a past timetable date before uploading a result.',
          ),
        ),
      );
      return;
    }

    final fallbackMission = _buildFallbackResultUploadMission(
      lessonLabel: lessonLabel,
      selectedSubject: selectedSubject,
    );
    if (!mounted || fallbackMission == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Pick a valid lesson slot on today or a past date before uploading a paper result.',
          ),
        ),
      );
      return;
    }

    await _openResultReport(workspace, fallbackMission);
  }

  Future<void> _sendMissionResult(
    TeacherWorkspaceData workspace,
    MissionPayload mission,
  ) async {
    final resultPackageId = mission.latestResultPackageId.trim();
    if (resultPackageId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No result package is available yet for this mission.'),
        ),
      );
      return;
    }

    if (_sendingResultMissionIds.contains(mission.id)) {
      return;
    }

    setState(() {
      _sendingResultMissionIds.add(mission.id);
    });

    try {
      // WHY: One-tap send from the mission list reduces friction for teachers
      // when they need to deliver many completed results quickly.
      await _api.sendTeacherResultPackage(
        token: workspace.session.token,
        resultPackageId: resultPackageId,
        recipients: const [],
        sendInApp: true,
        sendEmail: true,
      );

      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Result sent for "${mission.displayTitle}".')),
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
        setState(() {
          _sendingResultMissionIds.remove(mission.id);
        });
      }
    }
  }

  void _toggleDraftSelectionMode(List<MissionPayload> visibleDraftMissions) {
    if (visibleDraftMissions.isEmpty ||
        _isArchivingDraftMissions ||
        _isDeletingDraftMissions) {
      return;
    }

    setState(() {
      if (_isSelectingDraftMissions) {
        _isSelectingDraftMissions = false;
        _selectedDraftMissionIds.clear();
        return;
      }

      _isSelectingDraftMissions = true;
      _selectedDraftMissionIds.clear();
    });
  }

  void _toggleDraftSelection(MissionPayload mission) {
    if (_isArchivingDraftMissions || _isDeletingDraftMissions) {
      return;
    }

    setState(() {
      _isSelectingDraftMissions = true;
      if (_selectedDraftMissionIds.contains(mission.id)) {
        _selectedDraftMissionIds.remove(mission.id);
      } else {
        _selectedDraftMissionIds.add(mission.id);
      }
    });
  }

  void _clearDraftSelection() {
    if (!_isSelectingDraftMissions && _selectedDraftMissionIds.isEmpty) {
      return;
    }

    setState(() {
      _isSelectingDraftMissions = false;
      _selectedDraftMissionIds.clear();
    });
  }

  void _pruneSelectedDraftMissions() {
    final visibleDraftIds = (_draftMissions ?? const <MissionPayload>[])
        .map((mission) => mission.id)
        .toSet();
    _selectedDraftMissionIds.removeWhere((id) => !visibleDraftIds.contains(id));
    if (_selectedDraftMissionIds.isEmpty) {
      _isSelectingDraftMissions = false;
    }
  }

  Future<bool> _archiveDraftMissions(
    TeacherWorkspaceData workspace,
    List<MissionPayload> drafts,
  ) async {
    try {
      for (final mission in drafts) {
        // WHY: Each archive request carries the visible student's id so the
        // backend can enforce teacher, student, and draft ownership together.
        await _api.archiveTeacherMission(
          token: workspace.session.token,
          studentId: workspace.selectedStudent.id,
          missionId: mission.id,
        );
      }

      if (!mounted) {
        return false;
      }

      final archivedIds = drafts.map((mission) => mission.id).toSet();
      setState(() {
        final currentDrafts = _draftMissions ?? workspace.draftMissions;
        _draftMissions = currentDrafts
            .where((mission) => !archivedIds.contains(mission.id))
            .toList(growable: false);
        _selectedDraftMissionIds.removeAll(archivedIds);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            drafts.length == 1
                ? 'Draft archived.'
                : '${drafts.length} drafts archived.',
          ),
        ),
      );
      return true;
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
      return false;
    }
  }

  Future<bool> _deleteDraftMissions(
    TeacherWorkspaceData workspace,
    List<MissionPayload> drafts,
  ) async {
    try {
      for (final mission in drafts) {
        // WHY: The student scope is explicit at the API boundary so a stale
        // selection can never delete another learner's teacher-owned draft.
        await _api.deleteTeacherMission(
          token: workspace.session.token,
          studentId: workspace.selectedStudent.id,
          missionId: mission.id,
        );
      }

      if (!mounted) {
        return false;
      }

      final deletedIds = drafts.map((mission) => mission.id).toSet();
      setState(() {
        final currentDrafts = _draftMissions ?? workspace.draftMissions;
        _draftMissions = currentDrafts
            .where((mission) => !deletedIds.contains(mission.id))
            .toList(growable: false);
        _selectedDraftMissionIds.removeAll(deletedIds);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            drafts.length == 1
                ? 'Draft deleted.'
                : '${drafts.length} drafts deleted.',
          ),
        ),
      );
      return true;
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
      return false;
    }
  }

  Future<void> _archiveSelectedDraftMissions(
    TeacherWorkspaceData workspace,
  ) async {
    if (_isArchivingDraftMissions || _isDeletingDraftMissions) {
      return;
    }

    final visibleDrafts = _draftMissions ?? workspace.draftMissions;
    final selectedDrafts = visibleDrafts
        .where((mission) => _selectedDraftMissionIds.contains(mission.id))
        .toList(growable: false);
    if (selectedDrafts.isEmpty) {
      return;
    }

    setState(() => _isArchivingDraftMissions = true);
    final archived = await _archiveDraftMissions(workspace, selectedDrafts);
    if (!mounted) {
      return;
    }
    setState(() {
      _isArchivingDraftMissions = false;
      if (archived) {
        _isSelectingDraftMissions = false;
        _selectedDraftMissionIds.clear();
      }
    });
  }

  Future<void> _deleteSelectedDraftMissions(
    TeacherWorkspaceData workspace,
  ) async {
    if (_isDeletingDraftMissions) {
      return;
    }

    final visibleDrafts = _draftMissions ?? workspace.draftMissions;
    final selectedDrafts = visibleDrafts
        .where((mission) => _selectedDraftMissionIds.contains(mission.id))
        .toList(growable: false);

    if (selectedDrafts.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Select at least one draft to delete.')),
      );
      return;
    }

    final shouldDelete = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final count = selectedDrafts.length;
        return AlertDialog(
          title: const Text('Delete selected drafts?'),
          content: Text(
            count == 1
                ? 'This draft will be permanently deleted.'
                : '$count drafts will be permanently deleted.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFFB3261E),
              ),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );

    if (shouldDelete != true || !mounted) {
      return;
    }

    setState(() {
      _isDeletingDraftMissions = true;
    });

    final deleted = await _deleteDraftMissions(workspace, selectedDrafts);
    if (!mounted) {
      return;
    }
    setState(() {
      _isDeletingDraftMissions = false;
      if (deleted) {
        _isSelectingDraftMissions = false;
        _selectedDraftMissionIds.clear();
      }
    });
  }

  Future<void> _openAssessmentDraftsList(
    TeacherWorkspaceData workspace,
    List<MissionPayload> missions, {
    SubjectSummary? selectedSubject,
    required String lessonLabel,
  }) async {
    final assessmentSubject =
        selectedSubject ??
        (missions.isNotEmpty && missions.first.subject != null
            ? SubjectSummary(
                id: missions.first.subject!.id,
                name: missions.first.subject!.name,
              )
            : null);
    var assessmentDraftCounts = <String, int>{};

    if (assessmentSubject != null && assessmentSubject.id.isNotEmpty) {
      try {
        assessmentDraftCounts = await _api.fetchTeacherAssessmentDraftCounts(
          token: workspace.session.token,
          studentId: workspace.selectedStudent.id,
          subjectId: assessmentSubject.id,
        );
      } catch (error) {
        if (!mounted) {
          return;
        }
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
        return;
      }
    }

    if (!mounted) {
      return;
    }

    final result = await Navigator.of(context).push<_AssessmentDraftListResult>(
      MaterialPageRoute(
        builder: (_) => AssessmentDraftListScreen(
          studentName: workspace.selectedStudent.name,
          studentXp: workspace.selectedStudent.xp,
          missions: missions,
          assessmentDraftCounts: assessmentDraftCounts,
          onArchive: (drafts) => _archiveDraftMissions(workspace, drafts),
          onDelete: (drafts) => _deleteDraftMissions(workspace, drafts),
        ),
      ),
    );

    if (!mounted || result == null) {
      return;
    }

    if (result.createNew) {
      if (assessmentSubject == null || assessmentSubject.id.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Select a timetable subject slot first, then create the new assessment draft.',
            ),
          ),
        );
        return;
      }

      try {
        // WHY: A teacher may delete a draft before choosing Create new. Refresh
        // server-owned A/B availability so the builder never uses stale counts.
        assessmentDraftCounts = await _api.fetchTeacherAssessmentDraftCounts(
          token: workspace.session.token,
          studentId: workspace.selectedStudent.id,
          subjectId: assessmentSubject.id,
        );
      } catch (error) {
        if (!mounted) {
          return;
        }
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
        return;
      }

      if (!mounted) {
        return;
      }

      await _openMissionBuilder(
        workspace: workspace,
        subject: assessmentSubject,
        lessonLabel: lessonLabel,
        openAssessmentOnStart: true,
        assessmentDraftCounts: assessmentDraftCounts,
      );
      return;
    }

    final selected = result.mission;
    if (selected == null) {
      return;
    }

    if (result.reuseExisting) {
      await _reuseMissionDraft(workspace, selected);
      return;
    }

    await _openMissionBuilder(
      workspace: workspace,
      subject: SubjectSummary(
        id: selected.subject?.id ?? '',
        name: selected.subject?.name ?? 'Mission',
      ),
      lessonLabel: selected.sessionType == 'afternoon'
          ? 'Afternoon'
          : 'Morning',
      initialDraft: selected,
    );
  }

  SubjectSummary? _resolveStandalonePaperSubject(
    TeacherWorkspaceData workspace, {
    SubjectSummary? selectedSubject,
  }) {
    if (selectedSubject != null && selectedSubject.id.trim().isNotEmpty) {
      return selectedSubject;
    }

    for (final subject in workspace.teacherSubjects) {
      if (_teacherSubjectMatches(subject.name)) {
        return subject;
      }
    }

    return workspace.teacherSubjects.isEmpty
        ? null
        : workspace.teacherSubjects.first;
  }

  Future<void> _openStandalonePaperScreen({
    required TeacherWorkspaceData workspace,
    required String paperKind,
    SubjectSummary? selectedSubject,
  }) async {
    final subject = _resolveStandalonePaperSubject(
      workspace,
      selectedSubject: selectedSubject,
    );

    if (subject == null || subject.id.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'A valid subject is required before opening standalone Test or Exam drafts.',
          ),
        ),
      );
      return;
    }

    final schedule = _scheduleForDate(workspace.timetable, _selectedLessonDate);
    final initialSessionType =
        _resolvedLessonForTeacher(schedule).trim().toLowerCase() == 'afternoon'
        ? 'afternoon'
        : 'morning';
    final selectedStudents = await showModalBottomSheet<List<StudentSummary>>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => _StandalonePaperStudentSelectionSheet(
        students: workspace.students,
        initialStudentId: workspace.selectedStudent.id,
        paperLabel: paperKind.trim().toUpperCase() == 'EXAM' ? 'Exam' : 'Test',
      ),
    );

    if (!mounted || selectedStudents == null || selectedStudents.isEmpty) {
      return;
    }

    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => paperKind.trim().toUpperCase() == 'EXAM'
            ? StandaloneExamScreen(
                session: _session,
                students: selectedStudents,
                subject: subject,
                initialTargetDate: _selectedLessonDate,
                initialSessionType: initialSessionType,
                api: _api,
              )
            : StandaloneTestScreen(
                session: _session,
                students: selectedStudents,
                subject: subject,
                initialTargetDate: _selectedLessonDate,
                initialSessionType: initialSessionType,
                api: _api,
              ),
      ),
    );
  }

  Future<void> _openDailyDraftsList(
    TeacherWorkspaceData workspace,
    List<MissionPayload> missions, {
    SubjectSummary? selectedSubject,
    required String lessonLabel,
  }) async {
    final result = await Navigator.of(context).push<_DailyDraftListResult>(
      MaterialPageRoute(
        builder: (_) => DailyDraftListScreen(
          studentName: workspace.selectedStudent.name,
          missions: missions,
          onArchive: (drafts) => _archiveDraftMissions(workspace, drafts),
          onDelete: (drafts) => _deleteDraftMissions(workspace, drafts),
        ),
      ),
    );

    if (!mounted || result == null) {
      return;
    }

    if (result.createNew) {
      final fallbackSubject =
          selectedSubject ??
          (missions.isNotEmpty && missions.first.subject != null
              ? SubjectSummary(
                  id: missions.first.subject!.id,
                  name: missions.first.subject!.name,
                )
              : null);
      if (fallbackSubject == null || fallbackSubject.id.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Select a timetable subject slot first, then create a daily draft.',
            ),
          ),
        );
        return;
      }

      await _openMissionBuilder(
        workspace: workspace,
        subject: fallbackSubject,
        lessonLabel: lessonLabel,
      );
      return;
    }

    final selected = result.mission;
    if (selected == null) {
      return;
    }

    if (result.reuseExisting) {
      await _reuseMissionDraft(workspace, selected);
      return;
    }

    await _openMissionBuilder(
      workspace: workspace,
      subject: SubjectSummary(
        id: selected.subject?.id ?? '',
        name: selected.subject?.name ?? 'Mission',
      ),
      lessonLabel: selected.sessionType == 'afternoon'
          ? 'Afternoon'
          : 'Morning',
      initialDraft: selected,
    );
  }

  bool _isAssessmentDraft(MissionPayload mission) {
    return mission.isDraft &&
        mission.draftFormat == 'QUESTIONS' &&
        mission.assessmentSequenceByTaskCode.values.any(
          (value) => value == 'A' || value == 'B',
        );
  }

  Future<void> _openCriterionReview(
    TeacherWorkspaceData workspace,
    CriterionOverview criterion,
  ) {
    final schedule = _scheduleForDate(workspace.timetable, _selectedLessonDate);
    final resolvedLesson = _resolvedLessonForTeacher(schedule);
    final selectedSubject = resolvedLesson == 'Morning'
        ? schedule?.morningMission
        : schedule?.afternoonMission;
    final selectedTeacher = resolvedLesson == 'Morning'
        ? schedule?.morningTeacher
        : schedule?.afternoonTeacher;
    final matchesSelectedLesson =
        selectedSubject != null &&
        (criterion.subject?.id ?? '') == selectedSubject.id;
    final teacherOwnsSlot = _teacherMatchesLessonSlot(
      subject: selectedSubject,
      teacher: selectedTeacher,
    );
    final selectedDateIsPast = _selectedLessonDate.isBefore(
      _dateOnly(DateTime.now()),
    );
    final hasMissionForSlot = _hasMissionForSlot(
      subjectId: selectedSubject?.id ?? '',
      lessonLabel: resolvedLesson,
      drafts: _draftMissions ?? workspace.draftMissions,
      published: _recentMissions ?? workspace.recentMissions,
    );
    final shouldOfferDailyDraft =
        matchesSelectedLesson &&
        teacherOwnsSlot &&
        !selectedDateIsPast &&
        !hasMissionForSlot;

    return _openCriterionReviewByIds(
      workspace,
      workspace.selectedStudent.id,
      criterion.criterion.id,
      onDraftDailyMission: shouldOfferDailyDraft
          ? () => _openMissionBuilder(
              workspace: workspace,
              subject: selectedSubject,
              lessonLabel: resolvedLesson,
            )
          : null,
    );
  }

  Future<void> _openCriterionReviewByIds(
    TeacherWorkspaceData workspace,
    String studentId,
    String criterionId, {
    VoidCallback? onDraftDailyMission,
  }) async {
    final shouldRefresh = await showCriterionReviewSheet(
      context,
      session: _session,
      studentId: studentId,
      criterionId: criterionId,
      api: _api,
      onDraftDailyMission: onDraftDailyMission,
    );

    if (shouldRefresh != true || !mounted) {
      return;
    }

    if (studentId != workspace.selectedStudent.id) {
      return;
    }

    final refreshed = await _api.fetchStudentCriteria(
      token: _session.token,
      studentId: studentId,
    );

    if (!mounted) {
      return;
    }

    setState(() {
      _criteria = refreshed.criteria;
    });
  }

  Future<void> _openNotification(
    TeacherWorkspaceData workspace,
    AppNotification notification,
  ) async {
    try {
      final resolvedNotification = notification.isRead
          ? notification
          : await _api.markNotificationRead(
              token: _session.token,
              notificationId: notification.id,
            );

      if (!mounted) {
        return;
      }

      setState(() {
        _notificationInbox = _markNotificationLocally(resolvedNotification);
      });

      final studentId = resolvedNotification.studentId ?? '';
      final criterionId = resolvedNotification.criterionId ?? '';

      // WHY: Review notifications should take the teacher directly to the
      // criterion action sheet so the inbox becomes a working queue, not a
      // passive message list that requires more hunting through the UI.
      if (studentId.isNotEmpty && criterionId.isNotEmpty) {
        await _openCriterionReviewByIds(workspace, studentId, criterionId);
        return;
      }

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(resolvedNotification.title)));
    } catch (error) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  NotificationInboxData _markNotificationLocally(AppNotification notification) {
    final current = _notificationInbox;
    final notifications = [
      ...(current?.notifications ?? const <AppNotification>[]),
    ];

    final updatedNotifications = notifications
        .map(
          (item) => item.id == notification.id
              ? item.copyWith(
                  isRead: notification.isRead,
                  readAt: notification.readAt,
                )
              : item,
        )
        .toList(growable: false);

    final unreadCount = updatedNotifications
        .where((item) => !item.isRead)
        .length;

    return NotificationInboxData(
      unreadCount: unreadCount,
      notifications: updatedNotifications,
    );
  }

  List<String> _buildStudentResultSubjectFilters(
    List<ResultHistoryItem> results,
  ) {
    final labels = <String>{_allTeacherResultSubjectsFilterLabel};

    for (final result in results) {
      final subjectName = (result.subject?.name ?? '').trim();
      if (subjectName.isNotEmpty) {
        labels.add(subjectName);
      }
    }

    return labels.toList(growable: false);
  }

  List<String> _buildStudentResultDateFilters(List<ResultHistoryItem> results) {
    final dates = <String>{};

    for (final result in results) {
      final dateKey = _studentResultDateKeyForResult(result);
      if (dateKey != 'No date') {
        dates.add(dateKey);
      }
    }

    final sortedDates = dates.toList(growable: false)
      ..sort((left, right) => right.compareTo(left));
    return <String>[_allTeacherResultDatesFilterLabel, ...sortedDates];
  }

  List<ResultHistoryItem> _filterStudentResults(
    List<ResultHistoryItem> results, {
    required String subject,
    required String dateKey,
  }) {
    return results
        .where((result) {
          final matchesSubject =
              subject == _allTeacherResultSubjectsFilterLabel ||
              (result.subject?.name ?? '').trim() == subject;
          final matchesDate =
              dateKey == _allTeacherResultDatesFilterLabel ||
              _studentResultDateKeyForResult(result) == dateKey;
          return matchesSubject && matchesDate;
        })
        .toList(growable: false);
  }

  bool get _teacherResultDownloadsLocked =>
      _isDownloadingDayResults || _downloadingResultPackageId.isNotEmpty;

  List<ResultHistoryItem> _resultsForSelectedDownloadDay(
    List<ResultHistoryItem> results,
  ) {
    if (_selectedResultDate == _allTeacherResultDatesFilterLabel) {
      return const <ResultHistoryItem>[];
    }

    return results
        .where(
          (result) =>
              _studentResultDateKeyForResult(result) == _selectedResultDate,
        )
        .toList(growable: false);
  }

  Future<void> _downloadSelectedDayResults({
    required TeacherWorkspaceData workspace,
    required List<ResultHistoryItem> results,
  }) async {
    if (_teacherResultDownloadsLocked) {
      return;
    }
    if (results.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No saved result packages are available for that day.'),
        ),
      );
      return;
    }

    setState(() => _isDownloadingDayResults = true);
    try {
      final exportRows = await Future.wait(
        results.map(_loadTeacherResultExportRow),
      );
      final downloaded = await downloadTextFile(
        fileName: _buildTeacherDayResultsFileName(
          studentName: workspace.selectedStudent.name,
          dateLabel: _selectedResultDate,
        ),
        content: const TeacherResultReportHtmlBuilder().build(
          studentName: workspace.selectedStudent.name,
          entries: exportRows,
          summaryLabel: _selectedResultDate,
        ),
        mimeType: 'text/html;charset=utf-8',
      );

      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            downloaded
                ? 'Downloaded ${exportRows.length} result package${exportRows.length == 1 ? '' : 's'} for $_selectedResultDate.'
                : 'Download is not available on this device yet.',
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
        setState(() => _isDownloadingDayResults = false);
      }
    }
  }

  Future<void> _downloadStudentResult({
    required TeacherWorkspaceData workspace,
    required ResultHistoryItem result,
  }) async {
    final resultPackageId = result.latestResultPackageId.trim();
    if (_teacherResultDownloadsLocked || resultPackageId.isEmpty) {
      return;
    }

    setState(() => _downloadingResultPackageId = resultPackageId);
    try {
      final exportRow = await _loadTeacherResultExportRow(result);
      final downloaded = await downloadTextFile(
        fileName: _buildTeacherSingleResultFileName(
          studentName: workspace.selectedStudent.name,
          result: result,
        ),
        content: const TeacherResultReportHtmlBuilder().build(
          studentName: workspace.selectedStudent.name,
          entries: [exportRow],
          summaryLabel: _studentResultDateKeyForResult(result),
        ),
        mimeType: 'text/html;charset=utf-8',
      );

      if (!mounted) {
        return;
      }

      final resultTitle = result.displayTitle.trim().isEmpty
          ? 'result'
          : result.displayTitle.trim();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            downloaded
                ? 'Downloaded $resultTitle.'
                : 'Download is not available on this device yet.',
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
        setState(() => _downloadingResultPackageId = '');
      }
    }
  }

  Future<TeacherResultReportEntry> _loadTeacherResultExportRow(
    ResultHistoryItem result,
  ) async {
    final resultPackageId = result.latestResultPackageId.trim();
    if (resultPackageId.isEmpty) {
      throw Exception('This result does not have a saved result package yet.');
    }

    // WHY: Teacher downloads must use the immutable saved result package so the
    // exported copy always matches the reviewed evidence in the report screen.
    final resultPackage = await _api.getTeacherResultPackage(
      token: _session.token,
      resultPackageId: resultPackageId,
    );
    return TeacherResultReportEntry(
      result: result,
      resultPackage: resultPackage,
    );
  }

  String _buildTeacherDayResultsFileName({
    required String studentName,
    required String dateLabel,
  }) {
    final studentSlug = _sanitizeTeacherDownloadFileName(studentName);
    final dateSlug = _sanitizeTeacherDownloadFileName(dateLabel);
    return '${studentSlug}_${dateSlug}_results.html';
  }

  String _buildTeacherSingleResultFileName({
    required String studentName,
    required ResultHistoryItem result,
  }) {
    final studentSlug = _sanitizeTeacherDownloadFileName(studentName);
    final resultSlug = _sanitizeTeacherDownloadFileName(result.displayTitle);
    final dateSlug = _sanitizeTeacherDownloadFileName(
      _studentResultDateKeyForResult(result),
    );
    return '${studentSlug}_${dateSlug}_${resultSlug}_result.html';
  }

  String _sanitizeTeacherDownloadFileName(String value) {
    final sanitized = value
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'-+'), '-')
        .replaceAll(RegExp(r'^-|-$'), '');
    return sanitized.isEmpty ? 'result' : sanitized;
  }

  String _studentResultDateKeyForResult(ResultHistoryItem result) {
    final scheduledDate = (result.availableOnDate ?? '').trim();
    if (scheduledDate.isNotEmpty) {
      return _formatTeacherMissionDate(scheduledDate);
    }

    return _formatTeacherMissionDate(result.publishedAt ?? result.createdAt);
  }

  MissionPayload? _publishedMissionForLesson(
    List<MissionPayload> missions, {
    required String lessonLabel,
    required String subjectId,
  }) {
    final lessonKey = lessonLabel.toLowerCase();
    final selectedDateKey = _dateKey(_selectedLessonDate);

    for (final mission in missions) {
      // WHY: Session XP should come from the authored mission for this exact
      // date and slot so the rewarded value matches what the teacher planned.
      if (mission.sessionType == lessonKey &&
          (mission.availableOnDate ?? '') == selectedDateKey &&
          (mission.subject?.id ?? '') == subjectId) {
        return mission;
      }
    }

    return null;
  }

  bool _canCreateFallbackResultUpload(SubjectSummary? selectedSubject) {
    if (selectedSubject == null || selectedSubject.id.trim().isEmpty) {
      return false;
    }

    // WHY: Paper result uploads should only represent work from lessons that
    // have already happened, not future timetable slots.
    return !_dateOnly(_selectedLessonDate).isAfter(_dateOnly(DateTime.now()));
  }

  MissionPayload? _buildFallbackResultUploadMission({
    required String lessonLabel,
    SubjectSummary? selectedSubject,
  }) {
    if (!_canCreateFallbackResultUpload(selectedSubject) ||
        selectedSubject == null) {
      return null;
    }

    final normalizedLessonLabel = lessonLabel == 'Afternoon'
        ? 'Afternoon'
        : 'Morning';

    return MissionPayload(
      id: '',
      title: '${selectedSubject.name} $normalizedLessonLabel Paper Assessment',
      teacherNote:
          'Teacher-uploaded paper assessment for this timetable lesson slot.',
      sourceUnitText: '',
      sourceRawText: '',
      sourceFileName: '',
      sourceFileType: '',
      draftFormat: 'QUESTIONS',
      essayMode: '',
      draftJson: null,
      source: 'bank',
      status: 'paper_assessment',
      sessionType: normalizedLessonLabel.toLowerCase(),
      difficulty: 'medium',
      taskCodes: const <String>[],
      xpReward: 30,
      xpEarned: 0,
      questionCount: 5,
      scoreCorrect: 0,
      scoreTotal: 0,
      scorePercent: 0,
      latestResultPackageId: '',
      createdAt: null,
      publishedAt: null,
      availableOnDate: _dateKey(_selectedLessonDate),
      availableOnDay: _weekdayLabelForDate(_selectedLessonDate),
      subject: MissionSubject(
        id: selectedSubject.id,
        name: selectedSubject.name,
        icon: selectedSubject.icon,
        color: selectedSubject.color,
      ),
      questions: const <MissionQuestion>[],
    );
  }

  String _resolvedLessonForTeacher(TodaySchedule? schedule) {
    if (schedule == null) {
      return _selectedLesson;
    }

    final ownsMorning = _teacherMatchesLessonSlot(
      subject: schedule.morningMission,
      teacher: schedule.morningTeacher,
    );
    final ownsAfternoon = _teacherMatchesLessonSlot(
      subject: schedule.afternoonMission,
      teacher: schedule.afternoonTeacher,
    );

    if (ownsMorning && !ownsAfternoon) {
      return 'Morning';
    }

    if (ownsAfternoon && !ownsMorning) {
      return 'Afternoon';
    }

    return _selectedLesson;
  }

  bool _teacherMatchesLessonSlot({
    required SubjectSummary? subject,
    required TeacherSummary? teacher,
  }) {
    if (teacher?.id == _session.user.id) {
      return true;
    }

    final subjectName = _normalizeLessonValue(subject?.name);

    // WHY: The UI should still resolve to the teacher's own subject slot if a
    // stale timetable payload temporarily omits the expected teacher id. The
    // backend remains authoritative and will reject invalid generation attempts.
    return subjectName.isNotEmpty && _teacherSubjectMatches(subjectName);
  }

  bool _teacherSubjectMatches(String? subjectName) {
    final normalizedSubject = _normalizeLessonValue(subjectName);
    if (normalizedSubject.isEmpty) {
      return false;
    }

    final normalizedTeacherSubjects = <String>{
      _normalizeLessonValue(_session.user.subjectSpecialty),
      ..._session.user.subjectSpecialties.map(_normalizeLessonValue),
    }..removeWhere((value) => value.isEmpty);

    return normalizedTeacherSubjects.contains(normalizedSubject);
  }

  String _normalizeLessonValue(String? value) {
    return (value ?? '').trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  }

  TodaySchedule? _scheduleForDate(
    List<TodaySchedule> timetable,
    DateTime date,
  ) {
    const weekdayNames = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    final weekdayName = weekdayNames[date.weekday - 1];

    for (final entry in timetable) {
      if (entry.day == weekdayName) {
        return entry;
      }
    }

    return null;
  }

  bool _isSameDateOnly(DateTime left, DateTime right) {
    return left.year == right.year &&
        left.month == right.month &&
        left.day == right.day;
  }

  DateTime _dateOnly(DateTime value) {
    return DateTime(value.year, value.month, value.day);
  }

  bool _isWeekendDate(DateTime date) =>
      date.weekday == DateTime.saturday || date.weekday == DateTime.sunday;

  String _weekdayLabelForDate(DateTime date) {
    const weekdayNames = <String>[
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    return weekdayNames[date.weekday - 1];
  }

  List<_TeacherTimetableSlotOption> _teacherAllowedTimetableSlots(
    TeacherWorkspaceData workspace,
    DateTime date,
  ) {
    final schedule = _scheduleForDate(workspace.timetable, date);
    if (schedule == null) {
      return const <_TeacherTimetableSlotOption>[];
    }

    return <_TeacherTimetableSlotOption>[
      if ((schedule.morningTeacher?.id ?? '').isEmpty ||
          schedule.morningTeacher?.id == _session.user.id)
        _TeacherTimetableSlotOption(
          sessionType: 'morning',
          label: 'Morning',
          currentSubjectName: schedule.morningMission.name,
        ),
      if ((schedule.afternoonTeacher?.id ?? '').isEmpty ||
          schedule.afternoonTeacher?.id == _session.user.id)
        _TeacherTimetableSlotOption(
          sessionType: 'afternoon',
          label: 'Afternoon',
          currentSubjectName: schedule.afternoonMission.name,
        ),
    ];
  }

  void _syncTeacherTimetableEditor(
    TeacherWorkspaceData workspace,
    DateTime date,
  ) {
    final allowedSlots = _teacherAllowedTimetableSlots(workspace, date);
    if (allowedSlots.isEmpty) {
      _selectedTeacherTimetableSessionType = 'morning';
      _selectedTeacherTimetableSubjectId = workspace.teacherSubjects.isNotEmpty
          ? workspace.teacherSubjects.first.id
          : '';
      _selectedTeacherTimetableRoom = _teacherTimetableRoomForSession(
        schedule: _scheduleForDate(workspace.timetable, date),
        sessionType: _selectedTeacherTimetableSessionType,
      );
      return;
    }

    final schedule = _scheduleForDate(workspace.timetable, date);
    final preferredSession = _resolvedLessonForTeacher(schedule).toLowerCase();
    _selectedTeacherTimetableSessionType =
        allowedSlots.any((option) => option.sessionType == preferredSession)
        ? preferredSession
        : allowedSlots.first.sessionType;

    final selectedSlotSubject =
        _selectedTeacherTimetableSessionType == 'afternoon'
        ? schedule?.afternoonMission
        : schedule?.morningMission;
    if (selectedSlotSubject != null &&
        workspace.teacherSubjects.any(
          (subject) => subject.id == selectedSlotSubject.id,
        )) {
      _selectedTeacherTimetableSubjectId = selectedSlotSubject.id;
    } else {
      _selectedTeacherTimetableSubjectId = workspace.teacherSubjects.isNotEmpty
          ? workspace.teacherSubjects.first.id
          : '';
    }
    // WHY: The inline teacher editor must always mirror the currently selected
    // timetable date so saving updates the visible day instead of a stale slot.
    _selectedTeacherTimetableRoom = _teacherTimetableRoomForSession(
      schedule: schedule,
      sessionType: _selectedTeacherTimetableSessionType,
    );
  }

  _TeacherTimetableRoomPair _parseTeacherTimetableRooms(String value) {
    final parts = value
        .split('/')
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toList(growable: false);

    final morningRoom = _resolveTeacherRoomOption(
      parts.isNotEmpty ? parts.first : '',
      fallback: _selectedTeacherTimetableRoom,
    );
    final afternoonRoom = _resolveTeacherRoomOption(
      parts.length > 1 ? parts[1] : '',
      fallback: morningRoom,
    );

    return _TeacherTimetableRoomPair(
      morningRoom: morningRoom,
      afternoonRoom: afternoonRoom,
    );
  }

  String _resolveTeacherRoomOption(
    String currentRoom, {
    required String fallback,
  }) {
    if (_teacherTimetableRoomOptions.contains(currentRoom)) {
      return currentRoom;
    }
    if (_teacherTimetableRoomOptions.contains(fallback)) {
      return fallback;
    }
    return _teacherTimetableRoomOptions.first;
  }

  String _teacherTimetableRoomForSession({
    required TodaySchedule? schedule,
    required String sessionType,
  }) {
    final rooms = _parseTeacherTimetableRooms(schedule?.room ?? '');
    return sessionType == 'afternoon' ? rooms.afternoonRoom : rooms.morningRoom;
  }

  String _composeTeacherTimetableRoom({
    required TodaySchedule schedule,
    required String sessionType,
    required String selectedRoom,
  }) {
    final rooms = _parseTeacherTimetableRooms(schedule.room);
    final morningRoom = sessionType == 'morning'
        ? selectedRoom
        : rooms.morningRoom;
    final afternoonRoom = sessionType == 'afternoon'
        ? selectedRoom
        : rooms.afternoonRoom;

    // WHY: Teacher edits only one slot at a time, so saving must preserve the
    // opposite slot's room while updating the chosen lesson room.
    return '$morningRoom / $afternoonRoom';
  }

  Future<void> _saveTeacherTimetableEntry(
    TeacherWorkspaceData workspace,
  ) async {
    if (_isSavingTeacherTimetable) {
      return;
    }

    if (_isWeekendDate(_selectedLessonDate)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Weekend dates stay as rest days with no subject.'),
        ),
      );
      return;
    }

    final schedule = _scheduleForDate(workspace.timetable, _selectedLessonDate);
    if (schedule == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Management must create the weekday timetable before teachers edit lesson slots.',
          ),
        ),
      );
      return;
    }

    if (workspace.teacherSubjects.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'This teacher has no teachable subjects configured for timetable editing yet.',
          ),
        ),
      );
      return;
    }

    if (_teacherAllowedTimetableSlots(workspace, _selectedLessonDate).isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'This weekday is already assigned to other teachers. Ask management to change the timetable.',
          ),
        ),
      );
      return;
    }

    if (_selectedTeacherTimetableSubjectId.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Choose your subject first.')),
      );
      return;
    }

    if (_selectedTeacherTimetableRoom.trim().isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Choose a room first.')));
      return;
    }

    setState(() => _isSavingTeacherTimetable = true);
    try {
      await _api.saveTeacherTimetableSlot(
        token: _session.token,
        studentId: workspace.selectedStudent.id,
        day: _weekdayLabelForDate(_selectedLessonDate),
        sessionType: _selectedTeacherTimetableSessionType,
        subjectId: _selectedTeacherTimetableSubjectId,
        room: _composeTeacherTimetableRoom(
          schedule: schedule,
          sessionType: _selectedTeacherTimetableSessionType,
          selectedRoom: _selectedTeacherTimetableRoom,
        ),
      );

      if (!mounted) {
        return;
      }

      setState(() {
        _selectedLesson = _selectedTeacherTimetableSessionType == 'afternoon'
            ? 'Afternoon'
            : 'Morning';
        _reloadTeacherWorkspaceForStudent(_selectedStudentId);
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Saved ${_selectedTeacherTimetableSessionType == 'afternoon' ? 'afternoon' : 'morning'} lesson for ${_weekdayLabelForDate(_selectedLessonDate)}.',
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
        setState(() => _isSavingTeacherTimetable = false);
      }
    }
  }

  void _toggleTeacherTimetableEditor(TeacherWorkspaceData workspace) {
    setState(() {
      _showTeacherTimetableEditor = !_showTeacherTimetableEditor;
      if (_showTeacherTimetableEditor) {
        // WHY: Opening the inline editor should always mirror the selected
        // planner date so the teacher edits the visible timetable slot.
        _syncTeacherTimetableEditor(workspace, _selectedLessonDate);
      }
    });
  }

  bool _hasMissionForSlot({
    required String subjectId,
    required String lessonLabel,
    required List<MissionPayload> drafts,
    required List<MissionPayload> published,
  }) {
    if (subjectId.isEmpty) {
      return false;
    }

    final lessonKey = lessonLabel.toLowerCase();
    final selectedDateKey = _dateKey(_selectedLessonDate);

    bool matchesSlot(MissionPayload mission) {
      return mission.sessionType == lessonKey &&
          (mission.availableOnDate ?? '') == selectedDateKey &&
          (mission.subject?.id ?? '') == subjectId;
    }

    return drafts.any(matchesSlot) || published.any(matchesSlot);
  }

  String _dateKey(DateTime date) {
    final year = date.year.toString().padLeft(4, '0');
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');

    return '$year-$month-$day';
  }

  String _selectedDateSummary(TodaySchedule? schedule) {
    if (_selectedLessonDate.weekday == DateTime.saturday ||
        _selectedLessonDate.weekday == DateTime.sunday) {
      return 'Weekend view';
    }

    return schedule?.day ?? 'No lesson scheduled';
  }

  List<_TeacherCertificationSubjectOption> _teacherOwnedCertificationSubjects({
    required List<TodaySchedule> timetable,
    required List<SubjectCertificationSummary> certifications,
  }) {
    final ordered = <_TeacherCertificationSubjectOption>[];
    final seenSubjectIds = <String>{};

    void addSubject(SubjectSummary? subject) {
      final subjectId = subject?.id ?? '';
      if (subjectId.isEmpty || seenSubjectIds.contains(subjectId)) {
        return;
      }
      seenSubjectIds.add(subjectId);
      ordered.add(
        _TeacherCertificationSubjectOption(
          subjectId: subjectId,
          subjectName: subject?.name ?? '',
          subjectIcon: subject?.icon,
          subjectColor: subject?.color,
        ),
      );
    }

    for (final entry in timetable) {
      if (_teacherMatchesLessonSlot(
        subject: entry.morningMission,
        teacher: entry.morningTeacher,
      )) {
        addSubject(entry.morningMission);
      }
      if (_teacherMatchesLessonSlot(
        subject: entry.afternoonMission,
        teacher: entry.afternoonTeacher,
      )) {
        addSubject(entry.afternoonMission);
      }
    }

    for (final certification in certifications) {
      if (seenSubjectIds.contains(certification.subjectId)) {
        continue;
      }
      // WHY: Existing certification plans must stay visible even if the current
      // timetable payload no longer exposes the subject in this week's slots.
      seenSubjectIds.add(certification.subjectId);
      ordered.add(
        _TeacherCertificationSubjectOption(
          subjectId: certification.subjectId,
          subjectName: certification.subjectName,
          subjectIcon: certification.subjectIcon.isEmpty
              ? null
              : certification.subjectIcon,
          subjectColor: certification.subjectColor.isEmpty
              ? null
              : certification.subjectColor,
        ),
      );
    }

    return ordered;
  }

  Future<void> _openCertificationPlanEditor({
    required TeacherWorkspaceData workspace,
    required _TeacherCertificationSubjectOption subject,
    SubjectCertificationSummary? initialCertification,
  }) async {
    final labelController = TextEditingController(
      text: initialCertification?.certificationLabel.isNotEmpty == true
          ? initialCertification!.certificationLabel
          : '${subject.subjectName} Certification',
    );
    final reasonController = TextEditingController();
    final selectedTaskCodes = <String>{
      ...?initialCertification?.requiredTaskCodes,
    };
    bool isSaving = false;

    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: Text(
                initialCertification == null
                    ? 'Set certification objectives'
                    : 'Update certification objectives',
              ),
              content: SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        subject.subjectName,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Choose every task focus this student must pass for this subject. Qualifying missions will target one objective at a time.',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: AppPalette.textMuted,
                        ),
                      ),
                      if (initialCertification != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          'Current plan: v${initialCertification.planVersion ?? 1} · ${initialCertification.planSource == 'teacher_plan' ? 'Teacher-owned plan' : 'Legacy subject template'}',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: AppPalette.textMuted),
                        ),
                        if ((initialCertification.planChangeReason ?? '')
                            .isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              'Last change reason: ${initialCertification.planChangeReason}',
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: AppPalette.textMuted),
                            ),
                          ),
                      ],
                      const SizedBox(height: AppSpacing.compact),
                      TextField(
                        controller: labelController,
                        decoration: const InputDecoration(
                          labelText: 'Certification label',
                          hintText: 'e.g. English Course Certification',
                        ),
                      ),
                      const SizedBox(height: AppSpacing.compact),
                      TextField(
                        controller: reasonController,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: 'Change reason',
                          hintText:
                              'Why are you setting or updating this plan?',
                        ),
                      ),
                      const SizedBox(height: AppSpacing.compact),
                      Text(
                        'Required task focuses',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: kTaskFocusCodes
                            .map((taskCode) {
                              final isSelected = selectedTaskCodes.contains(
                                taskCode,
                              );
                              return FilterChip(
                                selected: isSelected,
                                label: Text(taskCode),
                                onSelected: (selected) {
                                  setDialogState(() {
                                    if (selected) {
                                      selectedTaskCodes.add(taskCode);
                                    } else {
                                      selectedTaskCodes.remove(taskCode);
                                    }
                                  });
                                },
                              );
                            })
                            .toList(growable: false),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'To count toward certification, a qualifying mission must target exactly one of these task focuses.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppPalette.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isSaving
                      ? null
                      : () => Navigator.of(dialogContext).pop(false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: isSaving
                      ? null
                      : () async {
                          final certificationLabel = labelController.text
                              .trim();
                          final changeReason = reasonController.text.trim();

                          // WHY: Certification plans become the audit source for
                          // future mission evidence, so blank objectives or no
                          // change reason would make later progress impossible to
                          // defend.
                          if (selectedTaskCodes.isEmpty) {
                            ScaffoldMessenger.of(dialogContext).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Select at least one required task focus.',
                                ),
                              ),
                            );
                            return;
                          }
                          if (changeReason.length < 3) {
                            ScaffoldMessenger.of(dialogContext).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Add a short change reason so the plan stays auditable.',
                                ),
                              ),
                            );
                            return;
                          }

                          setDialogState(() => isSaving = true);
                          try {
                            await _api.updateTeacherStudentCertificationPlan(
                              token: workspace.session.token,
                              studentId: workspace.selectedStudent.id,
                              subjectId: subject.subjectId,
                              requiredTaskCodes: selectedTaskCodes.toList()
                                ..sort(),
                              certificationLabel: certificationLabel,
                              changeReason: changeReason,
                            );
                            if (!mounted) {
                              return;
                            }
                            setState(() {
                              _reloadTeacherWorkspaceForStudent(
                                _selectedStudentId,
                              );
                            });
                            if (context.mounted) {
                              Navigator.of(dialogContext).pop(true);
                            }
                          } catch (error) {
                            if (dialogContext.mounted) {
                              ScaffoldMessenger.of(dialogContext).showSnackBar(
                                SnackBar(content: Text(error.toString())),
                              );
                              setDialogState(() => isSaving = false);
                            }
                          }
                        },
                  child: Text(
                    initialCertification == null
                        ? 'Save objectives'
                        : 'Create new version',
                  ),
                ),
              ],
            );
          },
        );
      },
    );

    if (!mounted || saved != true) {
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          initialCertification == null
              ? '${subject.subjectName} certification objectives saved.'
              : '${subject.subjectName} certification plan updated.',
        ),
      ),
    );
  }
}

class _LoadingState extends StatelessWidget {
  const _LoadingState({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.screen),
        child: SoftPanel(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: AppSpacing.item),
              Text(label, style: Theme.of(context).textTheme.bodyLarge),
            ],
          ),
        ),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onBack});

  final String message;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.screen),
        child: SoftPanel(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Could not load the teacher workspace',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: AppSpacing.item),
              Text(message, style: Theme.of(context).textTheme.bodyMedium),
              const SizedBox(height: AppSpacing.section),
              FilledButton(onPressed: onBack, child: const Text('Go Back')),
            ],
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.onBack,
    required this.title,
    required this.user,
    required this.onLogout,
    required this.onProfileTap,
    required this.appearanceAction,
  });

  final VoidCallback onBack;
  final String title;
  final AppUser user;
  final VoidCallback onLogout;
  final VoidCallback onProfileTap;
  final Widget appearanceAction;

  @override
  Widget build(BuildContext context) {
    // WHY: A stable light header keeps identity and navigation readable on
    // either canvas, like Tests & Exams, without restyling the dashboard.
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Row(
        children: [
          _HeaderButton(icon: Icons.arrow_back_ios_new_rounded, onTap: onBack),
          const SizedBox(width: 14),
          Expanded(
            child: Text(title, style: Theme.of(context).textTheme.titleLarge),
          ),
          appearanceAction,
          const SizedBox(width: 8),
          ProfileAvatarButton(
            user: user,
            onLogout: onLogout,
            onTap: onProfileTap,
          ),
        ],
      ),
    );
  }
}

class _HeaderButton extends StatelessWidget {
  const _HeaderButton({required this.icon, this.onTap});

  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Ink(
        width: 46,
        height: 46,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.74),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Icon(icon, color: AppPalette.navy, size: 20),
      ),
    );
  }
}

class _StudentContextCard extends StatelessWidget {
  const _StudentContextCard({
    required this.student,
    required this.date,
    required this.onStudentTap,
    required this.actions,
    required this.yearGroupEditor,
    this.status,
  });

  final StudentSummary student;
  final DateTime date;
  final VoidCallback onStudentTap;
  final List<Widget> actions;
  final Widget yearGroupEditor;
  final Widget? status;

  @override
  Widget build(BuildContext context) {
    final studentInfo = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CurrentDatePanel(
          title: 'Selected Lesson Date',
          date: date,
          compact: true,
        ),
        const SizedBox(height: AppSpacing.compact),
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onStudentTap,
            borderRadius: BorderRadius.circular(AppSpacing.chip),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 20,
                    backgroundColor: AppPalette.navy,
                    child: const Icon(
                      Icons.person_outline_rounded,
                      color: Colors.white,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.compact),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          student.name,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${student.yearGroup.trim().isEmpty ? 'Year group not set' : student.yearGroup.trim()} · ${student.xp} XP',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: AppPalette.textMuted),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: AppPalette.textMuted,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );

    return SoftPanel(
      solid: true,
      key: const Key('teacher_student_lesson_context'),
      padding: const EdgeInsets.all(AppSpacing.item),
      colors: const [_teacherSectionSurface, _teacherSectionSurface],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Student & Lesson Context',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, constraints) {
              // WHY: Keep the learner/date together. Actions move beneath them
              // on smaller windows and wrap at their natural button widths.
              final isWide = constraints.maxWidth >= 900;
              final actionBar = Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: isWide ? WrapAlignment.end : WrapAlignment.start,
                children: actions,
              );
              if (isWide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: studentInfo),
                    const SizedBox(width: AppSpacing.screen),
                    Expanded(child: actionBar),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  studentInfo,
                  const SizedBox(height: AppSpacing.compact),
                  actionBar,
                ],
              );
            },
          ),
          const SizedBox(height: 8),
          yearGroupEditor,
          if (status != null) ...[
            const SizedBox(height: AppSpacing.compact),
            status!,
          ],
        ],
      ),
    );
  }
}

class _StudentPickerSheet extends StatefulWidget {
  const _StudentPickerSheet({
    required this.students,
    required this.selectedStudentId,
  });

  final List<StudentSummary> students;
  final String selectedStudentId;

  @override
  State<_StudentPickerSheet> createState() => _StudentPickerSheetState();
}

class _StudentPickerSheetState extends State<_StudentPickerSheet> {
  String _selectedYearGroup = kAllStudentYearGroups;

  @override
  Widget build(BuildContext context) {
    final visibleStudents = filterStudentsByYearGroup(
      widget.students,
      _selectedYearGroup,
    );
    return SafeArea(
      child: FractionallySizedBox(
        heightFactor: 0.85,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screen,
            AppSpacing.item,
            AppSpacing.screen,
            AppSpacing.section,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Choose Student',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: AppSpacing.compact),
              Text(
                'Switch student before assigning missions or saving lesson sessions.',
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: AppPalette.textMuted),
              ),
              const SizedBox(height: AppSpacing.item),
              StudentYearGroupFilter(
                selectedYearGroup: _selectedYearGroup,
                onChanged: (yearGroup) {
                  setState(() => _selectedYearGroup = yearGroup);
                },
              ),
              const SizedBox(height: AppSpacing.item),
              Expanded(
                child: visibleStudents.isEmpty
                    ? Center(
                        child: Text(
                          'No students are saved in this year group.',
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: AppPalette.textMuted),
                        ),
                      )
                    : ListView.builder(
                        itemCount: visibleStudents.length,
                        itemBuilder: (context, index) {
                          final student = visibleStudents[index];
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: InkWell(
                              onTap: () =>
                                  Navigator.of(context).pop(student.id),
                              borderRadius: BorderRadius.circular(
                                AppSpacing.radiusMd,
                              ),
                              child: Ink(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.item,
                                  vertical: AppSpacing.compact,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.78),
                                  borderRadius: BorderRadius.circular(
                                    AppSpacing.radiusMd,
                                  ),
                                  border: Border.all(
                                    color:
                                        student.id == widget.selectedStudentId
                                        ? AppPalette.primaryBlue
                                        : Colors.white,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.person_rounded,
                                      color: AppPalette.textMuted,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        [
                                          student.name,
                                          '${student.xp} XP',
                                          if (student.yearGroup
                                              .trim()
                                              .isNotEmpty)
                                            student.yearGroup.trim(),
                                        ].join(' · '),
                                        style: Theme.of(
                                          context,
                                        ).textTheme.bodyLarge,
                                      ),
                                    ),
                                    if (student.id == widget.selectedStudentId)
                                      const Icon(
                                        Icons.check_circle_rounded,
                                        color: AppPalette.primaryBlue,
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StandalonePaperStudentSelectionSheet extends StatefulWidget {
  const _StandalonePaperStudentSelectionSheet({
    required this.students,
    required this.initialStudentId,
    required this.paperLabel,
  });

  final List<StudentSummary> students;
  final String initialStudentId;
  final String paperLabel;

  @override
  State<_StandalonePaperStudentSelectionSheet> createState() =>
      _StandalonePaperStudentSelectionSheetState();
}

class _StandalonePaperStudentSelectionSheetState
    extends State<_StandalonePaperStudentSelectionSheet> {
  late final Set<String> _selectedStudentIds;

  @override
  void initState() {
    super.initState();
    _selectedStudentIds = <String>{
      if (widget.initialStudentId.trim().isNotEmpty) widget.initialStudentId,
    };
  }

  @override
  Widget build(BuildContext context) {
    final selectedStudent = widget.students.firstWhere(
      (student) => student.id == widget.initialStudentId,
      orElse: () => widget.students.first,
    );
    final yearGroups =
        widget.students
            .map((student) => student.yearGroup.trim())
            .where((yearGroup) => yearGroup.isNotEmpty)
            .toSet()
            .toList(growable: false)
          ..sort();

    return SafeArea(
      child: FractionallySizedBox(
        heightFactor: 0.88,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screen,
            AppSpacing.item,
            AppSpacing.screen,
            AppSpacing.section,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Choose students',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: AppSpacing.compact),
              Text(
                'Build one shared ${widget.paperLabel} draft for one learner, a whole year group, or your full assigned class.',
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: AppPalette.textMuted),
              ),
              const SizedBox(height: AppSpacing.item),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ActionChip(
                    label: const Text('Current student only'),
                    onPressed: () => setState(() {
                      _selectedStudentIds
                        ..clear()
                        ..add(selectedStudent.id);
                    }),
                  ),
                  ActionChip(
                    label: const Text('All assigned students'),
                    onPressed: () => setState(() {
                      _selectedStudentIds
                        ..clear()
                        ..addAll(widget.students.map((student) => student.id));
                    }),
                  ),
                  ...yearGroups.map(
                    (yearGroup) => ActionChip(
                      label: Text('All $yearGroup'),
                      onPressed: () => setState(() {
                        // WHY: Teachers often prepare one paper for an entire
                        // class year, so this shortcut keeps bulk selection
                        // quick instead of forcing checkbox-by-checkbox taps.
                        _selectedStudentIds
                          ..clear()
                          ..addAll(
                            widget.students
                                .where(
                                  (student) =>
                                      student.yearGroup.trim() == yearGroup,
                                )
                                .map((student) => student.id),
                          );
                      }),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.item),
              Expanded(
                child: ListView.separated(
                  itemCount: widget.students.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: AppSpacing.compact),
                  itemBuilder: (context, index) {
                    final student = widget.students[index];
                    final isSelected = _selectedStudentIds.contains(student.id);
                    final subtitle = [
                      '${student.xp} XP',
                      if (student.yearGroup.trim().isNotEmpty)
                        student.yearGroup.trim(),
                    ].join(' · ');
                    return InkWell(
                      onTap: () => setState(() {
                        if (isSelected) {
                          _selectedStudentIds.remove(student.id);
                        } else {
                          _selectedStudentIds.add(student.id);
                        }
                      }),
                      borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                      child: Ink(
                        padding: const EdgeInsets.all(AppSpacing.item),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.82),
                          borderRadius: BorderRadius.circular(
                            AppSpacing.radiusMd,
                          ),
                          border: Border.all(
                            color: isSelected
                                ? AppPalette.primaryBlue
                                : Colors.white,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              isSelected
                                  ? Icons.check_circle_rounded
                                  : Icons.radio_button_unchecked_rounded,
                              color: isSelected
                                  ? AppPalette.primaryBlue
                                  : AppPalette.textMuted,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    student.name,
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodyLarge,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    subtitle,
                                    style: Theme.of(context).textTheme.bodySmall
                                        ?.copyWith(color: AppPalette.textMuted),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: AppSpacing.item),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _selectedStudentIds.isEmpty
                      ? null
                      : () {
                          final selectedStudents = widget.students
                              .where(
                                (student) =>
                                    _selectedStudentIds.contains(student.id),
                              )
                              .toList(growable: false);
                          Navigator.of(context).pop(selectedStudents);
                        },
                  icon: const Icon(Icons.arrow_forward_rounded),
                  label: Text(
                    _selectedStudentIds.isEmpty
                        ? 'Select at least one student'
                        : 'Continue with ${_selectedStudentIds.length} student${_selectedStudentIds.length == 1 ? '' : 's'}',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TeacherCriterionPanel extends StatelessWidget {
  const _TeacherCriterionPanel({
    required this.criteria,
    required this.onTap,
    required this.onClose,
  });

  final VoidCallback onClose;
  final List<CriterionOverview> criteria;
  final ValueChanged<CriterionOverview> onTap;

  @override
  Widget build(BuildContext context) {
    return SoftPanel(
      solid: true,
      key: const Key('teacher_qualification_review'),
      padding: const EdgeInsets.all(AppSpacing.item),
      colors: const [_missionPanelSurface, _missionPanelSurface],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.fact_check_outlined,
                size: 20,
                color: AppPalette.primaryBlue,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Qualification Review',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              IconButton(
                tooltip: 'Close Qualification Review',
                onPressed: onClose,
                icon: const Icon(Icons.close_rounded, size: 20),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Reset locked knowledge checks and review submitted criteria for your own subject.',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: AppPalette.textMuted),
          ),
          const SizedBox(height: AppSpacing.compact),
          if (criteria.isEmpty)
            Text(
              'No criteria match this teacher\'s subject yet.',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: AppPalette.textMuted),
            )
          else
            ...criteria.map(
              (criterion) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: InkWell(
                  onTap: () => onTap(criterion),
                  borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                  child: Ink(
                    padding: const EdgeInsets.all(AppSpacing.compact),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                criterion.criterion.title,
                                style: Theme.of(context).textTheme.bodyLarge,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                '${criterion.subject?.name ?? 'Subject'} · ${criterion.unit?.title ?? 'Unit'}',
                                style: Theme.of(context).textTheme.bodyMedium
                                    ?.copyWith(color: AppPalette.textMuted),
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  _StatusPill(
                                    label: _criterionStateLabel(
                                      criterion.progress,
                                    ),
                                  ),
                                  _StatusPill(
                                    label:
                                        '${criterion.progress.wordCount}/${criterion.criterion.requiredWordCount} words',
                                  ),
                                  _StatusPill(
                                    label:
                                        '${criterion.flags.attemptsRemaining} attempts left',
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        const Icon(
                          Icons.arrow_forward_ios_rounded,
                          color: AppPalette.navy,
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

  String _criterionStateLabel(CriterionProgress progress) {
    switch (progress.criterionState) {
      case 'learning_required':
        return 'Learning';
      case 'learning_check_active':
        return progress.learningLocked ? 'Reset needed' : 'Knowledge check';
      case 'essay_builder_unlocked':
        return 'Essay Builder';
      case 'ready_for_submission':
        return 'Ready to submit';
      case 'submitted':
        return 'Review now';
      case 'approved':
        return 'Approved';
      case 'revision_requested':
        return 'Revision';
      default:
        return 'Criterion';
    }
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: Theme.of(
          context,
        ).textTheme.bodySmall?.copyWith(color: AppPalette.navy),
      ),
    );
  }
}

class _DraftMissionsPanel extends StatefulWidget {
  const _DraftMissionsPanel({
    required this.paperActions,
    required this.missions,
    required this.dailyDraftCount,
    required this.assessmentDraftCount,
    required this.isSelectingDrafts,
    required this.isArchivingDrafts,
    required this.isDeletingDrafts,
    required this.selectedDraftMissionIds,
    required this.onOpenDailyDrafts,
    required this.onOpenAssessmentDrafts,
    required this.onToggleDraftSelectionMode,
    required this.onCancelDraftSelection,
    required this.onToggleDraftSelection,
    required this.onArchiveSelectedDrafts,
    required this.onDeleteSelectedDrafts,
    required this.onEdit,
    required this.onReuse,
  });

  final List<Widget> paperActions;
  final List<MissionPayload> missions;
  final int dailyDraftCount;
  final int assessmentDraftCount;
  final bool isSelectingDrafts;
  final bool isArchivingDrafts;
  final bool isDeletingDrafts;
  final Set<String> selectedDraftMissionIds;
  final VoidCallback onOpenDailyDrafts;
  final VoidCallback onOpenAssessmentDrafts;
  final VoidCallback onToggleDraftSelectionMode;
  final VoidCallback onCancelDraftSelection;
  final ValueChanged<MissionPayload> onToggleDraftSelection;
  final VoidCallback onArchiveSelectedDrafts;
  final VoidCallback onDeleteSelectedDrafts;
  final ValueChanged<MissionPayload> onEdit;
  final ValueChanged<MissionPayload> onReuse;

  @override
  State<_DraftMissionsPanel> createState() => _DraftMissionsPanelState();
}

class _DraftMissionsPanelState extends State<_DraftMissionsPanel> {
  String _selectedLevel = _allMissionLevelsFilter;
  _AssignedMissionFilter _selectedTypeFilter = _AssignedMissionFilter.all;

  @override
  Widget build(BuildContext context) {
    final missions = widget.missions;
    final levelFilters = _missionLevelFilters(missions);
    final selectedLevel = levelFilters.contains(_selectedLevel)
        ? _selectedLevel
        : _allMissionLevelsFilter;
    final levelFilteredMissions = missions
        .where((mission) => _missionMatchesLevel(mission, selectedLevel))
        .toList(growable: false);
    final typeFilters = _missionTypeFilters(missions);
    final selectedTypeFilter = typeFilters.contains(_selectedTypeFilter)
        ? _selectedTypeFilter
        : _AssignedMissionFilter.all;
    final filteredMissions = levelFilteredMissions
        .where(
          (mission) =>
              selectedTypeFilter == _AssignedMissionFilter.all ||
              _assignedMissionFilterFor(mission) == selectedTypeFilter,
        )
        .toList(growable: false);

    return SoftPanel(
      solid: true,
      padding: const EdgeInsets.all(AppSpacing.item),
      colors: const [_missionPanelSurface, _missionPanelSurface],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: _draftMissionAccent,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.edit_note_rounded,
                  color: Colors.white,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Draft Missions',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: AppPalette.navy,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Review and prepare missions before publishing.',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppPalette.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _DraftMissionToolbar(
            paperActions: widget.paperActions,
            dailyDraftCount: widget.dailyDraftCount,
            assessmentDraftCount: widget.assessmentDraftCount,
            isSelecting: widget.isSelectingDrafts,
            onOpenDailyDrafts: widget.onOpenDailyDrafts,
            onOpenAssessmentDrafts: widget.onOpenAssessmentDrafts,
            onSelectDrafts: widget.onToggleDraftSelectionMode,
          ),
          if (missions.isNotEmpty) ...[
            const SizedBox(height: 14),
            _MissionFilterLabel(label: 'Task focus'),
            const SizedBox(height: 7),
            _MissionLevelFilterBar(
              keyPrefix: 'draft_level_filter',
              filters: levelFilters,
              selectedFilter: selectedLevel,
              missions: missions,
              accentColor: _draftMissionAccent,
              onSelected: (filter) {
                setState(() {
                  // WHY: This is a presentation-only filter. Draft ownership,
                  // scheduling, content, and publish state remain unchanged.
                  _selectedLevel = filter;
                  widget.onCancelDraftSelection();
                });
              },
            ),
            const SizedBox(height: 12),
            _MissionFilterLabel(label: 'Mission type'),
            const SizedBox(height: 7),
            _AssignedMissionFilterBar(
              keyPrefix: 'draft_filter',
              filters: typeFilters,
              selectedFilter: selectedTypeFilter,
              missions: levelFilteredMissions,
              accentColor: _draftMissionAccent,
              onSelected: (filter) {
                setState(() {
                  // WHY: Draft filtering changes only what the teacher sees;
                  // it never changes mission content, ownership, or state.
                  _selectedTypeFilter = filter;
                  widget.onCancelDraftSelection();
                });
              },
            ),
            const SizedBox(height: 10),
            if (widget.isSelectingDrafts)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.item,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                ),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      widget.selectedDraftMissionIds.isEmpty
                          ? 'Selection mode active'
                          : '${widget.selectedDraftMissionIds.length} selected across pages',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: AppPalette.navy,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    TextButton(
                      onPressed:
                          widget.isDeletingDrafts || widget.isArchivingDrafts
                          ? null
                          : widget.onCancelDraftSelection,
                      child: const Text('Cancel'),
                    ),
                    TextButton.icon(
                      onPressed:
                          widget.isArchivingDrafts ||
                              widget.isDeletingDrafts ||
                              widget.selectedDraftMissionIds.isEmpty
                          ? null
                          : widget.onArchiveSelectedDrafts,
                      icon: widget.isArchivingDrafts
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.archive_outlined, size: 18),
                      label: Text(
                        widget.isArchivingDrafts
                            ? 'Archiving...'
                            : 'Archive selected',
                      ),
                    ),
                    TextButton.icon(
                      onPressed:
                          widget.isArchivingDrafts ||
                              widget.isDeletingDrafts ||
                              widget.selectedDraftMissionIds.isEmpty
                          ? null
                          : widget.onDeleteSelectedDrafts,
                      icon: widget.isDeletingDrafts
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.delete_outline_rounded, size: 18),
                      style: TextButton.styleFrom(
                        foregroundColor: const Color(0xFFB3261E),
                      ),
                      label: Text(
                        widget.isDeletingDrafts
                            ? 'Deleting...'
                            : widget.selectedDraftMissionIds.isEmpty
                            ? 'Delete selected'
                            : 'Delete selected (${widget.selectedDraftMissionIds.length})',
                      ),
                    ),
                  ],
                ),
              ),
          ],
          const SizedBox(height: AppSpacing.item),
          if (missions.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppSpacing.item),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.76),
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
              ),
              child: Text(
                'No draft missions yet. Generate one above, review it, and publish when ready.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            )
          else if (filteredMissions.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.item),
              child: Text(
                'No matching draft missions.',
                key: const Key('draft_missions_empty_filter'),
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: AppPalette.textMuted),
              ),
            )
          else
            _MissionResults(
              key: ValueKey(
                'draft_${selectedLevel}_${selectedTypeFilter.name}',
              ),
              missions: filteredMissions,
              onSearchChanged: widget.onCancelDraftSelection,
              itemBuilder: (mission) {
                final isSelected = widget.selectedDraftMissionIds.contains(
                  mission.id,
                );
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _DraftMissionListItem(
                    mission: mission,
                    dateLabel: _formatMissionDate(
                      mission.availableOnDate ?? mission.createdAt,
                    ),
                    isSelecting: widget.isSelectingDrafts,
                    isSelected: isSelected,
                    onSelect: () => widget.onToggleDraftSelection(mission),
                    onEdit: () => widget.onEdit(mission),
                    onReuse: () => widget.onReuse(mission),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  String _formatMissionDate(String? value) {
    if (value == null || value.isEmpty) {
      return 'Just now';
    }

    final parsed = DateTime.tryParse(value)?.toLocal();

    if (parsed == null) {
      return 'Just now';
    }

    return '${_month(parsed.month)} ${parsed.day}';
  }

  String _month(int month) {
    const labels = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];

    return labels[month - 1];
  }
}

class _DraftMissionToolbar extends StatelessWidget {
  const _DraftMissionToolbar({
    required this.paperActions,
    required this.dailyDraftCount,
    required this.assessmentDraftCount,
    required this.isSelecting,
    required this.onOpenDailyDrafts,
    required this.onOpenAssessmentDrafts,
    required this.onSelectDrafts,
  });

  final List<Widget> paperActions;
  final int dailyDraftCount;
  final int assessmentDraftCount;
  final bool isSelecting;
  final VoidCallback onOpenDailyDrafts;
  final VoidCallback onOpenAssessmentDrafts;
  final VoidCallback onSelectDrafts;

  @override
  Widget build(BuildContext context) {
    final tabs = Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: _missionFilterSurface,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Wrap(
        spacing: 2,
        runSpacing: 2,
        children: [
          _DraftToolbarTab(
            label: 'Daily drafts',
            count: dailyDraftCount,
            icon: Icons.list_alt_rounded,
            onTap: onOpenDailyDrafts,
          ),
          _DraftToolbarTab(
            label: 'Assessment drafts',
            count: assessmentDraftCount,
            icon: Icons.assignment_outlined,
            onTap: onOpenAssessmentDrafts,
          ),
        ],
      ),
    );
    final actions = <Widget>[
      ...paperActions,
      OutlinedButton.icon(
        onPressed: isSelecting ? null : onSelectDrafts,
        style: _missionOutlinedActionStyle(
          foregroundColor: _draftMissionAccent,
        ),
        icon: const Icon(Icons.checklist_rtl_rounded, size: 16),
        label: Text(isSelecting ? 'Selecting drafts' : 'Select drafts'),
      ),
    ];

    // WHY: Content-sized groups share one row when space permits and wrap
    // naturally for narrow windows or larger text without stretching buttons.
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        spacing: AppSpacing.item,
        runSpacing: AppSpacing.compact,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          tabs,
          Wrap(spacing: 8, runSpacing: 8, children: actions),
        ],
      ),
    );
  }
}

class _DraftToolbarTab extends StatelessWidget {
  const _DraftToolbarTab({
    required this.label,
    required this.count,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final int count;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: _draftMissionAccent),
              const SizedBox(width: 6),
              Text(
                label,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppPalette.navy,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 5),
              Text(
                '$count',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: AppPalette.textMuted,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DraftMissionListItem extends StatelessWidget {
  const _DraftMissionListItem({
    required this.mission,
    required this.dateLabel,
    required this.isSelecting,
    required this.isSelected,
    required this.onSelect,
    required this.onEdit,
    required this.onReuse,
  });

  final MissionPayload mission;
  final String dateLabel;
  final bool isSelecting;
  final bool isSelected;
  final VoidCallback onSelect;
  final VoidCallback onEdit;
  final VoidCallback onReuse;

  @override
  Widget build(BuildContext context) {
    final missionType = _assignedMissionFilterFor(mission).label;
    final taskFocus = mission.taskCodes.isEmpty
        ? 'No task focus'
        : mission.taskCodes.join(' + ');
    final missionUnit = mission.draftFormat == 'ESSAY_BUILDER'
        ? '${mission.questionCount} sentences'
        : '${mission.questionCount} questions';

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: isSelecting ? onSelect : onEdit,
        borderRadius: BorderRadius.circular(16),
        child: Ink(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: isSelected
                  ? _draftMissionAccent
                  : AppPalette.navy.withValues(alpha: 0.1),
              width: isSelected ? 1.5 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      mission.displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: AppPalette.navy,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  _CompactMissionTag(
                    label: missionType,
                    foregroundColor: _draftMissionAccent,
                    backgroundColor: _draftMissionAccent.withValues(
                      alpha: 0.09,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '$taskFocus · $missionType · $dateLabel',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: AppPalette.textMuted),
              ),
              const SizedBox(height: 7),
              Text(
                '${mission.subject?.name ?? 'Mission'} · ${mission.sessionType} · $missionUnit',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (mission.teacherNote.trim().isNotEmpty) ...[
                const SizedBox(height: 7),
                Text(
                  mission.teacherNote.trim(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppPalette.navy.withValues(alpha: 0.82),
                  ),
                ),
              ],
              const SizedBox(height: 9),
              if (isSelecting)
                _DraftSelectionControl(isSelected: isSelected, onTap: onSelect)
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: onEdit,
                      style: FilledButton.styleFrom(
                        backgroundColor: _draftMissionAccent,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(0, 36),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(9),
                        ),
                      ),
                      icon: const Icon(Icons.edit_outlined, size: 16),
                      label: const Text('Edit'),
                    ),
                    OutlinedButton.icon(
                      onPressed: onReuse,
                      style: _missionOutlinedActionStyle(),
                      icon: const Icon(Icons.refresh_rounded, size: 16),
                      label: const Text('Reuse'),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DraftSelectionControl extends StatelessWidget {
  const _DraftSelectionControl({required this.isSelected, required this.onTap});

  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onTap,
      style: _missionOutlinedActionStyle(
        foregroundColor: isSelected ? Colors.white : AppPalette.navy,
        backgroundColor: isSelected ? AppPalette.primaryBlue : Colors.white,
      ),
      icon: Icon(
        isSelected ? Icons.check_circle_rounded : Icons.circle_outlined,
        size: 17,
      ),
      label: Text(isSelected ? 'Selected' : 'Select'),
    );
  }
}

const int _missionPageSize = 8;
const double _missionColumnMinimumWidth = 360;
const double _missionGridGap = 12;

enum _MissionSort {
  newest('Newest first'),
  oldest('Oldest first'),
  taskFocus('Task focus'),
  type('Mission type'),
  status('Status'),
  subject('Subject');

  const _MissionSort(this.label);
  final String label;
}

// WHY: All teacher mission lists share presentation-only paging. Builders keep
// their existing permissions and actions; the original lists are never sorted
// or truncated in place, so counts, selection and assessment XP remain intact.
class _MissionResults extends StatefulWidget {
  const _MissionResults({
    super.key,
    required this.missions,
    required this.itemBuilder,
    this.showAssignmentStatus = false,
    this.onSearchChanged,
  });

  final List<MissionPayload> missions;
  final Widget Function(MissionPayload) itemBuilder;
  final bool showAssignmentStatus;
  final VoidCallback? onSearchChanged;

  @override
  State<_MissionResults> createState() => _MissionResultsState();
}

class _MissionResultsState extends State<_MissionResults> {
  final _searchController = TextEditingController();
  _MissionSort _sort = _MissionSort.newest;
  String _status = 'All';
  int _page = 0;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant _MissionResults oldWidget) {
    super.didUpdateWidget(oldWidget);
    // WHY: Refreshes and removals must not strand the teacher on an empty page.
    final oldIds = oldWidget.missions.map((mission) => mission.id).join('|');
    final newIds = widget.missions.map((mission) => mission.id).join('|');
    if (oldIds != newIds) _page = 0;
  }

  int _compare(MissionPayload left, MissionPayload right) {
    int date(MissionPayload mission) =>
        DateTime.tryParse(
          mission.availableOnDate ??
              mission.publishedAt ??
              mission.createdAt ??
              '',
        )?.millisecondsSinceEpoch ??
        0;
    final comparison = switch (_sort) {
      _MissionSort.newest => date(right).compareTo(date(left)),
      _MissionSort.oldest => date(left).compareTo(date(right)),
      _MissionSort.taskFocus => _compareMissionTaskCodes(
        _assignedMissionTaskGroup(left),
        _assignedMissionTaskGroup(right),
      ),
      _MissionSort.type => _assignedMissionFilterFor(
        left,
      ).label.compareTo(_assignedMissionFilterFor(right).label),
      _MissionSort.status =>
        (widget.showAssignmentStatus ? left.assignmentLabel : left.status)
            .compareTo(
              widget.showAssignmentStatus
                  ? right.assignmentLabel
                  : right.status,
            ),
      _MissionSort.subject => (left.subject?.name ?? '').compareTo(
        right.subject?.name ?? '',
      ),
    };
    if (comparison != 0) return comparison;
    final titleComparison = left.displayTitle.compareTo(right.displayTitle);
    return titleComparison != 0 ? titleComparison : left.id.compareTo(right.id);
  }

  @override
  Widget build(BuildContext context) {
    final query = _searchController.text.trim().toLowerCase();
    final missions = widget.missions.where((mission) {
      final matchesStatus =
          _status == 'All' ||
          (_status == 'Completed'
              ? mission.isAssignmentLocked
              : !mission.isAssignmentLocked);
      final searchable =
          '${mission.displayTitle} ${mission.title} ${mission.subject?.name ?? ''} ${mission.displayType} '
                  '${mission.taskCodes.join(' ')} ${_assignedMissionFilterFor(mission).label}'
              .toLowerCase();
      return matchesStatus && searchable.contains(query);
    }).toList()..sort(_compare);
    final pageCount = (missions.length / _missionPageSize).ceil();
    final page = pageCount == 0 ? 0 : _page.clamp(0, pageCount - 1);
    final start = page * _missionPageSize;
    final visible = missions.skip(start).take(_missionPageSize).toList();
    final summary = missions.isEmpty
        ? '0 shown of 0'
        : 'Showing ${start + 1}–${start + visible.length} of ${missions.length}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.showAssignmentStatus) ...[
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: ['All', 'Current', 'Completed'].map((status) {
              final count = widget.missions
                  .where(
                    (mission) =>
                        status == 'All' ||
                        (status == 'Completed'
                            ? mission.isAssignmentLocked
                            : !mission.isAssignmentLocked),
                  )
                  .length;
              return ChoiceChip(
                key: Key('assigned_status_${status.toLowerCase()}'),
                label: Text('$status $count'),
                selected: _status == status,
                onSelected: (_) => setState(() {
                  _status = status;
                  _page = 0;
                }),
              );
            }).toList(),
          ),
          const SizedBox(height: 8),
        ],
        TextField(
          controller: _searchController,
          decoration: InputDecoration(
            hintText: 'Search missions...',
            isDense: true,
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: query.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    onPressed: () {
                      setState(() {
                        _searchController.clear();
                        _page = 0;
                      });
                      widget.onSearchChanged?.call();
                    },
                    icon: const Icon(Icons.close_rounded),
                  ),
            border: const OutlineInputBorder(),
          ),
          onChanged: (_) {
            setState(() => _page = 0);
            // WHY: Bulk draft actions must not retain hidden search selections.
            widget.onSearchChanged?.call();
          },
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, constraints) => Wrap(
            spacing: 16,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(summary, style: Theme.of(context).textTheme.bodySmall),
              SizedBox(
                width: constraints.maxWidth < 240 ? constraints.maxWidth : 240,
                child: DropdownButton<_MissionSort>(
                  isExpanded: true,
                  value: _sort,
                  underline: const SizedBox.shrink(),
                  items: _MissionSort.values
                      .map(
                        (sort) => DropdownMenuItem(
                          value: sort,
                          child: Text(
                            'Sort: ${sort.label}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (sort) {
                    if (sort == null) return;
                    setState(() {
                      _sort = sort;
                      _page = 0;
                    });
                  },
                ),
              ),
            ],
          ),
        ),
        if (missions.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text('No missions match this search or status.'),
          )
        else
          LayoutBuilder(
            builder: (context, constraints) {
              // WHY: Natural-height cards let actions wrap without clipping.
              // Larger text gets one column so controls remain usable.
              final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
              final twoColumns =
                  constraints.maxWidth >=
                  _missionColumnMinimumWidth * 2 * textScale + _missionGridGap;
              final width = twoColumns
                  ? (constraints.maxWidth - _missionGridGap) / 2
                  : constraints.maxWidth;
              return Wrap(
                spacing: _missionGridGap,
                runSpacing: _missionGridGap,
                children: visible
                    .map(
                      (mission) => SizedBox(
                        width: width,
                        child: widget.itemBuilder(mission),
                      ),
                    )
                    .toList(),
              );
            },
          ),
        if (pageCount > 1) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TextButton.icon(
                onPressed: page == 0
                    ? null
                    : () => setState(() => _page = page - 1),
                icon: const Icon(Icons.chevron_left_rounded),
                label: const Text('Previous'),
              ),
              Text('Page ${page + 1} of $pageCount'),
              TextButton.icon(
                onPressed: page + 1 >= pageCount
                    ? null
                    : () => setState(() => _page = page + 1),
                icon: const Icon(Icons.chevron_right_rounded),
                label: const Text('Next'),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

const String _allMissionLevelsFilter = 'All';
const Color _draftMissionAccent = Color(0xFF3156D3);
const Color _assignedMissionAccent = Color(0xFF0F766E);
const Color _missionPanelSurface = Color(0xFFF4F6FA);
const Color _teacherSectionSurface = Color(0xFFE7EDF4);
const Color _missionFilterSurface = Color(0xFFE9EDF3);
const List<String> _coreMissionLevelFilters = <String>[
  'P1',
  'P2',
  'P3',
  'P4',
  'M1',
  'M2',
  'M3',
];

List<String> _missionLevelFilters(List<MissionPayload> missions) {
  final extraLevels =
      missions
          .expand((mission) => mission.taskCodes)
          .map((code) => code.trim().toUpperCase())
          .where(
            (code) =>
                code.isNotEmpty && !_coreMissionLevelFilters.contains(code),
          )
          .toSet()
          .toList(growable: false)
        ..sort(_compareMissionTaskCodes);
  return <String>[
    _allMissionLevelsFilter,
    ..._coreMissionLevelFilters,
    ...extraLevels,
  ];
}

int _compareMissionTaskCodes(String left, String right) {
  int rank(String value) {
    final match = RegExp(r'^([A-Z]+)(\d+)$').firstMatch(value);
    if (match == null) return 10000;
    final prefix = match.group(1);
    final prefixRank = switch (prefix) {
      'P' => 0,
      'M' => 1000,
      'D' => 2000,
      _ => 9000,
    };
    return prefixRank + (int.tryParse(match.group(2) ?? '') ?? 999);
  }

  final rankComparison = rank(left).compareTo(rank(right));
  return rankComparison == 0 ? left.compareTo(right) : rankComparison;
}

bool _missionMatchesLevel(MissionPayload mission, String selectedLevel) {
  if (selectedLevel == _allMissionLevelsFilter) return true;
  return mission.taskCodes.any(
    (code) => code.trim().toUpperCase() == selectedLevel,
  );
}

class _MissionFilterLabel extends StatelessWidget {
  const _MissionFilterLabel({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: Theme.of(context).textTheme.bodySmall?.copyWith(
        color: AppPalette.navy,
        fontWeight: FontWeight.w800,
      ),
    );
  }
}

class _MissionLevelFilterBar extends StatelessWidget {
  const _MissionLevelFilterBar({
    required this.keyPrefix,
    required this.filters,
    required this.selectedFilter,
    required this.missions,
    required this.onSelected,
    required this.accentColor,
  });

  final String keyPrefix;
  final List<String> filters;
  final String selectedFilter;
  final List<MissionPayload> missions;
  final ValueChanged<String> onSelected;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 7,
      runSpacing: 7,
      children: filters
          .map((filter) {
            final count = filter == _allMissionLevelsFilter
                ? missions.length
                : missions
                      .where((mission) => _missionMatchesLevel(mission, filter))
                      .length;
            return _MissionFilterButton(
              key: Key('${keyPrefix}_${filter.toLowerCase()}'),
              label: filter,
              count: count,
              isSelected: selectedFilter == filter,
              accentColor: accentColor,
              onTap: () => onSelected(filter),
            );
          })
          .toList(growable: false),
    );
  }
}

class _MissionFilterButton extends StatelessWidget {
  const _MissionFilterButton({
    super.key,
    required this.label,
    required this.count,
    required this.isSelected,
    required this.accentColor,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool isSelected;
  final Color accentColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isEmpty = count == 0;
    final foreground = isSelected
        ? Colors.white
        : isEmpty
        ? AppPalette.textMuted.withValues(alpha: 0.62)
        : AppPalette.navy;
    return Material(
      color: isSelected ? accentColor : _missionFilterSurface,
      borderRadius: BorderRadius.circular(9),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(9),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: foreground,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 5),
              Text(
                '$count',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: foreground.withValues(alpha: 0.78),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CompactMissionTag extends StatelessWidget {
  const _CompactMissionTag({
    required this.label,
    this.foregroundColor = AppPalette.navy,
    this.backgroundColor = const Color(0xFFF1F5FA),
  });

  final String label;
  final Color foregroundColor;
  final Color backgroundColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: foregroundColor,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

ButtonStyle _missionOutlinedActionStyle({
  Color foregroundColor = AppPalette.navy,
  Color backgroundColor = Colors.white,
}) {
  return OutlinedButton.styleFrom(
    foregroundColor: foregroundColor,
    backgroundColor: backgroundColor,
    minimumSize: const Size(0, 38),
    padding: const EdgeInsets.symmetric(horizontal: 12),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    side: BorderSide(color: AppPalette.navy.withValues(alpha: 0.28)),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
  );
}

enum _AssignedMissionFilter {
  all('All'),
  objective('Objective'),
  theory('Theory'),
  essay('Essay'),
  assessmentA('Assessment A'),
  assessmentB('Assessment B'),
  unknown('Type unavailable');

  const _AssignedMissionFilter(this.label);

  final String label;
}

List<_AssignedMissionFilter> _missionTypeFilters(
  List<MissionPayload> missions,
) {
  return <_AssignedMissionFilter>[
    _AssignedMissionFilter.all,
    if (missions.any(
      (mission) =>
          _assignedMissionFilterFor(mission) == _AssignedMissionFilter.unknown,
    ))
      _AssignedMissionFilter.unknown,
    _AssignedMissionFilter.objective,
    _AssignedMissionFilter.theory,
    _AssignedMissionFilter.essay,
    _AssignedMissionFilter.assessmentA,
    if (missions.any(
      (mission) =>
          _assignedMissionFilterFor(mission) ==
          _AssignedMissionFilter.assessmentB,
    ))
      _AssignedMissionFilter.assessmentB,
  ];
}

_AssignedMissionFilter _assignedMissionFilterFor(MissionPayload mission) {
  final format = mission.draftFormat.trim().toUpperCase();
  if (format == 'THEORY') {
    return _AssignedMissionFilter.theory;
  }
  if (format == 'ESSAY_BUILDER') {
    return _AssignedMissionFilter.essay;
  }

  final assessmentSequences = mission.assessmentSequenceByTaskCode.values
      .map((value) => value.trim().toUpperCase())
      .where((value) => value == 'A' || value == 'B')
      .toSet();
  if (assessmentSequences.contains('B') && !assessmentSequences.contains('A')) {
    return _AssignedMissionFilter.assessmentB;
  }
  if (assessmentSequences.contains('A')) {
    // WHY: Assessment classification comes from stored sequence metadata,
    // never from question count.
    return _AssignedMissionFilter.assessmentA;
  }
  return format == 'QUESTIONS'
      ? _AssignedMissionFilter.objective
      : _AssignedMissionFilter.unknown;
}

String _assignedMissionTaskGroup(MissionPayload mission) {
  final taskCodes = mission.taskCodes
      .map((code) => code.trim().toUpperCase())
      .where((code) => code.isNotEmpty)
      .toSet()
      .toList(growable: false);
  if (taskCodes.isEmpty) {
    return 'No task focus';
  }
  if (taskCodes.length == 1) {
    return taskCodes.single;
  }
  return taskCodes.join(' + ');
}

class TeacherAssignedMissionsPanel extends StatefulWidget {
  const TeacherAssignedMissionsPanel({
    super.key,
    required this.missions,
    required this.sendingResultMissionIds,
    required this.isExpanded,
    required this.onToggleExpanded,
    required this.onEdit,
    required this.onMoveBackToDraft,
    required this.onSendResult,
    required this.onViewResult,
    required this.onRedoResult,
    required this.onMoveResult,
    required this.resultEvidenceActionMissionIds,
  });

  final List<MissionPayload> missions;
  final Set<String> sendingResultMissionIds;
  final bool isExpanded;
  final VoidCallback onToggleExpanded;
  final ValueChanged<MissionPayload> onEdit;
  final ValueChanged<MissionPayload> onMoveBackToDraft;
  final ValueChanged<MissionPayload> onSendResult;
  final ValueChanged<MissionPayload> onViewResult;
  final ValueChanged<MissionPayload> onRedoResult;
  final ValueChanged<MissionPayload> onMoveResult;
  final Set<String> resultEvidenceActionMissionIds;

  @override
  State<TeacherAssignedMissionsPanel> createState() =>
      _TeacherAssignedMissionsPanelState();
}

class _TeacherAssignedMissionsPanelState
    extends State<TeacherAssignedMissionsPanel> {
  _AssignedMissionFilter _selectedFilter = _AssignedMissionFilter.all;
  String _selectedLevel = _allMissionLevelsFilter;

  @override
  Widget build(BuildContext context) {
    final missions = widget.missions;
    final sendingResultMissionIds = widget.sendingResultMissionIds;
    final resultEvidenceActionMissionIds =
        widget.resultEvidenceActionMissionIds;
    final isExpanded = widget.isExpanded;
    final onToggleExpanded = widget.onToggleExpanded;
    final onEdit = widget.onEdit;
    final onMoveBackToDraft = widget.onMoveBackToDraft;
    final onSendResult = widget.onSendResult;
    final onViewResult = widget.onViewResult;
    final onRedoResult = widget.onRedoResult;
    final onMoveResult = widget.onMoveResult;
    final totalAssignedXp = missions.fold<int>(
      0,
      (total, mission) =>
          total +
          (mission.evidenceMovedFromTaskCode.trim().isNotEmpty
              ? 0
              : mission.xpReward < 0
              ? 0
              : mission.xpReward),
    );
    final totalEarnedXp = missions.fold<int>(0, (total, mission) {
      if (mission.evidenceMovedFromTaskCode.trim().isNotEmpty) {
        // WHY: A derived evidence mission transfers qualification evidence but
        // never creates a second XP opportunity in dashboard totals.
        return total;
      }
      final reward = mission.xpReward < 0 ? 0 : mission.xpReward;
      final earned = mission.xpEarned < 0
          ? 0
          : (mission.xpEarned > reward ? reward : mission.xpEarned);
      return total + earned;
    });
    final assignedProgressRatio = totalAssignedXp <= 0
        ? 0.0
        : totalEarnedXp / totalAssignedXp;
    final levelFilters = _missionLevelFilters(missions);
    final selectedLevel = levelFilters.contains(_selectedLevel)
        ? _selectedLevel
        : _allMissionLevelsFilter;
    final levelFilteredMissions = missions
        .where((mission) => _missionMatchesLevel(mission, selectedLevel))
        .toList(growable: false);
    final availableFilters = _missionTypeFilters(missions);
    final selectedFilter = availableFilters.contains(_selectedFilter)
        ? _selectedFilter
        : _AssignedMissionFilter.all;
    final filteredMissions = levelFilteredMissions
        .where(
          (mission) =>
              selectedFilter == _AssignedMissionFilter.all ||
              _assignedMissionFilterFor(mission) == selectedFilter,
        )
        .toList(growable: false);

    return SoftPanel(
      solid: true,
      padding: const EdgeInsets.all(AppSpacing.item),
      colors: const [_missionPanelSurface, _missionPanelSurface],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _AssignedMissionsHeader(
            missionCount: missions.length,
            earnedXp: totalEarnedXp,
            totalXp: totalAssignedXp,
            progressRatio: assignedProgressRatio,
            isExpanded: isExpanded,
            onToggleExpanded: onToggleExpanded,
          ),
          if (isExpanded) ...[
            const SizedBox(height: 14),
            _MissionFilterLabel(label: 'Task focus'),
            const SizedBox(height: 7),
            _MissionLevelFilterBar(
              keyPrefix: 'assigned_level_filter',
              filters: levelFilters,
              selectedFilter: selectedLevel,
              missions: missions,
              accentColor: _assignedMissionAccent,
              onSelected: (filter) {
                setState(() {
                  // WHY: Task-focus filtering is view-only and must never
                  // change the mission's qualification evidence or result.
                  _selectedLevel = filter;
                });
              },
            ),
            const SizedBox(height: AppSpacing.compact),
            _MissionFilterLabel(label: 'Mission type'),
            const SizedBox(height: 7),
            _AssignedMissionFilterBar(
              keyPrefix: 'assigned_filter',
              filters: availableFilters,
              selectedFilter: selectedFilter,
              missions: levelFilteredMissions,
              accentColor: _assignedMissionAccent,
              onSelected: (filter) {
                setState(() {
                  // WHY: Filtering changes only the teacher's view. Mission
                  // order, evidence, scoring, and progression remain untouched.
                  _selectedFilter = filter;
                });
              },
            ),
            const SizedBox(height: AppSpacing.compact),
            if (missions.isEmpty)
              Text(
                'No assigned missions yet. Generate one from the panel above.',
                style: Theme.of(context).textTheme.bodyMedium,
              )
            else if (filteredMissions.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.item),
                child: Text(
                  selectedLevel == _allMissionLevelsFilter
                      ? 'No ${selectedFilter.label} missions assigned.'
                      : 'No $selectedLevel ${selectedFilter.label.toLowerCase()} missions assigned.',
                  key: const Key('assigned_missions_empty_filter'),
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(color: AppPalette.textMuted),
                ),
              )
            else
              _MissionResults(
                key: ValueKey(
                  'assigned_${selectedLevel}_${selectedFilter.name}',
                ),
                missions: filteredMissions,
                showAssignmentStatus: true,
                itemBuilder: (mission) => _AssignedMissionListItem(
                  key: Key('assigned_mission_${mission.id}'),
                  mission: mission,
                  isSendingResult: sendingResultMissionIds.contains(mission.id),
                  isManagingEvidence: resultEvidenceActionMissionIds.contains(
                    mission.id,
                  ),
                  onEdit: () => onEdit(mission),
                  onMoveBackToDraft: () => onMoveBackToDraft(mission),
                  onSendResult: () => onSendResult(mission),
                  onViewResult: () => onViewResult(mission),
                  onRedoResult: () => onRedoResult(mission),
                  onMoveResult: () => onMoveResult(mission),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _AssignedMissionsHeader extends StatelessWidget {
  const _AssignedMissionsHeader({
    required this.missionCount,
    required this.earnedXp,
    required this.totalXp,
    required this.progressRatio,
    required this.isExpanded,
    required this.onToggleExpanded,
  });

  final int missionCount;
  final int earnedXp;
  final int totalXp;
  final double progressRatio;
  final bool isExpanded;
  final VoidCallback onToggleExpanded;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: _assignedMissionAccent,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.library_books_rounded,
                color: Colors.white,
                size: 21,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Assigned Missions',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: AppPalette.navy,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Published missions available on their scheduled lesson date.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppPalette.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            IconButton(
              tooltip: isExpanded ? 'Collapse' : 'Expand',
              onPressed: onToggleExpanded,
              icon: Icon(
                isExpanded
                    ? Icons.keyboard_arrow_up_rounded
                    : Icons.keyboard_arrow_down_rounded,
                color: AppPalette.navy,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Text(
                    '$missionCount mission${missionCount == 1 ? '' : 's'}',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppPalette.navy,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    totalXp == 0 ? 'No XP assigned' : '$earnedXp/$totalXp XP',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: _assignedMissionAccent,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 7),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  minHeight: 5,
                  value: progressRatio.clamp(0.0, 1.0).toDouble(),
                  backgroundColor: _missionFilterSurface,
                  valueColor: const AlwaysStoppedAnimation<Color>(
                    _assignedMissionAccent,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _AssignedMissionFilterBar extends StatelessWidget {
  const _AssignedMissionFilterBar({
    required this.keyPrefix,
    required this.filters,
    required this.selectedFilter,
    required this.missions,
    required this.onSelected,
    required this.accentColor,
  });

  final String keyPrefix;
  final List<_AssignedMissionFilter> filters;
  final _AssignedMissionFilter selectedFilter;
  final List<MissionPayload> missions;
  final ValueChanged<_AssignedMissionFilter> onSelected;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: filters
          .map((filter) {
            final count = filter == _AssignedMissionFilter.all
                ? missions.length
                : missions
                      .where(
                        (mission) =>
                            _assignedMissionFilterFor(mission) == filter,
                      )
                      .length;
            return _MissionFilterButton(
              key: Key('${keyPrefix}_${filter.name}'),
              label: filter.label,
              count: count,
              isSelected: selectedFilter == filter,
              accentColor: accentColor,
              onTap: () => onSelected(filter),
            );
          })
          .toList(growable: false),
    );
  }
}

class _AssignedMissionListItem extends StatelessWidget {
  const _AssignedMissionListItem({
    super.key,
    required this.mission,
    required this.isSendingResult,
    required this.isManagingEvidence,
    required this.onEdit,
    required this.onMoveBackToDraft,
    required this.onSendResult,
    required this.onViewResult,
    required this.onRedoResult,
    required this.onMoveResult,
  });

  final MissionPayload mission;
  final bool isSendingResult;
  final bool isManagingEvidence;
  final VoidCallback onEdit;
  final VoidCallback onMoveBackToDraft;
  final VoidCallback onSendResult;
  final VoidCallback onViewResult;
  final VoidCallback onRedoResult;
  final VoidCallback onMoveResult;

  @override
  Widget build(BuildContext context) {
    final scoreTotal = mission.scoreTotal > 0
        ? mission.scoreTotal
        : mission.questionCount;
    final scoreCorrect = mission.scoreCorrect.clamp(0, scoreTotal);
    final scoreRatio = scoreTotal <= 0 ? 0.0 : scoreCorrect / scoreTotal;
    final rewardXp = mission.xpReward < 0 ? 0 : mission.xpReward;
    final earnedXp = mission.xpEarned.clamp(0, rewardXp);
    final hasResultPackage = mission.latestResultPackageId.trim().isNotEmpty;
    final isMovedEvidence = mission.evidenceMovedFromTaskCode.trim().isNotEmpty;
    final isTheory = mission.draftFormat.trim().toUpperCase() == 'THEORY';
    final isTheoryPendingReview =
        isTheory &&
        hasResultPackage &&
        earnedXp == 0 &&
        mission.scoreTotal <= 0;
    final progressRatio = isTheoryPendingReview
        ? 0.0
        : isTheory && hasResultPackage
        ? mission.scorePercent.clamp(0, 100) / 100
        : scoreRatio;
    final progressLabel = isMovedEvidence && hasResultPackage
        ? '${mission.scorePercent}% · moved evidence · no new XP'
        : isTheoryPendingReview
        ? 'Pending review · XP pending'
        : isTheory && hasResultPackage
        ? '${mission.scorePercent}% · $earnedXp/$rewardXp XP'
        : isTheory
        ? 'Awaiting submission · $earnedXp/$rewardXp XP'
        : '$scoreCorrect/$scoreTotal · $earnedXp/$rewardXp XP';
    final canRequestRedo = hasResultPackage && !mission.evidenceCurrentExcluded;
    final canManageSubmittedEvidence = canShowTeacherEvidenceActions(mission);
    final missionType = _assignedMissionFilterFor(mission).label;
    final taskFocus = _assignedMissionTaskGroup(mission);
    final missionUnit = mission.draftFormat == 'ESSAY_BUILDER'
        ? '${mission.questionCount} sentences'
        : '${mission.questionCount} questions';
    final missionDate = _formatTeacherMissionDate(
      mission.availableOnDate ?? mission.publishedAt ?? mission.createdAt,
    );

    // WHY: Assigned missions are presented as compact list rows rather than
    // separate oversized cards so teachers can scan P1 and P2 quickly.
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: AppPalette.navy.withValues(alpha: 0.1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      mission.displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: AppPalette.navy,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '$taskFocus · $missionType · $missionDate',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppPalette.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                decoration: BoxDecoration(
                  color: _assignedMissionAccent.withValues(alpha: 0.09),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Text(
                  missionType,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: _assignedMissionAccent,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Text(
            '${mission.subject?.name ?? 'Mission'} · ${mission.sessionType} · $missionUnit',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 6),
          Text(
            '${mission.assignmentLabel} · Attempt ${mission.assignmentAttempt}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (mission.teacherNote.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              mission.teacherNote.trim(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
          if (hasResultPackage) ...[
            const SizedBox(height: 9),
            Text(
              progressLabel,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: AppPalette.navy,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 5),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                minHeight: 5,
                value: progressRatio.clamp(0.0, 1.0).toDouble(),
                backgroundColor: _missionFilterSurface,
                valueColor: const AlwaysStoppedAnimation<Color>(
                  _assignedMissionAccent,
                ),
              ),
            ),
          ],
          const SizedBox(height: 9),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (hasResultPackage)
                TeacherMissionResultActions(
                  missionId: mission.id,
                  compact: true,
                  sendLabel: isSendingResult
                      ? 'Sending result...'
                      : 'Send result',
                  onSend: isSendingResult ? null : onSendResult,
                  viewLabel: 'View result',
                  onView: onViewResult,
                  redoLabel: canRequestRedo ? 'Request redo' : null,
                  onRedo: canRequestRedo && !isManagingEvidence
                      ? onRedoResult
                      : null,
                  moveLabel: canManageSubmittedEvidence ? 'Move' : null,
                  onMove: canManageSubmittedEvidence && !isManagingEvidence
                      ? onMoveResult
                      : null,
                ),
              OutlinedButton.icon(
                onPressed: onEdit,
                style: _missionOutlinedActionStyle(
                  foregroundColor: _assignedMissionAccent,
                ),
                icon: const Icon(Icons.edit_outlined, size: 16),
                label: const Text('Edit'),
              ),
              TextButton(
                onPressed: onMoveBackToDraft,
                style: TextButton.styleFrom(
                  foregroundColor: AppPalette.textMuted,
                  minimumSize: const Size(0, 36),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                child: const Text('Move to draft'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TeacherStudentResultsPanel extends StatelessWidget {
  const _TeacherStudentResultsPanel({
    required this.studentName,
    required this.subjectFilters,
    required this.selectedSubject,
    required this.dateFilters,
    required this.selectedDate,
    required this.resultFilterBase,
    required this.selectedTaskCode,
    required this.selectedType,
    required this.onSelectTaskCode,
    required this.onSelectType,
    required this.filteredResults,
    required this.allResults,
    required this.isExpanded,
    required this.onToggleExpanded,
    required this.onSelectSubject,
    required this.onSelectDate,
    required this.onOpenResult,
    required this.onDownloadResult,
    required this.onUploadResult,
    required this.onDownloadDayResults,
    required this.canUploadResult,
    required this.canDownloadDayResults,
    required this.isDownloadingDayResults,
    required this.downloadsLocked,
    required this.downloadingResultPackageId,
    required this.uploadResultHelperText,
  });

  final String studentName;
  final List<String> subjectFilters;
  final String selectedSubject;
  final List<String> dateFilters;
  final String selectedDate;
  final List<ResultHistoryItem> resultFilterBase;
  final String selectedTaskCode;
  final ResultHistoryTypeFilter selectedType;
  final ValueChanged<String> onSelectTaskCode;
  final ValueChanged<ResultHistoryTypeFilter> onSelectType;
  final List<ResultHistoryItem> filteredResults;
  final List<ResultHistoryItem> allResults;
  final bool isExpanded;
  final VoidCallback onToggleExpanded;
  final ValueChanged<String> onSelectSubject;
  final ValueChanged<String> onSelectDate;
  final ValueChanged<ResultHistoryItem> onOpenResult;
  final ValueChanged<ResultHistoryItem> onDownloadResult;
  final VoidCallback onUploadResult;
  final VoidCallback onDownloadDayResults;
  final bool canUploadResult;
  final bool canDownloadDayResults;
  final bool isDownloadingDayResults;
  final bool downloadsLocked;
  final String downloadingResultPackageId;
  final String uploadResultHelperText;

  @override
  Widget build(BuildContext context) {
    final summaryChips = <String>[
      '${filteredResults.length} result${filteredResults.length == 1 ? '' : 's'}',
      selectedSubject,
      selectedDate == _allTeacherResultDatesFilterLabel
          ? 'All result dates'
          : selectedDate,
      if (selectedTaskCode != 'All') selectedTaskCode,
      if (selectedType != ResultHistoryTypeFilter.all) selectedType.label,
    ];

    return SoftPanel(
      solid: true,
      padding: const EdgeInsets.all(AppSpacing.item),
      colors: const [ResultReportVisualTokens.neutralSurface],
      key: const Key('teacher_student_results'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _ExpandablePanelHeader(
            title: 'Student Results',
            subtitle:
                'Saved result history for $studentName in the subjects you teach.',
            summaryChips: summaryChips,
            isExpanded: isExpanded,
            onTap: onToggleExpanded,
            action: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: canUploadResult ? onUploadResult : null,
                  icon: const Icon(Icons.upload_file_rounded),
                  label: const Text('Upload Result'),
                ),
                OutlinedButton.icon(
                  onPressed: canDownloadDayResults && !downloadsLocked
                      ? onDownloadDayResults
                      : null,
                  icon: Icon(
                    isDownloadingDayResults
                        ? Icons.hourglass_top_rounded
                        : Icons.download_rounded,
                  ),
                  label: Text(
                    isDownloadingDayResults ? 'Preparing...' : 'Download Day',
                  ),
                ),
              ],
            ),
          ),
          if (isExpanded) ...[
            const SizedBox(height: AppSpacing.compact),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: subjectFilters
                  .map(
                    (subject) => _TeacherResultFilterChip(
                      label: subject,
                      selected: selectedSubject == subject,
                      onTap: () => onSelectSubject(subject),
                    ),
                  )
                  .toList(growable: false),
            ),
            const SizedBox(height: AppSpacing.compact),
            LayoutBuilder(
              builder: (context, constraints) {
                final compact = constraints.maxWidth < 720;
                final dateFilter = DropdownButtonFormField<String>(
                  initialValue: selectedDate,
                  decoration: const InputDecoration(labelText: 'Result date'),
                  items: dateFilters
                      .map(
                        (dateLabel) => DropdownMenuItem<String>(
                          value: dateLabel,
                          child: Text(dateLabel),
                        ),
                      )
                      .toList(growable: false),
                  onChanged: (value) {
                    if (value == null) {
                      return;
                    }
                    onSelectDate(value);
                  },
                );
                final resultCount = Text(
                  '${filteredResults.length} saved result${filteredResults.length == 1 ? '' : 's'}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppPalette.textMuted,
                    fontWeight: FontWeight.w700,
                  ),
                );

                if (compact) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      dateFilter,
                      const SizedBox(height: 10),
                      resultCount,
                    ],
                  );
                }

                return Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(child: dateFilter),
                    const SizedBox(width: 12),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: resultCount,
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: AppSpacing.compact),
            ResultHistoryFilterBar(
              results: resultFilterBase,
              selectedTaskCode: selectedTaskCode,
              selectedType: selectedType,
              onTaskCodeSelected: onSelectTaskCode,
              onTypeSelected: onSelectType,
            ),
            const SizedBox(height: AppSpacing.item),
            if (filteredResults.isEmpty)
              Container(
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
                      allResults.isEmpty
                          ? 'No saved results are available yet for this student in your subjects.'
                          : 'No results match the selected filters.',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    if (allResults.isEmpty) ...[
                      const SizedBox(height: AppSpacing.compact),
                      Text(
                        '$uploadResultHelperText Use the Upload Result button above to start.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppPalette.textMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              )
            else
              LayoutBuilder(
                builder: (context, constraints) {
                  // WHY: Result cards use natural heights so long subject names
                  // and larger text never hide metadata or download actions.
                  final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
                  final twoColumns =
                      constraints.maxWidth >=
                      _missionColumnMinimumWidth * 2 * scale + _missionGridGap;
                  final width = twoColumns
                      ? (constraints.maxWidth - _missionGridGap) / 2
                      : constraints.maxWidth;
                  return Wrap(
                    spacing: _missionGridGap,
                    runSpacing: _missionGridGap,
                    children: filteredResults
                        .map(
                          (result) => SizedBox(
                            width: width,
                            child: _TeacherStudentResultCard(
                              result: result,
                              onView: () => onOpenResult(result),
                              onDownload: () => onDownloadResult(result),
                              isDownloading:
                                  downloadingResultPackageId ==
                                  result.latestResultPackageId.trim(),
                              downloadsLocked: downloadsLocked,
                            ),
                          ),
                        )
                        .toList(growable: false),
                  );
                },
              ),
          ],
        ],
      ),
    );
  }
}

class _ExpandablePanelHeader extends StatelessWidget {
  const _ExpandablePanelHeader({
    required this.title,
    required this.subtitle,
    required this.summaryChips,
    required this.isExpanded,
    required this.onTap,
    this.action,
  });

  final String title;
  final String subtitle;
  final List<String> summaryChips;
  final bool isExpanded;
  final VoidCallback onTap;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final visibleSummaryChips = summaryChips
        .map((label) => label.trim())
        .where((label) => label.isNotEmpty)
        .toList(growable: false);

    return Material(
      color: Colors.transparent,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                onTap: onTap,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final titleText = Text(
                                title,
                                style: Theme.of(context).textTheme.titleMedium,
                              );

                              if (action == null) {
                                return titleText;
                              }

                              if (constraints.maxWidth < 440) {
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    titleText,
                                    const SizedBox(height: 8),
                                    action!,
                                  ],
                                );
                              }

                              return Row(
                                children: [
                                  Flexible(child: titleText),
                                  const SizedBox(width: 12),
                                  action!,
                                ],
                              );
                            },
                          ),
                          const SizedBox(height: 6),
                          Text(
                            subtitle,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(color: AppPalette.textMuted),
                          ),
                          if (visibleSummaryChips.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: visibleSummaryChips
                                  .map(
                                    (label) =>
                                        _ExpandablePanelChip(label: label),
                                  )
                                  .toList(growable: false),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.78),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: AppPalette.primaryBlue.withValues(alpha: 0.14),
                        ),
                      ),
                      child: Center(
                        child: AnimatedRotation(
                          turns: isExpanded ? 0.5 : 0,
                          duration: const Duration(milliseconds: 180),
                          child: const Icon(Icons.keyboard_arrow_down_rounded),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ExpandablePanelChip extends StatelessWidget {
  const _ExpandablePanelChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: AppPalette.primaryBlue.withValues(alpha: 0.12),
        ),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: AppPalette.navy,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _TeacherResultFilterChip extends StatelessWidget {
  const _TeacherResultFilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: selected
              ? AppPalette.primaryBlue
              : Colors.white.withValues(alpha: 0.82),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected
                ? AppPalette.primaryBlue
                : AppPalette.primaryBlue.withValues(alpha: 0.18),
          ),
        ),
        child: Text(
          label,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: selected ? Colors.white : AppPalette.navy,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _TeacherStudentResultCard extends StatelessWidget {
  const _TeacherStudentResultCard({
    required this.result,
    required this.onView,
    required this.onDownload,
    required this.isDownloading,
    required this.downloadsLocked,
  });

  final ResultHistoryItem result;
  final VoidCallback onView;
  final VoidCallback onDownload;
  final bool isDownloading;
  final bool downloadsLocked;

  @override
  Widget build(BuildContext context) {
    final subjectName = (result.subject?.name ?? '').trim().isEmpty
        ? 'No subject'
        : result.subject!.name.trim();
    final hasResultPackage = result.latestResultPackageId.trim().isNotEmpty;
    final scoreTotal = result.scoreTotal > 0
        ? result.scoreTotal
        : result.questionCount;
    final earnedXp = result.xpEarned < 0
        ? 0
        : (result.xpEarned > result.xpReward
              ? result.xpReward
              : result.xpEarned);
    final scoreLabel =
        '${result.scoreCorrect}/$scoreTotal (${result.scorePercent}%)';
    final theorySummary = result.draftFormat == 'THEORY'
        ? result.scoreTotal <= 0 && earnedXp == 0
              ? 'Pending review · XP pending'
              : '${result.scorePercent}% scored · $earnedXp/${result.xpReward} XP'
        : '$scoreLabel score · $earnedXp/${result.xpReward} XP';
    final dateLabel = _formatTeacherMissionDate(
      result.availableOnDate ?? result.publishedAt ?? result.createdAt,
    );
    final formatLabel = result.isPaperAssessment
        ? 'Paper assessment'
        : result.draftFormat == 'ESSAY_BUILDER'
        ? 'Essay'
        : '${result.displayType} · Q${result.questionCount}';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(color: ResultReportVisualTokens.neutralBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final title = Text(
                result.displayTitle,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  color: ResultReportVisualTokens.navy,
                  fontWeight: FontWeight.w800,
                ),
              );
              final subject = Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: ResultReportVisualTokens.neutralSurface,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  subjectName,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: ResultReportVisualTokens.muted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              );
              if (constraints.maxWidth < 320 ||
                  MediaQuery.textScalerOf(context).scale(14) > 18) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [title, const SizedBox(height: 6), subject],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 3, child: title),
                  const SizedBox(width: 10),
                  Flexible(flex: 2, child: subject),
                ],
              );
            },
          ),
          const SizedBox(height: 8),
          Text(
            theorySummary,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: ResultReportVisualTokens.accent,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '$formatLabel · ${result.sessionType} · $dateLabel',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: AppPalette.textMuted),
          ),
          if (result.taskCodes.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Task Focus: ${result.taskCodes.join(', ')}',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: AppPalette.textMuted),
            ),
          ],
          const SizedBox(height: AppSpacing.compact),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: onView,
                style: _missionOutlinedActionStyle(
                  foregroundColor: Colors.white,
                  backgroundColor: ResultReportVisualTokens.accent,
                ),
                icon: const Icon(Icons.visibility_rounded, size: 17),
                label: const Text('View Result'),
              ),
              OutlinedButton.icon(
                onPressed: hasResultPackage && !downloadsLocked
                    ? onDownload
                    : null,
                style: _missionOutlinedActionStyle(
                  foregroundColor: ResultReportVisualTokens.accent,
                ),
                icon: Icon(
                  isDownloading
                      ? Icons.hourglass_top_rounded
                      : Icons.download_rounded,
                  size: 17,
                ),
                label: Text(isDownloading ? 'Preparing...' : 'Download Result'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AssessmentDraftListResult {
  const _AssessmentDraftListResult._({
    required this.createNew,
    required this.reuseExisting,
    required this.mission,
  });

  factory _AssessmentDraftListResult.open(MissionPayload mission) {
    return _AssessmentDraftListResult._(
      createNew: false,
      reuseExisting: false,
      mission: mission,
    );
  }

  factory _AssessmentDraftListResult.reuse(MissionPayload mission) {
    return _AssessmentDraftListResult._(
      createNew: false,
      reuseExisting: true,
      mission: mission,
    );
  }

  factory _AssessmentDraftListResult.createNew() {
    return const _AssessmentDraftListResult._(
      createNew: true,
      reuseExisting: false,
      mission: null,
    );
  }

  final bool createNew;
  final bool reuseExisting;
  final MissionPayload? mission;
}

class _DailyDraftListResult {
  const _DailyDraftListResult._({
    required this.createNew,
    required this.reuseExisting,
    required this.mission,
  });

  factory _DailyDraftListResult.open(MissionPayload mission) {
    return _DailyDraftListResult._(
      createNew: false,
      reuseExisting: false,
      mission: mission,
    );
  }

  factory _DailyDraftListResult.reuse(MissionPayload mission) {
    return _DailyDraftListResult._(
      createNew: false,
      reuseExisting: true,
      mission: mission,
    );
  }

  factory _DailyDraftListResult.createNew() {
    return const _DailyDraftListResult._(
      createNew: true,
      reuseExisting: false,
      mission: null,
    );
  }

  final bool createNew;
  final bool reuseExisting;
  final MissionPayload? mission;
}

class _DraftSelectionControls extends StatelessWidget {
  const _DraftSelectionControls({
    required this.hasDrafts,
    required this.isSelecting,
    required this.isArchiving,
    required this.isDeleting,
    required this.selectedCount,
    required this.onSelect,
    required this.onCancel,
    required this.onArchive,
    required this.onDelete,
  });

  final bool hasDrafts;
  final bool isSelecting;
  final bool isArchiving;
  final bool isDeleting;
  final int selectedCount;
  final VoidCallback onSelect;
  final VoidCallback onCancel;
  final VoidCallback onArchive;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    if (!isSelecting) {
      return Align(
        alignment: Alignment.centerRight,
        child: TextButton.icon(
          key: const Key('select-drafts-button'),
          onPressed: hasDrafts ? onSelect : null,
          icon: const Icon(Icons.checklist_rtl_rounded, size: 18),
          label: const Text('Select drafts'),
        ),
      );
    }

    final isBusy = isArchiving || isDeleting;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.item,
        vertical: 10,
      ),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
      ),
      child: Wrap(
        spacing: 10,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            selectedCount == 0
                ? 'Selection mode active'
                : '$selectedCount selected',
            key: const Key('draft-selection-count'),
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: AppPalette.navy,
              fontWeight: FontWeight.w600,
            ),
          ),
          TextButton(
            onPressed: isBusy ? null : onCancel,
            child: const Text('Cancel'),
          ),
          TextButton.icon(
            key: const Key('archive-selected-button'),
            onPressed: isBusy || selectedCount == 0 ? null : onArchive,
            icon: isArchiving
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.archive_outlined, size: 18),
            label: const Text('Archive selected'),
          ),
          TextButton.icon(
            key: const Key('delete-selected-button'),
            onPressed: isBusy || selectedCount == 0 ? null : onDelete,
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFFB3261E),
            ),
            icon: isDeleting
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.delete_outline_rounded, size: 18),
            label: const Text('Delete selected'),
          ),
        ],
      ),
    );
  }
}

class _DraftListHeader extends StatelessWidget {
  const _DraftListHeader({
    required this.title,
    required this.createLabel,
    required this.onBack,
    required this.onCreate,
  });

  final String title;
  final String createLabel;
  final VoidCallback onBack;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final titleRow = Row(
      children: [
        _HeaderButton(icon: Icons.arrow_back_ios_new_rounded, onTap: onBack),
        const SizedBox(width: 14),
        Expanded(
          child: Text(title, style: Theme.of(context).textTheme.titleLarge),
        ),
      ],
    );
    final createButton = TextButton.icon(
      onPressed: onCreate,
      icon: const Icon(Icons.add_circle_outline_rounded, size: 18),
      label: Text(createLabel),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 680) {
          // WHY: The long create labels sit below the title on phones so the
          // teacher never loses either action to horizontal overflow.
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [titleRow, const SizedBox(height: 8), createButton],
          );
        }
        return Row(
          children: [
            Expanded(child: titleRow),
            const SizedBox(width: 12),
            createButton,
          ],
        );
      },
    );
  }
}

typedef DraftManagementCallback =
    Future<bool> Function(List<MissionPayload> missions);

mixin _DraftListManagementState<T extends StatefulWidget> on State<T> {
  List<MissionPayload> get initialDraftMissions;
  DraftManagementCallback get archiveDrafts;
  DraftManagementCallback get deleteDrafts;

  void afterDraftsDeleted(List<MissionPayload> deletedMissions) {}

  late List<MissionPayload> _missions;
  String _selectedCriterion = kAllCriterionFilter;
  bool _isSelecting = false;
  bool _isArchiving = false;
  bool _isDeleting = false;
  final Set<String> _selectedMissionIds = <String>{};

  @override
  void initState() {
    super.initState();
    _missions = List<MissionPayload>.of(initialDraftMissions);
  }

  List<MissionPayload> get _filteredMissions =>
      filterMissionsByTaskCode(_missions, _selectedCriterion);

  void _selectCriterion(String criterion) {
    setState(() {
      _selectedCriterion = criterion;
      // WHY: Filter changes clear selection so hidden drafts can never be
      // archived or deleted accidentally.
      _selectedMissionIds.clear();
    });
  }

  void _toggleSelectionMode() {
    if (_filteredMissions.isEmpty || _isArchiving || _isDeleting) {
      return;
    }
    setState(() {
      _isSelecting = !_isSelecting;
      _selectedMissionIds.clear();
    });
  }

  void _cancelSelection() {
    setState(() {
      _isSelecting = false;
      _selectedMissionIds.clear();
    });
  }

  void _toggleSelection(MissionPayload mission) {
    if (_isArchiving || _isDeleting) {
      return;
    }
    setState(() {
      _isSelecting = true;
      if (!_selectedMissionIds.add(mission.id)) {
        _selectedMissionIds.remove(mission.id);
      }
    });
  }

  List<MissionPayload> get _selectedVisibleMissions => _filteredMissions
      .where((mission) => _selectedMissionIds.contains(mission.id))
      .toList(growable: false);

  Future<void> _archiveSelected() async {
    final selected = _selectedVisibleMissions;
    if (selected.isEmpty || _isArchiving || _isDeleting) {
      return;
    }
    setState(() => _isArchiving = true);
    final archived = await archiveDrafts(selected);
    if (!mounted) {
      return;
    }
    setState(() {
      _isArchiving = false;
      if (archived) {
        _removeManagedMissions(selected);
      }
    });
  }

  Future<void> _deleteSelected() async {
    final selected = _selectedVisibleMissions;
    if (selected.isEmpty || _isArchiving || _isDeleting) {
      return;
    }
    final count = selected.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete selected drafts?'),
        content: Text(
          count == 1
              ? '1 draft will be permanently deleted.'
              : '$count drafts will be permanently deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFFB3261E),
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    setState(() => _isDeleting = true);
    final deleted = await deleteDrafts(selected);
    if (!mounted) {
      return;
    }
    setState(() {
      _isDeleting = false;
      if (deleted) {
        afterDraftsDeleted(selected);
        _removeManagedMissions(selected);
      }
    });
  }

  void _removeManagedMissions(List<MissionPayload> managedMissions) {
    final ids = managedMissions.map((mission) => mission.id).toSet();
    _missions.removeWhere((mission) => ids.contains(mission.id));
    _selectedMissionIds.clear();
    _isSelecting = false;
  }
}

class DailyDraftListScreen extends StatefulWidget {
  const DailyDraftListScreen({
    super.key,
    required this.studentName,
    required this.missions,
    required this.onArchive,
    required this.onDelete,
  });

  final String studentName;
  final List<MissionPayload> missions;
  final DraftManagementCallback onArchive;
  final DraftManagementCallback onDelete;

  @override
  State<DailyDraftListScreen> createState() => _DailyDraftListScreenState();
}

class _DailyDraftListScreenState extends State<DailyDraftListScreen>
    with _DraftListManagementState<DailyDraftListScreen> {
  @override
  List<MissionPayload> get initialDraftMissions => widget.missions;

  @override
  DraftManagementCallback get archiveDrafts => widget.onArchive;

  @override
  DraftManagementCallback get deleteDrafts => widget.onDelete;

  @override
  Widget build(BuildContext context) {
    return FocusScaffold(
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.screen),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _DraftListHeader(
                title: 'Daily Draft Missions',
                createLabel: 'Create new daily mission draft',
                onBack: () => Navigator.of(context).pop(),
                onCreate: () => Navigator.of(
                  context,
                ).pop(_DailyDraftListResult.createNew()),
              ),
              const SizedBox(height: AppSpacing.compact),
              Text(
                'Only daily draft missions for ${widget.studentName} are shown here. Assessment drafts are in their own page.',
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: AppPalette.textMuted),
              ),
              const SizedBox(height: AppSpacing.section),
              CriterionFilterBar(
                selectedCriterion: _selectedCriterion,
                onCriterionSelected: _selectCriterion,
              ),
              const SizedBox(height: AppSpacing.compact),
              _DraftSelectionControls(
                hasDrafts: _filteredMissions.isNotEmpty,
                isSelecting: _isSelecting,
                isArchiving: _isArchiving,
                isDeleting: _isDeleting,
                selectedCount: _selectedMissionIds.length,
                onSelect: _toggleSelectionMode,
                onCancel: _cancelSelection,
                onArchive: _archiveSelected,
                onDelete: _deleteSelected,
              ),
              const SizedBox(height: AppSpacing.compact),
              SoftPanel(
                colors: const [Color(0xFFF7FBFF), Color(0xFFE6F3FF)],
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_filteredMissions.isEmpty)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(AppSpacing.item),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.76),
                          borderRadius: BorderRadius.circular(
                            AppSpacing.radiusMd,
                          ),
                        ),
                        child: Text(
                          _selectedCriterion == kAllCriterionFilter
                              ? 'No daily drafts yet. Create one from the lesson panel.'
                              : 'No $_selectedCriterion daily drafts for this student yet.',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      )
                    else
                      _MissionResults(
                        key: ValueKey('daily_$_selectedCriterion'),
                        missions: _filteredMissions,
                        onSearchChanged: () =>
                            setState(_selectedMissionIds.clear),
                        itemBuilder: (mission) => Padding(
                          padding: const EdgeInsets.only(
                            bottom: AppSpacing.compact,
                          ),
                          child: _MissionCard(
                            mission: mission,
                            badgeLabel: 'Daily Draft',
                            compactOnNarrow: true,
                            dateLabel: _formatMissionDate(
                              mission.availableOnDate ?? mission.createdAt,
                            ),
                            actionLabel: _isSelecting
                                ? (_selectedMissionIds.contains(mission.id)
                                      ? 'Selected'
                                      : 'Tap to select')
                                : 'Open daily draft',
                            showSelectionControl: _isSelecting,
                            isSelected: _selectedMissionIds.contains(
                              mission.id,
                            ),
                            onSelectionTap: () => _toggleSelection(mission),
                            quaternaryActionLabel: _isSelecting
                                ? null
                                : 'Use for another student',
                            onQuaternaryTap: _isSelecting
                                ? null
                                : () => Navigator.of(
                                    context,
                                  ).pop(_DailyDraftListResult.reuse(mission)),
                            onTap: _isSelecting
                                ? () => _toggleSelection(mission)
                                : () => Navigator.of(
                                    context,
                                  ).pop(_DailyDraftListResult.open(mission)),
                          ),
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

  String _formatMissionDate(String? value) {
    if (value == null || value.isEmpty) {
      return 'Just now';
    }

    final parsed = DateTime.tryParse(value)?.toLocal();
    if (parsed == null) {
      return 'Just now';
    }

    return '${_month(parsed.month)} ${parsed.day}';
  }

  String _month(int month) {
    const labels = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];

    return labels[month - 1];
  }
}

class AssessmentDraftListScreen extends StatefulWidget {
  const AssessmentDraftListScreen({
    super.key,
    required this.studentName,
    required this.studentXp,
    required this.missions,
    required this.assessmentDraftCounts,
    required this.onArchive,
    required this.onDelete,
  });

  final String studentName;
  final int studentXp;
  final List<MissionPayload> missions;
  final Map<String, int> assessmentDraftCounts;
  final DraftManagementCallback onArchive;
  final DraftManagementCallback onDelete;

  @override
  State<AssessmentDraftListScreen> createState() =>
      _AssessmentDraftListScreenState();
}

class _AssessmentDraftListScreenState extends State<AssessmentDraftListScreen>
    with _DraftListManagementState<AssessmentDraftListScreen> {
  late Map<String, int> _assessmentDraftCounts;

  @override
  void initState() {
    super.initState();
    _assessmentDraftCounts = Map<String, int>.of(widget.assessmentDraftCounts);
  }

  @override
  List<MissionPayload> get initialDraftMissions => widget.missions;

  @override
  DraftManagementCallback get archiveDrafts => widget.onArchive;

  @override
  DraftManagementCallback get deleteDrafts => widget.onDelete;

  @override
  void afterDraftsDeleted(List<MissionPayload> deletedMissions) {
    for (final mission in deletedMissions) {
      for (final taskCode in mission.taskCodes.toSet()) {
        final normalizedCode = taskCode.trim().toUpperCase();
        final currentCount = _assessmentDraftCounts[normalizedCode] ?? 0;
        if (currentCount > 0) {
          _assessmentDraftCounts[normalizedCode] = currentCount - 1;
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final totalAvailableXp = _missions.fold<int>(
      0,
      (total, mission) => total + (mission.xpReward < 0 ? 0 : mission.xpReward),
    );
    final safeStudentXp = widget.studentXp < 0 ? 0 : widget.studentXp;
    final cappedStudentXp = totalAvailableXp <= 0
        ? 0
        : (safeStudentXp > totalAvailableXp ? totalAvailableXp : safeStudentXp);
    final progressRatio = totalAvailableXp <= 0
        ? 0.0
        : cappedStudentXp / totalAvailableXp;
    final missionProgress = <String, _MissionDraftProgress>{};
    var remainingMissionXp = cappedStudentXp;
    for (final mission in _missions) {
      final rewardXp = mission.xpReward < 0 ? 0 : mission.xpReward;
      final filledXp = rewardXp <= 0
          ? 0
          : (remainingMissionXp >= rewardXp ? rewardXp : remainingMissionXp);
      if (remainingMissionXp > 0) {
        remainingMissionXp -= filledXp;
      }
      missionProgress[mission.id] = _MissionDraftProgress(
        totalXp: rewardXp,
        filledXp: filledXp,
        ratio: rewardXp <= 0 ? 0 : filledXp / rewardXp,
      );
    }

    return FocusScaffold(
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.screen),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _DraftListHeader(
                title: 'Assessment Draft Missions',
                createLabel: 'Create new assessment draft',
                onBack: () => Navigator.of(context).pop(),
                onCreate: () => Navigator.of(
                  context,
                ).pop(_AssessmentDraftListResult.createNew()),
              ),
              const SizedBox(height: AppSpacing.compact),
              Text(
                'Only assessment drafts for ${widget.studentName} are shown here. Daily drafts stay in the main Draft Missions section.',
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: AppPalette.textMuted),
              ),
              const SizedBox(height: AppSpacing.compact),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(AppSpacing.item),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.76),
                  borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'XP progress from assessment drafts',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '$cappedStudentXp / $totalAvailableXp XP filled',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: AppPalette.textMuted,
                      ),
                    ),
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          return Stack(
                            children: [
                              Container(
                                height: 12,
                                width: double.infinity,
                                color: Colors.white.withValues(alpha: 0.78),
                              ),
                              Container(
                                height: 12,
                                width: constraints.maxWidth * progressRatio,
                                decoration: const BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: AppPalette.progressGradient,
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      totalAvailableXp == 0
                          ? 'Create assessment drafts to build available XP for this student.'
                          : 'Available XP is the sum of XP reward across current assessment drafts.',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppPalette.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              if (_assessmentDraftCounts.values.any((count) => count > 0)) ...[
                const SizedBox(height: 8),
                Text(
                  _assessmentDraftCounts.entries
                      .where((entry) => entry.value > 0)
                      .map(
                        (entry) => assessmentTaskCodeAvailabilityMessage(
                          entry.key,
                          entry.value,
                        ),
                      )
                      .join('\n'),
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: AppPalette.textMuted),
                ),
              ],
              const SizedBox(height: AppSpacing.section),
              CriterionFilterBar(
                selectedCriterion: _selectedCriterion,
                onCriterionSelected: _selectCriterion,
              ),
              const SizedBox(height: AppSpacing.compact),
              _DraftSelectionControls(
                hasDrafts: _filteredMissions.isNotEmpty,
                isSelecting: _isSelecting,
                isArchiving: _isArchiving,
                isDeleting: _isDeleting,
                selectedCount: _selectedMissionIds.length,
                onSelect: _toggleSelectionMode,
                onCancel: _cancelSelection,
                onArchive: _archiveSelected,
                onDelete: _deleteSelected,
              ),
              const SizedBox(height: AppSpacing.compact),
              SoftPanel(
                colors: const [Color(0xFFF7FBFF), Color(0xFFE6F3FF)],
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_filteredMissions.isEmpty)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(AppSpacing.item),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.76),
                          borderRadius: BorderRadius.circular(
                            AppSpacing.radiusMd,
                          ),
                        ),
                        child: Text(
                          _selectedCriterion == kAllCriterionFilter
                              ? 'No assessment drafts yet. Build one from 10-question assessment mode.'
                              : 'No $_selectedCriterion assessment drafts for this student yet.',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      )
                    else
                      _MissionResults(
                        key: ValueKey('assessment_$_selectedCriterion'),
                        missions: _filteredMissions,
                        onSearchChanged: () =>
                            setState(_selectedMissionIds.clear),
                        itemBuilder: (mission) {
                          // WHY: Filtering must not reallocate the visual XP
                          // fill between drafts, so progress is keyed from the
                          // original full-list order rather than filtered index.
                          final xpProgress = missionProgress[mission.id]!;
                          return Padding(
                            padding: const EdgeInsets.only(
                              bottom: AppSpacing.compact,
                            ),
                            child: _MissionCard(
                              mission: mission,
                              badgeLabel: 'Assessment Draft',
                              compactOnNarrow: true,
                              dateLabel: _formatMissionDate(
                                mission.availableOnDate ?? mission.createdAt,
                              ),
                              actionLabel: _isSelecting
                                  ? (_selectedMissionIds.contains(mission.id)
                                        ? 'Selected'
                                        : 'Tap to select')
                                  : 'Open assessment draft',
                              showSelectionControl: _isSelecting,
                              isSelected: _selectedMissionIds.contains(
                                mission.id,
                              ),
                              onSelectionTap: () => _toggleSelection(mission),
                              quaternaryActionLabel: _isSelecting
                                  ? null
                                  : 'Use for another student',
                              onQuaternaryTap: _isSelecting
                                  ? null
                                  : () => Navigator.of(context).pop(
                                      _AssessmentDraftListResult.reuse(mission),
                                    ),
                              topProgressRatio: xpProgress.ratio,
                              topProgressLabel:
                                  '${xpProgress.filledXp}/${xpProgress.totalXp} XP filled',
                              onTap: _isSelecting
                                  ? () => _toggleSelection(mission)
                                  : () => Navigator.of(context).pop(
                                      _AssessmentDraftListResult.open(mission),
                                    ),
                            ),
                          );
                        },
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

  String _formatMissionDate(String? value) {
    if (value == null || value.isEmpty) {
      return 'Just now';
    }

    final parsed = DateTime.tryParse(value)?.toLocal();
    if (parsed == null) {
      return 'Just now';
    }

    return '${_month(parsed.month)} ${parsed.day}';
  }

  String _month(int month) {
    const labels = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];

    return labels[month - 1];
  }
}

class _MissionDraftProgress {
  const _MissionDraftProgress({
    required this.totalXp,
    required this.filledXp,
    required this.ratio,
  });

  final int totalXp;
  final int filledXp;
  final double ratio;
}

typedef _EditTeacherCertificationPlan =
    Future<void> Function({
      required TeacherWorkspaceData workspace,
      required _TeacherCertificationSubjectOption subject,
      SubjectCertificationSummary? initialCertification,
    });

class _TeacherCertificationSubjectOption {
  const _TeacherCertificationSubjectOption({
    required this.subjectId,
    required this.subjectName,
    this.subjectIcon,
    this.subjectColor,
  });

  final String subjectId;
  final String subjectName;
  final String? subjectIcon;
  final String? subjectColor;
}

class _TeacherCertificationPanel extends StatelessWidget {
  const _TeacherCertificationPanel({
    required this.workspace,
    required this.subjects,
    required this.certifications,
    required this.studentName,
    required this.onEditPlan,
    required this.onViewAllStudents,
  });

  final TeacherWorkspaceData workspace;
  final List<_TeacherCertificationSubjectOption> subjects;
  final List<SubjectCertificationSummary> certifications;
  final String studentName;
  final _EditTeacherCertificationPlan onEditPlan;
  final VoidCallback onViewAllStudents;

  @override
  Widget build(BuildContext context) {
    final certificationsBySubject = <String, SubjectCertificationSummary>{
      for (final certification in certifications)
        certification.subjectId: certification,
    };

    return SoftPanel(
      solid: true,
      key: const Key('teacher_certification'),
      padding: const EdgeInsets.all(AppSpacing.item),
      colors: const [_teacherSectionSurface, _teacherSectionSurface],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final heading = Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: AppPalette.navy,
                      borderRadius: BorderRadius.circular(AppSpacing.chip),
                    ),
                    child: const Icon(
                      Icons.workspace_premium_outlined,
                      size: 20,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Task-focus certification',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                ],
              );
              final action = OutlinedButton.icon(
                key: const Key('view_all_students_certification'),
                onPressed: onViewAllStudents,
                style: _missionOutlinedActionStyle(),
                icon: const Icon(Icons.groups_outlined, size: 16),
                label: const Text('View All Students'),
              );
              // WHY: Keep the overview at the top of certification without
              // crowding the student context or squeezing the mobile heading.
              if (constraints.maxWidth < 600) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [heading, const SizedBox(height: 8), action],
                );
              }
              return Row(
                children: [
                  Expanded(child: heading),
                  const SizedBox(width: 12),
                  action,
                ],
              );
            },
          ),
          const SizedBox(height: 4),
          Text(
            'Set the certification objectives for each subject you teach, then target one task focus per qualifying mission so progress stays auditable.',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: AppPalette.textMuted),
          ),
          const SizedBox(height: AppSpacing.compact),
          if (subjects.isEmpty)
            Text(
              'No timetable subjects are assigned to this teacher for $studentName yet.',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: AppPalette.textMuted),
            )
          else
            ...subjects.map((subject) {
              final certification = certificationsBySubject[subject.subjectId];
              return Padding(
                padding: EdgeInsets.only(
                  bottom: subject == subjects.last ? 0 : 8,
                ),
                child: _TeacherCertificationCard(
                  subject: subject,
                  certification: certification,
                  onEditPlan: () => onEditPlan(
                    workspace: workspace,
                    subject: subject,
                    initialCertification: certification,
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }
}

class _AllStudentCertificationDialog extends StatefulWidget {
  const _AllStudentCertificationDialog({
    required this.api,
    required this.session,
    required this.students,
  });

  final FocusMissionApi api;
  final AuthSession session;
  final List<StudentSummary> students;

  @override
  State<_AllStudentCertificationDialog> createState() =>
      _AllStudentCertificationDialogState();
}

class _AllStudentCertificationDialogState
    extends State<_AllStudentCertificationDialog> {
  final Map<String, List<SubjectCertificationSummary>> _certifications = {};
  final Set<String> _errors = {};
  final Set<String> _downloading = {};
  final Map<String, String> _downloadErrors = {};
  final Set<String> _archiveDownloading = {};
  final Map<String, String> _archiveErrors = {};
  final Set<String> _teacherDownloading = {};
  final Map<String, String> _teacherErrors = {};
  late final List<StudentSummary> _students;
  String _query = '';
  String _updateSort = 'name';
  String _updateTerm = 'all';
  String _objective = 'all';
  List<SchoolReportingCalendar> _reportingCalendars = [];
  String? _academicYear;
  bool _calendarsLoading = true;
  bool _calendarError = false;

  SubjectCertificationSummary? _latestWorkUpdate(String studentId) {
    SubjectCertificationSummary? latest;
    for (final summary
        in _certifications[studentId] ?? <SubjectCertificationSummary>[]) {
      final at = summary.latestWorkUpdatedAt;
      if (at != null &&
          (latest == null || at.isAfter(latest.latestWorkUpdatedAt!))) {
        latest = summary;
      }
    }
    return latest;
  }

  List<String> get _availableObjectives => _orderedTaskCodes(
    {
      for (final summaries in _certifications.values)
        for (final summary in summaries) ...summary.requiredTaskCodes,
    }.toList(),
  );

  bool _matchesObjective(StudentSummary student) {
    // WHY: An unavailable row is not evidence that an objective is absent.
    if (_objective == 'all' ||
        _errors.contains(student.id) ||
        !_certifications.containsKey(student.id)) {
      return true;
    }
    return _certifications[student.id]!.any(
      (summary) => summary.requiredTaskCodes.contains(_objective),
    );
  }

  SchoolReportingCalendar? get _selectedCalendar {
    for (final calendar in _reportingCalendars) {
      if (calendar.academicYear == _academicYear) return calendar;
    }
    return null;
  }

  SchoolHalfTerm? get _selectedHalfTerm {
    for (final period in _selectedCalendar?.halfTerms ?? <SchoolHalfTerm>[]) {
      if (period.name == _updateTerm) return period;
    }
    return null;
  }

  // WHAT: Load backend default or saved school boundaries through the read API.
  // WHY: Holiday gaps and academic years cannot be inferred from month numbers.
  // HOW: Keep this independent of roster loading and never write calendar data.
  Future<void> _loadReportingCalendars() async {
    setState(() {
      _calendarsLoading = true;
      _calendarError = false;
    });
    try {
      final calendars = await widget.api.fetchTeacherReportingCalendars(
        token: widget.session.token,
      );
      if (!mounted) return;
      calendars.sort((a, b) => b.academicYear.compareTo(a.academicYear));
      final today = DateTime.now().toIso8601String().substring(0, 10);
      // WHY: Holiday gaps still belong to the current academic year; do not
      // jump to next year's defaults just because no teaching period is active.
      final now = DateTime.now();
      final start = now.month >= 9 ? now.year : now.year - 1;
      final expectedYear = '$start-${start + 1}';
      final currentYear = calendars.any((c) => c.academicYear == expectedYear)
          ? expectedYear
          : null;
      final firstLoad = _academicYear == null;
      setState(() {
        _reportingCalendars = calendars;
        _academicYear = calendars.any((c) => c.academicYear == _academicYear)
            ? _academicYear
            : currentYear ??
                  (calendars.isEmpty ? null : calendars.first.academicYear);
        // WHY: New openings default to today's period. Refreshing dates keeps
        // the teacher's explicit choice, including Choose at download.
        if (firstLoad) {
          _updateTerm =
              _selectedCalendar?.halfTerms
                  .where(
                    (p) =>
                        p.startDate.compareTo(today) <= 0 &&
                        p.endDate.compareTo(today) >= 0,
                  )
                  .firstOrNull
                  ?.name ??
              'all';
        } else if (_updateTerm != 'all' && _selectedHalfTerm == null) {
          _updateTerm = 'all';
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _calendarError = true);
    } finally {
      if (mounted) setState(() => _calendarsLoading = false);
    }
  }

  // WHAT: One-tap before/after-break buttons replace the separate Filter dialog.
  // WHY: All six periods remain discoverable, including missing school dates.
  // HOW: The chosen period scopes ZIPs; keep learners visible across marking dates.
  Widget _buildUpdateFilters(int visibleStudents) {
    final calendar = _selectedCalendar;
    final selected = _selectedHalfTerm;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth >= 540
                ? (constraints.maxWidth - 12) / 2
                : constraints.maxWidth;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                if (calendar == null)
                  SizedBox(
                    width: width,
                    child: DropdownButtonFormField<String>(
                      key: const Key('student_update_year_unavailable'),
                      decoration: const InputDecoration(
                        labelText: 'Academic year',
                      ),
                      hint: const Text('School dates not configured'),
                      isExpanded: true,
                      isDense: false,
                      items: const [],
                      onChanged: null,
                    ),
                  )
                else
                  SizedBox(
                    width: width,
                    child: DropdownButtonFormField<String>(
                      key: ValueKey('student_update_year_$_academicYear'),
                      initialValue: _academicYear,
                      decoration: const InputDecoration(
                        labelText: 'Academic year',
                      ),
                      isExpanded: true,
                      isDense: false,
                      itemHeight: null,
                      items: [
                        for (final value in _reportingCalendars)
                          DropdownMenuItem(
                            value: value.academicYear,
                            child: Text(value.academicYear),
                          ),
                      ],
                      onChanged: (value) => setState(() {
                        _academicYear = value;
                        if (_updateTerm != 'all' && _selectedHalfTerm == null) {
                          _updateTerm = 'all';
                        }
                      }),
                    ),
                  ),
                SizedBox(
                  width: width,
                  child: DropdownButtonFormField<String>(
                    key: const Key('student_objective_filter'),
                    initialValue: _objective,
                    decoration: const InputDecoration(
                      labelText: 'Learning objective',
                    ),
                    isExpanded: true,
                    isDense: false,
                    itemHeight: null,
                    items: [
                      const DropdownMenuItem(
                        value: 'all',
                        child: Text('All learning objectives'),
                      ),
                      for (final code in _availableObjectives)
                        DropdownMenuItem(value: code, child: Text(code)),
                    ],
                    onChanged: (value) =>
                        setState(() => _objective = value ?? 'all'),
                  ),
                ),
                SizedBox(
                  width: width,
                  child: DropdownButtonFormField<String>(
                    key: const Key('student_update_sort'),
                    initialValue: _updateSort,
                    decoration: const InputDecoration(labelText: 'Sort by'),
                    isExpanded: true,
                    isDense: false,
                    itemHeight: null,
                    items: const [
                      DropdownMenuItem(
                        value: 'name',
                        child: Text('Student name'),
                      ),
                      DropdownMenuItem(
                        value: 'latest',
                        child: Text('Latest updated first'),
                      ),
                    ],
                    onChanged: (value) =>
                        setState(() => _updateSort = value ?? 'name'),
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: ChoiceChip(
            key: const Key('student_half_term_all'),
            label: const Text('Choose at download'),
            selected: _updateTerm == 'all',
            onSelected: (_) => setState(() => _updateTerm = 'all'),
          ),
        ),
        if (_calendarsLoading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text('Loading school half-term dates…'),
          )
        else if (_calendarError)
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('School half-term dates could not be loaded.'),
              TextButton(
                onPressed: _loadReportingCalendars,
                child: const Text('Retry dates'),
              ),
            ],
          )
        else if (calendar == null)
          const Text(
            'Set all six once: Management → School half-term dates. Then refresh saved dates here.',
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const Key('refresh_school_term_dates'),
            onPressed: _calendarsLoading ? null : _loadReportingCalendars,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Refresh saved dates'),
          ),
        ),
        if (calendar != null) Text(calendar.sourceLabel),
        const Text('ZIP download period'),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, constraints) {
            // WHY: Reserve the selected checkmark and scaled label width;
            // narrow phones and larger text must never truncate a term name.
            final label = TextPainter(
              text: TextSpan(
                text: 'Autumn 2',
                style:
                    ChipTheme.of(context).labelStyle ??
                    Theme.of(context).textTheme.labelLarge,
              ),
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
            )..layout();
            final minimumButtonWidth = label.width + 72;
            label.dispose();
            final pairWidth = minimumButtonWidth * 2 + 8;
            final width = constraints.maxWidth >= pairWidth * 3 + 24
                ? (constraints.maxWidth - 24) / 3
                : constraints.maxWidth;
            final buttonWidth = width >= pairWidth ? (width - 8) / 2 : width;
            return Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                for (final season in ['Autumn', 'Spring', 'Summer'])
                  SizedBox(
                    width: width,
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final part in [1, 2])
                          SizedBox(
                            width: buttonWidth,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                ChoiceChip(
                                  key: ValueKey(
                                    'student_half_term_$season $part',
                                  ),
                                  label: Text('$season $part'),
                                  selected: _updateTerm == '$season $part',
                                  onSelected:
                                      !_calendarsLoading &&
                                          !_calendarError &&
                                          calendar != null &&
                                          calendar.halfTerms.any(
                                            (p) => p.name == '$season $part',
                                          )
                                      ? (_) => setState(
                                          () => _updateTerm = '$season $part',
                                        )
                                      : null,
                                ),
                                Text(
                                  calendar == null
                                      ? 'Dates not configured'
                                      : part == 1
                                      ? 'Before break'
                                      : 'After break',
                                  textAlign: TextAlign.center,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 8),
        Text(
          selected == null
              ? 'Choose a half-term here, or choose when downloading.'
              : '${selected.name} · ${_formatTeacherMissionDate(selected.startDate)} – ${_formatTeacherMissionDate(selected.endDate)} · fully marked in this half-term',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        if (_objective != 'all')
          Text(
            'Showing $_objective · progress bars and totals show the whole certification.',
          ),
        Text('$visibleStudents of ${_students.length} assigned students'),
      ],
    );
  }

  @override
  void initState() {
    super.initState();
    _students = [...widget.students]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    unawaited(_loadStudents());
    unawaited(_loadReportingCalendars());
  }

  Future<void> _loadStudents() async {
    var next = 0;
    Future<void> loadNext() async {
      // WHY: Bound requests to four at a time so large assigned cohorts do not
      // overwhelm the existing API; closing the view stops queued requests.
      while (mounted && next < _students.length) {
        final student = _students[next++];
        await _loadStudent(student.id);
      }
    }

    await Future.wait(List.generate(4, (_) => loadNext()));
  }

  Future<void> _loadStudent(String studentId) async {
    setState(() => _errors.remove(studentId));
    try {
      // WHY: Only the teacher's assigned roster is requested. The existing API
      // remains authoritative for pass/review states and certification totals.
      final summaries = await widget.api.fetchTeacherStudentCertification(
        token: widget.session.token,
        studentId: studentId,
      );
      if (!mounted) return;
      setState(() => _certifications[studentId] = summaries);
    } catch (_) {
      if (!mounted) return;
      // WHY: A failed request must stay visibly unavailable, never look like
      // unstarted work or hide the other learners' successfully loaded evidence.
      setState(() => _errors.add(studentId));
    }
  }

  Future<void> _downloadStudent(StudentSummary student) async {
    if (_downloading.contains(student.id)) return;
    setState(() {
      _downloading.add(student.id);
      _downloadErrors.remove(student.id);
    });
    try {
      final bytes = await widget.api.exportStudentPowerpoint(
        token: widget.session.token,
        studentId: student.id,
      );
      if (!mounted) return;
      final saved = await downloadBinaryFile(
        fileName: '${student.name}-Student-copy.pptx'.replaceAll(
          RegExp(r'[^a-zA-Z0-9.\-]+'),
          '-',
        ),
        bytes: bytes,
        mimeType:
            'application/vnd.openxmlformats-officedocument.presentationml.presentation',
      );
      if (!mounted) return;
      if (!saved) {
        setState(
          () => _downloadErrors[student.id] =
              'Open the web app to download this PowerPoint.',
        );
      }
    } catch (error) {
      if (!mounted) return;
      // WHY: Preserve the row and other students' progress after an export
      // failure; a second click retries only this learner's document.
      setState(
        () => _downloadErrors[student.id] = error is FocusMissionApiException
            ? error.message
            : 'PowerPoint could not be prepared. Please retry.',
      );
    } finally {
      if (mounted) setState(() => _downloading.remove(student.id));
    }
  }

  Future<void> _downloadArchive(StudentSummary student) async {
    if (_archiveDownloading.contains(student.id)) return;
    // WHY: Freeze the clicked period before the options request; switching
    // tabs while an export is pending must not change that export's dates.
    final requestedYear = _academicYear;
    final requestedHalfTerm = _updateTerm;
    final requestedRevision = _selectedCalendar?.revision;

    setState(() {
      _archiveDownloading.add(student.id);
      _archiveErrors.remove(student.id);
    });
    try {
      final options = await widget.api.fetchMarkedWorkExportOptions(
        token: widget.session.token,
        studentId: student.id,
      );
      if (!mounted) return;
      if (options.calendars.isEmpty) {
        throw const FocusMissionApiException(
          'Management must configure school half-term dates before downloading this report.',
        );
      }
      if (options.units.isEmpty) {
        throw const FocusMissionApiException(
          'No report units are available for this student in your assigned subjects.',
        );
      }
      final calendar = options.calendars
          .where((item) => item.academicYear == requestedYear)
          .firstOrNull;
      final halfTerm = calendar?.halfTerms
          .where((item) => item.name == requestedHalfTerm)
          .firstOrNull;
      if (requestedHalfTerm != 'all' &&
          (calendar == null || halfTerm == null)) {
        throw const FocusMissionApiException(
          'The selected school dates are no longer available. Refresh saved dates and choose a half-term again.',
        );
      }
      // WHY: The dates shown when clicking must match the dates exported.
      if (requestedHalfTerm != 'all' &&
          calendar!.revision != requestedRevision) {
        throw const FocusMissionApiException(
          'School dates changed. Refresh saved dates before downloading.',
        );
      }
      final selected = requestedHalfTerm != 'all' && options.units.length == 1
          ? (
              unitId: options.units.single.id,
              calendar: calendar!,
              halfTerm: halfTerm!,
            )
          : await _selectArchiveScope(
              student,
              options,
              selectedCalendar: calendar,
              selectedHalfTerm: halfTerm,
            );
      if (selected == null || !mounted) return;
      final download = await widget.api.exportMarkedStudentWorkArchive(
        token: widget.session.token,
        studentId: student.id,
        unitId: selected.unitId,
        academicYear: selected.calendar.academicYear,
        halfTerm: selected.halfTerm.name,
        calendarRevision: selected.calendar.revision,
      );
      if (!mounted) return;
      final saved = await downloadBinaryFile(
        fileName: download.fileName,
        bytes: download.bytes,
        mimeType: 'application/zip',
      );
      if (!mounted) return;
      if (!saved) {
        setState(
          () => _archiveErrors[student.id] =
              'Open the web app to download this PDF ZIP.',
        );
      }
    } catch (error) {
      if (!mounted) return;
      // WHY: An archive failure must leave the other learners and the separate
      // PowerPoint download available. Retry only the requested student's ZIP.
      setState(
        () => _archiveErrors[student.id] = error is FocusMissionApiException
            ? error.message
            : 'The PDF ZIP could not be prepared. Please retry.',
      );
    } finally {
      if (mounted) setState(() => _archiveDownloading.remove(student.id));
    }
  }

  Future<
    ({
      String unitId,
      SchoolReportingCalendar calendar,
      SchoolHalfTerm halfTerm,
    })?
  >
  _selectArchiveScope(
    StudentSummary student,
    MarkedWorkExportOptions options, {
    SchoolReportingCalendar? selectedCalendar,
    SchoolHalfTerm? selectedHalfTerm,
  }) async {
    String? unitId = options.units.length == 1 ? options.units.first.id : null;
    var calendar = selectedCalendar ?? options.calendars.first;
    SchoolHalfTerm? halfTerm = selectedHalfTerm;
    final fixedPeriod = selectedHalfTerm != null;
    // WHY: A chosen roster period cannot be silently changed in the unit dialog.
    // With no shared period selected, retain the explicit year/half-term chooser.
    return showDialog<
      ({
        String unitId,
        SchoolReportingCalendar calendar,
        SchoolHalfTerm halfTerm,
      })
    >(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('Download Task Focus Report'),
          scrollable: true,
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(student.name),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  key: const Key('marked_archive_unit'),
                  initialValue: unitId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Unit'),
                  items: options.units
                      .map(
                        (unit) => DropdownMenuItem(
                          value: unit.id,
                          child: Text(
                            unit.label,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (value) => update(() => unitId = value),
                ),
                const SizedBox(height: 16),
                if (!fixedPeriod)
                  DropdownButtonFormField<String>(
                    key: const Key('marked_archive_year'),
                    initialValue: calendar.academicYear,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Academic year',
                    ),
                    items: options.calendars
                        .map(
                          (item) => DropdownMenuItem(
                            value: item.academicYear,
                            child: Text(item.academicYear),
                          ),
                        )
                        .toList(),
                    onChanged: (value) => update(() {
                      calendar = options.calendars.firstWhere(
                        (item) => item.academicYear == value,
                      );
                      halfTerm = null;
                    }),
                  ),
                const SizedBox(height: 16),
                if (!fixedPeriod)
                  DropdownButtonFormField<String>(
                    key: ValueKey(
                      'marked_archive_half_term_${calendar.academicYear}',
                    ),
                    initialValue: halfTerm?.name,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Half-term'),
                    items: calendar.halfTerms
                        .map(
                          (item) => DropdownMenuItem(
                            value: item.name,
                            child: Text(item.name),
                          ),
                        )
                        .toList(),
                    onChanged: (value) => update(
                      () => halfTerm = calendar.halfTerms.firstWhere(
                        (item) => item.name == value,
                      ),
                    ),
                  ),
                if (halfTerm != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    '${fixedPeriod ? '${calendar.academicYear} · ${halfTerm!.name} · ' : ''}${_formatTeacherMissionDate(halfTerm!.startDate)} to ${_formatTeacherMissionDate(halfTerm!.endDate)} inclusive (UK dates)',
                  ),
                ],
                const SizedBox(height: 12),
                const Text(
                  'Only submitted work fully marked in this half-term is included. Both dates appear in the reports.',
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
              key: const Key('download_marked_archive'),
              onPressed: unitId == null || halfTerm == null
                  ? null
                  : () => Navigator.pop(context, (
                      unitId: unitId!,
                      calendar: calendar,
                      halfTerm: halfTerm!,
                    )),
              child: Text(
                fixedPeriod ? 'Download ${halfTerm!.name} ZIP' : 'Download ZIP',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _downloadTeacherCopy(StudentSummary student) async {
    if (_teacherDownloading.contains(student.id)) return;
    // WHY: Each export has independent state; preparing a PDF must not block
    // the student's editable copy, ZIP, or another student's downloads.
    setState(() {
      _teacherDownloading.add(student.id);
      _teacherErrors.remove(student.id);
    });
    try {
      final bytes = await widget.api.exportStudentTeacherPdf(
        token: widget.session.token,
        studentId: student.id,
      );
      if (!mounted) return;
      final saved = await downloadBinaryFile(
        fileName: '${student.name}-Teacher-copy.pdf'.replaceAll(
          RegExp(r'[^a-zA-Z0-9.\-]+'),
          '-',
        ),
        bytes: bytes,
        mimeType: 'application/pdf',
      );
      if (!mounted) return;
      if (!saved) {
        setState(
          () => _teacherErrors[student.id] =
              'Open the web app to download this teacher PDF.',
        );
      }
    } catch (error) {
      if (!mounted) return;
      setState(
        () => _teacherErrors[student.id] = error is FocusMissionApiException
            ? error.message
            : 'The teacher PDF could not be prepared. Please retry.',
      );
    } finally {
      if (mounted) setState(() => _teacherDownloading.remove(student.id));
    }
  }

  List<String> _orderedTaskCodes(List<String> taskCodes) {
    final pattern = RegExp(r'^([PMD])(\d+)$');
    // WHY: This changes display order only. Use every configured criterion,
    // including later codes, without changing qualification progression.
    return [...taskCodes]..sort((a, b) {
      final first = pattern.firstMatch(a);
      final second = pattern.firstMatch(b);
      if (first != null && second != null) {
        final group = 'PMD'
            .indexOf(first[1]!)
            .compareTo('PMD'.indexOf(second[1]!));
        if (group != 0) return group;
        return int.parse(first[2]!).compareTo(int.parse(second[2]!));
      }
      if (first != null) return -1;
      if (second != null) return 1;
      return a.compareTo(b);
    });
  }

  Widget _buildCriterionProgress(
    StudentSummary student,
    SubjectCertificationSummary summary,
  ) {
    final codes = _orderedTaskCodes(summary.requiredTaskCodes);
    // WHY: Every configured criterion has its own equal-width step. Only
    // server-confirmed passes fill it; pending work and out-of-order gaps stay
    // unfilled instead of implying that an earlier criterion has been passed.
    final passedCodes = summary.passedTaskCodes.toSet();
    return Semantics(
      label:
          '${summary.subjectName} certification progress for ${student.name}',
      value:
          '${codes.where(passedCodes.contains).length} of ${codes.length} criteria completed',
      child: ClipRRect(
        key: ValueKey(
          'certification_progress_${student.id}_${summary.subjectId}',
        ),
        borderRadius: BorderRadius.circular(10),
        child: Row(
          children: [
            for (var index = 0; index < codes.length; index++) ...[
              if (index > 0) const SizedBox(width: 2),
              Expanded(
                child: Tooltip(
                  message:
                      '${codes[index]} · ${passedCodes.contains(codes[index]) ? 'Passed' : 'Not yet completed'}',
                  child: LinearProgressIndicator(
                    key: ValueKey(
                      'certification_step_${student.id}_${summary.subjectId}_${codes[index]}',
                    ),
                    value: passedCodes.contains(codes[index]) ? 1 : 0,
                    minHeight: 18,
                    color: const Color(0xFF157347),
                    backgroundColor: const Color(0xFFD5E6FF),
                    semanticsLabel: codes[index],
                    semanticsValue: passedCodes.contains(codes[index])
                        ? 'Passed'
                        : 'Not yet completed',
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildStudent(StudentSummary student) {
    final summaries = _certifications[student.id]
        ?.where(
          (summary) =>
              _objective == 'all' ||
              summary.requiredTaskCodes.contains(_objective),
        )
        .toList(growable: false);
    final mutedStyle = Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(color: AppPalette.textMuted);
    final profile = Row(
      children: [
        AvatarBadge(
          key: ValueKey('certification_avatar_${student.id}'),
          imageUrl: student.avatar,
          colors: const [AppPalette.sky, AppPalette.aqua],
          size: 52,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                student.name,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (student.yearGroup.isNotEmpty)
                Text(student.yearGroup, style: mutedStyle),
              Text(
                _latestWorkUpdate(student.id)?.latestWorkUpdatedOn != null
                    ? 'Last work update: ${_formatTeacherMissionDate(_latestWorkUpdate(student.id)!.latestWorkUpdatedOn)}'
                    : 'Last work update unavailable',
                style: mutedStyle,
              ),
            ],
          ),
        ),
      ],
    );
    final download = OutlinedButton.icon(
      key: ValueKey('certification_download_${student.id}'),
      onPressed: _downloading.contains(student.id)
          ? null
          : () => _downloadStudent(student),
      style: _missionOutlinedActionStyle(),
      icon: _downloading.contains(student.id)
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.download_rounded, size: 18),
      label: Text(
        _downloading.contains(student.id)
            ? 'Preparing…'
            : 'Student copy (editable PPTX)',
      ),
    );
    final teacherDownload = OutlinedButton.icon(
      key: ValueKey('certification_teacher_pdf_${student.id}'),
      onPressed: _teacherDownloading.contains(student.id)
          ? null
          : () => _downloadTeacherCopy(student),
      style: _missionOutlinedActionStyle(),
      icon: _teacherDownloading.contains(student.id)
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.picture_as_pdf_outlined, size: 18),
      label: Text(
        _teacherDownloading.contains(student.id)
            ? 'Preparing PDF…'
            : 'Teacher copy (PDF)',
      ),
    );
    final archiveDownload = OutlinedButton.icon(
      key: ValueKey('certification_pdf_zip_${student.id}'),
      onPressed: _archiveDownloading.contains(student.id)
          ? null
          : () => _downloadArchive(student),
      style: _missionOutlinedActionStyle(),
      icon: _archiveDownloading.contains(student.id)
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.folder_zip_outlined, size: 18),
      label: Text(
        _archiveDownloading.contains(student.id)
            ? 'Preparing ZIP…'
            : _selectedHalfTerm != null
            ? 'Download ${_selectedHalfTerm!.name} ZIP'
            : 'Download Task Focus Report',
      ),
    );
    final actions = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        Tooltip(
          message: 'Download non-editable teacher copy as PDF',
          child: teacherDownload,
        ),
        Tooltip(
          message: 'Download editable student copy as PowerPoint',
          child: download,
        ),
        Tooltip(
          message: _selectedHalfTerm == null
              ? 'Choose a unit and half-term for submitted and marked work'
              : 'Download only submitted work fully marked in ${_selectedHalfTerm!.name}',
          child: archiveDownload,
        ),
      ],
    );
    return Container(
      key: ValueKey('certification_student_${student.id}'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _teacherSectionSurface,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // WHY: Give names the full row and bound the three-button Wrap so
          // long download labels never squeeze an avatar or student name.
          profile,
          const SizedBox(height: 8),
          actions,
          if (_downloadErrors[student.id] != null) ...[
            const SizedBox(height: 8),
            Text(_downloadErrors[student.id]!, style: mutedStyle),
          ],
          if (_archiveErrors[student.id] != null) ...[
            const SizedBox(height: 8),
            Text(_archiveErrors[student.id]!, style: mutedStyle),
          ],
          if (_teacherErrors[student.id] != null) ...[
            const SizedBox(height: 8),
            Text(_teacherErrors[student.id]!, style: mutedStyle),
          ],
          const SizedBox(height: 8),
          if (_errors.contains(student.id)) ...[
            const Text('Certification progress could not be loaded.'),
            TextButton.icon(
              onPressed: () => _loadStudent(student.id),
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Retry'),
            ),
          ] else if (summaries == null)
            const Text('Loading certification progress…')
          else if (summaries.isEmpty)
            const Text('No certification objectives set yet.')
          else
            for (final summary in summaries) ...[
              const SizedBox(height: 8),
              Text(
                summary.subjectName,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              if (summary.certificationLabel.isNotEmpty)
                Text(summary.certificationLabel, style: mutedStyle),
              Text(
                '${summary.passedTaskCodes.length}/${summary.requiredTaskCodes.length} passed · ${summary.completionPercentage}% complete',
                style: mutedStyle,
              ),
              if (summary.requiredTaskCodes.isNotEmpty) ...[
                const SizedBox(height: 10),
                _buildCriterionProgress(student, summary),
              ],
              const SizedBox(height: 10),
              if (summary.requiredTaskCodes.isEmpty)
                const Text('No certification objectives set yet.')
              else
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final code in _orderedTaskCodes(
                      summary.requiredTaskCodes
                          .where(
                            (code) => _objective == 'all' || code == _objective,
                          )
                          .toList(),
                    ))
                      Builder(
                        builder: (context) {
                          final evidence = summary.evidenceRows
                              .where((row) => row.taskCode == code)
                              .firstOrNull;
                          final details = <String>[
                            if (evidence?.reason.isNotEmpty == true)
                              evidence!.reason,
                            if (evidence?.completedAt != null)
                              'Completed: ${_formatTeacherMissionDate(evidence!.completedAt)}',
                          ];
                          return Tooltip(
                            message: details.join('\n'),
                            child: _TeacherCertificationChip(
                              taskCode: code,
                              status: evidence?.status ?? 'not_started',
                              scorePercent: evidence?.bestScorePercent ?? 0,
                            ),
                          );
                        },
                      ),
                  ],
                ),
            ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final students = _students
        .where((student) {
          return '${student.name} ${student.yearGroup}'.toLowerCase().contains(
                _query,
              ) &&
              _matchesObjective(student);
        })
        .toList(growable: false);
    if (_updateSort == 'latest') {
      students.sort((a, b) {
        final first = _latestWorkUpdate(a.id)?.latestWorkUpdatedAt;
        final second = _latestWorkUpdate(b.id)?.latestWorkUpdatedAt;
        if (first != null && second != null) {
          final compared = second.compareTo(first);
          if (compared != 0) return compared;
        } else if (first != null) {
          return -1;
        } else if (second != null) {
          return 1;
        }
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    }
    final loaded = _certifications.length + _errors.length;
    return Dialog(
      insetPadding: const EdgeInsets.all(12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1100),
        child: SizedBox(
          width: double.maxFinite,
          height: MediaQuery.sizeOf(context).height * 0.85,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, constraints) => Text(
                          constraints.maxWidth < 500
                              ? 'All students'
                              : 'All students · Certificate progress',
                          // WHY: Use the modal's actual available width so a
                          // compact heading leaves room for enlarged-text users.
                          style: constraints.maxWidth < 500
                              ? Theme.of(context).textTheme.titleMedium
                              : Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close certificate progress',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                // WHY: Keep Close visible; scroll filters with the roster so
                // short screens can reach all settings without an overflow.
                Expanded(
                  child: CustomScrollView(
                    key: const Key('student_certification_scroll'),
                    slivers: [
                      SliverToBoxAdapter(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            LayoutBuilder(
                              builder: (context, constraints) =>
                                  constraints.maxWidth < 548
                                  ? Padding(
                                      padding: const EdgeInsets.only(bottom: 8),
                                      child: Text(
                                        'Certificate progress',
                                        style: Theme.of(
                                          context,
                                        ).textTheme.titleMedium,
                                      ),
                                    )
                                  : const SizedBox.shrink(),
                            ),
                            const Text(
                              'Green: passed · Yellow: awaiting review · Red: not yet passed · Blue: not started',
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              decoration: const InputDecoration(
                                labelText: 'Search students or year group',
                                prefixIcon: Icon(Icons.search_rounded),
                              ),
                              onChanged: (value) => setState(
                                () => _query = value.trim().toLowerCase(),
                              ),
                            ),
                            const SizedBox(height: 8),
                            _buildUpdateFilters(students.length),
                            if (loaded < _students.length) ...[
                              const SizedBox(height: 8),
                              LinearProgressIndicator(
                                value: loaded / _students.length,
                              ),
                            ],
                            const SizedBox(height: 12),
                          ],
                        ),
                      ),
                      if (students.isEmpty)
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: Center(
                            child: Text(
                              _students.isEmpty
                                  ? _noTeacherStudentsMessage
                                  : _objective == 'all'
                                  ? 'No students match your search.'
                                  : 'No students match these filters.',
                            ),
                          ),
                        )
                      else
                        SliverList(
                          delegate: SliverChildBuilderDelegate(
                            (_, index) => index.isOdd
                                ? const SizedBox(height: 12)
                                : _buildStudent(students[index ~/ 2]),
                            childCount: students.length * 2 - 1,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TeacherCertificationCard extends StatelessWidget {
  const _TeacherCertificationCard({
    required this.subject,
    required this.certification,
    required this.onEditPlan,
  });

  final _TeacherCertificationSubjectOption subject;
  final SubjectCertificationSummary? certification;
  final VoidCallback onEditPlan;

  CertificationEvidenceRow? _evidenceForTaskCode(String taskCode) {
    final rows =
        certification?.evidenceRows ?? const <CertificationEvidenceRow>[];
    for (final row in rows) {
      if (row.taskCode == taskCode) {
        return row;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final hasPlan = certification != null;
    final isUnlocked = certification?.certificateUnlocked == true;
    final requiredTaskCodes =
        certification?.requiredTaskCodes ?? const <String>[];
    final passedTaskCodes = certification?.passedTaskCodes ?? const <String>[];
    final remainingTaskCodes =
        certification?.remainingTaskCodes ?? const <String>[];
    final summaryText = hasPlan
        ? remainingTaskCodes.isEmpty
              ? 'All required task focuses are complete.'
              : 'Still needed: ${remainingTaskCodes.join(', ')}'
        : 'No certification objectives set yet.';
    final mutedStyle = Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(color: AppPalette.textMuted);
    // WHY: Keep all plan/progress metadata visible in one wrapping secondary
    // line, using the existing server-provided values without recalculating.
    final metadata = hasPlan
        ? <String>[
            '${certification!.completionPercentage}% complete',
            'Average on passed focuses ${certification!.averagePassedScorePercent.toStringAsFixed(1)}%',
            if ((certification!.planVersion ?? 0) > 0) ...[
              'Plan v${certification!.planVersion}',
              certification!.planSource == 'teacher_plan'
                  ? 'Teacher-owned plan'
                  : 'Legacy template',
            ],
            if ((certification!.planChangeReason ?? '').isNotEmpty)
              'Last changed ${certification!.planChangeReason}',
          ]
        : const <String>[];
    final action = OutlinedButton.icon(
      onPressed: onEditPlan,
      style: _missionOutlinedActionStyle(foregroundColor: _draftMissionAccent),
      icon: Icon(
        hasPlan ? Icons.edit_note_rounded : Icons.playlist_add_rounded,
        size: 16,
      ),
      label: Text(hasPlan ? 'Edit objectives' : 'Set objectives'),
    );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.compact),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(color: AppPalette.navy.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  subject.subjectName,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: hasPlan
                        ? (isUnlocked ? AppPalette.mint : AppPalette.sun)
                              .withValues(alpha: 0.14)
                        : AppPalette.sky.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(AppSpacing.chip),
                  ),
                  child: Text(
                    !hasPlan
                        ? 'Needs setup'
                        : isUnlocked
                        ? 'Certificate unlocked'
                        : '${passedTaskCodes.length}/${requiredTaskCodes.length} passed',
                    style: mutedStyle?.copyWith(
                      color: !hasPlan
                          ? AppPalette.navy
                          : isUnlocked
                          ? AppPalette.mint
                          : AppPalette.orange,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (hasPlan) ...[
            const SizedBox(height: 4),
            Text(certification!.certificationLabel, style: mutedStyle),
            const SizedBox(height: 4),
            Text(summaryText, style: mutedStyle),
            const SizedBox(height: 4),
            Text(metadata.join(' · '), style: mutedStyle),
          ],
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: Wrap(
              spacing: AppSpacing.compact,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (hasPlan)
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: requiredTaskCodes
                        .map((taskCode) {
                          final evidence = _evidenceForTaskCode(taskCode);
                          return _TeacherCertificationChip(
                            taskCode: taskCode,
                            status: evidence?.status ?? 'not_started',
                            scorePercent: evidence?.bestScorePercent ?? 0,
                          );
                        })
                        .toList(growable: false),
                  )
                else
                  Text(summaryText, style: mutedStyle),
                action,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TeacherCertificationChip extends StatelessWidget {
  const _TeacherCertificationChip({
    required this.taskCode,
    required this.status,
    required this.scorePercent,
  });

  final String taskCode;
  final String status;
  final double scorePercent;

  @override
  Widget build(BuildContext context) {
    late final Color backgroundColor;
    late final Color borderColor;
    late final Color textColor;

    switch (status) {
      case 'passed':
        backgroundColor = const Color(0xFFE8FFF0);
        borderColor = const Color(0xFF8DDBAC);
        textColor = const Color(0xFF157347);
        break;
      case 'pending_review':
        backgroundColor = const Color(0xFFFFF7E5);
        borderColor = const Color(0xFFF4CD79);
        textColor = const Color(0xFFB27300);
        break;
      case 'not_passed':
        backgroundColor = const Color(0xFFFFF0F0);
        borderColor = const Color(0xFFFFB3B3);
        textColor = const Color(0xFFB42318);
        break;
      default:
        backgroundColor = const Color(0xFFF5F8FF);
        borderColor = const Color(0xFFD5E6FF);
        textColor = AppPalette.navy;
        break;
    }

    final label = status == 'passed'
        ? '$taskCode · ${scorePercent.toStringAsFixed(0)}%'
        : status == 'pending_review'
        ? '$taskCode · Pending'
        : taskCode;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: borderColor),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: textColor,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _MissionCard extends StatelessWidget {
  const _MissionCard({
    required this.mission,
    required this.badgeLabel,
    required this.dateLabel,
    required this.actionLabel,
    required this.onTap,
    this.topProgressRatio,
    this.topProgressLabel,
    this.quaternaryActionLabel,
    this.onQuaternaryTap,
    this.showSelectionControl = false,
    this.isSelected = false,
    this.onSelectionTap,
    this.compactOnNarrow = false,
  });

  final MissionPayload mission;
  final String badgeLabel;
  final String dateLabel;
  final String actionLabel;
  final VoidCallback onTap;
  final double? topProgressRatio;
  final String? topProgressLabel;
  final String? quaternaryActionLabel;
  final VoidCallback? onQuaternaryTap;
  final bool showSelectionControl;
  final bool isSelected;
  final VoidCallback? onSelectionTap;
  final bool compactOnNarrow;

  @override
  Widget build(BuildContext context) {
    final handleSelectionTap = onSelectionTap ?? onTap;
    // WHY: Draft cards stay compact at every width; pagination owns columns.
    final isCompactCard = compactOnNarrow;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: showSelectionControl ? handleSelectionTap : onTap,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        child: Ink(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.8),
            borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
            border: showSelectionControl && isSelected
                ? Border.all(
                    color: AppPalette.primaryBlue.withValues(alpha: 0.65),
                    width: 1.5,
                  )
                : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (topProgressRatio != null && topProgressLabel != null) ...[
                Text(
                  topProgressLabel!,
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: AppPalette.textMuted),
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final ratio = topProgressRatio!
                          .clamp(0.0, 1.0)
                          .toDouble();
                      return Stack(
                        children: [
                          Container(
                            height: 8,
                            width: double.infinity,
                            color: Colors.white.withValues(alpha: 0.78),
                          ),
                          Container(
                            height: 8,
                            width: constraints.maxWidth * ratio,
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                colors: AppPalette.progressGradient,
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                const SizedBox(height: AppSpacing.item),
              ],
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!isCompactCard) ...[
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: AppPalette.teacherGradient,
                        ),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(
                        mission.sessionType == 'morning'
                            ? Icons.wb_sunny_rounded
                            : Icons.nights_stay_rounded,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.item),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          mission.displayTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${mission.taskCodes.join(' + ')} · ${_assignedMissionFilterFor(mission).label} · $dateLabel',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: AppPalette.textMuted),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${mission.subject?.name ?? 'Mission'} · ${mission.sessionType} · ${mission.questionCount} ${mission.draftFormat == 'ESSAY_BUILDER' ? 'sentences' : 'questions'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        if (mission.taskCodes.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            'Task Focus: ${mission.taskCodes.join(', ')}',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: AppPalette.primaryBlue,
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                        ],
                        if ((mission.availableOnDate ?? '').isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            'Scheduled for ${mission.availableOnDate}',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: AppPalette.primaryBlue),
                          ),
                        ],
                        if (mission.teacherNote.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            mission.teacherNote,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                        const SizedBox(height: 10),
                        Text(
                          actionLabel,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: AppPalette.primaryBlue,
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                        if (quaternaryActionLabel != null &&
                            onQuaternaryTap != null) ...[
                          const SizedBox(height: 6),
                          TextButton(
                            onPressed: onQuaternaryTap,
                            style: TextButton.styleFrom(
                              minimumSize: const Size(0, 40),
                              padding: EdgeInsets.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              alignment: Alignment.centerLeft,
                            ),
                            child: Text(
                              quaternaryActionLabel!,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    color: AppPalette.navy,
                                    fontWeight: FontWeight.w700,
                                  ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.compact),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      _MissionMiniPill(label: badgeLabel),
                      const SizedBox(height: 8),
                      Text(
                        dateLabel,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppPalette.textMuted,
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (showSelectionControl)
                        InkWell(
                          onTap: handleSelectionTap,
                          borderRadius: BorderRadius.circular(999),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? AppPalette.primaryBlue
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: isSelected
                                    ? AppPalette.primaryBlue
                                    : AppPalette.textMuted.withValues(
                                        alpha: 0.45,
                                      ),
                              ),
                            ),
                            child: isSelected
                                ? const Icon(
                                    Icons.check_rounded,
                                    size: 14,
                                    color: Colors.white,
                                  )
                                : null,
                          ),
                        )
                      else
                        const Icon(
                          Icons.arrow_forward_ios_rounded,
                          size: 14,
                          color: AppPalette.textMuted,
                        ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MissionMiniPill extends StatelessWidget {
  const _MissionMiniPill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppPalette.sky.withValues(alpha: 0.28),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: Theme.of(
          context,
        ).textTheme.bodySmall?.copyWith(color: AppPalette.navy),
      ),
    );
  }
}

class TeacherMissionResultActions extends StatelessWidget {
  const TeacherMissionResultActions({
    super.key,
    required this.missionId,
    this.compact = false,
    this.sendLabel,
    this.onSend,
    this.viewLabel,
    this.onView,
    this.redoLabel,
    this.onRedo,
    this.moveLabel,
    this.onMove,
  });

  final String missionId;
  final bool compact;
  final String? sendLabel;
  final VoidCallback? onSend;
  final String? viewLabel;
  final VoidCallback? onView;
  final String? redoLabel;
  final VoidCallback? onRedo;
  final String? moveLabel;
  final VoidCallback? onMove;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      key: Key('result_actions_$missionId'),
      spacing: 8,
      runSpacing: 8,
      children: [
        if (viewLabel != null)
          _MissionActionButton(
            label: viewLabel!,
            icon: Icons.visibility_rounded,
            onTap: onView,
            backgroundColor: _assignedMissionAccent,
            foregroundColor: Colors.white,
            compact: compact,
          ),
        if (sendLabel != null)
          _MissionActionButton(
            label: sendLabel!,
            icon: Icons.send_rounded,
            onTap: onSend,
            backgroundColor: Colors.white,
            foregroundColor: _assignedMissionAccent,
            compact: compact,
          ),
        if (redoLabel != null)
          _MissionSecondaryActionButton(
            key: Key('result_redo_$missionId'),
            label: redoLabel!,
            icon: Icons.replay_rounded,
            onTap: onRedo,
            compact: compact,
          ),
        if (moveLabel != null)
          _MissionSecondaryActionButton(
            key: Key('result_move_$missionId'),
            label: moveLabel!,
            icon: Icons.drive_file_move_outline,
            onTap: onMove,
            compact: compact,
          ),
      ],
    );
  }
}

class _MissionActionButton extends StatelessWidget {
  const _MissionActionButton({
    required this.label,
    required this.icon,
    required this.onTap,
    required this.backgroundColor,
    required this.foregroundColor,
    this.compact = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final Color backgroundColor;
  final Color foregroundColor;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final isEnabled = onTap != null;
    return Opacity(
      opacity: isEnabled ? 1 : 0.58,
      child: Material(
        color: Colors.transparent,
        child: Ink(
          decoration: BoxDecoration(
            color: isEnabled ? backgroundColor : _missionFilterSurface,
            borderRadius: BorderRadius.circular(9),
            border: Border.all(
              color: isEnabled
                  ? foregroundColor.withValues(alpha: 0.34)
                  : AppPalette.textMuted.withValues(alpha: 0.18),
            ),
          ),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(9),
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: compact ? 0 : 140),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: compact ? 10 : 12,
                  vertical: compact ? 8 : 10,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      icon,
                      size: 16,
                      color: isEnabled ? foregroundColor : AppPalette.textMuted,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      label,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: isEnabled
                            ? foregroundColor
                            : AppPalette.textMuted,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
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

class _MissionSecondaryActionButton extends StatelessWidget {
  const _MissionSecondaryActionButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onTap,
    this.compact = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      onPressed: onTap,
      style: TextButton.styleFrom(
        minimumSize: Size(0, compact ? 34 : 38),
        padding: EdgeInsets.symmetric(
          horizontal: 10,
          vertical: compact ? 6 : 8,
        ),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        foregroundColor: AppPalette.textMuted,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
      ),
      icon: Icon(icon, size: 16),
      label: Text(
        label,
        style: Theme.of(
          context,
        ).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _TargetStarsRow extends StatelessWidget {
  const _TargetStarsRow({
    required this.target,
    required this.enabled,
    required this.onSetStars,
  });

  final TargetSummary target;
  final bool enabled;
  final ValueChanged<int> onSetStars;

  String _formatAuditDateTime(String? rawValue) {
    final parsed = rawValue == null
        ? null
        : DateTime.tryParse(rawValue)?.toLocal();
    if (parsed == null) {
      return '';
    }
    final month = parsed.month.toString().padLeft(2, '0');
    final day = parsed.day.toString().padLeft(2, '0');
    final hour = parsed.hour.toString().padLeft(2, '0');
    final minute = parsed.minute.toString().padLeft(2, '0');
    return '${parsed.year}-$month-$day $hour:$minute';
  }

  @override
  Widget build(BuildContext context) {
    final statusLabel = target.status.replaceAll('_', ' ');
    final typeLabel = target.targetType == 'fixed_daily_mission'
        ? 'Default · Daily mission'
        : target.targetType == 'fixed_assessment'
        ? 'Default · Assessment'
        : 'Custom target';
    final savedAtLabel = _formatAuditDateTime(
      target.updatedAt ?? target.createdAt,
    );
    final creatorName = target.createdByName.trim();
    final auditParts = <String>[
      'For ${target.awardDateKey.trim().isEmpty ? 'selected date' : target.awardDateKey.trim()}',
      if (savedAtLabel.isNotEmpty) 'Saved $savedAtLabel',
      if (creatorName.isNotEmpty) 'By $creatorName',
    ];

    return Container(
      padding: const EdgeInsets.all(AppSpacing.item),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  target.title,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              _MissionMiniPill(label: '${target.xpAwarded} XP'),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '$typeLabel · $statusLabel',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: AppPalette.textMuted),
          ),
          if (target.description.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              target.description.trim(),
              style: Theme.of(context).textTheme.bodySmall,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
          if (auditParts.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              auditParts.join(' · '),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: AppPalette.textMuted,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              Text(
                'Stars',
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: AppPalette.textMuted),
              ),
              const SizedBox(width: 8),
              ...List.generate(3, (index) {
                final starValue = index + 1;
                final selected = target.stars >= starValue;
                return IconButton(
                  onPressed: enabled ? () => onSetStars(starValue) : null,
                  iconSize: 20,
                  visualDensity: VisualDensity.compact,
                  splashRadius: 18,
                  padding: const EdgeInsets.all(2),
                  icon: Icon(
                    selected ? Icons.star_rounded : Icons.star_border_rounded,
                    color: selected ? AppPalette.sun : AppPalette.textMuted,
                  ),
                );
              }),
              const SizedBox(width: 4),
              Text(
                '${target.stars}/3',
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: AppPalette.navy),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ChoicePill extends StatelessWidget {
  const _ChoicePill({
    required this.label,
    required this.selected,
    required this.colors,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final List<Color> colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          gradient: selected ? LinearGradient(colors: colors) : null,
          color: selected ? null : Colors.white.withValues(alpha: 0.68),
          borderRadius: BorderRadius.circular(999),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: colors.first.withValues(alpha: 0.18),
                    blurRadius: 16,
                    offset: const Offset(0, 8),
                  ),
                ]
              : null,
        ),
        child: Text(
          label,
          style: Theme.of(context).textTheme.bodyLarge?.copyWith(
            color: selected ? Colors.white : AppPalette.navy,
          ),
        ),
      ),
    );
  }
}

class _TeacherTimetableSlotOption {
  const _TeacherTimetableSlotOption({
    required this.sessionType,
    required this.label,
    required this.currentSubjectName,
  });

  final String sessionType;
  final String label;
  final String currentSubjectName;
}

class _TeacherTimetableInlineEditor extends StatelessWidget {
  const _TeacherTimetableInlineEditor({
    required this.selectedDate,
    required this.isWeekend,
    required this.hasSchedule,
    required this.hasTeacherSubjects,
    required this.hasEditableSlot,
    required this.selectedRoom,
    required this.roomOptions,
    required this.selectedSessionType,
    required this.selectedSubjectId,
    required this.isSaving,
    required this.slotOptions,
    required this.subjectOptions,
    required this.onSessionChanged,
    required this.onSubjectChanged,
    required this.onRoomChanged,
    required this.onSave,
  });

  final DateTime selectedDate;
  final bool isWeekend;
  final bool hasSchedule;
  final bool hasTeacherSubjects;
  final bool hasEditableSlot;
  final String selectedRoom;
  final List<String> roomOptions;
  final String selectedSessionType;
  final String selectedSubjectId;
  final bool isSaving;
  final List<_TeacherTimetableSlotOption> slotOptions;
  final List<SubjectSummary> subjectOptions;
  final ValueChanged<String> onSessionChanged;
  final ValueChanged<String> onSubjectChanged;
  final ValueChanged<String> onRoomChanged;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    return SoftPanel(
      colors: const [Color(0xFFF7FBFF), Color(0xFFEAF4FF)],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Edit ${_formatTeacherTimetableDate(selectedDate)}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          Text(
            'Pick a weekday below. The selected date stays editable here so you can set your lesson slot, subject, and room without using a popup.',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: AppPalette.textMuted),
          ),
          const SizedBox(height: AppSpacing.compact),
          if (isWeekend)
            _TeacherTimetableInfoCard(
              message: 'Weekend dates stay as rest days with no subject.',
            )
          else if (!hasSchedule)
            _TeacherTimetableInfoCard(
              message:
                  'Management must create the weekday timetable before teachers edit lesson slots.',
            )
          else if (!hasTeacherSubjects)
            _TeacherTimetableInfoCard(
              message:
                  'This teacher has no teachable subjects configured for timetable editing yet.',
            )
          else if (!hasEditableSlot)
            _TeacherTimetableInfoCard(
              message:
                  'This weekday is already assigned to other teachers. Ask management to change the timetable.',
            )
          else ...[
            DropdownButtonFormField<String>(
              key: ValueKey(
                'teacher-inline-${selectedDate.toIso8601String()}-slot',
              ),
              initialValue: selectedSessionType,
              decoration: const InputDecoration(labelText: 'Lesson slot'),
              items: slotOptions
                  .map(
                    (option) => DropdownMenuItem<String>(
                      value: option.sessionType,
                      child: Text(
                        '${option.label} · ${option.currentSubjectName}',
                      ),
                    ),
                  )
                  .toList(growable: false),
              onChanged: (value) {
                if (value == null) {
                  return;
                }
                onSessionChanged(value);
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              key: ValueKey(
                'teacher-inline-${selectedDate.toIso8601String()}-subject',
              ),
              initialValue: selectedSubjectId.isNotEmpty
                  ? selectedSubjectId
                  : null,
              decoration: const InputDecoration(labelText: 'Your subject'),
              items: subjectOptions
                  .map(
                    (subject) => DropdownMenuItem<String>(
                      value: subject.id,
                      child: Text(subject.name),
                    ),
                  )
                  .toList(growable: false),
              onChanged: (value) {
                if (value == null) {
                  return;
                }
                onSubjectChanged(value);
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              key: ValueKey(
                'teacher-inline-${selectedDate.toIso8601String()}-room',
              ),
              initialValue: selectedRoom,
              decoration: const InputDecoration(labelText: 'Lesson room'),
              items: roomOptions
                  .map(
                    (room) => DropdownMenuItem<String>(
                      value: room,
                      child: Text(room),
                    ),
                  )
                  .toList(growable: false),
              onChanged: (value) {
                if (value == null) {
                  return;
                }
                onRoomChanged(value);
              },
            ),
            const SizedBox(height: 10),
            Text(
              'Saving this entry updates the selected weekday in the timetable below.',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: AppPalette.textMuted),
            ),
            const SizedBox(height: AppSpacing.compact),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: isSaving ? null : onSave,
                icon: const Icon(Icons.save_rounded),
                label: Text(
                  isSaving
                      ? 'Saving timetable...'
                      : 'Save ${slotOptions.firstWhere((option) => option.sessionType == selectedSessionType, orElse: () => slotOptions.first).label.toLowerCase()} lesson',
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _TeacherSessionCommentPreview {
  const _TeacherSessionCommentPreview({
    required this.comment,
    required this.metaLabel,
  });

  final String comment;
  final String metaLabel;
}

class _TeacherTimetableRoomPair {
  const _TeacherTimetableRoomPair({
    required this.morningRoom,
    required this.afternoonRoom,
  });

  final String morningRoom;
  final String afternoonRoom;
}

class _TeacherTimetableInfoCard extends StatelessWidget {
  const _TeacherTimetableInfoCard({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.item),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
      ),
      child: Text(message, style: Theme.of(context).textTheme.bodyMedium),
    );
  }
}

String _formatTeacherTimetableDate(DateTime date) {
  const monthNames = <String>[
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  const weekdays = <String>[
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];
  return '${weekdays[date.weekday - 1]} ${date.day} ${monthNames[date.month - 1]} ${date.year}';
}
