/**
 * WHAT: A compact credential card for temporary teacher access from a student.
 * WHY: Shared student devices need explicit teacher authentication without
 * replacing the student's saved session or offering saved teacher passwords.
 * HOW: Debounce school-scoped email suggestions, validate teacher credentials
 * through the API, and return an in-memory session to the student dashboard.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/constants/seed_credentials.dart';
import '../../../core/utils/focus_mission_api.dart';
import '../../../shared/models/focus_mission_models.dart';

Future<AuthSession?> showTeacherSwitchSheet(
  BuildContext context, {
  required AuthSession studentSession,
  required FocusMissionApi api,
}) => showDialog<AuthSession>(
  context: context,
  builder: (_) => _TeacherSwitchSheet(studentSession: studentSession, api: api),
);

class _TeacherSwitchSheet extends StatefulWidget {
  const _TeacherSwitchSheet({required this.studentSession, required this.api});
  final AuthSession studentSession;
  final FocusMissionApi api;
  @override
  State<_TeacherSwitchSheet> createState() => _TeacherSwitchSheetState();
}

class _TeacherSwitchSheetState extends State<_TeacherSwitchSheet> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _passwordFocus = FocusNode();
  Timer? _debounce;
  int _searchGeneration = 0;
  List<DemoAccount> _matches = const [];
  bool _busy = false;
  String? _error;
  String? _searchMessage;

  @override
  void dispose() {
    _debounce?.cancel();
    // WHY: Cancel the browser autofill context; credentials are never saved by
    // this flow. Browser extensions may still apply their own user settings.
    TextInput.finishAutofillContext(shouldSave: false);
    _email.dispose();
    _password.clear();
    _password.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  void _search(String value) {
    _debounce?.cancel();
    final generation = ++_searchGeneration;
    final query = value.trim();
    setState(() {
      _matches = const [];
      _searchMessage = null;
      _error = null;
    });
    if (query.isEmpty) return;
    _debounce = Timer(const Duration(milliseconds: 250), () async {
      try {
        final accounts = await widget.api.findTeacherSwitchAccounts(
          studentToken: widget.studentSession.token,
          query: query,
        );
        // WHY: A slower prefix response must not replace more recent matches.
        if (!mounted || generation != _searchGeneration) return;
        setState(() {
          _matches = accounts;
        });
      } catch (_) {
        if (!mounted || generation != _searchGeneration) return;
        setState(() {
          _searchMessage = 'Enter the full teacher email to continue.';
        });
      }
    });
  }

  Future<void> _submit() async {
    if (_busy || !_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final session = await widget.api.switchToTeacher(
        studentToken: widget.studentSession.token,
        email: _email.text.trim(),
        password: _password.text,
      );
      if (!mounted) return;
      // WHY: Never open a staff workspace from an unexpected API role.
      if (session.user.role != 'teacher') {
        throw const FormatException('Teacher sign-in is required.');
      }
      _password.clear();
      TextInput.finishAutofillContext(shouldSave: false);
      if (mounted) Navigator.of(context).pop(session);
    } catch (_) {
      if (!mounted) return;
      _password.clear();
      setState(() {
        _error = 'Check the teacher email and password, then try again.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Dialog(
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: AutofillGroup(
          onDisposeAction: AutofillContextAction.cancel,
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.switch_account_rounded),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Switch to teacher',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close teacher sign-in',
                      onPressed: _busy
                          ? null
                          : () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const Text(
                  'Temporary access. Close the teacher workspace to return here.',
                ),
                const SizedBox(height: 16),
                TextFormField(
                  key: const Key('teacher_switch_email'),
                  controller: _email,
                  enabled: !_busy,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.email],
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: const InputDecoration(
                    labelText: 'Teacher email',
                    hintText: 'Type a name or email',
                  ),
                  onChanged: _search,
                  onFieldSubmitted: (_) => _passwordFocus.requestFocus(),
                  validator: (value) =>
                      RegExp(
                        r'^[^\s@]+@[^\s@]+\.[^\s@]+$',
                      ).hasMatch((value ?? '').trim())
                      ? null
                      : 'Enter the teacher email.',
                ),
                for (final match in _matches)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(match.name),
                    subtitle: Text(match.email),
                    onTap: _busy
                        ? null
                        : () {
                            _debounce?.cancel();
                            ++_searchGeneration;
                            setState(() {
                              _email.text = match.email;
                              _matches = const [];
                            });
                            _passwordFocus.requestFocus();
                          },
                  ),
                if (_searchMessage != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(_searchMessage!),
                  ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('teacher_switch_password'),
                  controller: _password,
                  focusNode: _passwordFocus,
                  enabled: !_busy,
                  obscureText: true,
                  autofillHints: null,
                  autocorrect: false,
                  enableSuggestions: false,
                  enableIMEPersonalizedLearning: false,
                  textInputAction: TextInputAction.done,
                  decoration: const InputDecoration(labelText: 'Password'),
                  onFieldSubmitted: (_) => _submit(),
                  validator: (value) => (value ?? '').length >= 8
                      ? null
                      : 'Enter the teacher password.',
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _busy ? null : _submit,
                  icon: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.login_rounded),
                  label: Text(_busy ? 'Signing in…' : 'Open teacher workspace'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
