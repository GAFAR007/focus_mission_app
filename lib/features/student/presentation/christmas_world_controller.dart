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
  int interactions = 0, activityCycle = 0;
  String? speech, conversationPartner, voiceKey;
  bool speaking = false, facingLeft = false;
  double mouth = 0;
  // WHY: The same prop survives a card transition; delivery never grants XP.
  String? carriedObject;
  double speechUntil = 0, speechFrom = 0;
  bool leavingForSpace = false;
  bool get walking => behaviour == ChristmasBehaviour.walking;
}

/// A decoration has one identity and one location, even while two helpers carry it.
class ChristmasObject {
  ChristmasObject(
    this.id,
    this.kind,
    this.location,
    this.x, {
    this.large = false,
  });
  final String id, kind;
  final bool large;
  int location;
  double x;
  final carriers = <String>[];
  final reservedBy = <String>[];
}

class ChristmasDelivery {
  ChristmasDelivery(this.object, this.helpers, this.destination);
  final ChristmasObject object;
  final List<ChristmasActor> helpers;
  final int destination;
  String stage = 'approach';
  double until = 0;
}

class ChristmasSpeech {
  ChristmasSpeech(
    this.serial,
    this.actor,
    this.key,
    this.text,
    this.start,
    this.end,
  );
  final int serial;
  final ChristmasActor actor;
  final String key, text;
  final double start, end;
}

class ChristmasWorldController extends ChangeNotifier {
  ChristmasWorldController({String firstName = '', int seed = 17})
    : firstName = firstName.trim().split(RegExp(r'\s+')).first,
      _random = math.Random(seed);
  final String firstName;
  final math.Random _random;
  final places = <int, String>{};
  final cardWidths = <int, double>{};
  final visiblePlaces = <int>{};
  final objects = <String, ChristmasObject>{};
  final deliveries = <ChristmasDelivery>[];
  final speeches = <ChristmasSpeech>[];
  final voiceDurations = <String, double>{};
  final voiceTexts = <String, String>{};
  final heldCards = <int>{};
  double _speechSlot = 0;
  int _speechSerial = 0, _jobSequence = 0;
  double _presenceAfter = 0;
  String? get speakingActor => actors.where((a) => a.speaking).firstOrNull?.id;

  final _helperLocations = <String, int?>{};
  List<Map<String, dynamic>> enterHelper() {
    // WHY: Lease existing identities instead of spawning independent copies.
    // The dashboard clock is paused by the shared speech coordinator.
    if (_helperLocations.isNotEmpty) return const [];
    final guests = <Map<String, dynamic>>[];
    for (final actor in activeActors) {
      _helperLocations[actor.id] = actor.location;
      guests.add({
        'id': actor.id,
        'kind': actor.kind,
        'emotion': actor.emotion.name,
        'carriedObject': actor.carriedObject,
        'facingLeft': actor.facingLeft,
      });
      actor.location = -777;
      actor.speaking = false;
      actor.mouth = 0;
    }
    _emit();
    return guests;
  }

  void leaveHelper() {
    for (final actor in actors) {
      if (_helperLocations.containsKey(actor.id)) {
        actor.location = _helperLocations[actor.id];
      }
    }
    _helperLocations.clear();
    _emit();
  }

  void setSpeaking(String id, bool value, [double mouth = 0]) {
    for (final actor in actors) {
      actor.speaking = value && actor.id == id;
      actor.mouth = actor.speaking ? mouth : 0;
    }
    _emit();
  }

  double cardExtent(int place) {
    final occupants = inCard(place).toList();
    final santaApproaching =
        activeActors.any((a) => a.id == 'santa' && a.destination == place) ||
        deliveries.any(
          (j) =>
              j.destination == place && j.helpers.any((a) => a.id == 'santa'),
        );
    if (occupants.any((a) => a.id == 'santa') || santaApproaching) return 160;
    if (occupants.isNotEmpty || deliveries.any((j) => j.destination == place)) {
      return 120;
    }
    // WHY: Empty cards have no permanent character-sized blank area.
    return objects.values.any((o) => o.location == place && o.carriers.isEmpty)
        ? 48
        : 0;
  }

