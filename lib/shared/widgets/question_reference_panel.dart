/**
 * WHAT: Adds named references to one Essay or Theory question.
 * WHY: Learners and teachers need a small optional source control that preserves
 * the answer, primary learning action, and server-owned submission boundary.
 * HOW: Load/save through FocusMissionApi, display attributed clickable links,
 * and let the server decide editability and ownership for every mutation.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/utils/focus_mission_api.dart';
import '../models/focus_mission_models.dart';

Uri? referenceUri(String value) {
  final text = value.trim();
  final uri = Uri.tryParse(text);
  return text.length <= 2048 &&
          uri != null &&
          const {'http', 'https'}.contains(uri.scheme) &&
          uri.host.isNotEmpty &&
          uri.userInfo.isEmpty &&
          !RegExp(r'[\x00-\x20\x7f]').hasMatch(text)
      ? uri
      : null;
}

class QuestionReferencePanel extends StatefulWidget {
  const QuestionReferencePanel({
    super.key,
    required this.api,
    required this.token,
    required this.missionId,
    required this.questionIndex,
    required this.actorId,
    this.asTeacher = false,
    this.allowEdit = true,
  });
  final FocusMissionApi api;
  final String token, missionId, actorId;
  final int questionIndex;
  final bool asTeacher, allowEdit;
  @override
  State<QuestionReferencePanel> createState() => _QuestionReferencePanelState();
}

class _QuestionReferencePanelState extends State<QuestionReferencePanel> {
  QuestionReferencesData? _data;
  bool _busy = false;
  String _error = '';
  int _request = 0;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant QuestionReferencePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.missionId != widget.missionId ||
        oldWidget.questionIndex != widget.questionIndex ||
        oldWidget.token != widget.token ||
        oldWidget.asTeacher != widget.asTeacher) {
      _data = null;
      _load();
    }
  }

  Future<void> _load() async {
    final request = ++_request;
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      final data = await widget.api.fetchQuestionReferences(
        token: widget.token,
        missionId: widget.missionId,
        questionIndex: widget.questionIndex,
        asTeacher: widget.asTeacher,
      );
      // WHY: A slow response from the previous question must not replace this one's links.
      if (mounted && request == _request) setState(() => _data = data);
    } catch (_) {
      if (mounted && request == _request) {
        setState(() => _error = 'References could not load.');
      }
    } finally {
      if (mounted && request == _request) setState(() => _busy = false);
    }
  }

  Future<void> _add() async {
    final request = _request;
    // WHY: A dialog opened on one question must save to that question even if
    // its parent navigates while the dialog is still visible.
    final api = widget.api;
    final token = widget.token;
    final missionId = widget.missionId;
    final questionIndex = widget.questionIndex;
    final asTeacher = widget.asTeacher;
    await showDialog<void>(
      context: context,
      builder: (_) => _ReferenceDialog(
        onSave: (name, url) async {
          final data = await api.addQuestionReference(
            token: token,
            missionId: missionId,
            questionIndex: questionIndex,
            asTeacher: asTeacher,
            name: name,
            url: url,
          );
          if (mounted && request == _request) {
            setState(() {
              _data = data;
              _error = '';
            });
          }
        },
      ),
    );
  }

  Future<void> _remove(QuestionReferenceData reference) async {
    final request = _request;
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      final data = await widget.api.removeQuestionReference(
        token: widget.token,
        missionId: widget.missionId,
        questionIndex: widget.questionIndex,
        asTeacher: widget.asTeacher,
        referenceId: reference.id,
      );
      if (mounted && request == _request) setState(() => _data = data);
    } catch (_) {
      if (mounted && request == _request) {
        setState(
          () =>
              _error = 'Reference could not be removed. Reload and try again.',
        );
      }
    } finally {
      if (mounted && request == _request) setState(() => _busy = false);
    }
  }

  Future<void> _open(QuestionReferenceData reference) async {
    final uri = referenceUri(reference.url);
    try {
      if (uri != null &&
          await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        return;
      }
    } catch (_) {
      /* Show a local, retryable message; do not alter saved links. */
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This reference could not open.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final editable = widget.allowEdit && _data?.editable == true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final ref in _data?.references ?? const <QuestionReferenceData>[])
          Row(
            children: [
              Expanded(
                child: TextButton.icon(
                  onPressed: () => _open(ref),
                  icon: const Icon(Icons.link_rounded),
                  label: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '${ref.name}\n${ref.addedByRole == 'teacher' ? 'Teacher' : 'Student'} reference',
                    ),
                  ),
                ),
              ),
              if (editable && ref.addedBy == widget.actorId)
                IconButton(
                  tooltip: 'Remove ${ref.name}',
                  onPressed: _busy ? null : () => _remove(ref),
                  constraints: const BoxConstraints(
                    minHeight: 48,
                    minWidth: 48,
                  ),
                  icon: const Icon(Icons.close_rounded),
                ),
            ],
          ),
        if (_busy)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: LinearProgressIndicator(),
          ),
        if (_error.isNotEmpty)
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(_error),
              TextButton(
                onPressed: _busy ? null : _load,
                child: const Text('Reload references'),
              ),
            ],
          ),
        if (editable)
          TextButton.icon(
            key: ValueKey(
              'add_reference_${widget.missionId}_${widget.questionIndex}',
            ),
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: _busy || (_data?.references.length ?? 0) >= 20
                ? null
                : _add,
            icon: const Icon(Icons.add_link_rounded),
            label: const Text('Add reference'),
          ),
      ],
    );
  }
}

class _ReferenceDialog extends StatefulWidget {
  const _ReferenceDialog({required this.onSave});
  final Future<void> Function(String name, String url) onSave;
  @override
  State<_ReferenceDialog> createState() => _ReferenceDialogState();
}

class _ReferenceDialogState extends State<_ReferenceDialog> {
  final _name = TextEditingController();
  final _url = TextEditingController();
  final _form = GlobalKey<FormState>();
  bool _saving = false;
  String _error = '';
  @override
  void dispose() {
    _name.dispose();
    _url.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = '';
    });
    try {
      await widget.onSave(_name.text.trim(), _url.text.trim());
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error =
              'Reference could not save. Check the connection or reload the question.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: const Text('Add reference'),
      content: SingleChildScrollView(
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _name,
                enabled: !_saving,
                maxLength: 160,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Reference name'),
                validator: (value) => (value ?? '').trim().isEmpty
                    ? 'Enter a reference name.'
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _url,
                enabled: !_saving,
                maxLength: 2048,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'Link',
                  hintText: 'https://…',
                ),
                validator: (value) => referenceUri(value ?? '') == null
                    ? 'Enter a full http or https link.'
                    : null,
              ),
              if (_error.isNotEmpty) Text(_error),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Saving…' : 'Save reference'),
        ),
      ],
    ),
  );
}
