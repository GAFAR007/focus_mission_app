/**
 * WHAT: One presentation-only Christmas world shared by the visible student cards.
 * WHY: Characters keep their identity, prop, interrupted work and destination as
 * they cross clipped card edges. This state never writes learning, XP or rewards.
 * HOW: Advance a small scene clock only while visible, schedule bounded scenes,
 * and expose character state to the existing card decoration widgets.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments
import 'dart:math' as math;
import 'package:flutter/foundation.dart';

enum ChristmasActivity {
  shovel,
  presents,
  decorate,
  list,
  chat,
  feed,
  rest,
  cocoa,
  help,
  stroll,
  wave,
}

enum ChristmasEmotion {
  happy,
  busy,
  surprised,
  confused,
  tired,
  annoyed,
  grumpy,
  relaxed,
}

enum ChristmasBehaviour {
  working,
  walking,
  interrupted,
  talking,
  reacting,
  resuming,
  resting,
}

class ChristmasActor {
  ChristmasActor(this.id, this.kind, this.personality, this.activity);
  final String id, kind, personality;
  ChristmasActivity activity;
  ChristmasActivity? interruptedActivity;
  ChristmasEmotion emotion = ChristmasEmotion.happy;
  ChristmasBehaviour behaviour = ChristmasBehaviour.working;
  int? location, destination;
  double x = .22, phase = 0, stateUntil = 0, lastInteraction = -100;
  double nextActivity = 12, cooldownUntil = 0;
  int interactions = 0;
  String? speech, conversationPartner;
  // WHY: The same prop survives a card transition; delivery never grants XP.
  String? carriedObject;
  double speechUntil = 0, speechFrom = 0;
  bool leavingForSpace = false;
  bool get walking => behaviour == ChristmasBehaviour.walking;
}

class ChristmasWorldController extends ChangeNotifier {
  ChristmasWorldController({String firstName = '', int seed = 17})
    : firstName = firstName.trim().split(RegExp(r'\s+')).first,
      _random = math.Random(seed);
  final String firstName;
  final math.Random _random;
  final places = <int, String>{};
  final visiblePlaces = <int>{};
  final actors = [
    ChristmasActor('santa', 'santa', 'warm', ChristmasActivity.shovel),
    ChristmasActor('pip', 'elf', 'energetic', ChristmasActivity.presents)
      ..carriedObject = 'red-gold',
    ChristmasActor('fern', 'elf', 'shy', ChristmasActivity.decorate),
    ChristmasActor('snowdrop', 'bunny', 'curious', ChristmasActivity.stroll),
  ];
  double time = 0;
  String level = 'calm';
  bool paused = false, reducedMotion = false, _disposed = false;
  int _scene = 0, _lastXp = -1, _lastCompleted = -1;
  double _nextScene = 32;
  String get nameSuffix => firstName.isEmpty ? '' : ', $firstName';
  Iterable<ChristmasActor> get activeActors => level == 'off'
      ? const []
      : actors.where(
          (a) => level == 'interactive' || a.id == 'santa' || a.kind == 'bunny',
        );
  Iterable<ChristmasActor> inCard(int place) =>
      activeActors.where((a) => a.location == place);

  void configure({
    required String level,
    required bool paused,
    required bool reducedMotion,
  }) {
    final changed =
        this.level != level ||
        this.paused != paused ||
        this.reducedMotion != reducedMotion;
    this.level = level;
    this.paused = paused;
    this.reducedMotion = reducedMotion;
    if (changed) _emit();
  }

  void register(int place, String label, bool visible) {
    places[place] = label;
    final changed = visible
        ? visiblePlaces.add(place)
        : visiblePlaces.remove(place);
    if (visible && changed) {
      var i = 0;
      for (final actor in activeActors) {
        if (actor.location == null || !visiblePlaces.contains(actor.location)) {
          actor.location = visiblePlaces.elementAt(i++ % visiblePlaces.length);
          actor.x = .2 + (i % 3) * .24;
          actor.nextActivity = time + 8 + i * 4;
        }
      }
    }
    // WHY: Redistribute surplus actors as another card becomes visible instead
    // of stacking an entire village in the first card during initial layout.
    if (visible && visiblePlaces.length > 1) {
      final crowd = activeActors
          .where((a) => a.location == visiblePlaces.first)
          .toList();
      for (final actor in crowd.skip(2)) {
        actor.location = place;
        actor.x = actor.id == 'fern' ? .35 : .72;
      }
    }
    if (changed) _emit();
  }

  void unregister(int place) {
    places.remove(place);
    visiblePlaces.remove(place);
  }

  int? _nextPlace(ChristmasActor actor) {
    final visible = visiblePlaces.toList();
    if (visible.isEmpty) return actor.location;
    final index = visible.indexOf(actor.location ?? -1);
    return visible[(index + 1) % visible.length];
  }

  void _walk(ChristmasActor actor, {bool space = false}) {
    actor.destination = actor.conversationPartner == 'santa'
        ? actors.first.location
        : _nextPlace(actor);
    actor.behaviour = ChristmasBehaviour.walking;
    actor.leavingForSpace = space;
    actor.emotion = space ? ChristmasEmotion.grumpy : ChristmasEmotion.happy;
  }

  void advance(double seconds) {
    // WHY: Pause and reduced motion freeze world time, including cooldowns and
    // scheduled scenes, rather than accumulating a burst when the page returns.
    if (_disposed ||
        paused ||
        reducedMotion ||
        level == 'off' ||
        visiblePlaces.isEmpty) {
      return;
    }
    time += seconds.clamp(0, .12);
    for (final actor in activeActors) {
      if (!visiblePlaces.contains(actor.location)) continue;
      actor.phase += seconds;
      if (actor.speech != null && time >= actor.speechUntil) {
        actor.speech = null;
      }
      if (actor.walking) {
        actor.x += seconds * (actor.kind == 'bunny' ? .14 : .075);
        if (actor.x > 1.14) {
          actor.location = visiblePlaces.contains(actor.destination)
              ? actor.destination
              : _nextPlace(actor);
          actor.x = -.14;
          actor.destination = null;
          // WHY: Entry is a continuation of the same gait/prop, never a new actor.
        }
        if (actor.x >= .48 && actor.x < .51 && actor.destination == null) {
          actor.behaviour = ChristmasBehaviour.resuming;
          actor.stateUntil = time + .8;
          if (actor.conversationPartner == 'santa' &&
              actors.first.location == actor.location) {
            _say(
              actor,
              'Santa, could you help with this delivery?',
              duration: 3,
            );
            _say(
              actors.first,
              'Of course! Thank you for working so carefully.',
              delay: 3.2,
            );
            actor.conversationPartner = null;
          }
          if (actor.carriedObject != null) {
            actor.carriedObject =
                null; // WHY: Delivered decoration, never an XP reward.
          }
        }
      } else if (actor.behaviour == ChristmasBehaviour.interrupted ||
          actor.behaviour == ChristmasBehaviour.talking ||
          actor.behaviour == ChristmasBehaviour.reacting) {
        if (time >= actor.stateUntil) {
          if (actor.leavingForSpace) {
            _walk(actor, space: true);
          } else {
            actor.behaviour = ChristmasBehaviour.resuming;
            actor.stateUntil = time + .6;
          }
        }
      } else if (actor.behaviour == ChristmasBehaviour.resuming &&
          time >= actor.stateUntil) {
        actor.activity = actor.interruptedActivity ?? actor.activity;
        actor.interruptedActivity = null;
        actor.behaviour = actor.activity == ChristmasActivity.rest
            ? ChristmasBehaviour.resting
            : ChristmasBehaviour.working;
        actor.nextActivity =
            time + (level == 'calm' ? 26 : 12) + _random.nextInt(9);
        actor.leavingForSpace = false;
      } else if (time >= actor.nextActivity) {
        if (time >= actor.cooldownUntil) {
          actor.emotion = ChristmasEmotion.happy;
          actor.interactions = 0;
        }
        actor.activity =
            ChristmasActivity.values[(_scene++ + actors.indexOf(actor)) %
                ChristmasActivity.values.length];
        if (actor.activity == ChristmasActivity.presents ||
            actor.activity == ChristmasActivity.help) {
          actor.carriedObject = 'red-gold';
        }
        if (actor.activity == ChristmasActivity.rest) {
          actor.emotion = ChristmasEmotion.tired;
        }
        _walk(actor);
      }
      if (actor.cooldownUntil > 0 &&
          time >= actor.cooldownUntil &&
          !actor.walking) {
        actor.cooldownUntil = 0;
        actor.interactions = 0;
        actor.emotion = ChristmasEmotion.relaxed;
        actor.leavingForSpace = false;
      }
    }
    if (level == 'interactive' && time >= _nextScene) {
      _encounter();
      _nextScene = time + 30 + _random.nextInt(25);
    }
    _emit();
  }

  void _say(
    ChristmasActor actor,
    String text, {
    double duration = 5,
    double delay = 0,
  }) {
    actor.speech = text;
    actor.speechFrom = time + delay;
    actor.speechUntil = time + delay + duration;
  }

  String activityLabel(ChristmasActor a) => switch (a.activity) {
    ChristmasActivity.shovel => 'clearing a little snow',
    ChristmasActivity.presents => 'delivering this present',
    ChristmasActivity.decorate => 'decorating the tree',
    ChristmasActivity.list => 'checking the Christmas list',
    ChristmasActivity.chat => 'helping the elves',
    ChristmasActivity.feed => 'feeding Snowdrop',
    ChristmasActivity.rest => 'taking a little rest',
    ChristmasActivity.cocoa => 'enjoying some warm cocoa',
    ChristmasActivity.help => 'helping with a big present',
    ChristmasActivity.stroll => 'walking to the next card',
    ChristmasActivity.wave => 'saying a friendly hello',
  };

  String interact(String id, {bool doubleTap = false}) {
    final a = actors.firstWhere((a) => a.id == id);
    if (level == 'off') return '';
    if (time - a.lastInteraction > 22 && time >= a.cooldownUntil) {
      a.interactions = 0;
    }
    a.lastInteraction = time;
    // WHY: The gesture recognizer resolves single/double taps before this call.
    // A double tap is one busy acknowledgement, not two competing greetings.
    a.interactions = math.max(a.interactions + 1, doubleTap ? 2 : 1);
    a.interruptedActivity ??= a.activity;
    a.behaviour = ChristmasBehaviour.interrupted;
    a.stateUntil = time + 5;
    final count = a.interactions;
    a.emotion = switch (count) {
      1 => ChristmasEmotion.happy,
      2 => ChristmasEmotion.busy,
      3 => ChristmasEmotion.surprised,
      4 => ChristmasEmotion.annoyed,
      _ => ChristmasEmotion.grumpy,
    };
    final String text;
    if (a.kind == 'bunny') {
      text = count < 3
          ? 'Sniff, sniff! Hello$nameSuffix!'
          : 'A little hop, then a little rest.';
      a.phase = 0;
    } else if (a.kind == 'santa') {
      text = switch (count) {
        1 => 'Ho, ho, ho! Hello$nameSuffix!',
        2 => 'Hello again! I’m ${activityLabel(a)}.',
        3 => 'Oh! A Christmas surprise$nameSuffix!',
        4 => 'So much snow, so little time! One moment?',
        5 => 'Even Santa needs a tiny break. Ho, ho, ho!',
        _ => 'I’ll finish my work and come back with a smile.',
      };
    } else {
      text = switch (count) {
        1 =>
          a.personality == 'shy'
              ? 'A little hello$nameSuffix. This gift is a surprise!'
              : 'Hello$nameSuffix! Special delivery!',
        2 => 'I’m ${activityLabel(a)} for Santa!',
        3 => 'Oops! I nearly dropped my present!',
        4 => 'Santa is waiting. Just one moment!',
        5 => 'I’ll ask Santa for a little helping hand.',
        _ => 'Back soon! Time to find Santa.',
      };
    }
    if (count >= 6) {
      a.leavingForSpace = true;
      a.cooldownUntil = time + 18;
      a.stateUntil = time + 3;
      if (a.kind == 'elf') {
        a.destination = actors.first.location;
        a.conversationPartner = 'santa';
      }
    }
    _say(a, text);
    _emit();
    return text;
  }

  void _encounter() {
    final santa = actors.first;
    final elf = actors[1];
    if (!visiblePlaces.contains(santa.location) ||
        !visiblePlaces.contains(elf.location) ||
        santa.interactions > 0 ||
        elf.interactions > 0 ||
        santa.walking ||
        elf.walking) {
      return;
    }
    // WHY: A paired scene shares a real visible location; unrelated loops never
    // pretend to converse across invisible cards.
    elf.destination = santa.location;
    if (elf.location != santa.location) {
      _walk(elf);
      elf.destination = santa.location;
      return;
    }
    elf.conversationPartner = santa.id;
    santa.conversationPartner = elf.id;
    elf.behaviour = santa.behaviour = ChristmasBehaviour.talking;
    elf.stateUntil = santa.stateUntil = time + 6;
    final scene = _random.nextInt(4);
    if (scene == 0) {
      elf.carriedObject = 'red-gold';
      santa.activity = ChristmasActivity.list;
      _say(elf, 'Santa, where shall this present go?', duration: 3);
      _say(
        santa,
        '${places[_nextPlace(elf)] ?? 'The next card'}, please! Thank you, Pip.',
        delay: 3.2,
      );
    } else if (scene == 1) {
      santa.activity = ChristmasActivity.help;
      elf.emotion = ChristmasEmotion.surprised;
      _say(elf, 'This present is a big one!', duration: 3);
      _say(santa, 'Let’s carry it together.', delay: 3.2);
    } else if (scene == 2) {
      actors.last.location = santa.location;
      actors.last.x = .8;
      elf.emotion = ChristmasEmotion.surprised;
      _say(elf, 'Snowdrop! That ribbon is tickly!', duration: 3);
      _say(santa, 'A little carrot for our little friend.', delay: 3.2);
      santa.activity = ChristmasActivity.feed;
    } else {
      santa.activity = elf.activity = ChristmasActivity.decorate;
      _say(elf, 'One more star for the tree?', duration: 3);
      _say(santa, 'That looks lovely. Well done, team!', delay: 3.2);
    }
  }

  void observeProgress({required int xp, required int completed}) {
    // WHY: The first snapshot is a baseline, never a fabricated achievement.
    // Only an increase from authenticated data can trigger decorative praise.
    if (_lastXp >= 0 && (xp > _lastXp || completed > _lastCompleted)) {
      _say(
        actors.first,
        completed > _lastCompleted
            ? 'Lovely effort$nameSuffix! Another mission completed.'
            : 'Your XP has grown$nameSuffix. Lovely effort!',
      );
    }
    _lastXp = xp;
    _lastCompleted = completed;
  }

  int? activityFrame(ChristmasActor a) {
    if (a.kind != 'santa' || a.behaviour == ChristmasBehaviour.interrupted) {
      return null;
    }
    final step = (a.phase * 2).floor() % 2;
    if (a.walking) return a.carriedObject != null ? 11 + step : null;
    return switch (a.activity) {
      ChristmasActivity.rest => 0,
      ChristmasActivity.cocoa => 1 + step,
      ChristmasActivity.list => 3 + step,
      ChristmasActivity.decorate => 5 + step,
      ChristmasActivity.feed => 7 + step,
      ChristmasActivity.chat => 9,
      ChristmasActivity.help => 10,
      ChristmasActivity.presents => 11,
      ChristmasActivity.shovel => 13 + step,
      _ => null,
    };
  }

  int frame(ChristmasActor a) {
    final step = (a.phase * 3.5).floor() % 2;
    if (a.kind == 'bunny') {
      if (a.walking) return 13 + step;
      if (a.activity == ChristmasActivity.rest) return 15;
      return a.behaviour == ChristmasBehaviour.interrupted && step == 1
          ? 13
          : 12;
    }
    if (a.kind == 'elf') {
      if (a.walking) return (a.carriedObject == null ? 8 : 10) + step;
      if (a.behaviour == ChristmasBehaviour.interrupted) {
        return switch (a.emotion) {
          ChristmasEmotion.happy => 2,
          ChristmasEmotion.busy => 5,
          ChristmasEmotion.surprised => 6,
          _ => 7,
        };
      }
      if (a.carriedObject != null && a.phase % 16 > 12 && a.phase % 16 < 14) {
        return 6;
      }
      return a.personality == 'shy' ? 3 : (a.phase % 5 > 4.65 ? 1 : 0);
    }
    if (a.walking) return 11 + step;
    if (a.behaviour == ChristmasBehaviour.interrupted) {
      return switch (a.emotion) {
        ChristmasEmotion.happy => 2 + step,
        ChristmasEmotion.busy => 4,
        ChristmasEmotion.surprised => 5,
        ChristmasEmotion.confused => 6,
        ChristmasEmotion.tired => 7,
        ChristmasEmotion.annoyed => 8,
        ChristmasEmotion.grumpy => 9,
        ChristmasEmotion.relaxed => 10,
      };
    }
    if (a.activity == ChristmasActivity.shovel) return 13 + step;
    if (a.activity == ChristmasActivity.presents ||
        a.activity == ChristmasActivity.help) {
      return 15;
    }
    if (a.activity == ChristmasActivity.rest) return 7;
    if (a.activity == ChristmasActivity.wave) return 2 + step;
    return a.phase % 5 > 4.65
        ? 1
        : (a.emotion == ChristmasEmotion.relaxed ? 10 : 0);
  }

  void _emit() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
