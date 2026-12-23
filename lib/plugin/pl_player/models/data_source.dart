import 'dart:convert' show utf8;

import 'package:PiliPlus/utils/path_utils.dart';
import 'package:path/path.dart' as path;

sealed class DataSource {
  final String videoSource;
  final String? audioSource;

  DataSource({
    required this.videoSource,
    required this.audioSource,
  });

  String playbackUri(bool audioOnly, {bool backup = false}) {
    final retry = backup && this is NetworkSource
        ? this as NetworkSource
        : null;
    final video = retry?.backupVideo ?? videoSource;
    final audio = retry?.backupAudio ?? audioSource;
    return combine(video, audio, audioOnly);
  }

  static String combine(String video, String? audio, bool audioOnly) {
    if (audio == null || audio.isEmpty) return video;
    if (audioOnly) return audio;
    return 'edl://!no_chapters;%${utf8.encode(video).length}%$video;'
        '!new_stream;!no_chapters;%${utf8.encode(audio).length}%$audio';
  }
}

class NetworkSource extends DataSource {
  final String? backupVideo;
  final String? backupAudio;
  final Iterable<String> videoUrls;
  final Iterable<String> audioUrls;
  final bool softwareDecode;

  NetworkSource({
    required super.videoSource,
    required super.audioSource,
    this.backupVideo,
    this.backupAudio,
    this.videoUrls = const [],
    this.audioUrls = const [],
    this.softwareDecode = false,
  });
}

class FileSource extends DataSource {
  final String dir;
  final bool isMp4;

  FileSource({
    required this.dir,
    required this.isMp4,
    required bool hasDashAudio,
    required String typeTag,
  }) : super(
         videoSource: path.join(
           dir,
           typeTag,
           isMp4 ? PathUtils.videoNameType1 : PathUtils.videoNameType2,
         ),
         audioSource: isMp4 || !hasDashAudio
             ? null
             : path.join(dir, typeTag, PathUtils.audioNameType2),
       );
}
