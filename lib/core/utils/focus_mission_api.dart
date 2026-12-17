/**
 * WHAT:
 * FocusMissionApi wraps backend requests for auth, timetable, missions, and
 * criterion progression.
 * WHY:
 * The Flutter UI needs one stable service boundary so learning enforcement,
 * learning-check attempts, essay-builder actions, and teacher review stay
 * consistent across screens.
 * HOW:
 * Send authenticated JSON requests to the Express API and decode the responses
 * into typed frontend models. School calendars and marked-work archives retain
 * server-owned dates, revisions and exact download filenames. Teacher-switch
 * requests retain the authenticated student token until teacher credentials pass.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments

import 'dart:convert';
import 'dart:math';
import '../../shared/models/xp_journey.dart';
import '../../shared/models/student_seasonal_theme.dart';
import '../../shared/models/learning_helper_page.dart';

import 'package:http/http.dart' as http;

import '../constants/seed_credentials.dart';
import '../constants/api_config.dart';
import '../../shared/models/user_role.dart';
import '../../features/teacher/models/analytics_models.dart';
import '../../features/teacher/models/standalone_paper_models.dart';
import '../../shared/models/focus_mission_models.dart';
import '../../shared/models/school_access_session.dart';

Map<String, dynamic> _missionPayloadToJson(MissionPayload mission) {
  return <String, dynamic>{
    'id': mission.id,
    'title': mission.title,
    'teacherNote': mission.teacherNote,
    'sourceUnitText': mission.sourceUnitText,
    'sourceRawText': mission.sourceRawText,
    'sourceFileName': mission.sourceFileName,
    'sourceFileType': mission.sourceFileType,
    'draftFormat': mission.draftFormat,
    'essayMode': mission.essayMode,
    'draftJson': mission.draftJson,
    'source': mission.source,
    'status': mission.status,
    'sessionType': mission.sessionType,
    'difficulty': mission.difficulty,
    'taskCodes': mission.taskCodes,
    'xpReward': mission.xpReward,
    'xpEarned': mission.xpEarned,
    'questionCount': mission.questionCount,
    'scoreCorrect': mission.scoreCorrect,
    'scoreTotal': mission.scoreTotal,
    'scorePercent': mission.scorePercent,
    'latestResultPackageId': mission.latestResultPackageId,
    'aiModel': mission.aiModel,
    'createdAt': mission.createdAt,
    'publishedAt': mission.publishedAt,
    'availableOnDate': mission.availableOnDate,
    'availableOnDay': mission.availableOnDay,
    'subject': mission.subject == null
        ? null
        : {
            'id': mission.subject!.id,
            'name': mission.subject!.name,
            'icon': mission.subject!.icon,
            'color': mission.subject!.color,
          },
    'questions': mission.questions
        .map(
          (question) => <String, dynamic>{
            'id': question.id,
            'imageDataUrl': question.imageDataUrl,
            'imageDescription': question.imageDescription,
            'learningText': question.learningText,
            'learningVideoUrl': question.learningVideoUrl,
            'learningVideoPlacement': question.learningVideoPlacement,
            'prompt': question.prompt,
            'options': question.options,
            'correctIndex': question.correctIndex,
            'explanation': question.explanation,
            'expectedAnswer': question.expectedAnswer,
            'minWordCount': question.minWordCount,
            'allowStudentUpload': question.allowStudentUpload,
          },
        )
        .toList(growable: false),
  };
}

class FocusMissionApi {
  FocusMissionApi({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  String _helperQuery(Map<String, dynamic> context) => Uri(
    queryParameters: {
      for (final entry in context.entries)
        if (entry.value != null && entry.value.toString().isNotEmpty)
          entry.key: entry.value.toString(),
    },
  ).query;

  Future<LearningHelperPage> fetchLearningHelper({
    required String token,
    Map<String, dynamic> context = const {},
  }) async {
    return LearningHelperPage(
      await _requestJson(
        'GET',
        '/student/helper?${_helperQuery(context)}',
        token: token,
      ),
    );
  }

  Future<Map<String, dynamic>> fetchLearningHelperSpeech({
    required String token,
    required Map<String, dynamic> context,
    String speaker = 'robot',
  }) => _requestJson(
    'POST',
    '/student/helper/speech?${_helperQuery({...context, 'speaker': speaker})}',
    token: token,
    body: const {},
  );

  Future<SchoolAccessSession> verifySchoolAccess({required String code}) async {
    final json = await _requestJson(
      'POST',
      '/auth/access-gate/verify',
      body: {'code': code},
    );

    return SchoolAccessSession.fromJson(json);
  }

  Future<AuthSession> login({
    required String email,
    required String password,
  }) async {
    final json = await _requestJson(
      'POST',
      '/auth/login',
      body: {'email': email, 'password': password},
    );

    return AuthSession.fromJson(json);
  }

  Future<List<DemoAccount>> findTeacherSwitchAccounts({
    required String studentToken,
    required String query,
  }) async {
    final json = await _requestJson(
      'GET',
      '/auth/teacher-switch/accounts?query=${Uri.encodeQueryComponent(query)}',
      token: studentToken,
    );
    return (json['accounts'] as List<dynamic>? ?? const [])
        .map(
          (item) => DemoAccount.fromJson(
            (item as Map<dynamic, dynamic>).cast<String, dynamic>(),
          ),
        )
        .toList(growable: false);
  }

  Future<AuthSession> switchToTeacher({
    required String studentToken,
    required String email,
    required String password,
  }) async {
    final json = await _requestJson(
      'POST',
      '/auth/teacher-switch/login',
      token: studentToken,
      body: {'email': email, 'password': password},
    );
    return AuthSession.fromJson(json);
  }

  Future<AppUser> fetchCurrentUser({required String token}) async {
    final json = await _requestJson('GET', '/auth/me', token: token);

    return AppUser.fromJson(
      (json['user'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<String> requestPasswordResetCode({required String email}) async {
    final json = await _requestJson(
      'POST',
      '/auth/password-reset/request',
      body: {'email': email},
    );

    return (json['message'] ?? '').toString();
  }

  Future<AuthSession> confirmPasswordReset({
    required String email,
    required String code,
    required String newPassword,
  }) async {
    final json = await _requestJson(
      'POST',
      '/auth/password-reset/confirm',
      body: {'email': email, 'code': code, 'newPassword': newPassword},
    );

    return AuthSession.fromJson(json);
  }

  Future<List<DemoAccount>> fetchDemoAccounts({
    required UserRole role,
    required String gateToken,
  }) async {
    final json = await _requestJson(
      'GET',
      '/auth/demo-accounts?role=${_authRoleValue(role)}',
      gateToken: gateToken,
    );
    final accounts = json['accounts'] as List<dynamic>? ?? const [];

    return accounts
        .map(
          (item) => DemoAccount.fromJson(
            (item as Map<dynamic, dynamic>).cast<String, dynamic>(),
          ),
        )
        .toList(growable: false);
  }

  Future<AppUser> updateProfileAvatar({
    required String token,
    required String avatar,
    required String avatarSeed,
  }) async {
    final json = await _requestJson(
      'PATCH',
      '/auth/me/avatar',
      token: token,
      body: {'avatar': avatar, 'avatarSeed': avatarSeed},
    );

    return AppUser.fromJson(
      (json['user'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<XpLeaderboard> fetchXpLeaderboard({
    required String token,
    String period = 'overall',
  }) async {
    final json = await _requestJson(
      'GET',
      '/xp/leaderboard?period=$period',
      token: token,
    );
    return XpLeaderboard.fromJson(json);
  }

  Future<StudentDashboardData> fetchStudentDashboard({
    required String token,
    required String studentId,
  }) async {
    final json = await _requestJson(
      'GET',
      '/student/dashboard/$studentId',
      token: token,
    );

    return StudentDashboardData.fromJson(json);
  }

  Future<String> fetchStudentSeasonalTheme({
    required String token,
    required String studentId,
  }) async {
    final json = await _requestJson(
      'GET',
      '/auth/students/$studentId/seasonal-theme',
      token: token,
    );
    return (json['theme'] ?? 'off').toString();
  }

  Future<String> saveStudentSeasonalTheme({
    required String token,
    required String studentId,
    required String theme,
  }) async {
    // WHY: The server checks staff assignment and school; the UI sends no role.
    final json = await _requestJson(
      'PATCH',
      '/auth/students/$studentId/seasonal-theme',
      token: token,
      body: {'theme': theme},
    );
    return (json['theme'] ?? 'off').toString();
  }

  Future<StudentSeasonalPreference> fetchStudentSeasonalPreference({
    required String token,
    required String studentId,
  }) async => StudentSeasonalPreference.fromJson(
    await _requestJson(
      'GET',
      '/auth/students/$studentId/seasonal-theme',
      token: token,
    ),
  );

  Future<StudentSeasonalPreference> saveStudentSeasonalPreference({
    required String token,
    required String studentId,
    required String theme,
    required String animationLevel,
    String? voicePack,
  }) async {
    // WHY: The server owns the staff ceiling; a learner may only reduce motion.
    return StudentSeasonalPreference.fromJson(
      await _requestJson(
        'PATCH',
        '/auth/students/$studentId/seasonal-theme',
        token: token,
        body: {
          'theme': theme,
          'animationLevel': animationLevel,
          'voicePack': ?voicePack,
        },
      ),
    );
  }

  Future<List<StudentSummary>> fetchStudents({required String token}) async {
    final json = await _requestJson('GET', '/teacher/students', token: token);
    final students = json['students'] as List<dynamic>? ?? const [];

    return students
        .map(
          (item) => StudentSummary.fromJson(
            (item as Map<dynamic, dynamic>).cast<String, dynamic>(),
          ),
        )
        .toList();
  }

  Future<List<SubjectSummary>> fetchTeacherSubjects({
    required String token,
  }) async {
    final json = await _requestJson('GET', '/teacher/subjects', token: token);
    final subjects = json['subjects'] as List<dynamic>? ?? const [];

    return subjects
        .map(
          (item) => SubjectSummary.fromJson(
            (item as Map<dynamic, dynamic>).cast<String, dynamic>(),
          ),
        )
        .toList(growable: false);
  }

  Future<List<DailyTrendPoint>> getDailyTrend({
    required String token,
    required String studentId,
    String? from,
    String? to,
  }) async {
    final json = await _requestList(
      'GET',
      '/teacher/students/$studentId/daily-trend${_buildDateRangeQuery(from: from, to: to)}',
      token: token,
    );
    return json
        .map(
          (item) => DailyTrendPoint.fromJson(
            (item as Map<dynamic, dynamic>).cast<String, dynamic>(),
          ),
        )
        .toList(growable: false);
  }

  Future<List<SessionBreakdown>> getSessionBreakdown({
    required String token,
    required String studentId,
    String? from,
    String? to,
  }) async {
    final json = await _requestList(
      'GET',
      '/teacher/students/$studentId/session-breakdown${_buildDateRangeQuery(from: from, to: to)}',
      token: token,
    );
    return json
        .map(
          (item) => SessionBreakdown.fromJson(
            (item as Map<dynamic, dynamic>).cast<String, dynamic>(),
          ),
        )
        .toList(growable: false);
  }

  Future<List<SubjectAnalytics>> getSubjectAnalytics({
    required String token,
    required String studentId,
    String? from,
    String? to,
  }) async {
    final json = await _requestList(
      'GET',
      '/teacher/students/$studentId/subjects${_buildDateRangeQuery(from: from, to: to)}',
      token: token,
    );
    return json
        .map(
          (item) => SubjectAnalytics.fromJson(
            (item as Map<dynamic, dynamic>).cast<String, dynamic>(),
          ),
        )
        .toList(growable: false);
  }

  Future<List<BehaviourDistribution>> getBehaviourTrend({
    required String token,
    required String studentId,
    String? from,
    String? to,
  }) async {
    final json = await _requestList(
      'GET',
      '/teacher/students/$studentId/behaviour-trend${_buildDateRangeQuery(from: from, to: to)}',
      token: token,
    );
    return json
        .map(
          (item) => BehaviourDistribution.fromJson(
            (item as Map<dynamic, dynamic>).cast<String, dynamic>(),
          ),
        )
        .toList(growable: false);
  }

  Future<StudentCriteriaData> fetchStudentCriteria({
    required String token,
    required String studentId,
  }) async {
    final json = await _requestJson(
      'GET',
      '/criterion/student/$studentId',
      token: token,
    );

    return StudentCriteriaData.fromJson(json);
  }

  Future<CriterionDetailData> fetchCriterionDetail({
    required String token,
    required String studentId,
    required String criterionId,
  }) async {
    final json = await _requestJson(
      'GET',
      '/criterion/student/$studentId/$criterionId',
      token: token,
    );

    return CriterionDetailData.fromJson(json);
  }

  Future<CriterionProgressUpdate> completeCriterionLearning({
    required String token,
    required String studentId,
    required String criterionId,
  }) async {
    final json = await _requestJson(
      'POST',
      '/criterion/student/$studentId/$criterionId/learning/complete',
      token: token,
    );

    return CriterionProgressUpdate.fromJson(json);
  }

  Future<CriterionBlocksData> fetchLearningCheckBlocks({
    required String token,
    required String studentId,
    required String criterionId,
  }) async {
    final json = await _requestJson(
      'GET',
      '/criterion/student/$studentId/$criterionId/blocks/learning-check',
      token: token,
    );

    return CriterionBlocksData.fromJson(json);
  }

  Future<LearningCheckSubmissionData> submitLearningCheckAttempt({
    required String token,
    required String studentId,
    required String criterionId,
    required Map<String, int> answers,
  }) async {
    final json = await _requestJson(
      'POST',
      '/criterion/student/$studentId/$criterionId/blocks/learning-check/submit',
      token: token,
      body: {
        'answers': answers.entries
            .map(
              (entry) => {'blockId': entry.key, 'selectedIndex': entry.value},
            )
            .toList(growable: false),
      },
    );

    return LearningCheckSubmissionData.fromJson(json);
  }

  Future<CriterionBlocksData> resetLearningCheck({
    required String token,
    required String studentId,
    required String criterionId,
  }) async {
    final json = await _requestJson(
      'POST',
      '/criterion/student/$studentId/$criterionId/blocks/learning-check/reset',
      token: token,
    );

    return CriterionBlocksData.fromJson(json);
  }

  Future<CriterionBlocksData> fetchEssayBuilderBlocks({
    required String token,
    required String studentId,
    required String criterionId,
  }) async {
    final json = await _requestJson(
      'GET',
      '/criterion/student/$studentId/$criterionId/blocks/essay-builder',
      token: token,
    );

    return CriterionBlocksData.fromJson(json);
  }

  Future<EssayBuilderAppendData> appendEssayBuilderBlock({
    required String token,
    required String studentId,
    required String criterionId,
    required String blockId,
  }) async {
    final json = await _requestJson(
      'POST',
      '/criterion/student/$studentId/$criterionId/blocks/essay-builder/append',
      token: token,
      body: {'blockId': blockId},
    );

    return EssayBuilderAppendData.fromJson(json);
  }

  Future<CriterionSubmissionData> submitCriterion({
    required String token,
    required String studentId,
    required String criterionId,
  }) async {
    final json = await _requestJson(
      'POST',
      '/criterion/student/$studentId/$criterionId/submit',
      token: token,
    );

    return CriterionSubmissionData.fromJson(json);
  }

  Future<CriterionReviewData> reviewCriterion({
    required String token,
    required String studentId,
    required String criterionId,
    required String action,
  }) async {
    final json = await _requestJson(
      'POST',
      '/criterion/student/$studentId/$criterionId/review',
      token: token,
      body: {'action': action},
    );

    return CriterionReviewData.fromJson(json);
  }

  Future<NotificationInboxData> fetchNotificationInbox({
    required String token,
  }) async {
    final json = await _requestJson('GET', '/notifications', token: token);

    return NotificationInboxData.fromJson(json);
  }

  Future<AppNotification> markNotificationRead({
    required String token,
    required String notificationId,
  }) async {
    final json = await _requestJson(
      'PATCH',
      '/notifications/$notificationId/read',
      token: token,
    );

    return AppNotification.fromJson(
      (json['notification'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<List<MissionPayload>> fetchTeacherRecentMissions({
    required String token,
    required String studentId,
  }) async {
    final json = await _requestJson(
      'GET',
      '/teacher/missions/recent/$studentId',
      token: token,
    );
    final missions = json['missions'] as List<dynamic>? ?? const [];

    return missions
        .map(
          (item) => MissionPayload.fromJson(
            (item as Map<dynamic, dynamic>).cast<String, dynamic>(),
          ),
        )
        .toList(growable: false);
  }

  Future<TeacherMissionPathwayData> fetchTeacherMissionPathway({
    required String token,
    required String studentId,
    required String subjectId,
  }) async {
    final encodedSubjectId = Uri.encodeQueryComponent(subjectId.trim());
    final json = await _requestJson(
      'GET',
      '/teacher/students/$studentId/mission-pathway?subjectId=$encodedSubjectId',
      token: token,
    );

    return TeacherMissionPathwayData.fromJson(json);
  }

  Future<List<ResultHistoryItem>> fetchTeacherStudentResults({
    required String token,
    required String studentId,
  }) async {
    final json = await _requestJson(
      'GET',
      '/teacher/students/$studentId/results',
      token: token,
    );
    final results =
        (json['results'] as List<dynamic>? ??
                json['missions'] as List<dynamic>? ??
                const [])
            .cast<dynamic>();

    return results
        .map(
          (item) => ResultHistoryItem.fromJson(
            (item as Map<dynamic, dynamic>).cast<String, dynamic>(),
          ),
        )
        .toList(growable: false);
  }

  Future<List<ResultHistoryItem>> fetchManagementStudentResults({
    required String token,
    required String studentId,
  }) async {
    final json = await _requestJson(
      'GET',
      '/management/students/$studentId/results',
      token: token,
    );
    final results =
        (json['results'] as List<dynamic>? ??
                json['missions'] as List<dynamic>? ??
                const [])
            .cast<dynamic>();

    return results
        .map(
          (item) => ResultHistoryItem.fromJson(
            (item as Map<dynamic, dynamic>).cast<String, dynamic>(),
          ),
        )
        .toList(growable: false);
  }

  Future<ManagementTargetHistory> fetchManagementStudentTargets({
    required String token,
    required String studentId,
    required String dateKey,
  }) async {
    final json = await _requestJson(
      'GET',
      '/management/students/$studentId/targets?date=$dateKey',
      token: token,
    );

    return ManagementTargetHistory.fromJson(json);
  }

  Future<ManagementDayPlan> fetchManagementStudentDayPlan({
    required String token,
    required String studentId,
    required String dateKey,
  }) async {
    final json = await _requestJson(
      'GET',
      '/management/students/$studentId/day-plan?date=$dateKey',
      token: token,
    );

    return ManagementDayPlan.fromJson(
      (json['dayPlan'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<TeacherSummary> updateManagementTeacherSubjects({
    required String token,
    required String teacherId,
    required String subjectSpecialty,
    List<String> subjectSpecialties = const [],
  }) async {
    final json = await _requestJson(
      'PATCH',
      '/management/teachers/$teacherId/subjects',
      token: token,
      body: <String, dynamic>{
        'subjectSpecialty': subjectSpecialty.trim(),
        'subjectSpecialties': subjectSpecialties
            .map((value) => value.trim())
            .where((value) => value.isNotEmpty)
            .toList(growable: false),
      },
    );

    return TeacherSummary.fromJson(
      (json['teacher'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<ManagementSessionCoverAssignment> saveManagementStudentSessionCover({
    required String token,
    required String studentId,
    required String dateKey,
    required String sessionType,
    required String coverStaffId,
    String reason = '',
  }) async {
    final json = await _requestJson(
      'PUT',
      '/management/students/$studentId/covers',
      token: token,
      body: <String, dynamic>{
        'dateKey': dateKey.trim(),
        'sessionType': sessionType.trim().toLowerCase(),
        'coverStaffId': coverStaffId.trim(),
        if (reason.trim().isNotEmpty) 'reason': reason.trim(),
      },
    );

    return ManagementSessionCoverAssignment.fromJson(
      (json['coverAssignment'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<ManagementSessionCoverAssignment> removeManagementStudentSessionCover({
    required String token,
    required String studentId,
    required String dateKey,
    required String sessionType,
  }) async {
    final json = await _requestJson(
      'PATCH',
      '/management/students/$studentId/covers/remove',
      token: token,
      body: <String, dynamic>{
        'dateKey': dateKey.trim(),
        'sessionType': sessionType.trim().toLowerCase(),
      },
    );

    return ManagementSessionCoverAssignment.fromJson(
      (json['coverAssignment'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<List<StudentSummary>> fetchManagementStudents({
    required String token,
    String status = 'active',
  }) async {
    final normalizedStatus = status.trim().toLowerCase();
    final json = await _requestJson(
      'GET',
      normalizedStatus.isEmpty || normalizedStatus == 'active'
          ? '/management/students'
          : '/management/students?status=$normalizedStatus',
      token: token,
    );
    final students = json['students'] as List<dynamic>? ?? const [];

    return students
        .map(
          (item) => StudentSummary.fromJson(
            (item as Map<dynamic, dynamic>).cast<String, dynamic>(),
          ),
        )
        .toList(growable: false);
  }

  Future<AppUser> unarchiveManagementStudent({
    required String token,
    required String studentId,
  }) async {
    final json = await _requestJson(
      'PATCH',
      '/management/students/$studentId/unarchive',
      token: token,
    );

    return AppUser.fromJson(
      (json['student'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<AppUser> archiveManagementStudent({
    required String token,
    required String studentId,
  }) async {
    final json = await _requestJson(
      'PATCH',
      '/management/students/$studentId/archive',
      token: token,
    );

    return AppUser.fromJson(
      (json['student'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<AppUser> updateManagementStudentYearGroup({
    required String token,
    required String studentId,
    required String yearGroup,
  }) async {
    final json = await _requestJson(
      'PATCH',
      '/management/students/$studentId/year-group',
      token: token,
      body: <String, dynamic>{'yearGroup': yearGroup.trim()},
    );

    return AppUser.fromJson(
      (json['student'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<List<SubjectCertificationSummary>> fetchTeacherStudentCertification({
    required String token,
    required String studentId,
  }) async {
    final json = await _requestJson(
      'GET',
      '/teacher/students/$studentId/certification',
      token: token,
    );
    final certifications = json['certifications'] as List<dynamic>? ?? const [];

    return certifications
        .map(
          (item) => SubjectCertificationSummary.fromJson(
            (item as Map<dynamic, dynamic>).cast<String, dynamic>(),
          ),
        )
        .toList(growable: false);
  }

  Future<SubjectCertificationSummary> updateTeacherStudentCertificationPlan({
    required String token,
    required String studentId,
    required String subjectId,
    required List<String> requiredTaskCodes,
    required String certificationLabel,
    required String changeReason,
  }) async {
    final json = await _requestJson(
      'PATCH',
      '/teacher/students/$studentId/subjects/$subjectId/certification-plan',
      token: token,
      body: <String, dynamic>{
        'requiredTaskCodes': requiredTaskCodes,
        'certificationLabel': certificationLabel,
        'changeReason': changeReason,
      },
    );

    return SubjectCertificationSummary.fromJson(
      (json['certification'] as Map<dynamic, dynamic>).cast<String, dynamic>(),
    );
  }

  Future<AppUser> updateTeacherStudentYearGroup({
    required String token,
    required String studentId,
    required String yearGroup,
  }) async {
    final json = await _requestJson(
      'PATCH',
      '/teacher/students/$studentId/year-group',
      token: token,
      body: <String, dynamic>{'yearGroup': yearGroup.trim()},
    );

    return AppUser.fromJson(
      (json['student'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<List<SubjectCertificationSummary>>
  fetchManagementStudentCertification({
    required String token,
    required String studentId,
  }) async {
    final json = await _requestJson(
      'GET',
      '/management/students/$studentId/certification',
      token: token,
    );
    final certifications = json['certifications'] as List<dynamic>? ?? const [];

    return certifications
        .map(
          (item) => SubjectCertificationSummary.fromJson(
            (item as Map<dynamic, dynamic>).cast<String, dynamic>(),
          ),
        )
        .toList(growable: false);
  }

  Future<List<SubjectCertificationSettings>>
  fetchManagementCertificationSubjects({required String token}) async {
    final json = await _requestJson(
      'GET',
      '/management/subjects',
      token: token,
    );
    final subjects = json['subjects'] as List<dynamic>? ?? const [];

    return subjects
        .map(
          (item) => SubjectCertificationSettings.fromJson(
            (item as Map<dynamic, dynamic>).cast<String, dynamic>(),
          ),
        )
        .toList(growable: false);
  }

  Future<List<TeacherSummary>> fetchManagementTeachers({
    required String token,
  }) async {
    final json = await _requestJson(
      'GET',
      '/management/teachers',
      token: token,
    );
    final teachers = json['teachers'] as List<dynamic>? ?? const [];

    return teachers
        .map(
          (item) => TeacherSummary.fromJson(
            (item as Map<dynamic, dynamic>).cast<String, dynamic>(),
          ),
        )
        .toList(growable: false);
  }

  Future<SubjectCertificationSettings> updateManagementSubjectCertification({
    required String token,
    required String subjectId,
    required bool certificationEnabled,
    required List<String> requiredCertificationTaskCodes,
    String certificationLabel = 'Course Certification',
  }) async {
    final json = await _requestJson(
      'PATCH',
      '/management/subjects/$subjectId/certification',
      token: token,
      body: {
        'certificationEnabled': certificationEnabled,
        'requiredCertificationTaskCodes': requiredCertificationTaskCodes,
        'certificationLabel': certificationLabel,
      },
    );

    return SubjectCertificationSettings.fromJson(
      (json['certification'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<TodaySchedule> saveManagementStudentTimetableEntry({
    required String token,
    required String studentId,
    required String day,
    required String room,
    required String morningSubjectId,
    required String afternoonSubjectId,
    String morningTeacherId = '',
    String afternoonTeacherId = '',
  }) async {
    final json = await _requestJson(
      'PUT',
      '/management/students/$studentId/timetable',
      token: token,
      body: {
        'day': day,
        'room': room,
        'morningSubjectId': morningSubjectId,
        'afternoonSubjectId': afternoonSubjectId,
        if (morningTeacherId.trim().isNotEmpty)
          'morningTeacherId': morningTeacherId.trim(),
        if (afternoonTeacherId.trim().isNotEmpty)
          'afternoonTeacherId': afternoonTeacherId.trim(),
      },
    );

    return TodaySchedule.fromJson(
      (json['timetable'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<TodaySchedule> saveTeacherTimetableSlot({
    required String token,
    required String studentId,
    required String day,
    required String sessionType,
    required String subjectId,
    required String room,
  }) async {
    final json = await _requestJson(
      'PUT',
      '/teacher/students/$studentId/timetable-slot',
      token: token,
      body: {
        'day': day,
        'sessionType': sessionType,
        'subjectId': subjectId,
        'room': room.trim(),
      },
    );

    return TodaySchedule.fromJson(
      (json['timetable'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<AppUser> createManagementUser({
    required String token,
    required String role,
    required String name,
    required String email,
    required String password,
    String subjectSpecialty = '',
    List<String> subjectSpecialties = const [],
    String yearGroup = '',
  }) async {
    final json = await _requestJson(
      'POST',
      '/management/users',
      token: token,
      body: {
        'role': role,
        'name': name,
        'email': email,
        'password': password,
        if (subjectSpecialty.trim().isNotEmpty)
          'subjectSpecialty': subjectSpecialty.trim(),
        if (subjectSpecialties.isNotEmpty)
          'subjectSpecialties': subjectSpecialties
              .map((value) => value.trim())
              .where((value) => value.isNotEmpty)
              .toList(growable: false),
        if (role.trim().toLowerCase() == 'student' &&
            yearGroup.trim().isNotEmpty)
          'yearGroup': yearGroup.trim(),
      },
    );

    return AppUser.fromJson(
      (json['user'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<AppUser> createTeacherStudent({
    required String token,
    required String name,
    required String email,
    required String password,
    String yearGroup = '',
  }) async {
    final json = await _requestJson(
      'POST',
      '/teacher/students',
      token: token,
      body: {
        'name': name,
        'email': email,
        'password': password,
        if (yearGroup.trim().isNotEmpty) 'yearGroup': yearGroup.trim(),
      },
    );

    return AppUser.fromJson(
      (json['user'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<List<MissionPayload>> fetchTeacherDraftMissions({
    required String token,
    required String studentId,
  }) async {
    final json = await _requestJson(
      'GET',
      '/teacher/missions/drafts/$studentId',
      token: token,
    );
    final missions = json['missions'] as List<dynamic>? ?? const [];

    return missions
        .map(
          (item) => MissionPayload.fromJson(
            (item as Map<dynamic, dynamic>).cast<String, dynamic>(),
          ),
        )
        .toList(growable: false);
  }

  Future<MissionPayload> reuseTeacherMissionDraft({
    required String token,
    required String missionId,
    required String targetStudentId,
    required String targetDate,
    required String sessionType,
    bool shuffleQuestionOrder = false,
    bool shuffleAnswerOptions = false,
  }) async {
    final json = await _requestJson(
      'POST',
      '/teacher/missions/$missionId/reuse',
      token: token,
      body: {
        'targetStudentId': targetStudentId,
        'targetDate': targetDate,
        'sessionType': sessionType,
        'shuffleQuestionOrder': shuffleQuestionOrder,
        'shuffleAnswerOptions': shuffleAnswerOptions,
      },
    );

    return MissionPayload.fromJson(
      (json['mission'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<Map<String, int>> fetchTeacherAssessmentDraftCounts({
    required String token,
    required String studentId,
    required String subjectId,
  }) async {
    final encodedSubjectId = Uri.encodeQueryComponent(subjectId.trim());
    final json = await _requestJson(
      'GET',
      '/teacher/missions/assessment-draft-counts/$studentId?subjectId=$encodedSubjectId',
      token: token,
    );
    final rawCounts =
        (json['counts'] as Map<dynamic, dynamic>? ?? const <dynamic, dynamic>{})
            .cast<String, dynamic>();

    // WHY: Missing codes intentionally mean zero existing assessments. Only
    // non-negative server counts should influence the teacher's chip state.
    return rawCounts.map((rawCode, rawCount) {
      final code = rawCode.trim().toUpperCase();
      final parsedCount = int.tryParse(rawCount.toString()) ?? 0;
      return MapEntry(code, parsedCount < 0 ? 0 : parsedCount);
    });
  }

  Future<MentorOverviewData> fetchMentorOverview({
    required String token,
    required String studentId,
    String dateKey = '',
  }) async {
    final normalizedDateKey = dateKey.trim();
    final json = await _requestJson(
      'GET',
      normalizedDateKey.isEmpty
          ? '/mentor/overview/$studentId'
          : '/mentor/overview/$studentId?date=$normalizedDateKey',
      token: token,
    );

    return MentorOverviewData.fromJson(json);
  }

  Future<List<TodaySchedule>> fetchStudentTimetable({
    required String token,
    required String studentId,
  }) async {
    final json = await _requestJson(
      'GET',
      '/student/timetable/$studentId',
      token: token,
    );
    final timetable = json['timetable'] as List<dynamic>? ?? const [];

    return timetable
        .map(
          (item) => TodaySchedule.fromJson(
            (item as Map<dynamic, dynamic>).cast<String, dynamic>(),
          ),
        )
        .toList(growable: false);
  }

  Future<StudentSubjectReportData> fetchStudentSubjectReport({
    required String token,
    required String studentId,
    required String subjectId,
  }) async {
    final json = await _requestJson(
      'GET',
      '/student/subjects/$studentId/$subjectId/report',
      token: token,
    );

    return StudentSubjectReportData.fromJson(json);
  }

  Future<ResultPackageData> fetchStudentResultReport({
    required String token,
    required String resultPackageId,
  }) async {
    final json = await _requestJson(
      'GET',
      '/student/results/$resultPackageId',
      token: token,
    );

    return ResultPackageData.fromJson(
      (json['resultPackage'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<List<MissionPayload>> fetchStudentAssignedMissions({
    required String token,
    required String studentId,
    required String subjectId,
    required String sessionType,
  }) async {
    final json = await _requestJson(
      'GET',
      '/student/missions/assigned/$studentId?subjectId=$subjectId&sessionType=$sessionType',
      token: token,
    );
    final missions = json['missions'] as List<dynamic>? ?? const [];

    return missions
        .map(
          (item) => MissionPayload.fromJson(
            (item as Map<dynamic, dynamic>).cast<String, dynamic>(),
          ),
        )
        .toList(growable: false);
  }

  Future<List<StandalonePaperAvailability>> fetchStudentStandalonePapers({
    required String token,
    required String studentId,
  }) async {
    final json = await _requestJson(
      'GET',
      '/student/standalone-papers/$studentId',
      token: token,
    );
    final papers = json['papers'] as List<dynamic>? ?? const [];

    return papers
        .map(
          (item) => StandalonePaperAvailability.fromJson(
            (item as Map<dynamic, dynamic>).cast<String, dynamic>(),
          ),
        )
        .toList(growable: false);
  }

  Future<StartedStandalonePaperSession> startStandalonePaperSession({
    required String token,
    required String studentId,
    required String paperId,
  }) async {
    final json = await _requestJson(
      'POST',
      '/student/standalone-papers/$paperId/start',
      token: token,
      body: {'studentId': studentId},
    );

    return StartedStandalonePaperSession.fromJson(json);
  }

  Future<StartedStandalonePaperSession> getStandalonePaperSession({
    required String token,
    required String studentId,
    required String sessionId,
  }) async {
    final json = await _requestJson(
      'GET',
      '/student/standalone-paper-sessions/$sessionId/$studentId',
      token: token,
    );

    return StartedStandalonePaperSession.fromJson(json);
  }

  Future<StartedStandalonePaperSession> saveStandalonePaperSessionProgress({
    required String token,
    required String studentId,
    required String sessionId,
    required int itemIndex,
    int? selectedOptionIndex,
    String? textAnswer,
    bool? flagged,
    int? currentItemIndex,
  }) async {
    final json = await _requestJson(
      'PATCH',
      '/student/standalone-paper-sessions/$sessionId/progress',
      token: token,
      body: {
        'studentId': studentId,
        'itemIndex': itemIndex,
        ...?selectedOptionIndex == null
            ? null
            : {'selectedOptionIndex': selectedOptionIndex},
        ...?textAnswer == null ? null : {'textAnswer': textAnswer},
        ...?flagged == null ? null : {'flagged': flagged},
        ...?currentItemIndex == null
            ? null
            : {'currentItemIndex': currentItemIndex},
      },
    );

    return StartedStandalonePaperSession.fromJson(json);
  }

  Future<StartedStandalonePaperSession> recordStandalonePaperHeartbeat({
    required String token,
    required String studentId,
    required String sessionId,
  }) async {
    final json = await _requestJson(
      'POST',
      '/student/standalone-paper-sessions/$sessionId/heartbeat',
      token: token,
      body: {'studentId': studentId},
    );

    return StartedStandalonePaperSession.fromJson(json);
  }

  Future<StartedStandalonePaperSession> recordStandalonePaperIntegrityEvent({
    required String token,
    required String studentId,
    required String sessionId,
    required String eventType,
    String detail = '',
  }) async {
    final json = await _requestJson(
      'POST',
      '/student/standalone-paper-sessions/$sessionId/integrity',
      token: token,
      body: {
        'studentId': studentId,
        'eventType': eventType,
        if (detail.trim().isNotEmpty) 'detail': detail.trim(),
      },
    );

    return StartedStandalonePaperSession.fromJson(json);
  }

  Future<StartedStandalonePaperSession> submitStandalonePaperSession({
    required String token,
    required String studentId,
    required String sessionId,
  }) async {
    final json = await _requestJson(
      'POST',
      '/student/standalone-paper-sessions/$sessionId/submit',
      token: token,
      body: {'studentId': studentId},
    );

    return StartedStandalonePaperSession.fromJson(json);
  }

  Future<StartedMission> startSession({
    required String token,
    required String studentId,
    required String subjectId,
    required String sessionType,
    String? missionId,
  }) async {
    final json = await _requestJson(
      'POST',
      '/student/session/start',
      token: token,
      body: {
        'studentId': studentId,
        'subjectId': subjectId,
        'sessionType': sessionType,
        if (missionId != null && missionId.isNotEmpty) 'missionId': missionId,
      },
    );

    return StartedMission.fromJson(json);
  }

  Future<QuestionReferencesData> fetchQuestionReferences({
    required String token,
    required String missionId,
    required int questionIndex,
    required bool asTeacher,
  }) async => QuestionReferencesData.fromJson(
    await _requestJson(
      'GET',
      '/${asTeacher ? 'teacher' : 'student'}/missions/$missionId/questions/$questionIndex/references',
      token: token,
    ),
  );

  Future<QuestionReferencesData> addQuestionReference({
    required String token,
    required String missionId,
    required int questionIndex,
    required bool asTeacher,
    required String name,
    required String url,
  }) async => QuestionReferencesData.fromJson(
    await _requestJson(
      'POST',
      '/${asTeacher ? 'teacher' : 'student'}/missions/$missionId/questions/$questionIndex/references',
      token: token,
      body: {'name': name, 'url': url},
    ),
  );

  Future<QuestionReferencesData> removeQuestionReference({
    required String token,
    required String missionId,
    required int questionIndex,
    required bool asTeacher,
    required String referenceId,
  }) async => QuestionReferencesData.fromJson(
    await _requestJson(
      'DELETE',
      '/${asTeacher ? 'teacher' : 'student'}/missions/$missionId/questions/$questionIndex/references/$referenceId',
      token: token,
    ),
  );

  Future<EssayContextData> fetchEssayContext({
    required String token,
    required String missionId,
    bool asTeacher = false,
    List<String>? taskCodes,
  }) async {
    final contextQuery = asTeacher && taskCodes != null
        ? '?${Uri(queryParameters: {'taskCodes': taskCodes.join(',')}).query}'
        : '';
    final json = await _requestJson(
      'GET',
      '/${asTeacher ? 'teacher' : 'student'}/missions/$missionId/essay-context$contextQuery',
      token: token,
    );
    return EssayContextData.fromJson(
      (json['essayContext'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<MissionWorkDraftData> fetchMissionWorkDraft({
    required String token,
    required String missionId,
  }) async {
    final json = await _requestJson(
      'GET',
      '/student/missions/$missionId/work-draft',
      token: token,
    );
    return MissionWorkDraftData.fromJson(
      (json['workDraft'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<MissionWorkDraftData> saveMissionWorkDraft({
    required String token,
    required String missionId,
    List<Map<String, dynamic>>? theoryResponses,
    Map<String, dynamic>? essayBuilder,
  }) async {
    final json = await _requestJson(
      'PUT',
      '/student/missions/$missionId/work-draft',
      token: token,
      body: {
        ...?theoryResponses == null
            ? null
            : {'theoryResponses': theoryResponses},
        ...?essayBuilder == null ? null : {'essayBuilder': essayBuilder},
      },
    );
    return MissionWorkDraftData.fromJson(
      (json['workDraft'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<List<QuestionEvidenceFileData>> fetchQuestionEvidence({
    required String token,
    required String missionId,
    required bool asTeacher,
  }) async {
    final prefix = asTeacher ? '/teacher' : '/student';
    final json = await _requestJson(
      'GET',
      '$prefix/missions/$missionId/question-evidence',
      token: token,
    );
    return (json['evidenceFiles'] as List<dynamic>? ?? const [])
        .map(
          (item) => QuestionEvidenceFileData.fromJson(
            (item as Map<dynamic, dynamic>).cast<String, dynamic>(),
          ),
        )
        .toList(growable: false);
  }

  Future<QuestionEvidenceFileData> uploadQuestionEvidence({
    required String token,
    required String missionId,
    required int questionIndex,
    required List<int> fileBytes,
    required String fileName,
    required bool asTeacher,
  }) async {
    final prefix = asTeacher ? '/teacher' : '/student';
    final request = http.MultipartRequest(
      'POST',
      Uri.parse(
        '${ApiConfig.baseUrl}$prefix/missions/$missionId/questions/$questionIndex/evidence-file',
      ),
    );
    request.headers['Authorization'] = 'Bearer $token';
    request.files.add(
      http.MultipartFile.fromBytes(
        'evidenceFile',
        fileBytes,
        filename: fileName,
      ),
    );
    // WHY: Use the injected client so authenticated multipart behavior stays
    // testable and follows the same transport lifecycle as JSON requests.
    final streamed = await _client.send(request);
    final response = await http.Response.fromStream(streamed);
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode >= 400) {
      throw FocusMissionApiException(
        (json['message'] ?? 'Evidence upload failed.').toString(),
      );
    }
    return QuestionEvidenceFileData.fromJson(
      (json['evidenceFile'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<void> removeQuestionEvidence({
    required String token,
    required String missionId,
    required int questionIndex,
    required bool asTeacher,
  }) async {
    final prefix = asTeacher ? '/teacher' : '/student';
    await _requestJson(
      'DELETE',
      '$prefix/missions/$missionId/questions/$questionIndex/evidence-file',
      token: token,
    );
  }

  Future<List<int>> downloadQuestionEvidence({
    required String token,
    required String evidenceId,
    required bool asTeacher,
  }) async {
    final prefix = asTeacher ? '/teacher' : '/student';
    final response = await _client.get(
      Uri.parse(
        '${ApiConfig.baseUrl}$prefix/question-evidence/$evidenceId/download',
      ),
      headers: {'Authorization': 'Bearer $token'},
    );
    if (response.statusCode >= 400) {
      throw FocusMissionApiException('Evidence download failed.');
    }
    return response.bodyBytes;
  }

  Future<AppUser?> createSessionLog({
    required String token,
    required String studentId,
    required String subjectId,
    required String sessionType,
    required int focusScore,
    required int completedQuestions,
    required String behaviourStatus,
    required String notes,
    String dateKey = '',
    int xpAwarded = 20,
  }) async {
    final json = await _requestJson(
      'POST',
      '/teacher/session-log',
      token: token,
      body: {
        'studentId': studentId,
        'subjectId': subjectId,
        'sessionType': sessionType,
        if (dateKey.trim().isNotEmpty) 'dateKey': dateKey.trim(),
        'focusScore': focusScore,
        'completedQuestions': completedQuestions,
        'behaviourStatus': behaviourStatus,
        'notes': notes,
        'xpAwarded': xpAwarded,
      },
    );

    final student = json['student'];

    if (student is Map<dynamic, dynamic>) {
      return AppUser.fromJson(student.cast<String, dynamic>());
    }

    return null;
  }

  Future<MentorCoveredSessionsData> fetchMentorCoveredSessions({
    required String token,
    required String studentId,
    String dateKey = '',
  }) async {
    final normalizedDateKey = dateKey.trim();
    final json = await _requestJson(
      'GET',
      normalizedDateKey.isEmpty
          ? '/mentor/covered-sessions/$studentId'
          : '/mentor/covered-sessions/$studentId?date=$normalizedDateKey',
      token: token,
    );

    return MentorCoveredSessionsData.fromJson(json);
  }

  Future<MentorCoveredSessionsData> createMentorCoveredSessionLog({
    required String token,
    required String studentId,
    required String dateKey,
    required String sessionType,
    required int focusScore,
    required int completedQuestions,
    required String behaviourStatus,
    required String notes,
    int xpAwarded = 0,
  }) async {
    final json = await _requestJson(
      'POST',
      '/mentor/covered-session-log',
      token: token,
      body: <String, dynamic>{
        'studentId': studentId,
        'dateKey': dateKey.trim(),
        'sessionType': sessionType.trim().toLowerCase(),
        'focusScore': focusScore,
        'completedQuestions': completedQuestions,
        'behaviourStatus': behaviourStatus,
        'notes': notes,
        'xpAwarded': xpAwarded,
      },
    );

    final sessionJson = (json['session'] as Map<dynamic, dynamic>? ?? const {})
        .cast<String, dynamic>();
    final studentJson = (json['student'] as Map<dynamic, dynamic>? ?? const {})
        .cast<String, dynamic>();

    return MentorCoveredSessionsData(
      student: AppUser.fromJson(studentJson),
      dateKey: dateKey.trim(),
      sessions: <MentorCoveredSession>[
        MentorCoveredSession.fromJson(sessionJson),
      ],
    );
  }

  Future<void> updateDifficulty({
    required String token,
    required String studentId,
    required String difficulty,
  }) async {
    await _requestJson(
      'PATCH',
      '/mentor/difficulty/$studentId',
      token: token,
      body: {'preferredDifficulty': difficulty.toLowerCase()},
    );
  }

  Future<TargetSummary> createTarget({
    required String token,
    required String studentId,
    required String title,
    String description = '',
    String difficulty = 'medium',
    String targetType = 'custom',
    int stars = 0,
    String? awardDateKey,
    String? subjectId,
    String? sessionType,
  }) async {
    final json = await _requestJson(
      'POST',
      '/mentor/targets',
      token: token,
      body: {
        'studentId': studentId,
        'title': title,
        'description': description,
        'difficulty': difficulty,
        'targetType': targetType,
        'stars': stars,
        if (awardDateKey != null && awardDateKey.isNotEmpty)
          'awardDateKey': awardDateKey,
        if (subjectId != null && subjectId.isNotEmpty) 'subjectId': subjectId,
        if (sessionType != null && sessionType.isNotEmpty)
          'sessionType': sessionType,
      },
    );

    return TargetSummary.fromJson(
      (json['target'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<TargetSummary> updateTarget({
    required String token,
    required String targetId,
    int? stars,
    String? status,
    String? awardDateKey,
    String? subjectId,
    String? sessionType,
  }) async {
    final body =
        <String, dynamic>{
          'stars': stars,
          'status': status,
          'awardDateKey': awardDateKey,
          'subjectId': subjectId,
          'sessionType': sessionType,
        }..removeWhere(
          (key, value) =>
              value == null || (value is String && value.trim().isEmpty),
        );

    final json = await _requestJson(
      'PATCH',
      '/mentor/targets/$targetId',
      token: token,
      body: body,
    );

    return TargetSummary.fromJson(
      (json['target'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<TeacherWorkspaceData> loadTeacherWorkspace({
    required AuthSession session,
    String? selectedStudentId,
    String dateKey = '',
    bool includeSupplementalData = true,
  }) async {
    // WHY: The teacher roster and subject list are independent reference
    // reads. Starting them together removes an unnecessary startup waterfall
    // without changing either endpoint or its authorization boundary.
    final referenceData = await Future.wait<Object>([
      fetchStudents(token: session.token),
      fetchTeacherSubjects(token: session.token),
    ]);
    final students = referenceData[0] as List<StudentSummary>;
    final teacherSubjects = referenceData[1] as List<SubjectSummary>;

    if (students.isEmpty) {
      throw const FocusMissionApiException(
        'No students are assigned to this teacher yet.',
      );
    }

    final resolvedStudentId = (selectedStudentId ?? '').trim();
    final selectedStudent = students.firstWhere(
      (student) => student.id == resolvedStudentId,
      orElse: () => students.first,
    );

    final dashboardFuture = fetchStudentDashboard(
      token: session.token,
      studentId: selectedStudent.id,
    );
    final timetableFuture = fetchStudentTimetable(
      token: session.token,
      studentId: selectedStudent.id,
    );
    final supplementalFuture = includeSupplementalData
        ? loadTeacherWorkspaceSupplemental(
            session: session,
            studentId: selectedStudent.id,
            dateKey: dateKey,
          )
        : null;

    // WHY: Dashboard and timetable are the only selected-student reads needed
    // for the first useful workspace. Supplemental panels may join this batch
    // for legacy callers, while the teacher screen can intentionally defer them.
    final selectedData = await Future.wait<Object>([
      dashboardFuture,
      timetableFuture,
      ?supplementalFuture,
    ]);
    final selectedDashboard = selectedData[0] as StudentDashboardData;
    final timetable = selectedData[1] as List<TodaySchedule>;
    final supplemental = supplementalFuture == null
        ? const TeacherWorkspaceSupplementalData(
            criteria: [],
            draftMissions: [],
            recentMissions: [],
            studentResults: [],
            notificationInbox: NotificationInboxData(
              unreadCount: 0,
              notifications: [],
            ),
            targets: [],
          )
        : selectedData[2] as TeacherWorkspaceSupplementalData;

    return TeacherWorkspaceData(
      session: session,
      students: students,
      teacherSubjects: teacherSubjects,
      selectedStudent: selectedStudent,
      selectedDashboard: selectedDashboard,
      timetable: timetable,
      criteria: supplemental.criteria,
      draftMissions: supplemental.draftMissions,
      recentMissions: supplemental.recentMissions,
      studentResults: supplemental.studentResults,
      notificationInbox: supplemental.notificationInbox,
      targets: supplemental.targets,
    );
  }

  Future<TeacherWorkspaceSupplementalData> loadTeacherWorkspaceSupplemental({
    required AuthSession session,
    required String studentId,
    String dateKey = '',
  }) async {
    final criteriaFuture = fetchStudentCriteria(
      token: session.token,
      studentId: studentId,
    );
    final notificationInboxFuture = fetchNotificationInbox(
      token: session.token,
    );
    final draftMissionsFuture = fetchTeacherDraftMissions(
      token: session.token,
      studentId: studentId,
    );
    final recentMissionsFuture = fetchTeacherRecentMissions(
      token: session.token,
      studentId: studentId,
    );
    final studentResultsFuture = () async {
      try {
        return await fetchTeacherStudentResults(
          token: session.token,
          studentId: studentId,
        );
      } on FocusMissionApiException catch (error) {
        if (!_isMissingTeacherStudentResultsRoute(error)) {
          rethrow;
        }

        // WHY: Production may briefly run a newer frontend against an older
        // backend during deploy rollout. Falling back here keeps secondary
        // result history available without delaying the core workspace.
        final recentMissions = await recentMissionsFuture;
        return recentMissions
            .where((mission) => mission.latestResultPackageId.trim().isNotEmpty)
            .map(
              (mission) => ResultHistoryItem.fromJson({
                ..._missionPayloadToJson(mission),
                'resultPackageId': mission.latestResultPackageId,
                'resultKind': 'mission',
                'missionId': mission.id,
                'hasTeacherCopy': true,
              }),
            )
            .toList(growable: false);
      }
    }();
    final mentorOverviewFuture = fetchMentorOverview(
      token: session.token,
      studentId: studentId,
      dateKey: dateKey,
    );

    // WHY: These reads feed separate secondary panels and share no ordering
    // dependency. They start together, while the result-history fallback still
    // reuses the same recent-missions Future if an older backend is encountered.
    final supplementalData = await Future.wait<Object>([
      criteriaFuture,
      notificationInboxFuture,
      draftMissionsFuture,
      recentMissionsFuture,
      studentResultsFuture,
      mentorOverviewFuture,
    ]);
    final criteria = supplementalData[0] as StudentCriteriaData;
    final notificationInbox = supplementalData[1] as NotificationInboxData;
    final draftMissions = supplementalData[2] as List<MissionPayload>;
    final recentMissions = supplementalData[3] as List<MissionPayload>;
    final studentResults = supplementalData[4] as List<ResultHistoryItem>;
    final mentorOverview = supplementalData[5] as MentorOverviewData;

    return TeacherWorkspaceSupplementalData(
      criteria: criteria.criteria,
      draftMissions: draftMissions,
      recentMissions: recentMissions,
      studentResults: studentResults,
      notificationInbox: notificationInbox,
      targets: mentorOverview.targets,
    );
  }

  Future<MentorWorkspaceData> loadMentorWorkspace({
    required AuthSession mentorSession,
    String? selectedStudentId,
    String dateKey = '',
  }) async {
    // WHY: Management can stay logged in while teachers create learners, so
    // their workspace must fetch the live student list from the backend rather
    // than relying on the login-time assignedStudents snapshot.
    final isManagementSession =
        (mentorSession.user.role ?? '').trim().toLowerCase() == 'management';
    final students = isManagementSession
        ? await fetchManagementStudents(token: mentorSession.token)
        : mentorSession.user.assignedStudents
              .map(
                (studentId) =>
                    StudentSummary(id: studentId, name: '', xp: 0, streak: 0),
              )
              .toList(growable: false);

    if (students.isEmpty) {
      throw const FocusMissionApiException(
        'No students are assigned to this mentor yet.',
      );
    }

    final assignedStudentIds = students
        .map((student) => student.id.trim())
        .where((studentId) => studentId.isNotEmpty)
        .toList(growable: false);
    final normalizedSelectedStudentId = (selectedStudentId ?? '').trim();
    final resolvedStudentId =
        assignedStudentIds.contains(normalizedSelectedStudentId)
        ? normalizedSelectedStudentId
        : assignedStudentIds.first;
    final studentOverviews = <String, MentorOverviewData>{};
    for (final studentId in assignedStudentIds) {
      studentOverviews[studentId] = await fetchMentorOverview(
        token: mentorSession.token,
        studentId: studentId,
        dateKey: dateKey,
      );
    }

    final selectedOverview = studentOverviews[resolvedStudentId];
    if (selectedOverview == null) {
      throw const FocusMissionApiException(
        'Could not load mentor student overview.',
      );
    }

    final resolvedStudents = studentOverviews.values
        .map(
          (overview) => StudentSummary(
            id: overview.student.id,
            name: overview.student.name,
            xp: overview.student.xp,
            streak: overview.student.streak,
            yearGroup: (overview.student.yearGroup ?? '').trim(),
          ),
        )
        .toList(growable: false);
    final selectedTimetableStudent = resolvedStudents.firstWhere(
      (student) => student.id == resolvedStudentId,
      orElse: () => resolvedStudents.first,
    );
    final timetable = await fetchStudentTimetable(
      token: mentorSession.token,
      studentId: resolvedStudentId,
    );
    final notificationInbox = await fetchNotificationInbox(
      token: mentorSession.token,
    );

    return MentorWorkspaceData(
      session: mentorSession,
      students: resolvedStudents,
      selectedStudent: selectedTimetableStudent,
      overview: selectedOverview,
      timetable: timetable,
      notificationInbox: notificationInbox,
    );
  }

  Future<UploadedSourceDraft> uploadTeacherSourceDraft({
    required String token,
    required String subjectId,
    required String sessionType,
    required List<int> fileBytes,
    required String fileName,
    String uploadMode = 'ai_draft',
    bool previewOnly = false,
    String studentId = '',
    String targetDate = '',
    String title = '',
    String draftFormat = 'QUESTIONS',
    String essayMode = '',
    String difficulty = 'medium',
    int? questionCount,
    List<String> taskCodes = const [],
    String missionDraftId = '',
  }) async {
    final request = http.MultipartRequest(
      'POST',
      Uri.parse('${ApiConfig.baseUrl}/teacher/ai/extract-source'),
    );

    request.headers['Authorization'] = 'Bearer $token';
    if (previewOnly) request.fields['previewOnly'] = 'true';
    request.fields['subjectId'] = subjectId;
    request.fields['sessionType'] = sessionType;
    request.fields['uploadMode'] = uploadMode.trim().isEmpty
        ? 'ai_draft'
        : uploadMode.trim().toLowerCase();
    if (studentId.trim().isNotEmpty) {
      request.fields['studentId'] = studentId.trim();
    }
    if (targetDate.trim().isNotEmpty) {
      request.fields['targetDate'] = targetDate.trim();
    }
    if (title.trim().isNotEmpty) {
      request.fields['title'] = title.trim();
    }
    if (draftFormat.trim().isNotEmpty) {
      request.fields['draftFormat'] = draftFormat.trim().toUpperCase();
    }
    if (essayMode.trim().isNotEmpty) {
      request.fields['essayMode'] = essayMode.trim().toUpperCase();
    }
    if (difficulty.trim().isNotEmpty) {
      request.fields['difficulty'] = difficulty.trim().toLowerCase();
    }
    if (questionCount != null) {
      request.fields['questionCount'] = questionCount.toString();
    }
    if (taskCodes.isNotEmpty) {
      // WHY: Multipart form fields are strings, so task codes are encoded once
      // here and decoded by the backend service before draft generation.
      request.fields['taskCodes'] = jsonEncode(taskCodes);
    }
    if (missionDraftId.trim().isNotEmpty) {
      request.fields['missionDraftId'] = missionDraftId.trim();
    }
    request.files.add(
      http.MultipartFile.fromBytes('sourceFile', fileBytes, filename: fileName),
    );

    final streamed = await request.send();
    final response = await http.Response.fromStream(streamed);
    final json = jsonDecode(response.body) as Map<String, dynamic>;

    if (response.statusCode >= 400) {
      throw FocusMissionApiException(
        (json['message'] ?? 'Upload failed.').toString(),
      );
    }

    return UploadedSourceDraft.fromJson(
      (json['draft'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<List<ReportUnitOption>> fetchStandalonePaperUnits({
    required String token,
    required String studentId,
    required String subjectId,
  }) async {
    final json = await _requestJson(
      'GET',
      '/teacher/standalone-papers/$studentId/subjects/$subjectId/units',
      token: token,
    );
    return (json['units'] as List<dynamic>? ?? const [])
        .map(
          (item) => ReportUnitOption.fromJson(
            (item as Map<dynamic, dynamic>).cast<String, dynamic>(),
          ),
        )
        .toList(growable: false);
  }

  Future<List<StandalonePaperDraft>> fetchReusableStandalonePapers({
    required String token,
    required String studentId,
  }) async {
    final json = await _requestJson(
      'GET',
      '/teacher/standalone-papers/$studentId/available',
      token: token,
    );
    // WHY: The catalog contains summaries only; the server copies the selected
    // source revision after validating both teacher access and enrolment.
    return (json['papers'] as List<dynamic>? ?? const [])
        .map(
          (item) => StandalonePaperDraft.fromJson(
            (item as Map<dynamic, dynamic>).cast<String, dynamic>(),
          ),
        )
        .toList(growable: false);
  }

  Future<StandalonePaperDraft> reuseStandalonePaper({
    required String token,
    required String paperId,
    required String studentId,
    required DateTime expectedUpdatedAt,
  }) async {
    final json = await _requestJson(
      'POST',
      '/teacher/standalone-papers/$paperId/reuse',
      token: token,
      body: {
        'studentId': studentId,
        'expectedUpdatedAt': expectedUpdatedAt.toUtc().toIso8601String(),
      },
    );
    return StandalonePaperDraft.fromJson(
      (json['paper'] as Map<dynamic, dynamic>).cast<String, dynamic>(),
    );
  }

  Future<StandalonePaperDraft> assignStandalonePaperUnit({
    required String token,
    required String paperId,
    required String studentId,
    required String unitId,
    required String expectedUnitId,
  }) async {
    // WHY: Assignment is explicit and separate from editing published content.
    final json = await _requestJson(
      'PATCH',
      '/teacher/standalone-papers/$paperId/unit',
      token: token,
      body: {
        'studentId': studentId,
        'unitId': unitId,
        'expectedUnitId': expectedUnitId,
      },
    );
    return StandalonePaperDraft.fromJson(
      (json['paper'] as Map<dynamic, dynamic>).cast<String, dynamic>(),
    );
  }

  Future<List<StandalonePaperDraft>> fetchStandalonePapers({
    required String token,
    required String studentId,
    required String paperKind,
  }) async {
    final resolvedKind = paperKind.trim().toUpperCase();
    final json = await _requestJson(
      'GET',
      '/teacher/standalone-papers/$studentId?paperKind=$resolvedKind',
      token: token,
    );
    final papers = json['papers'] as List<dynamic>? ?? const [];

    return papers
        .map(
          (item) => StandalonePaperDraft.fromJson(
            (item as Map<dynamic, dynamic>).cast<String, dynamic>(),
          ),
        )
        .toList(growable: false);
  }

  Future<UploadedStandalonePaperDraft> uploadStandalonePaperSourceDraft({
    required String token,
    required String studentId,
    required String subjectId,
    required String paperKind,
    required String sessionType,
    required List<int> fileBytes,
    required String fileName,
    String title = '',
    String targetDate = '',
    String importKind = '',
  }) async {
    final request = http.MultipartRequest(
      'POST',
      Uri.parse('${ApiConfig.baseUrl}/teacher/standalone-papers/import'),
    );

    request.headers['Authorization'] = 'Bearer $token';
    request.fields['studentId'] = studentId.trim();
    request.fields['subjectId'] = subjectId.trim();
    request.fields['paperKind'] = paperKind.trim().toUpperCase();
    request.fields['sessionType'] = sessionType.trim().toLowerCase();
    if (title.trim().isNotEmpty) {
      request.fields['title'] = title.trim();
    }
    if (targetDate.trim().isNotEmpty) {
      request.fields['targetDate'] = targetDate.trim();
    }
    if (importKind.trim().isNotEmpty) {
      request.fields['importKind'] = importKind.trim().toUpperCase();
    }
    request.files.add(
      http.MultipartFile.fromBytes('sourceFile', fileBytes, filename: fileName),
    );

    final streamed = await request.send();
    final response = await http.Response.fromStream(streamed);
    final json = jsonDecode(response.body) as Map<String, dynamic>;

    if (response.statusCode >= 400) {
      throw FocusMissionApiException(
        (json['message'] ?? 'Standalone paper import failed.').toString(),
      );
    }

    return UploadedStandalonePaperDraft.fromJson(json);
  }

  Future<StandalonePaperDraft> createStandalonePaper({
    required String token,
    required String studentId,
    required String subjectId,
    required String paperKind,
    required String sessionType,
    required String title,
    required String teacherNote,
    required String sourceUnitText,
    required String sourceRawText,
    required String sourceFileName,
    required String sourceFileType,
    required String targetDate,
    required int durationMinutes,
    required List<StandalonePaperItem> items,
  }) async {
    final json = await _requestJson(
      'POST',
      '/teacher/standalone-papers',
      token: token,
      body: {
        'studentId': studentId,
        'subjectId': subjectId,
        'paperKind': paperKind.trim().toUpperCase(),
        'sessionType': sessionType.trim().toLowerCase(),
        'title': title,
        'teacherNote': teacherNote,
        'sourceUnitText': sourceUnitText,
        'sourceRawText': sourceRawText,
        'sourceFileName': sourceFileName,
        'sourceFileType': sourceFileType,
        'targetDate': targetDate,
        'durationMinutes': durationMinutes,
        'items': items.map((item) => item.toJson()).toList(growable: false),
      },
    );

    return StandalonePaperDraft.fromJson(
      (json['paper'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<StandalonePaperDraft> updateStandalonePaper({
    required String token,
    required String paperId,
    required String sessionType,
    required String title,
    required String teacherNote,
    required String sourceUnitText,
    required String sourceRawText,
    required String sourceFileName,
    required String sourceFileType,
    required String targetDate,
    required int durationMinutes,
    required List<StandalonePaperItem> items,
  }) async {
    final json = await _requestJson(
      'PATCH',
      '/teacher/standalone-papers/$paperId',
      token: token,
      body: {
        'title': title,
        'sessionType': sessionType.trim().toLowerCase(),
        'teacherNote': teacherNote,
        'sourceUnitText': sourceUnitText,
        'sourceRawText': sourceRawText,
        'sourceFileName': sourceFileName,
        'sourceFileType': sourceFileType,
        'targetDate': targetDate,
        'durationMinutes': durationMinutes,
        'items': items.map((item) => item.toJson()).toList(growable: false),
      },
    );

    return StandalonePaperDraft.fromJson(
      (json['paper'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<StandalonePaperDraft> setStandalonePaperExitAndResume({
    required String token,
    required String paperId,
    required bool allowExitAndResume,
  }) async {
    final json = await _requestJson(
      'PATCH',
      '/teacher/standalone-papers/$paperId',
      token: token,
      body: {'allowExitAndResume': allowExitAndResume},
    );
    return StandalonePaperDraft.fromJson(
      (json['paper'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<StandalonePaperDraft> updateStandalonePaperImage({
    required String token,
    required String paperId,
    required int itemIndex,
    required String imageDataUrl,
    required String imageDescription,
  }) async {
    final json = await _requestJson(
      'PATCH',
      '/teacher/standalone-papers/$paperId/items/$itemIndex/image',
      token: token,
      body: {
        'imageDataUrl': imageDataUrl,
        'imageDescription': imageDescription,
      },
    );
    return StandalonePaperDraft.fromJson(
      (json['paper'] as Map<dynamic, dynamic>).cast<String, dynamic>(),
    );
  }

  Future<void> deleteStandalonePaper({
    required String token,
    required String paperId,
  }) async {
    await _requestJson(
      'DELETE',
      '/teacher/standalone-papers/$paperId',
      token: token,
    );
  }

  Future<StandalonePaperDraft> publishStandalonePaper({
    required String token,
    required String paperId,
  }) async {
    final json = await _requestJson(
      'POST',
      '/teacher/standalone-papers/$paperId/publish',
      token: token,
    );
    return StandalonePaperDraft.fromJson(
      (json['paper'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<StandalonePaperDraft> unpublishStandalonePaper({
    required String token,
    required String paperId,
  }) async {
    final json = await _requestJson(
      'POST',
      '/teacher/standalone-papers/$paperId/unpublish',
      token: token,
    );
    return StandalonePaperDraft.fromJson(
      (json['paper'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<List<int>> downloadStandaloneStudentResult({
    required String token,
    required String studentId,
    required String paperId,
    required String sessionId,
    bool progress = false,
    bool blank = false,
  }) async {
    final response = await _client.get(
      Uri.parse(
        '${ApiConfig.baseUrl}/teacher/standalone-papers/$paperId/students/$studentId/${blank ? 'blank-worksheet.pdf' : 'attempts/$sessionId/${progress ? 'progress' : 'result'}.pdf'}',
      ),
      headers: {'Authorization': 'Bearer $token'},
    );
    if (response.statusCode != 200) {
      var message = 'Student result download failed. Please refresh and retry.';
      try {
        message = (jsonDecode(response.body)['message'] ?? message).toString();
      } catch (_) {}
      throw FocusMissionApiException(message);
    }
    // WHY: An error page must never be saved as a PDF.
    if (response.headers['content-type']?.split(';').first !=
            'application/pdf' ||
        response.bodyBytes.length < 5 ||
        ascii.decode(response.bodyBytes.take(5).toList(), allowInvalid: true) !=
            '%PDF-') {
      throw FocusMissionApiException(
        'The result PDF was incomplete. Please retry.',
      );
    }
    return response.bodyBytes;
  }

  Future<StandalonePaperSessionState?> fetchLatestStandalonePaperSession({
    required String token,
    required String paperId,
  }) async {
    final json = await _requestJson(
      'GET',
      '/teacher/standalone-papers/$paperId/session',
      token: token,
    );
    final session = json['session'];
    if (session is! Map<dynamic, dynamic>) {
      return null;
    }
    return StandalonePaperSessionState.fromJson(
      session.cast<String, dynamic>(),
    );
  }

  Future<void> reinstateStandalonePaper({
    required String token,
    required String paperId,
  }) async {
    await _requestJson(
      'POST',
      '/teacher/standalone-papers/$paperId/reinstate',
      token: token,
    );
  }

  Future<StandalonePaperSessionState> resetStandalonePaperSession({
    required String token,
    required String sessionId,
  }) async {
    final json = await _requestJson(
      'POST',
      '/teacher/standalone-paper-sessions/$sessionId/reset',
      token: token,
    );
    return StandalonePaperSessionState.fromJson(
      (json['session'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<StandalonePaperSessionState> scoreStandalonePaperSession({
    required String token,
    required String sessionId,
    required List<Map<String, dynamic>> reviews,
  }) async {
    final json = await _requestJson(
      'POST',
      '/teacher/standalone-paper-sessions/$sessionId/review',
      token: token,
      body: {'reviews': reviews},
    );
    return StandalonePaperSessionState.fromJson(
      (json['session'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<UploadedCriterionSourceDraft> uploadCriterionSourceDraft({
    required String token,
    required String criterionId,
    required List<int> fileBytes,
    required String fileName,
  }) async {
    final request = http.MultipartRequest(
      'POST',
      Uri.parse('${ApiConfig.baseUrl}/teacher/ai/extract-unit-source'),
    );

    request.headers['Authorization'] = 'Bearer $token';
    request.fields['criterionId'] = criterionId;
    request.files.add(
      http.MultipartFile.fromBytes('sourceFile', fileBytes, filename: fileName),
    );

    final streamed = await request.send();
    final response = await http.Response.fromStream(streamed);
    final json = jsonDecode(response.body) as Map<String, dynamic>;

    if (response.statusCode >= 400) {
      throw FocusMissionApiException(
        (json['message'] ?? 'Upload failed.').toString(),
      );
    }

    return UploadedCriterionSourceDraft.fromJson(
      (json['draft'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<CriterionAiDraft> generateCriterionLearningDraft({
    required String token,
    required String criterionId,
    required String unitText,
  }) async {
    final json = await _requestJson(
      'POST',
      '/teacher/ai/generate-learning-and-blocks',
      token: token,
      body: {'criterionId': criterionId, 'unitText': unitText},
    );

    return CriterionAiDraft.fromJson(
      (json['draft'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<CriterionAiDraft> approveCriterionLearningDraft({
    required String token,
    required CriterionAiDraft draft,
  }) async {
    final json = await _requestJson(
      'POST',
      '/teacher/approve-learning-and-blocks',
      token: token,
      body: {
        'criterionId': draft.criterion.id,
        'learningContent': {
          'title': draft.learningContent.title,
          'summary': draft.learningContent.summary,
          'sections': draft.learningContent.sections
              .map(
                (section) => {
                  'heading': section.heading,
                  'body': section.body,
                  'baseOrder': section.baseOrder,
                },
              )
              .toList(growable: false),
        },
        'learningCheckBlocks': draft.learningCheckBlocks
            .map(
              (block) => {
                'type': block.type,
                'phase': block.phase,
                'prompt': block.prompt,
                'options': block.options,
                'correctIndex': block.correctIndex,
                'generatedSentence': block.generatedSentence,
                'baseOrder': block.baseOrder,
                'isRequired': block.isRequired,
              },
            )
            .toList(growable: false),
        'essayBuilderBlocks': draft.essayBuilderBlocks
            .map(
              (block) => {
                'type': block.type,
                'phase': block.phase,
                'prompt': block.prompt,
                'options': block.options,
                'correctIndex': block.correctIndex,
                'generatedSentence': block.generatedSentence,
                'baseOrder': block.baseOrder,
                'isRequired': block.isRequired,
              },
            )
            .toList(growable: false),
      },
    );

    return CriterionAiDraft.fromJson(
      (json['draft'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<MissionPayload> generateTeacherMission({
    required String token,
    required String studentId,
    required String subjectId,
    required String sessionType,
    required String targetDate,
    required String title,
    required String unitText,
    String sourceRawText = '',
    String draftFormat = 'QUESTIONS',
    String essayMode = '',
    String missionDraftId = '',
    required String difficulty,
    required int questionCount,
    required int xpReward,
    List<String> taskCodes = const [],
    String sourceFileName = '',
    String sourceFileType = '',
  }) async {
    final json = await _requestJson(
      'POST',
      '/teacher/missions/generate',
      token: token,
      body: {
        'studentId': studentId,
        'subjectId': subjectId,
        'sessionType': sessionType,
        'targetDate': targetDate,
        'title': title,
        'unitText': unitText,
        'sourceRawText': sourceRawText,
        'draftFormat': draftFormat,
        if (essayMode.trim().isNotEmpty) 'essayMode': essayMode,
        if (missionDraftId.trim().isNotEmpty) 'missionDraftId': missionDraftId,
        'difficulty': difficulty,
        'questionCount': questionCount,
        'xpReward': xpReward,
        'taskCodes': taskCodes,
        'sourceFileName': sourceFileName,
        'sourceFileType': sourceFileType,
      },
    );

    return MissionPayload.fromJson(
      (json['mission'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<MissionPayload> previewTeacherMission({
    required String token,
    required String studentId,
    required String subjectId,
    required String sessionType,
    required String targetDate,
    required String title,
    required String unitText,
    String sourceRawText = '',
    String draftFormat = 'QUESTIONS',
    String essayMode = '',
    String missionDraftId = '',
    required String difficulty,
    required int questionCount,
    required int xpReward,
    List<String> taskCodes = const [],
    String sourceFileName = '',
    String sourceFileType = '',
  }) async {
    final json = await _requestJson(
      'POST',
      '/teacher/missions/preview',
      token: token,
      body: {
        'studentId': studentId,
        'subjectId': subjectId,
        'sessionType': sessionType,
        'targetDate': targetDate,
        'title': title,
        'unitText': unitText,
        'sourceRawText': sourceRawText,
        'draftFormat': draftFormat,
        if (essayMode.trim().isNotEmpty) 'essayMode': essayMode,
        if (missionDraftId.trim().isNotEmpty) 'missionDraftId': missionDraftId,
        'difficulty': difficulty,
        'questionCount': questionCount,
        'xpReward': xpReward,
        'taskCodes': taskCodes,
        'sourceFileName': sourceFileName,
        'sourceFileType': sourceFileType,
      },
    );

    return MissionPayload.fromJson(
      (json['mission'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<MissionPayload> updateTeacherMission({
    required String token,
    required String missionId,
    String? sessionType,
    String? targetDate,
    required String title,
    required String teacherNote,
    required String sourceUnitText,
    String sourceRawText = '',
    required String difficulty,
    required int xpReward,
    List<String> taskCodes = const [],
    required List<MissionQuestion> questions,
    String? draftFormat,
    String? essayMode,
    Map<String, dynamic>? draftJson,
    String sourceFileName = '',
    String sourceFileType = '',
    String status = 'draft',
  }) async {
    final json = await _requestJson(
      'PATCH',
      '/teacher/missions/$missionId',
      token: token,
      body: {
        ...?sessionType == null ? null : {'sessionType': sessionType},
        ...?targetDate == null ? null : {'targetDate': targetDate},
        'title': title,
        'teacherNote': teacherNote,
        'sourceUnitText': sourceUnitText,
        'sourceRawText': sourceRawText,
        'difficulty': difficulty,
        'xpReward': xpReward,
        'taskCodes': taskCodes,
        'sourceFileName': sourceFileName,
        'sourceFileType': sourceFileType,
        ...?draftFormat == null ? null : {'draftFormat': draftFormat},
        ...?essayMode == null ? null : {'essayMode': essayMode},
        ...?draftJson == null ? null : {'draftJson': draftJson},
        'status': status,
        'questions': questions
            .map(
              (question) => {
                'id': question.id,
                'answerMode': question.answerMode,
                'prompt': question.prompt,
                'imageDataUrl': question.imageDataUrl,
                'imageDescription': question.imageDescription,
                'learningText': question.learningText,
                'learningVideoUrl': question.learningVideoUrl,
                'learningVideoPlacement': question.learningVideoPlacement,
                'options': question.options,
                'correctIndex': question.correctIndex,
                'explanation': question.explanation,
                'expectedAnswer': question.expectedAnswer,
                'minWordCount': question.minWordCount,
                'allowStudentUpload': question.allowStudentUpload,
              },
            )
            .toList(growable: false),
      },
    );

    return MissionPayload.fromJson(
      (json['mission'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<MissionPayload> updateTeacherMissionStatus({
    required String token,
    required String missionId,
    required String status,
  }) async {
    final json = await _requestJson(
      'PATCH',
      '/teacher/missions/$missionId',
      token: token,
      body: {'status': status},
    );

    return MissionPayload.fromJson(
      (json['mission'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<void> deleteTeacherMission({
    required String token,
    required String studentId,
    required String missionId,
  }) async {
    final encodedStudentId = Uri.encodeQueryComponent(studentId.trim());
    await _requestJson(
      'DELETE',
      '/teacher/missions/$missionId?studentId=$encodedStudentId',
      token: token,
    );
  }

  Future<void> archiveTeacherMission({
    required String token,
    required String studentId,
    required String missionId,
  }) async {
    await _requestJson(
      'POST',
      '/teacher/missions/$missionId/archive',
      token: token,
      body: {'studentId': studentId},
    );
  }

  Future<MissionPayload> reextractTeacherMissionSource({
    required String token,
    required String missionId,
  }) async {
    final json = await _requestJson(
      'POST',
      '/teacher/missions/$missionId/reextract-source',
      token: token,
    );

    return MissionPayload.fromJson(
      (json['mission'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<ResultPackageData> getTeacherResultPackage({
    required String token,
    required String resultPackageId,
  }) async {
    final json = await _requestJson(
      'GET',
      '/teacher/results/$resultPackageId',
      token: token,
    );

    return ResultPackageData.fromJson(
      (json['resultPackage'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<ResultRedoOutcome> createTeacherResultRedo({
    required String token,
    required String resultPackageId,
  }) async {
    final json = await _requestJson(
      'POST',
      '/teacher/results/$resultPackageId/redo',
      token: token,
    );
    return ResultRedoOutcome.fromJson(
      (json['redo'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<EvidenceMovePreview> previewTeacherResultMove({
    required String token,
    required String resultPackageId,
    required String targetTaskCode,
  }) async {
    final json = await _requestJson(
      'POST',
      '/teacher/results/$resultPackageId/move-preview',
      token: token,
      body: {'targetTaskCode': targetTaskCode},
    );
    return EvidenceMovePreview.fromJson(
      (json['preview'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<void> moveTeacherResultEvidence({
    required String token,
    required String resultPackageId,
    required String targetTaskCode,
    required bool replaceTargetEvidence,
  }) async {
    await _requestJson(
      'POST',
      '/teacher/results/$resultPackageId/move-task-focus',
      token: token,
      body: {
        'targetTaskCode': targetTaskCode,
        'replaceTargetEvidence': replaceTargetEvidence,
      },
    );
  }

  Future<CriterionReportNavigation> fetchReportNavigation({
    required String token,
    required String studentId,
    required String subjectId,
  }) async {
    final json = await _requestJson(
      'GET',
      '/teacher/students/$studentId/subjects/$subjectId/report-navigation',
      token: token,
    );
    return CriterionReportNavigation.fromJson(json);
  }

  Future<CriterionReportNavigation> saveReportUnitNumber({
    required String token,
    required String studentId,
    required String subjectId,
    required int unitNumber,
    bool assignUnassigned = false,
  }) async {
    final json = await _requestJson(
      'POST',
      '/teacher/students/$studentId/subjects/$subjectId/report-units',
      token: token,
      body: {'unitNumber': unitNumber, 'assignUnassigned': assignUnassigned},
    );
    return CriterionReportNavigation.fromJson(json);
  }

  Future<CriterionDraftReportData> fetchCriterionDraftReport({
    required String token,
    required String studentId,
    required String subjectId,
    required String taskCode,
    String unitId = '',
  }) async {
    final json = await _requestJson(
      'GET',
      '/teacher/students/$studentId/subjects/$subjectId/task-focus/$taskCode/draft-report?unitId=${Uri.encodeQueryComponent(unitId.isEmpty ? 'unassigned' : unitId)}',
      token: token,
    );
    return CriterionDraftReportData.fromJson(
      (json['report'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<CriterionDraftReportData> saveCriterionDraftReport({
    required String token,
    required String studentId,
    required String subjectId,
    required String taskCode,
    String unitId = '',
    required String criterionWording,
    required String essayTeacherComment,
    required String essayNextTime,
    required List<Map<String, dynamic>> theoryQuestionComments,
  }) async {
    final json = await _requestJson(
      'PUT',
      '/teacher/students/$studentId/subjects/$subjectId/task-focus/$taskCode/draft-report?unitId=${Uri.encodeQueryComponent(unitId.isEmpty ? 'unassigned' : unitId)}',
      token: token,
      body: {
        'criterionWording': criterionWording,
        'essayTeacherComment': essayTeacherComment,
        'essayNextTime': essayNextTime,
        'theoryQuestionComments': theoryQuestionComments,
      },
    );
    return CriterionDraftReportData.fromJson(
      (json['report'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<List<int>> exportStudentTeacherPdf({
    required String token,
    required String studentId,
  }) async {
    final response = await _client.get(
      Uri.parse(
        '${ApiConfig.baseUrl}/teacher/students/${Uri.encodeComponent(studentId)}/teacher-copy.pdf',
      ),
      headers: {'Authorization': 'Bearer $token'},
    );
    if (response.statusCode != 200) {
      var message = 'The teacher PDF could not be prepared. Please retry.';
      try {
        final decoded = jsonDecode(response.body) as Map<String, dynamic>;
        message = (decoded['message'] ?? message).toString();
      } catch (_) {
        // WHY: Proxy errors should not hide the retry action behind JSON errors.
      }
      throw FocusMissionApiException(message);
    }
    // WHY: Never save an error page as a teacher's qualification report.
    if (response.headers['content-type']?.split(';').first.trim() !=
            'application/pdf' ||
        response.bodyBytes.length < 5 ||
        ascii.decode(response.bodyBytes.take(5).toList(), allowInvalid: true) !=
            '%PDF-') {
      throw const FocusMissionApiException(
        'The teacher PDF was incomplete. Please retry.',
      );
    }
    return response.bodyBytes;
  }

  Future<List<SchoolReportingCalendar>> fetchTeacherReportingCalendars({
    required String token,
  }) async {
    final json = await _requestJson(
      'GET',
      '/teacher/school-reporting-calendars',
      token: token,
    );
    return (json['calendars'] as List)
        .map(
          (item) => SchoolReportingCalendar.fromJson(
            Map<String, dynamic>.from(item as Map),
          ),
        )
        .toList();
  }

  Future<List<SchoolReportingCalendar>> fetchSchoolReportingCalendars({
    required String token,
  }) async {
    final json = await _requestJson(
      'GET',
      '/management/school-reporting-calendars',
      token: token,
    );
    return (json['calendars'] as List)
        .map(
          (item) => SchoolReportingCalendar.fromJson(
            Map<String, dynamic>.from(item as Map),
          ),
        )
        .toList();
  }

  Future<List<SchoolReportingCalendar>> saveSchoolReportingCalendar({
    required String token,
    required String academicYear,
    required int expectedRevision,
    required List<SchoolHalfTerm> halfTerms,
  }) async {
    final json = await _requestJson(
      'PUT',
      '/management/school-reporting-calendars/${Uri.encodeComponent(academicYear)}',
      token: token,
      body: {
        'expectedRevision': expectedRevision,
        'halfTerms': halfTerms.map((item) => item.toJson()).toList(),
      },
    );
    return (json['calendars'] as List)
        .map(
          (item) => SchoolReportingCalendar.fromJson(
            Map<String, dynamic>.from(item as Map),
          ),
        )
        .toList();
  }

  Future<MarkedWorkExportOptions> fetchMarkedWorkExportOptions({
    required String token,
    required String studentId,
  }) async {
    return MarkedWorkExportOptions.fromJson(
      await _requestJson(
        'GET',
        '/teacher/students/${Uri.encodeComponent(studentId)}/marked-work-options',
        token: token,
      ),
    );
  }

  Future<TaskFocusArchiveDownload> exportMarkedStudentWorkArchive({
    required String token,
    required String studentId,
    required String unitId,
    required String academicYear,
    required String halfTerm,
    required int calendarRevision,
  }) async {
    final query = Uri(
      queryParameters: {
        'unitId': unitId,
        'academicYear': academicYear,
        'halfTerm': halfTerm,
        'calendarRevision': '$calendarRevision',
      },
    ).query;
    final response = await _client.get(
      Uri.parse(
        '${ApiConfig.baseUrl}/teacher/students/${Uri.encodeComponent(studentId)}/marked-task-focus-work.zip?$query',
      ),
      headers: {'Authorization': 'Bearer $token'},
    );
    if (response.statusCode != 200) {
      var message =
          'The Task Focus report could not be prepared. Please retry.';
      try {
        message =
            (jsonDecode(response.body) as Map<String, dynamic>)['message']
                ?.toString() ??
            message;
      } catch (_) {
        /* Proxy errors may not be JSON. */
      }
      throw FocusMissionApiException(message);
    }
    // WHY: The server owns the actual download date and unit/half-term filename.
    // Refuse a missing header or invalid bytes instead of saving a guessed ZIP.
    String? fileName;
    try {
      final encoded = RegExp(
        r"filename\*=UTF-8''([^;]+)",
        caseSensitive: false,
      ).firstMatch(response.headers['content-disposition'] ?? '')?.group(1);
      if (encoded != null) fileName = Uri.decodeComponent(encoded);
    } catch (_) {
      /* An invalid header must not become a local path. */
    }
    if (response.headers['content-type']?.split(';').first.trim() !=
            'application/zip' ||
        response.bodyBytes.length < 4 ||
        response.bodyBytes[0] != 0x50 ||
        response.bodyBytes[1] != 0x4b ||
        response.bodyBytes[2] != 3 ||
        response.bodyBytes[3] != 4 ||
        fileName == null ||
        !fileName.endsWith('.zip') ||
        RegExp(r'[\\/\x00-\x1f\x7f]').hasMatch(fileName)) {
      throw const FocusMissionApiException(
        'The Task Focus ZIP was incomplete. Please retry.',
      );
    }
    return TaskFocusArchiveDownload(
      bytes: response.bodyBytes,
      fileName: fileName,
    );
  }

  Future<List<int>> exportStudentWorkArchive({
    required String token,
    required String studentId,
  }) async {
    final response = await _client.get(
      Uri.parse(
        '${ApiConfig.baseUrl}/teacher/students/${Uri.encodeComponent(studentId)}/task-focus-work.zip',
      ),
      headers: {'Authorization': 'Bearer $token'},
    );
    if (response.statusCode != 200) {
      var message = 'The PDF ZIP could not be prepared. Please retry.';
      try {
        final decoded = jsonDecode(response.body) as Map<String, dynamic>;
        message = (decoded['message'] ?? message).toString();
      } catch (_) {
        // WHY: A non-JSON proxy failure must still produce a useful message.
      }
      throw FocusMissionApiException(message);
    }
    // WHY: Never save an error page under the name of a qualification archive.
    if (response.headers['content-type']?.split(';').first.trim() !=
            'application/zip' ||
        response.bodyBytes.length < 4 ||
        response.bodyBytes[0] != 0x50 ||
        response.bodyBytes[1] != 0x4b) {
      throw const FocusMissionApiException(
        'The PDF ZIP was incomplete. Please retry.',
      );
    }
    return response.bodyBytes;
  }

  Future<List<int>> exportStudentPowerpoint({
    required String token,
    required String studentId,
  }) => _downloadPowerpoint(
    token: token,
    path:
        '/teacher/students/${Uri.encodeComponent(studentId)}/consolidation.pptx',
  );

  Future<List<int>> exportCriterionStudentPowerpoint({
    required String token,
    required String studentId,
    required String subjectId,
    required String taskCode,
    String? unitId,
  }) {
    final query = unitId == null
        ? ''
        : '?${Uri(queryParameters: {'unitId': unitId.isEmpty ? 'unassigned' : unitId}).query}';
    return _downloadPowerpoint(
      token: token,
      path:
          '/teacher/students/${Uri.encodeComponent(studentId)}/subjects/${Uri.encodeComponent(subjectId)}/task-focus/${Uri.encodeComponent(taskCode)}/student-copy.pptx$query',
    );
  }

  Future<List<int>> exportOwnStudentPowerpoint({
    required String token,
    required String resultPackageId,
  }) => _downloadPowerpoint(
    token: token,
    path:
        '/student/results/${Uri.encodeComponent(resultPackageId)}/student-copy.pptx',
  );

  Future<List<int>> _downloadPowerpoint({
    required String token,
    required String path,
  }) async {
    final response = await _client.get(
      Uri.parse('${ApiConfig.baseUrl}$path'),
      headers: {'Authorization': 'Bearer $token'},
    );
    if (response.statusCode != 200) {
      var message = 'PowerPoint download could not be prepared. Please retry.';
      try {
        final decoded = jsonDecode(response.body) as Map<String, dynamic>;
        message = (decoded['message'] ?? message).toString();
      } catch (_) {
        // WHY: Proxy failures may return HTML; preserve a useful retry message.
      }
      throw FocusMissionApiException(message);
    }
    // WHY: Never save an HTML/JSON proxy response with a misleading .pptx name.
    if (response.headers['content-type']?.split(';').first.trim() !=
            'application/vnd.openxmlformats-officedocument.presentationml.presentation' ||
        response.bodyBytes.length < 4 ||
        response.bodyBytes[0] != 0x50 ||
        response.bodyBytes[1] != 0x4b) {
      throw FocusMissionApiException(
        'The PowerPoint file was incomplete. Please retry.',
      );
    }
    return response.bodyBytes;
  }

  Future<List<int>> exportCriterionDraftReportPdf({
    required String token,
    required String studentId,
    required String subjectId,
    required String taskCode,
    String unitId = '',
    required String copy,
  }) async {
    final baseUri = Uri.parse(
      '${ApiConfig.baseUrl}/teacher/students/$studentId/subjects/$subjectId/task-focus/$taskCode/draft-report.pdf',
    );
    final uri = baseUri.replace(
      queryParameters: {
        'copy': copy,
        'unitId': unitId.isEmpty ? 'unassigned' : unitId,
      },
    );
    final response = await _client.get(
      uri,
      headers: {'Authorization': 'Bearer $token'},
    );
    if (response.statusCode >= 400) {
      String message = 'Report PDF export failed.';
      try {
        final decoded = jsonDecode(response.body) as Map<String, dynamic>;
        message = (decoded['message'] ?? message).toString();
      } catch (_) {
        // WHY: A binary/error proxy response may not be JSON; keep the calm
        // stable fallback instead of hiding the original HTTP failure.
      }
      throw FocusMissionApiException(message);
    }
    return response.bodyBytes;
  }

  Future<ResultPackageData> createTeacherManualResultPackage({
    required String token,
    required String missionId,
    required List<int> fileBytes,
    required String fileName,
  }) async {
    final request = http.MultipartRequest(
      'POST',
      Uri.parse(
        '${ApiConfig.baseUrl}/teacher/missions/$missionId/manual-result',
      ),
    );

    request.headers['Authorization'] = 'Bearer $token';
    request.files.add(
      http.MultipartFile.fromBytes('resultFile', fileBytes, filename: fileName),
    );

    final streamed = await request.send();
    final response = await http.Response.fromStream(streamed);
    final json = jsonDecode(response.body) as Map<String, dynamic>;

    if (response.statusCode >= 400) {
      throw FocusMissionApiException(
        (json['message'] ?? 'Manual result upload failed.').toString(),
      );
    }

    return ResultPackageData.fromJson(
      (json['resultPackage'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<ResultPackageData> createTeacherPaperResultPackage({
    required String token,
    required String studentId,
    required String subjectId,
    required String sessionType,
    required String targetDate,
    required List<int> fileBytes,
    required String fileName,
  }) async {
    final request = http.MultipartRequest(
      'POST',
      Uri.parse('${ApiConfig.baseUrl}/teacher/results/manual-upload'),
    );

    request.headers['Authorization'] = 'Bearer $token';
    request.fields['studentId'] = studentId;
    request.fields['subjectId'] = subjectId;
    request.fields['sessionType'] = sessionType;
    request.fields['targetDate'] = targetDate;
    request.files.add(
      http.MultipartFile.fromBytes('resultFile', fileBytes, filename: fileName),
    );

    final streamed = await request.send();
    final response = await http.Response.fromStream(streamed);
    final json = jsonDecode(response.body) as Map<String, dynamic>;

    if (response.statusCode >= 400) {
      throw FocusMissionApiException(
        (json['message'] ?? 'Manual result upload failed.').toString(),
      );
    }

    return ResultPackageData.fromJson(
      (json['resultPackage'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<ResultPackageData> createTeacherLessonManualResultPackage({
    required String token,
    required String studentId,
    required String subjectId,
    required String sessionType,
    required String targetDate,
    required List<int> fileBytes,
    required String fileName,
  }) {
    return createTeacherPaperResultPackage(
      token: token,
      studentId: studentId,
      subjectId: subjectId,
      sessionType: sessionType,
      targetDate: targetDate,
      fileBytes: fileBytes,
      fileName: fileName,
    );
  }

  Future<ResultPackageData> scoreTeacherTheoryResultPackage({
    required String token,
    required String resultPackageId,
    required List<Map<String, dynamic>> questions,
  }) async {
    final json = await _requestJson(
      'POST',
      '/teacher/results/$resultPackageId/score-theory',
      token: token,
      body: {'questions': questions},
    );

    return ResultPackageData.fromJson(
      (json['resultPackage'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<ResultPackageData> scoreTeacherManualResultPackage({
    required String token,
    required String resultPackageId,
    required int scoreCorrect,
    required int scoreTotal,
    String teacherFeedback = '',
  }) async {
    final json = await _requestJson(
      'POST',
      '/teacher/results/$resultPackageId/score-manual',
      token: token,
      body: {
        'scoreCorrect': scoreCorrect,
        'scoreTotal': scoreTotal,
        'teacherFeedback': teacherFeedback,
      },
    );

    return ResultPackageData.fromJson(
      (json['resultPackage'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<ResultPackageData> getManagementResultPackage({
    required String token,
    required String resultPackageId,
  }) async {
    final json = await _requestJson(
      'GET',
      '/management/results/$resultPackageId',
      token: token,
    );

    return ResultPackageData.fromJson(
      (json['resultPackage'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<ResultSendLog> sendTeacherResultPackage({
    required String token,
    required String resultPackageId,
    required List<String> recipients,
    required bool sendInApp,
    required bool sendEmail,
    String screenshotUrl = '',
  }) async {
    final json = await _requestJson(
      'POST',
      '/teacher/results/$resultPackageId/send',
      token: token,
      body: {
        'recipients': recipients,
        'channels': {'inApp': sendInApp, 'email': sendEmail},
        if (screenshotUrl.trim().isNotEmpty) 'screenshotUrl': screenshotUrl,
      },
    );

    return ResultSendLog.fromJson(
      (json['sendLog'] as Map<dynamic, dynamic>? ?? const {})
          .cast<String, dynamic>(),
    );
  }

  Future<ResultScreenshotUploadData> uploadTeacherResultScreenshot({
    required String token,
    required String resultPackageId,
    required List<int> fileBytes,
    String fileName = 'result-report.png',
  }) async {
    final request = http.MultipartRequest(
      'POST',
      Uri.parse(
        '${ApiConfig.baseUrl}/teacher/results/$resultPackageId/screenshot',
      ),
    );

    request.headers['Authorization'] = 'Bearer $token';
    request.files.add(
      http.MultipartFile.fromBytes(
        'screenshotFile',
        fileBytes,
        filename: fileName,
      ),
    );

    final streamed = await request.send();
    final response = await http.Response.fromStream(streamed);
    final json = jsonDecode(response.body) as Map<String, dynamic>;

    if (response.statusCode >= 400) {
      throw FocusMissionApiException(
        (json['message'] ?? 'Screenshot upload failed.').toString(),
      );
    }

    final screenshot =
        (json['screenshot'] as Map<dynamic, dynamic>? ?? const {})
            .cast<String, dynamic>();
    return ResultScreenshotUploadData.fromJson(screenshot);
  }

  String resolveApiUrl(String relativePath) {
    final rawPath = relativePath.trim();
    if (rawPath.isEmpty) {
      return '';
    }
    if (rawPath.startsWith('http://') || rawPath.startsWith('https://')) {
      return rawPath;
    }

    final baseUri = Uri.parse(ApiConfig.baseUrl);
    return Uri(
      scheme: baseUri.scheme,
      host: baseUri.host,
      port: baseUri.hasPort ? baseUri.port : null,
      path: rawPath,
    ).toString();
  }

  Future<CompleteMissionResult> completeStudentMission({
    required String token,
    required String studentId,
    required String subjectId,
    required String sessionType,
    String? missionId,
    required int focusScore,
    int? correctAnswers,
    required int completedQuestions,
    required String behaviourStatus,
    required String notes,
    String? startTime,
    String? submitTime,
    Map<String, dynamic>? resultEvidence,
    int xpAwarded = 20,
  }) async {
    final json = await _requestJson(
      'POST',
      '/student/session/complete',
      token: token,
      body: {
        'studentId': studentId,
        'subjectId': subjectId,
        'sessionType': sessionType,
        if (missionId != null && missionId.isNotEmpty) 'missionId': missionId,
        'focusScore': focusScore,
        ...?correctAnswers == null ? null : {'correctAnswers': correctAnswers},
        'completedQuestions': completedQuestions,
        'behaviourStatus': behaviourStatus,
        'notes': notes,
        ...?startTime == null ? null : {'startTime': startTime},
        ...?submitTime == null ? null : {'submitTime': submitTime},
        ...?resultEvidence == null ? null : {'resultEvidence': resultEvidence},
        'xpAwarded': xpAwarded,
      },
    );

    return CompleteMissionResult.fromJson(json);
  }

  Future<Map<String, dynamic>> _requestJson(
    String method,
    String path, {
    String? token,
    String? gateToken,
    Map<String, dynamic>? body,
  }) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}$path');
    final headers = <String, String>{
      'Content-Type': 'application/json',
      if (method == 'POST')
        'Idempotency-Key': List.generate(
          24,
          (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
        ).join(),
      if (token != null) 'Authorization': 'Bearer $token',
      'X-School-Access-Token': ?gateToken,
    };

    late final http.Response response;

    switch (method) {
      case 'GET':
        response = await _client.get(uri, headers: headers);
      case 'POST':
        response = await _client.post(
          uri,
          headers: headers,
          body: jsonEncode(body ?? const {}),
        );
      case 'PATCH':
        response = await _client.patch(
          uri,
          headers: headers,
          body: jsonEncode(body ?? const {}),
        );
      case 'PUT':
        // WHY: Timetable save flows use PUT endpoints, so the shared API client
        // must support full JSON PUT requests on Flutter web and native.
        response = await _client.put(
          uri,
          headers: headers,
          body: jsonEncode(body ?? const {}),
        );
      case 'DELETE':
        response = await _client.delete(uri, headers: headers);
      default:
        throw UnsupportedError('Unsupported method: $method');
    }

    final json = jsonDecode(response.body) as Map<String, dynamic>;

    if (response.statusCode >= 400) {
      throw FocusMissionApiException(
        (json['message'] ?? 'Request failed.').toString(),
      );
    }

    return json;
  }

  Future<List<dynamic>> _requestList(
    String method,
    String path, {
    String? token,
  }) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}$path');
    final headers = <String, String>{
      'Content-Type': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    };

    late final http.Response response;

    switch (method) {
      case 'GET':
        response = await _client.get(uri, headers: headers);
      default:
        throw UnsupportedError('Unsupported method: $method');
    }

    final decoded = jsonDecode(response.body);

    if (response.statusCode >= 400) {
      if (decoded is Map<String, dynamic>) {
        throw FocusMissionApiException(
          (decoded['message'] ?? 'Request failed.').toString(),
        );
      }
      throw const FocusMissionApiException('Request failed.');
    }

    if (decoded is! List<dynamic>) {
      throw const FocusMissionApiException('Unexpected list response.');
    }

    return decoded;
  }

  String _buildDateRangeQuery({String? from, String? to}) {
    final params = <String, String>{
      if (from != null && from.trim().isNotEmpty) 'from': from.trim(),
      if (to != null && to.trim().isNotEmpty) 'to': to.trim(),
    };
    if (params.isEmpty) {
      return '';
    }
    return '?${Uri(queryParameters: params).query}';
  }

  bool _isMissingTeacherStudentResultsRoute(FocusMissionApiException error) {
    final message = error.message;
    return message.contains('Route not found: GET') &&
        message.contains('/teacher/students/') &&
        message.contains('/results');
  }

  String _authRoleValue(UserRole role) {
    switch (role) {
      case UserRole.student:
        return 'student';
      case UserRole.teacher:
        return 'teacher';
      case UserRole.mentor:
        return 'mentor';
      case UserRole.management:
        return 'management';
    }
  }
}

class FocusMissionApiException implements Exception {
  const FocusMissionApiException(this.message);

  final String message;

  @override
  String toString() => message;
}
