import 'dart:async';

import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:core/core.dart';
import 'package:features_bookmarks/src/lesson/lesson_player.dart';
import 'package:flutter/foundation.dart';

/// Speeds a lesson can be played at, in the order the button steps through.
const lessonSpeeds = [1.0, 1.25, 1.5];

/// How many parts are spoken ahead of the one playing. More would be wasted
/// when the user stops early.
const _ahead = 1;

/// Teaches one bookmark, or one piece made from several: gets the lesson, has its parts spoken shortly before
/// they are needed and plays them one after another.
class LessonController extends ChangeNotifier {
  /// Creates a controller; call [start] once.
  LessonController({
    required this.id,
    required this.title,
    required Future<Result<Lesson>> Function(LessonLanguage) write,
    required LessonService service,
    required LessonStore store,
    required LessonPlayer player,
    required LessonLanguage defaultLanguage,
    this.autoPlay = true,
    this.fits,
    this.onWritten,
    this.onFinished,
  }) : _write = write,
       _wantsPlay = autoPlay,
       _service = service,
       _store = store,
       _player = player,
       _language = defaultLanguage {
    _subscriptions = [
      player.positions.listen(_onPosition),
      player.playing.listen(_onPlaying),
      player.finished.listen((_) => _onPartEnded()),
    ];
  }

  /// What the lesson is stored under.
  final String id;

  /// Title on the lock screen.
  final String title;

  /// Whether a lesson speaks as soon as it is open. If not, no speech is made
  /// until the user asks for it.
  final bool autoPlay;

  /// Whether a stored lesson may be shown; if not, a new one is written.
  final bool Function(Lesson lesson)? fits;

  /// Called when a new lesson was written.
  final void Function(Lesson lesson)? onWritten;

  /// Called when the last part has ended.
  final void Function()? onFinished;

  final Future<Result<Lesson>> Function(LessonLanguage) _write;
  final LessonService _service;
  final LessonStore _store;
  final LessonPlayer _player;
  late final List<StreamSubscription<void>> _subscriptions;

  LessonLanguage _language;
  Lesson? _lesson;
  Failure? _failure;
  Failure? _speechFailure;
  int _part = 0;
  Duration _position = Duration.zero;
  Duration? _length;
  bool _wantsPlay;
  bool _silent = false;
  bool _loaded = false;
  bool _finished = false;
  double _speed = lessonSpeeds.first;

  /// Speech being made, by part.
  var _making = <int, Future<Result<String>>>{};

  /// Grows whenever another part, language or nothing should play, so that
  /// work finishing late is ignored.
  int _turn = 0;
  bool _disposed = false;

  /// Language of the lesson shown or being written.
  LessonLanguage get language => _language;

  /// The lesson, once written.
  Lesson? get lesson => _lesson;

  /// Why there is no lesson.
  Failure? get failure => _failure;

  /// Why the current part cannot be heard; its text is still there.
  Failure? get speechFailure => _speechFailure;

  /// Index of the current part.
  int get part => _part;

  /// Whether it plays, or will as soon as the speech is ready.
  bool get playing => _wantsPlay;

  /// Whether the user is waiting for the current part's speech.
  bool get waiting =>
      _lesson != null &&
      !_silent &&
      !_loaded &&
      !_finished &&
      _speechFailure == null;

  /// Whether it is open for reading and nothing was played yet.
  bool get silent => _silent;

  /// Whether the last part has ended.
  bool get finished => _finished;

  /// Current speed.
  double get speed => _speed;

  /// How much of the lesson has been heard, from 0 to 1.
  double get progress {
    final lesson = _lesson;
    if (lesson == null) return 0;
    if (_finished) return 1;
    final length = _length?.inMilliseconds ?? 0;
    final inPart = length == 0
        ? 0.0
        : (_position.inMilliseconds / length).clamp(0.0, 1.0);
    return (_part + inPart) / lesson.parts.length;
  }

  /// Opens the lesson in the language chosen last and starts teaching.
  Future<void> start() async {
    final turn = _turn;
    final chosen = await _store.language();
    if (_disposed || turn != _turn) return;
    await _open(chosen ?? _language);
  }

  /// Teaches in [language] from now on.
  Future<void> switchLanguage(LessonLanguage language) async {
    if (language == _language) return;
    _savePlace();
    unawaited(_keep(() => _store.saveLanguage(language)));
    await _open(language);
  }

  /// Tries again what failed.
  Future<void> retry() => _lesson == null ? _open(_language) : playPart(_part);

  /// Writes the lesson again, such as when there are more links to use.
  Future<void> rewrite() => _open(_language, fresh: true);

  /// Plays, pauses, or starts over after the end.
  Future<void> toggle() async {
    if (_lesson == null) return;
    if (_finished) return playPart(0);
    if (_silent) {
      _wantsPlay = true;
      return _load(_part, from: _position);
    }
    if (_speechFailure != null) return retry();
    _wantsPlay = !_wantsPlay;
    notifyListeners();
    if (!_loaded) return;
    if (_wantsPlay) {
      _player.play();
    } else {
      _savePlace();
      await _player.pause();
    }
  }

  /// Steps to the next speed.
  Future<void> nextSpeed() async {
    final next = lessonSpeeds.indexOf(_speed) + 1;
    _speed = lessonSpeeds[next % lessonSpeeds.length];
    notifyListeners();
    await _player.setSpeed(_speed);
  }

  /// Plays from [part] on.
  Future<void> playPart(int part) {
    _wantsPlay = true;
    return _load(part);
  }

