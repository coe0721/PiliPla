import 'package:PiliPlus/models/common/video/cdn_type.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/plugin/pl_player/models/playback_recovery.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const v = 'https://upos-sz-mirrorali.bilivideo.com/upgcxcode/v?key=a%2Bb';
  const a = 'https://upos-sz-mirrorali.bilivideo.com/upgcxcode/a?key=c%2Fd';
  const v2 = 'https://upos-sz-mirrorcos.bilivideo.com/upgcxcode/v?key=x%2by';
  const a2 = 'https://upos-sz-mirrorcos.bilivideo.com/upgcxcode/a?key=1%2F2';
  final source = NetworkSource(
    videoSource: v,
    audioSource: a,
    videoUrls: [v, '', 'bad', 'file:///tmp/ignore', '$v&x=1', v2, v2],
    audioUrls: [a, a2],
  );
  setUp(() {
    VideoUtils.cdnService = CDNService.backupUrl;
    VideoUtils.disableAudioCDN = false;
  });

  test('同一地址去重，优先选择不同域名，保留音频与原始签名', () {
    final routes = PlaybackRoutes(source, false);
    expect(routes.videos, [v, v2, '$v&x=1']);
    expect(routes.uri, source.playbackUri(false));
    expect(routes.classify('Failed to open $v.'), FailedTrack.video);
    expect(routes.advance(FailedTrack.video), isTrue);
    expect(routes.video, v2);
    expect(routes.audio, a);
    expect(routes.uri, contains(v2));
    expect(routes.classify('Failed to open $v.'), isNull);
    expect(routes.classify('Failed to open https://sub.example/x'), isNull);
    expect(routes.classify('Can not open external file $a'), FailedTrack.audio);
    expect(routes.advance(FailedTrack.audio), isTrue);
    expect(routes.video, v2);
    expect(routes.audio, a2);
    expect(routes.advance(FailedTrack.unknown), isFalse);
  });

  test('纯音频不会启用视频，只有重复地址时不重开', () {
    final routes = PlaybackRoutes(source, true);
    expect(routes.advance(FailedTrack.video), isFalse);
    expect(routes.advance(FailedTrack.unknown), isTrue);
    expect(routes.uri, a2);
    final single = PlaybackRoutes(
      NetworkSource(
        videoSource: v,
        videoUrls: [v, v],
        audioSource: null,
      ),
      false,
    );
    expect(single.advance(FailedTrack.unknown), isFalse);
    expect(single.attempts, 0);
  });

  test('备用模式不合成阿里云地址，指定线路优先使用原签名', () {
    const raw = 'https://cn-01.bilivideo.com/upgcxcode/v?a=b%2bc&os=mcdn';
    expect(VideoUtils.playbackUrl([raw]), raw);
    VideoUtils.cdnService = CDNService.ali;
    expect(VideoUtils.playbackUrl([v2, v]), v);
    VideoUtils.recordFailedHost(v);
    expect(VideoUtils.playbackUrl([v2, v]), v2);
    expect(VideoUtils.playbackUrl([v]), v);
    VideoUtils.cdnService = CDNService.ali;
    expect(VideoUtils.playbackUrl([v2, v]), v);
  });

  OpenDecision sample(
    OpenWatch w,
    int ms, {
    int pos = 0,
    int buf = 0,
    bool video = false,
    bool idle = false,
    bool audio = false,
  }) => w.check(
    elapsed: Duration(milliseconds: ms),
    position: Duration(milliseconds: pos),
    buffer: Duration(milliseconds: buf),
    hasPicture: video,
    audioOnly: audio,
    idle: idle,
  );

  test('轻微网络错误后仍在缓冲，不在1.5秒重开，毫秒级进展有效', () {
    final w = OpenWatch()..failure = FailedTrack.unknown;
    expect(sample(w, 500), OpenDecision.wait);
    expect(sample(w, 1500, buf: 120), OpenDecision.wait);
    expect(sample(w, 6000, buf: 450), OpenDecision.wait);
    expect(
      sample(w, 6500, buf: 500, pos: 80, video: true),
      OpenDecision.wait,
    );
    expect(
      sample(w, 7000, buf: 750, pos: 200, video: true),
      OpenDecision.playing,
    );
  });

  test('确定空闲时提前换线，缺少报错也能检测无进展超时', () {
    final w = OpenWatch()..failure = FailedTrack.audio;
    expect(sample(w, 500, idle: true), OpenDecision.wait);
    expect(sample(w, 1000, idle: true), OpenDecision.changeRoute);
    expect(sample(OpenWatch(), 6000), OpenDecision.changeRoute);
  });

  test('续播定位到上次进度不代表已经开始播放', () {
    final w = OpenWatch();
    expect(sample(w, 500), OpenDecision.wait);
    expect(sample(w, 1000, pos: 30000, video: true), OpenDecision.wait);
    expect(sample(w, 6000, pos: 30000), OpenDecision.changeRoute);
  });

  test('旧视频报错和字幕地址不会错误关联到当前视频', () {
    final r = PlaybackRoutes(source, false);
    final old = r.uri;
    expect(r.classify('Failed to open $old'), FailedTrack.unknown);
    r.advance(FailedTrack.video);
    expect(r.classify('Failed to open $old'), isNull);
    expect(
      r.classify('Can not open external file https://subtitle.example/file'),
      isNull,
    );
  });

  test('暂时空闲但缓存仍在增长时不换线', () {
    final w = OpenWatch()..failure = FailedTrack.video;
    expect(sample(w, 1000, buf: 500, idle: true), OpenDecision.wait);
    expect(sample(w, 6000, buf: 700, idle: true), OpenDecision.wait);
  });

  test('有声音无画面给兼容选项，听视频保持正常', () {
    final w = OpenWatch();
    sample(w, 500, pos: 200);
    expect(sample(w, 8000, pos: 7600), OpenDecision.showRetry);
    expect(sample(w, 8500, pos: 7900, audio: true), OpenDecision.playing);
  });

  test('缓冲增长但解码没有开始，不反复清空缓存', () {
    final w = OpenWatch();
    expect(sample(w, 6000, buf: 10000), OpenDecision.wait);
    expect(sample(w, 15000, buf: 12000), OpenDecision.showRetry);
  });

  test('兼容播放选取可用的720P AVC，不改正常编码优先级', () {
    final model = PlayUrlModel.fromJson({
      'dash': {
        'video': [
          {'id': 80, 'baseUrl': v, 'codecid': 13},
          {'id': 80, 'baseUrl': v2, 'codecid': 7},
          {'id': 64, 'baseUrl': v, 'codecid': 7},
          {'id': 32, 'baseUrl': v, 'codecid': 7},
        ],
      },
    })..prepareStreams();
    expect(model.selectCompatibleVideo().id, 64);
    expect(model.selectVideo(80, [.AV1]).codecid, 13);
    model.dash!.video!.removeWhere((i) => i.codecid == 7);
    expect(model.selectCompatibleVideo().id, 80);
  });
}
