import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';

enum FailedTrack { video, audio, unknown }

/// Keep alternate addresses byte-for-byte as provided by the playback API.
class PlaybackRoutes {
  PlaybackRoutes(NetworkSource source, this.audioOnly)
    : videos = _candidates(source.videoSource, [
        ?source.backupVideo,
        ...source.videoUrls,
      ]),
      audios = _candidates(source.audioSource ?? '', [
        ?source.backupAudio,
        ...source.audioUrls,
      ]);

  final bool audioOnly;
  final List<String> videos;
  final List<String> audios;
  int _v = 0, _a = 0;
  int attempts = 0;
  String get video => videos[_v];
  String get audio => audios[_a];
  String get uri => DataSource.combine(video, audio, audioOnly);

  static List<String> _candidates(String primary, List<String> urls) {
    if (primary.isEmpty) return [''];
    final result = [primary];
    final hosts = {Uri.tryParse(primary)?.host};
    final sameHost = <String>[];
    for (final url in urls.toSet()) {
      final parsed = Uri.tryParse(url);
      if (url == primary ||
          parsed == null ||
          parsed.host.isEmpty ||
          !(parsed.isScheme('https') || parsed.isScheme('http'))) {
        continue;
      }
      if (hosts.add(parsed.host)) {
        result.add(url);
      } else {
        sameHost.add(url);
      }
    }
    return [...result, ...sameHost];
  }

  FailedTrack? classify(String message) {
    if (message.startsWith('tcp: ffurl_read returned ')) {
      return FailedTrack.unknown;
    }
    if (!message.startsWith('Failed to open ') &&
        !message.startsWith('Can not open external file ')) {
      return null;
    }
    if (message.contains('edl://')) {
      return message.contains(uri) ? FailedTrack.unknown : null;
    }
    if (audio.isNotEmpty && message.contains(audio)) return FailedTrack.audio;
    if (!audioOnly && message.contains(video)) return FailedTrack.video;
    return null; // e.g. subtitles and late errors for the previous video
  }

  bool advance(FailedTrack track) {
    if (attempts >= 2) return false;
    final changeVideo =
        (!audioOnly || audio.isEmpty) &&
        track != FailedTrack.audio &&
        _v + 1 < videos.length;
    final changeAudio = track != FailedTrack.video && _a + 1 < audios.length;
    if (!changeAudio && !changeVideo) return false;
    if (changeVideo) _v++;
    if (changeAudio) _a++;
    attempts++;
    return true;
  }
}

enum OpenDecision { wait, playing, changeRoute, showRetry }

/// Sample actual player state, not the UI's whole-second progress counters.
class OpenWatch {
  Duration _position = Duration.zero;
  Duration _buffer = Duration.zero;
  Duration _lastGrowth = Duration.zero;
  bool _sampled = false;
  int _advances = 0;
  FailedTrack? failure;

  OpenDecision check({
    required Duration elapsed,
    required Duration position,
    required Duration buffer,
    required bool hasPicture,
    required bool audioOnly,
    required bool idle,
  }) {
    if (_sampled && position > _position) {
      _advances++;
    } else {
      _advances = 0;
    }
    _sampled = true;
    _position = position;
    if (buffer > _buffer) {
      _lastGrowth = elapsed;
      _buffer = buffer;
    }
    if (_advances >= 2 && (hasPicture || audioOnly)) {
      return OpenDecision.playing;
    }
    // Audio progressing without a video output is not a failed network route.
    if (_advances > 0) {
      return !audioOnly && !hasPicture && elapsed.inSeconds >= 8
          ? OpenDecision.showRetry
          : OpenDecision.wait;
    }
    if (idle &&
        elapsed.inMilliseconds >= 1000 &&
        buffer <= position &&
        (failure != null || elapsed.inSeconds >= 2)) {
      return OpenDecision.changeRoute;
    }
    if (elapsed.inSeconds < 6) return OpenDecision.wait;
    if (elapsed - _lastGrowth < const Duration(seconds: 3)) {
      return elapsed.inSeconds >= 15
          ? OpenDecision.showRetry
          : OpenDecision.wait;
    }
    if (buffer > position && hasPicture) return OpenDecision.showRetry;
    return OpenDecision.changeRoute;
  }
}
