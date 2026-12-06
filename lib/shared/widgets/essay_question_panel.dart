/**
 * WHAT: Shows the exact criterion LO as the essay question, with teacher support.
 * WHY: Teacher preview and student writing must share the same question without
 * exposing report comments or replacing the student's saved writing.
 * HOW: Read authorized essay context separately from work drafts; show explicit
 * missing/error states and only allow normal web learning links.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/focus_mission_api.dart';
import '../models/focus_mission_models.dart';
import 'soft_panel.dart';

Uri? essayLearningUri(String value) {
  final uri = Uri.tryParse(value.trim());
  return value.length <= 2048 &&
          uri != null &&
          const {'http', 'https'}.contains(uri.scheme) &&
          uri.host.isNotEmpty &&
          uri.userInfo.isEmpty
      ? uri
      : null;
}

class EssayQuestionPanel extends StatefulWidget {
  const EssayQuestionPanel({
    super.key,
    required this.api,
    required this.token,
    required this.missionId,
    required this.taskCodes,
    this.asTeacher = false,
    this.learningResourceUrl,
  });

  final FocusMissionApi api;
  final String token;
  final String missionId;
  final List<String> taskCodes;
  final bool asTeacher;
  final String? learningResourceUrl;

  @override
  State<EssayQuestionPanel> createState() => _EssayQuestionPanelState();
}

class _EssayQuestionPanelState extends State<EssayQuestionPanel> {
  EssayContextData? _data;
  bool _failed = false;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant EssayQuestionPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.missionId != widget.missionId ||
        oldWidget.token != widget.token ||
        oldWidget.asTeacher != widget.asTeacher ||
        oldWidget.taskCodes.join(',') != widget.taskCodes.join(',')) {
      _data = null;
      _failed = false;
      _load();
    }
  }

  Future<void> _load() async {
    final request = ++_request;
    try {
      final data = await widget.api.fetchEssayContext(
        token: widget.token,
        missionId: widget.missionId,
        asTeacher: widget.asTeacher,
        taskCodes: widget.taskCodes,
      );
      if (mounted && request == _request) {
        setState(() {
          _data = data;
          _failed = false;
        });
      }
    } catch (_) {
      // WHY: A context retry must never clear or block the learner's work draft.
      if (mounted && request == _request) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final outcomes = _data?.learningOutcomes ?? const <EssayLearningOutcome>[];
    final uri = essayLearningUri(
      widget.learningResourceUrl ?? _data?.learningResourceUrl ?? '',
    );
    return SoftPanel(
      colors: const [Colors.white, Color(0xFFF0F6FF)],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Essay question · Learning objective',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              color: LearningColors.ink(context),
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 10),
          if (_failed) ...[
            const Text('The learning objective could not be loaded.'),
            TextButton.icon(
              onPressed: _load,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Retry question'),
            ),
          ] else if (_data == null)
            const Text('Loading learning objective…')
          else if (outcomes.isEmpty)
            const Text(
              'Learning objective not supplied yet. Your teacher can add it in the Task Focus report.',
            )
          else
            for (final outcome in outcomes)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  '${outcome.taskCode} · ${outcome.available ? outcome.text : 'Learning objective not supplied yet.'}',
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    color: LearningColors.ink(context),
                    fontWeight: FontWeight.w800,
                    height: 1.45,
                  ),
                ),
              ),
          if (uri != null)
            TextButton.icon(
              onPressed: () async {
                try {
                  final opened = await launchUrl(
                    uri,
                    webOnlyWindowName: '_blank',
                  );
                  if (!opened) throw StateError('Link unavailable');
                } catch (_) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Could not open the learning link. Please try again.',
                        ),
                      ),
                    );
                  }
                }
              },
              icon: const Icon(Icons.open_in_new_rounded),
              label: const Text('Open teacher learning link'),
            ),
        ],
      ),
    );
  }
}