  void holdCard(int place, bool held) {
    held ? heldCards.add(place) : heldCards.remove(place);
  }

  final actors = [
    ChristmasActor('santa', 'santa', 'warm', ChristmasActivity.shovel),
    ChristmasActor('pip', 'elf', 'energetic', ChristmasActivity.presents),
    ChristmasActor('fern', 'elf', 'confident', ChristmasActivity.decorate),
    ChristmasActor('snowdrop', 'bunny', 'curious', ChristmasActivity.stroll),
  ];
  double time = 0;
  String level = 'calm';
  bool paused = false, reducedMotion = false, _disposed = false;
  int _lastXp = -1, _lastCompleted = -1;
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

  void register(int place, String label, bool visible, {double? width}) {
    if (width != null && width > 0) cardWidths[place] = width;
    places[place] = label;
    final changed = visible
        ? visiblePlaces.add(place)
        : visiblePlaces.remove(place);
    final newPlace = !objects.containsKey('gift_$place');
    if (newPlace) {
      objects['gift_$place'] = ChristmasObject(
        'gift_$place',
        'gift',
        place,
        .78,
      );
      objects['tree_$place'] = ChristmasObject(
        'tree_$place',
        'tree',
        place,
        .12,
      );
      objects['bell_$place'] = ChristmasObject(
        'bell_$place',
        'bell',
        place,
        .91,
      );
    }
    if (visible && changed) {
      if (!objects.containsKey('team_present')) {
        objects['team_present'] = ChristmasObject(
          'team_present',
          'gift',
          place,
          .62,
          large: true,
        );
      }
      var index = 0;
      for (final actor in activeActors.where((a) => a.location == null)) {
        actor.location = place;
        actor.x = -.16 - index++ * .17;
        actor.behaviour = ChristmasBehaviour.walking;
        actor.destination = null;
        actor.nextActivity = time + 8 + index * 4;
      }
      _ensurePresence();
    }
    if (changed || newPlace) _emit();
  }

  void _ensurePresence() {
    if (visiblePlaces.isEmpty ||
        heldCards.isNotEmpty ||
        time < _presenceAfter) {
      return;
    }
    final onScreen = activeActors
        .where(
          (a) => visiblePlaces.contains(a.location) && a.x > -.5 && a.x < 1.16,
        )
        .toList();
    if (onScreen.isNotEmpty) return;
    final target = visiblePlaces.first;
    // WHY: Re-enter through a clipped edge when scrolling reveals a quiet area.
    // Never reset a prop or pop a character into the middle of a new card.
    final arrivals = level == 'interactive'
        ? actors.where((a) => a.kind == 'elf')
        : [actors.last];
    var offset = 0;
    for (final actor in arrivals) {
      final job = deliveries
          .where((j) => j.helpers.contains(actor))
          .firstOrNull;
      if (job != null) _parkDelivery(job);
      actor.location = target;
      actor.destination = null;
      actor.x = -.16 - offset++ * .2;
      actor.behaviour = ChristmasBehaviour.walking;
      actor.nextActivity = time + 16;
    }
    _presenceAfter = time + 4;
  }

  ChristmasActor? _helperFor(ChristmasActor actor) => actors
      .where(
        (a) =>
            a.kind == 'elf' &&
            a != actor &&
            visiblePlaces.contains(a.location) &&
            !deliveries.any((j) => j.helpers.contains(a)) &&
            a.behaviour != ChristmasBehaviour.interrupted,
      )
      .firstOrNull;

