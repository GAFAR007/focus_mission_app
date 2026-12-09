/**
 * WHAT: Local isolated WebGL scene embedded in the existing Flutter helper.
 * WHY: Pose-only messages keep tokens and private academic text out of the
 * renderer. Missing WebGL gracefully switches to the lightweight companion.
 * HOW: One iframe per modal, strict source/origin/channel checks, deterministic
 * disposal, and no external asset requests at runtime.
 */
// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use, dangling_library_doc_comments, slash_for_doc_comments
import 'dart:async';
import 'dart:html' as html;
import 'dart:ui_web' as ui;
import 'package:flutter/material.dart';
import 'helper_world_fallback.dart' as fallback;

class HelperWorld extends StatefulWidget {
  const HelperWorld({super.key, required this.state});
  final Map<String, dynamic> state;
  @override
  State<HelperWorld> createState() => _HelperWorldState();
}

class _HelperWorldState extends State<HelperWorld> {
  static int _serial = 0;
  late final _channel = 'focus-helper-${++_serial}';
  late final _frame = html.IFrameElement()
    ..src = 'helper/world.html#$_channel'
    ..title = 'Your animated learning companion'
    ..style.border = '0'
    ..style.width = '100%'
    ..style.height = '100%';
  StreamSubscription<html.MessageEvent>? _messages;
  Timer? _timeout;
  bool _failed = false, _ready = false;
  @override
  void initState() {
    super.initState();
    ui.platformViewRegistry.registerViewFactory(_channel, (_) => _frame);
    _messages = html.window.onMessage.listen((event) {
      if (event.origin != html.window.location.origin ||
          event.source != _frame.contentWindow ||
          event.data is! Map) {
        return;
      }
      final data = event.data as Map;
      if (data['channel'] != _channel) return;
      if (data['type'] == 'ready') {
        _ready = true;
        _timeout?.cancel();
        _send();
      }
      if (data['type'] == 'fallback') _fail();
    });
    _timeout = Timer(const Duration(seconds: 8), () {
      if (mounted && !_ready) _fail();
    });
  }

  void _fail() {
    if (!mounted || _failed) return;
    // WHY: Release a failed WebGL context before displaying the light fallback.
    _timeout?.cancel();
    _frame.src = 'about:blank';
    setState(() => _failed = true);
  }

  void _send() {
    if (_ready && !_failed) {
      _frame.contentWindow?.postMessage({
        'channel': _channel,
        'state': widget.state,
      }, html.window.location.origin);
    }
  }

  @override
  void didUpdateWidget(covariant HelperWorld oldWidget) {
    super.didUpdateWidget(oldWidget);
    _send();
  }

  @override
  void dispose() {
    _timeout?.cancel();
    _messages?.cancel();
    _frame.src = 'about:blank';
    _frame.remove();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _failed
      ? fallback.HelperWorld(state: widget.state)
      : HtmlElementView(viewType: _channel);
}
