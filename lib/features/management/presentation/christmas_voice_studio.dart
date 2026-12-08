/**
 * WHAT: Administrator audition of the fixed free Christmas voice pack.
 * WHY: Staff should hear the actual character recordings before approving audio;
 * there is no paid provider, unrestricted generation, microphone or cloud data.
 * HOW: Preview bundled lines with the real character painter and audio envelope.
 * Approval remains an explicit save in the existing student appearance panel.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments
import 'dart:async';
import 'package:flutter/material.dart';
import '../../../shared/models/christmas_voice_pack.dart';
import '../../student/presentation/christmas_world_controller.dart';
import '../../student/presentation/christmas_world_card.dart';
import '../../student/presentation/christmas_bell_stub.dart'
    if (dart.library.html) '../../student/presentation/christmas_bell_web.dart'
    as sound;

class ChristmasVoiceStudio extends StatefulWidget {
  const ChristmasVoiceStudio({
    super.key,
    required this.approved,
    required this.onChanged,
  });
  final bool approved;
  final ValueChanged<bool> onChanged;
  @override
  State<ChristmasVoiceStudio> createState() => _ChristmasVoiceStudioState();
}

class _ChristmasVoiceStudioState extends State<ChristmasVoiceStudio> {
  final _player = sound.ChristmasBell();
  final _world = ChristmasWorldController();
  ChristmasVoicePack? _pack;
  ChristmasWorldAtlas? _atlas;
  String _actor = 'santa', _emotion = 'happy';
  bool _playing = false, _unavailable = false, _disposed = false;
  double _position = 0;
  ChristmasVoiceLine? get _line => _pack?.lines['${_actor}_$_emotion'];
  @override
  void initState() {
    super.initState();
    _world.configure(level: 'interactive', paused: true, reducedMotion: true);
    for (final actor in _world.actors) {
      actor.location = -9;
    }
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final pack = await ChristmasVoicePack.load();
      if (!mounted) return;
      setState(() => _pack = pack);
      final atlas = await ChristmasWorldAtlas.load();
      if (!mounted) {
        atlas.dispose();
        return;
      }
      setState(() {
        _pack = pack;
        _atlas = atlas;
      });
      _pose();
    } catch (error) {
      debugPrint('Bundled voice preview unavailable: $error');
      if (mounted) setState(() => _unavailable = true);
    }
  }

  void _pose() {
    _player.stopVoice();
    _playing = false;
    _position = 0;
    for (final actor in _world.actors) {
      actor.location = actor.id == _actor ? 0 : -9;
      actor.x = .5;
      actor.behaviour = ChristmasBehaviour.interrupted;
      actor.emotion = switch (_emotion) {
        'happy' || 'happy2' => ChristmasEmotion.happy,
        'surprised' => ChristmasEmotion.surprised,
        'annoyed' => ChristmasEmotion.annoyed,
        'grumpy' || 'space' => ChristmasEmotion.grumpy,
        _ => ChristmasEmotion.busy,
      };
    }
    _world.setSpeaking(_actor, false);
  }

  Future<void> _play() async {
    final line = _line;
    if (line == null) return;
    _pose();
    setState(() => _playing = true);
    final played = await _player.playVoice(
      line.asset,
      onPosition: (p) {
        if (!mounted || _disposed) return;
        setState(() => _position = p);
        _world.setSpeaking(_actor, true, line.mouthAt(p));
      },
      onDone: () {
        if (!mounted || _disposed) return;
        setState(() => _playing = false);
        _world.setSpeaking(_actor, false);
      },
    );
    if (mounted && !played) {
      setState(() => _playing = false);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
          content: Text(
            'Preview could not play. Check the device sound settings.',
          ),
        ),
      );
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _player.dispose();
    _world.dispose();
    _atlas?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final emotions =
        _pack?.lines.values
            .where((line) => line.actor == _actor)
            .map((line) => line.emotion)
            .toList() ??
        ['happy'];
    return ExpansionTile(
      title: const Text('Voice Studio · Free recordings'),
      subtitle: const Text('Local Kokoro audio · £0 generation API cost'),
      children: [
        const Text(
          'AI-generated voices. Listen before approving. Students can choose silence. New dialogue is built offline; no live or personalised voice generation.',
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _actor,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Character'),
          items: const [
            DropdownMenuItem(
              value: 'santa',
              child: Text('Santa · British, bm_george'),
            ),
            DropdownMenuItem(
              value: 'snowdrop',
              child: Text('Snowdrop · af_heart'),
            ),
            DropdownMenuItem(value: 'pip', child: Text('Jingles · am_puck')),
            DropdownMenuItem(
              value: 'fern',
              child: Text('Holly · British, bf_emma'),
            ),
          ],
          onChanged: (value) => setState(() {
            _actor = value!;
            _emotion = 'happy';
            _pose();
          }),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          key: ValueKey('voice_emotion_$_actor'),
          initialValue: _emotion,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Reviewed line / emotion',
          ),
          items: [
            for (final emotion in emotions)
              DropdownMenuItem(value: emotion, child: Text(emotion)),
          ],
          onChanged: (value) => setState(() {
            _emotion = value!;
            _pose();
          }),
        ),
        if (_atlas != null)
          SizedBox(
            height: 160,
            child: ChristmasWorldCard(
              world: _world,
              seed: 0,
              label: 'Voice preview',
              atlas: _atlas,
              onSpeech: (_) {},
            ),
          ),
        if (_line != null) Text(_line!.text),
        if (_playing)
          LinearProgressIndicator(
            value: (_position / _line!.duration).clamp(0, 1),
          ),
        if (_unavailable)
          const Text(
            'The bundled preview is unavailable. Approval remains off until you can review it.',
          ),
        Wrap(
          spacing: 12,
          children: [
            OutlinedButton.icon(
              onPressed: _line == null ? null : _play,
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('Play recording'),
            ),
            TextButton(
              onPressed: () {
                _player.stopVoice();
              },
              child: const Text('Stop preview'),
            ),
          ],
        ),
        SwitchListTile(
          title: const Text('Approve free voices for this student'),
          subtitle: const Text('Press Apply theme below to save this choice.'),
          value: widget.approved,
          onChanged: _pack == null ? null : widget.onChanged,
        ),
        const Text(
          'Paid providers: disabled. Daily and monthly paid API limit: £0. Recordings contain no student names. To revise a line, use the offline voice builder and release a new reviewed pack.',
        ),
      ],
    );
  }
}