  bool _beginDelivery(ChristmasActor actor) {
    if (level != 'interactive' ||
        actor.kind == 'bunny' ||
        !visiblePlaces.contains(actor.location) ||
        heldCards.contains(actor.location)) {
      return false;
    }
    final available = objects.values
        .where(
          (o) =>
              o.location == actor.location &&
              o.carriers.isEmpty &&
              o.reservedBy.isEmpty,
        )
        .toList();
    if (available.isEmpty || deliveries.any((j) => j.helpers.contains(actor))) {
      return false;
    }
    final large = available.where((o) => o.large).firstOrNull;
    final object = large ?? available[(_jobSequence++) % available.length];
    final partner = object.large ? _helperFor(actor) : null;
    if (object.large && partner == null) return false;
    final helpers = [actor, ?partner];
    final destination = _nextPlace(actor) ?? actor.location!;
    final job = ChristmasDelivery(object, helpers, destination);
    deliveries.add(job);
    object.reservedBy.addAll(helpers.map((a) => a.id));
    for (final helper in helpers) {
      // WHY: Helping is a visible activity, not a scheduling label immediately
      // replaced by delivery; both helpers still share the same physical job.
      helper.activity =
          actor.activity == ChristmasActivity.help || helper != actor
          ? ChristmasActivity.help
          : ChristmasActivity.presents;
      helper.behaviour = ChristmasBehaviour.working;
      helper.destination = destination;
      helper.interactions = 0;
    }
    if (partner != null) {
      _say(
        actor,
        actor.id == 'santa'
            ? 'Could you help me with this present?'
            : 'Could you give me a hand with this present?',
        key: '${actor.id}_help',
      );
      _say(
        partner,
        'Come on, we can move it together.',
        key: '${partner.id}_help',
        delay: 1,
      );
    }
    return true;
  }

  double _helperSpacing(int? place) =>
      (56 / (cardWidths[place] ?? 350)).clamp(.035, .22);

  bool _towards(
    ChristmasActor actor,
    double target,
    double dt, {
    double speed = .11,
  }) {
    final distance = target - actor.x;
    if (distance.abs() <= dt * speed) {
      actor.x = target;
      return true;
    }
    actor.facingLeft = distance < 0;
    actor.x += distance.sign * dt * speed;
    actor.behaviour = ChristmasBehaviour.walking;
    return false;
  }

  void _parkDelivery(ChristmasDelivery job) {
    // WHY: An interruption or viewport handover puts down the one real object;
    // cancellation never duplicates, destroys or resets it to its spawn point.
    final lead = job.helpers.first;
    job.object.location = lead.location ?? job.object.location;
    job.object.x = lead.x.clamp(.1, .9);
    job.object.carriers.clear();
    job.object.reservedBy.clear();
    for (final a in job.helpers) {
      a.carriedObject = null;
      a.destination = null;
      a.nextActivity = time + 10;
      if (a.behaviour != ChristmasBehaviour.interrupted) {
        a.behaviour = ChristmasBehaviour.resuming;
      }
    }
    deliveries.remove(job);
  }

  void _advanceDeliveries(double dt) {
    for (final job in List<ChristmasDelivery>.of(deliveries)) {
      final lead = job.helpers.first;
      if (job.helpers.any((a) => a.leavingForSpace)) {
        _parkDelivery(job);
        continue;
      }
      if (heldCards.contains(lead.location) ||
          heldCards.contains(job.destination)) {
        continue;
      }
      if (job.helpers.any(
        (a) => a.behaviour == ChristmasBehaviour.interrupted,
      )) {
        continue;
      }
      if (!visiblePlaces.contains(lead.location) &&
          !visiblePlaces.contains(job.destination)) {
        continue;
      }
      for (final a in job.helpers) {
        a.phase += dt;
      }
      if (job.stage == 'approach') {
        var ready = true;
        for (var i = 0; i < job.helpers.length; i++) {
          final a = job.helpers[i];
          if (a.location != job.object.location) {
            _towards(a, 1.15, dt);
            if (a.x >= 1.14) {
              a.location = job.object.location;
              a.x = -.15;
            }
            ready = false;
          } else {
            ready =
                _towards(
                  a,
                  job.object.x +
                      (job.helpers.length == 1
                          ? -.04
                          : (i == 0 ? -.5 : .5) *
                                _helperSpacing(job.object.location)),
                  dt,
                ) &&
                ready;
          }
        }
        if (ready) {
          job.stage = 'lift';
          job.until = time + 1.3;
          for (final a in job.helpers) {
            a.behaviour = ChristmasBehaviour.working;
          }
        }
      } else if (job.stage == 'lift' && time >= job.until) {
        job.object.carriers.addAll(job.helpers.map((a) => a.id));
        for (final a in job.helpers) {
          a.carriedObject = job.object.id;
        }
        job.stage = 'travel';
      } else if (job.stage == 'travel') {
        final target = lead.location == job.destination ? .62 : 1.16;
        final arrived = _towards(
          lead,
          target,
          dt,
          speed: job.object.large ? .065 : .10,
        );
        for (var i = 1; i < job.helpers.length; i++) {
          job.helpers[i].x = lead.x + i * _helperSpacing(lead.location);
          job.helpers[i].location = lead.location;
          job.helpers[i].behaviour = ChristmasBehaviour.walking;
        }
        if (lead.x >= 1.14 && lead.location != job.destination) {
          for (var i = 0; i < job.helpers.length; i++) {
            job.helpers[i].location = job.destination;
            job.helpers[i].x = -.24 + i * _helperSpacing(job.destination);
          }
        } else if (arrived && lead.location == job.destination) {
          job.stage = 'lower';
          job.until = time + 1.3;
          for (final a in job.helpers) {
            a.behaviour = ChristmasBehaviour.working;
          }
        }
      } else if (job.stage == 'lower' && time >= job.until) {
        job.object.location = job.destination;
        final neighbours = objects.values
            .where(
              (o) =>
                  o != job.object &&
                  o.location == job.destination &&
                  o.kind == job.object.kind,
            )
            .length;
        job.object.x = (.58 + (neighbours % 3) * .11).clamp(.1, .9);
        job.object.carriers.clear();
        job.object.reservedBy.clear();
        for (final a in job.helpers) {
          a.carriedObject = null;
          a.destination = null;
          a.behaviour = ChristmasBehaviour.resuming;
          a.stateUntil = time + .8;
          a.nextActivity = time + 15;
        }
        _say(
          job.helpers.last,
          'There we are. Safely delivered. Thank you for helping!',
          key: '${job.helpers.last.id}_delivery',
        );
        deliveries.remove(job);
      }
    }
  }