  Future<void> _open(LessonLanguage language, {bool fresh = false}) async {
    final turn = ++_turn;
    bool late() => _disposed || turn != _turn;
    _language = language;
    _lesson = null;
    _failure = null;
    _speechFailure = null;
    _loaded = false;
    _finished = false;
    _silent = false;
    _wantsPlay = autoPlay;
    _part = 0;
    _position = Duration.zero;
    _making = {};
    notifyListeners();
    unawaited(_player.pause());

    var lesson = fresh ? null : await _store.lesson(id, language);
    if (late()) return;
    if (lesson != null && fits?.call(lesson) == false) lesson = null;
    LessonPlace? place;
    if (lesson == null) {
      final result = await _write(language);
      lesson = result.valueOrNull;
      // Kept even if the user has moved on: it is paid for.
      if (lesson != null) {
        final written = lesson;
        await _keep(() => _store.saveLesson(id, written));
        onWritten?.call(lesson);
      }
      if (late()) return;
      if (lesson == null) {
        _failure = result.failureOrNull;
        notifyListeners();
        return;
      }
    } else {
      place = await _store.place(id, language);
      if (late()) return;
    }
    _lesson = lesson;
    final known = place != null && place.part < lesson.parts.length;
    if (!autoPlay) {
      _silent = true;
      if (known) {
        _part = place.part;
        _position = place.position;
      }
      notifyListeners();
      return;
    }
    await _load(
      known ? place.part : 0,
      from: known ? place.position : Duration.zero,
      rewrite: !fresh,
    );
  }

  Future<void> _load(
    int part, {
    Duration from = Duration.zero,
    bool rewrite = true,
  }) async {
    final lesson = _lesson;
    if (lesson == null) return;
    final turn = ++_turn;
    bool late() => _disposed || turn != _turn;
    _part = part;
    _position = from;
    _length = null;
    _loaded = false;
    _finished = false;
    _silent = false;
    _speechFailure = null;
    notifyListeners();
    final cached = await _store.audio(id, _language, part);
    if (late()) return;
    // The part before must not run on while the user waits for this one.
    if (cached == null) unawaited(_player.pause());

    final speech = cached != null
        ? Result<String>.ok(cached)
        : await _speech(part);
    if (late()) return;
    final failure = speech.failureOrNull;
    if (failure != null) {
      // The service does not know this lesson any more: write it again, once.
      if (failure is InvalidInput && rewrite) {
        return _open(_language, fresh: true);
      }
      return _cannotPlay(failure);
    }
    try {
      final length = await _player.load(
        speech.valueOrNull!,
        title: _lesson?.title ?? title,
        start: from,
      );
      if (late()) return;
      _length = length;
      await _player.setSpeed(_speed);
      if (late()) return;
    } on Object catch (e) {
      if (!late()) _cannotPlay(Unknown('Cannot play: ${e.runtimeType}'));
      return;
    }
    _loaded = true;
    if (_wantsPlay) _player.play();
    notifyListeners();
    await _speakAhead(turn);
  }

  Future<void> _speakAhead(int turn) async {
    final last = _lesson!.parts.length - 1;
    for (var p = _part + 1; p <= _part + _ahead && p <= last; p++) {
      final speech = await _speech(p);
      // A failure shows only if the user gets there and it fails again.
      if (_disposed || turn != _turn || !speech.isOk) return;
    }
  }

  void _cannotPlay(Failure failure) {
    _speechFailure = failure;
    _wantsPlay = false;
    unawaited(_player.pause());
    notifyListeners();
  }

  /// Path of the speech of [part], made once however often it is asked for.
  Future<Result<String>> _speech(int part) {
    final making = _making;
    return making[part] ??= _speak(part).then((result) {
      if (!result.isOk) making.remove(part)?.ignore();
      return result;
    });
  }

  Future<Result<String>> _speak(int part) async {
    final language = _language;
    final words = _lesson!.parts[part];
    try {
      final stored = await _store.audio(id, language, part);
      if (stored != null) return Result.ok(stored);
      final result = await _service.speak(words, language);
      final bytes = result.valueOrNull;
      if (bytes == null) return Result.err(result.failureOrNull!);
      return Result.ok(await _store.saveAudio(id, language, part, bytes));
    } on Object catch (e) {
      return Result.err(Unknown('Cannot keep speech: ${e.runtimeType}'));
    }
  }

  void _onPosition(Duration position) {
    if (!_loaded || _finished) return;
    _position = position;
    notifyListeners();
  }

  /// The lock screen or a phone call may pause and resume too.
  void _onPlaying(bool playing) {
    if (!_loaded || _finished || playing == _wantsPlay) return;
    _wantsPlay = playing;
    if (!playing) _savePlace();
    notifyListeners();
  }

  void _onPartEnded() {
    final lesson = _lesson;
    if (lesson == null || !_loaded || _finished) return;
    if (_part + 1 < lesson.parts.length) {
      unawaited(_load(_part + 1));
      _savePlace();
      return;
    }
    _turn++;
    _finished = true;
    _wantsPlay = false;
    _part = 0;
    _position = Duration.zero;
    _savePlace();
    unawaited(_player.pause());
    notifyListeners();
    onFinished?.call();
  }

  void _savePlace() {
    if (_lesson == null) return;
    final place = (part: _part, position: _position);
    unawaited(_keep(() => _store.savePlace(id, _language, place)));
  }

  /// Stores something the lesson can go on without, such as on a full disk.
  Future<void> _keep(Future<void> Function() save) async {
    try {
      await save();
    } on Object catch (e) {
      debugPrint('Lesson not stored: ${e.runtimeType}');
    }
  }

  @override
  void dispose() {
    _savePlace();
    _disposed = true;
    _turn++;
    for (final s in _subscriptions) {
      unawaited(s.cancel());
    }
    unawaited(_player.stop());
    super.dispose();
  }
}
