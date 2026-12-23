import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('只选实际可用的画质和编码，缺少菜单或主链接也能播放', () {
    final model =
        PlayUrlModel.fromJson({
            'accept_quality': [120, 80, 64],
            'dash': {
              'minBufferTime': 2,
              'video': [
                {
                  'id': 80,
                  'baseUrl': '',
                  'backupUrl': [null, ''],
                },
                {'id': 64, 'baseUrl': 'https://video/av1', 'codecid': 13},
                {'id': 120, 'base_url': 'https://video/4k', 'codecs': 'hev1.1'},
                {
                  'id': 64,
                  'backup_url': ['https://video/avc'],
                  'codecid': 7,
                },
                {'id': 999, 'base_url': 'https://video/unknown'},
              ],
              'audio': [
                {'id': 30280, 'base_url': ''},
              ],
            },
          })
          ..prepareStreams()
          ..syncFormats();
    final stream = model.selectVideo(80, [.AVC, .AV1]);
    expect(stream.playUrls.single, 'https://video/avc');
    expect(stream.format, VideoDecodeFormatType.AVC);
    expect(model.selectVideo(16, [.AV1]).format, VideoDecodeFormatType.AV1);
    expect(model.selectVideo(127, [.AVC]).format, VideoDecodeFormatType.HEVC);
    expect(model.selectVideo(999, [.AVC]).id, 999);
    expect(model.dash!.audio, isNull);
    expect(model.supportFormats!.first.codecs, ['av01', 'avc1']);
  });

  test('没有链接的画质与音质仍供菜单读取，播放前再排除', () {
    final model = PlayUrlModel.fromJson({
      'dash': {
        'video': [
          {'id': 80},
        ],
        'audio': [
          {'id': 30280},
        ],
      },
    });
    expect(model.dash!.video!.single.id, 80);
    expect(model.dash!.audio!.single.id, 30280);
    model.prepareStreams();
    expect(model.hasDash, isFalse);
    expect(model.dash, isNull);
  });

  test('空 DASH 可以回退到完整分段，不能跳过损坏的片段', () {
    final model = PlayUrlModel.fromJson({
      'dash': {'video': []},
      'durl': [
        {
          'backup_url': ['https://video/mp4'],
        },
      ],
    });
    expect(model.hasDash, isFalse);
    expect(model.hasDurl, isTrue);
    model.durl!.add(Durl.fromJson({}));
    expect(model.hasDurl, isFalse);
  });

  test('备用播放地址保持签名和 UTF-8 字节长度，纯音频不打开视频', () {
    final source = NetworkSource(
      videoSource: '一',
      audioSource: 'a',
      backupVideo: 'v%2B',
      backupAudio: '音',
    );
    expect(source.playbackUri(false), contains('%3%一;'));
    expect(
      source.playbackUri(false, backup: true),
      endsWith('%4%v%2B;!new_stream;!no_chapters;%3%音'),
    );
    expect(source.playbackUri(true, backup: true), '音');
  });
}