  bool beginDelivery(String actorId) =>
      _beginDelivery(actors.firstWhere((a) => a.id == actorId));

  void nudgeObject(String id) {
    final object = objects[id];
    if (object == null ||
        object.carriers.isNotEmpty ||
        object.reservedBy.isNotEmpty) {
      return;
    }
    object.x = (object.x + (object.x > .75 ? -.04 : .04)).clamp(.1, .9);
    _emit();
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
    actor.facingLeft = false;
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
        heldCards.isNotEmpty ||
        visiblePlaces.isEmpty) {
      return;
    }
    seconds = seconds.clamp(0, .12);
    time += seconds;
    _ensurePresence();
    _advanceDeliveries(seconds);
    for (final actor in activeActors) {
      if (!visiblePlaces.contains(actor.location)) continue;
      if (heldCards.contains(actor.location)) continue;
      if (deliveries.any((j) => j.helpers.contains(actor)) &&
          actor.behaviour != ChristmasBehaviour.interrupted) {
        continue;
      }
      actor.phase += seconds;
      if (actor.speech != null && time >= actor.speechUntil) {
        actor.speech = null;
      }
      if (actor.walking) {
        actor.facingLeft = false;
        actor.x += seconds * (actor.kind == 'bunny' ? .14 : .075);
        if (actor.x > 1.14) {
          actor.location = visiblePlaces.contains(actor.destination)
              ? actor.destination
              : _nextPlace(actor);
          actor.x = -.14;
          actor.destination = null;
          // WHY: Entry is a continuation of the same gait/prop, never a new actor.
        }
        final restingX = [.22, .45, .65, .84][actors.indexOf(actor)];
        if (actor.x >= restingX &&
            actor.x < restingX + .03 &&
            actor.destination == null) {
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
        actor.activity = ChristmasActivity
            .values[(actor.activityCycle++) % ChristmasActivity.values.length];

        if (actor.activity == ChristmasActivity.rest) {
          actor.emotion = ChristmasEmotion.tired;
        }
        if (actor.kind == 'bunny') {
          final object = objects.values
              .where(
                (o) =>
                    o.location == actor.location &&
                    o.carriers.isEmpty &&
                    o.reservedBy.isEmpty,
              )
              .firstOrNull;
          if (object != null && (actor.x - object.x).abs() < .2) {
            nudgeObject(object.id);
            // WHY: Only nudge a nearby object; the bunny never teleports to it.
          }
        }
        if ((actor.activity != ChristmasActivity.presents &&
                actor.activity != ChristmasActivity.help) ||
            !_beginDelivery(actor)) {
          _walk(actor);
        }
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
    String? key,
    bool immediate = false,
  }) {
    final emotionKey = switch (actor.emotion) {
      ChristmasEmotion.happy =>
        actor.interactions == 1 && _speechSerial.isOdd ? 'happy2' : 'happy',
      ChristmasEmotion.busy => 'busy',
      ChristmasEmotion.surprised => 'surprised',
      ChristmasEmotion.annoyed => 'annoyed',
      ChristmasEmotion.grumpy => actor.interactions >= 6 ? 'space' : 'grumpy',
      _ => 'busy',
    };
    final voiceKey = key ?? '${actor.id}_$emotionKey';
    if (immediate) {
      for (final a in actors) {
        a.speech = null;
      }
      speeches.clear();
      _speechSlot = time;
    }
    if (!immediate && _speechSlot > time + 15) return;
    final start = immediate ? time : math.max(time + delay, _speechSlot);
    final end = start + (voiceDurations[voiceKey] ?? duration) + .35;
    text = voiceTexts[voiceKey] ?? text;
    if (immediate &&
        actor.interactions == 1 &&
        firstName.isNotEmpty &&
        voiceTexts.containsKey(voiceKey)) {
      // WHY: Personal greetings stay on the device and are never sent for speech.
      text = 'Hello, $firstName! $text';
    }
    actor.speech = text;
    actor.voiceKey = voiceKey;
    actor.speechFrom = start;
    actor.speechUntil = end;
    if (immediate && voiceDurations.containsKey(voiceKey)) {
      actor.stateUntil = end;
    }
    _speechSlot = end + .35;
    speeches.removeWhere((s) => s.end < time - 1);
    speeches.add(
      ChristmasSpeech(++_speechSerial, actor, voiceKey, text, start, end),
    );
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
    _say(a, text, immediate: true);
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
        elf.walking ||
        deliveries.any(
          (job) => job.helpers.contains(santa) || job.helpers.contains(elf),
        )) {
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
      _beginDelivery(elf);
      santa.activity = ChristmasActivity.list;
      _say(
        santa,
        'Could you take those presents to the next room, please?',
        key: 'santa_delivery',
      );
      _say(
        elf,
        'Of course, Santa! We are on our way.',
        key: '${elf.id}_delivery',
      );
    } else if (scene == 1) {
      santa.activity = ChristmasActivity.help;
      elf.emotion = ChristmasEmotion.surprised;
      _beginDelivery(santa);
      _say(elf, 'This present is a big one!', key: '${elf.id}_help');
      _say(santa, 'Let’s carry it together.', key: 'santa_help', delay: 1);
    } else if (scene == 2) {
      if (actors.last.location != santa.location) {
        _walk(actors.last);
        actors.last.destination = santa.location;
        return;
      }
      elf.emotion = ChristmasEmotion.surprised;
      _say(elf, 'Snowdrop! That ribbon is tickly!', key: '${elf.id}_carrot');
      _say(
        santa,
        'A little carrot for our little friend.',
        key: 'santa_carrot',
        delay: 3.2,
      );
      santa.activity = ChristmasActivity.feed;
    } else {
      santa.activity = elf.activity = ChristmasActivity.decorate;
      _say(elf, 'One more star for the tree?', key: '${elf.id}_decorate');
      _say(
        santa,
        'That looks lovely. Well done, team!',
        key: 'santa_decorate',
        delay: 3.2,
      );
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
        key: 'santa_achievement',
      );
    }
    _lastXp = xp;
    _lastCompleted = completed;
  }

  int? activityFrame(ChristmasActor a) {
    if (a.kind != 'santa' || a.behaviour == ChristmasBehaviour.interrupted) {
      return null;
    }
    if (a.carriedObject != null ||
        deliveries.any((j) => j.helpers.contains(a))) {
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
      ChristmasActivity.help => 9,
      ChristmasActivity.presents => 3,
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
      if (a.walking) return 8 + step;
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
      return 0;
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
