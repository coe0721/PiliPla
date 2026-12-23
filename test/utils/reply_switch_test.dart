import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/reply/reply_sort_type.dart';
import 'package:PiliPlus/pages/common/reply/reply_controller.dart';
import 'package:PiliPlus/grpc/bilibili/pagination.pb.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';

class _Replies extends ReplyController<MainListReply> {
  _Replies() {
    sortByLikes = true.obs;
    sortType = ReplySortType.hot.obs;
    mode = Mode.MAIN_LIST_HOT;
  }
  @override
  int get sourceId => 1;
  @override
  int get oid => 1;
  @override
  int get replyType => 1;
  @override
  Future<void> saveSort(ReplySortType? target) async {}
  final requests = <Completer<LoadingState<MainListReply>>>[];
  @override
  Future<LoadingState<MainListReply>> customGetData() {
    final c = Completer<LoadingState<MainListReply>>();
    requests.add(c);
    return c.future;
  }

  @override
  List<ReplyInfo> getDataList(MainListReply response) => response.replies;
  void answer(int index, List<int> likes, {bool end = false}) {
    requests[index].complete(
      Success(
        MainListReply(
          cursor: CursorReply(next: Int64(index + 1), isEnd: end),
          paginationReply: FeedPaginationReply(nextOffset: '${index + 1}'),
          replies: likes.map((n) => ReplyInfo(id: Int64(n), like: Int64(n))),
        ),
      ),
    );
  }

  List<int> get likes =>
      loadingState.value.data!.map((i) => i.like.toInt()).toList();
}

void main() {
  late Directory temp;
  const key = SettingBoxKey.replyLikePages;
  setUpAll(() async {
    temp = await Directory.systemTemp.createTemp('pilipla-replies-');
    Hive.init(temp.path);
    GStorage.setting = await Hive.openBox('setting');
  });
  setUp(() => GStorage.setting.clear());
  tearDownAll(() async {
    await Hive.close();
    await temp.delete(recursive: true);
  });

  test('未配置默认5页，异常配置回退或限制在1至20页', () async {
    expect(Pref.replyLikePages, 5);
    await GStorage.setting.put(key, 'bad');
    expect(Pref.replyLikePages, 5);
    await GStorage.setting.put(key, 0);
    expect(Pref.replyLikePages, 1);
    await GStorage.setting.put(key, 99);
    expect(Pref.replyLikePages, 20);
  });

  for (final pages in [1, 5, 8, 20]) {
    test('首批按设置请求 $pages 页，后续只加载一页且不插队', () async {
      if (pages != 5) await GStorage.setting.put(key, pages);
      final c = _Replies();
      final first = c.queryData();
      for (var i = 0; i < pages; i++) {
        expect(c.skipEmptyPages, isFalse);
        c.answer(i, [i + 1]);
        await Future<void>.delayed(Duration.zero);
      }
      expect(c.requests, hasLength(pages));
      await first;
      expect(c.likes, List.generate(pages, (i) => pages - i));
      final next = c.queryData(false);
      expect(c.skipEmptyPages, isTrue);
      c.answer(pages, [30, 90]);
      await next;
      expect(c.likes.last, 30);
      expect(c.likes[pages], 90);
      expect(c.requests, hasLength(pages + 1));
    });
  }

  test('刷新重新读取设置，空页计入首批，遇末页停止', () async {
    await GStorage.setting.put(key, 2);
    final c = _Replies();
    final first = c.queryData();
    c.answer(0, []);
    await Future<void>.delayed(Duration.zero);
    c.answer(1, [7]);
    await first;
    expect(c.likes, [7]);
    await GStorage.setting.put(key, 20);
    final refreshed = c.onRefresh();
    c.answer(2, [2]);
    await Future<void>.delayed(Duration.zero);
    c.answer(3, [3]);
    await Future<void>.delayed(Duration.zero);
    c.answer(4, [9], end: true);
    await refreshed;
    expect(c.likes, [9, 3, 2]);
    expect(c.requests, hasLength(5));
  });

  test('首批全空时能从下页继续，不会一直重载第一页', () async {
    await GStorage.setting.put(key, 1);
    final c = _Replies();
    final first = c.queryData();
    c.answer(0, []);
    await first;
    expect(c.canContinueEmptyBatch, isTrue);
    expect(c.nextOffset, '1');
    final more = c.onLoadMore();
    c.answer(1, [2, 7], end: true);
    await more;
    expect(c.likes, [7, 2]);
    expect(c.canContinueEmptyBatch, isFalse);
  });

  test('20页预加载途中切换到最新，旧结果不覆盖，也不再请求下一页', () async {
    await GStorage.setting.put(key, 20);
    final c = _Replies();
    final first = c.queryData();
    c.answer(0, [5]);
    await Future<void>.delayed(Duration.zero);
    final latest = c.selectServerSort(ReplySortType.time);
    expect(c.skipEmptyPages, isTrue);
    c.answer(2, [3, 9]);
    await latest;
    c.answer(1, [100]);
    await first;
    expect(c.likes, [3, 9]);
    expect(c.requests, hasLength(3));
  });

  for (final sort in [ReplySortType.hot, ReplySortType.time]) {
    test('点赞→$sort→点赞，只接受最后一次选择', () async {
      final c = _Replies();
      final old = c.queryData();
      final other = c.selectServerSort(sort);
      final latest = c.selectLikeSort();
      expect(c.requests, hasLength(3));
      expect(c.mode, Mode.MAIN_LIST_HOT);
      c.answer(1, [99], end: true);
      await other;
      expect(c.isLoading, isTrue);
      c.answer(2, [2, 8], end: true);
      await latest;
      c.answer(0, [15], end: true);
      await old;
      expect(c.likes, [8, 2]);
      expect(c.nextOffset, '3');
      expect(c.isLoading, isFalse);
    });
  }

  test('前三页去重合并，后到的高赞留在新批次', () async {
    await GStorage.setting.put(key, 3);
    final c = _Replies();
    final first = c.queryData();
    c.answer(0, [3, 5]);
    await Future<void>.delayed(Duration.zero);
    c.answer(1, [5, 9]);
    await Future<void>.delayed(Duration.zero);
    c.answer(2, [7]);
    await first;
    final more = c.queryData(false);
    c.answer(3, [1, 99, 5], end: true);
    await more;
    expect(c.likes, [9, 7, 5, 3, 99, 1]);
  });

  test('置顶标记缺失仍保留置顶，追加批次的首条不受保护', () async {
    await GStorage.setting.put(key, 3);
    final c = _Replies();
    final first = c.queryData();
    c.requests.first.complete(
      Success(
        MainListReply(
          upTop: ReplyInfo(id: Int64(1), like: Int64(1)),
          paginationReply: FeedPaginationReply(nextOffset: '1'),
          replies: [ReplyInfo(id: Int64(8), like: Int64(8))],
        ),
      ),
    );
    await Future<void>.delayed(Duration.zero);
    c.answer(1, [6]);
    await Future<void>.delayed(Duration.zero);
    c.answer(2, [5]);
    await first;
    final more = c.queryData(false);
    c.answer(3, [4, 99], end: true);
    await more;
    expect(c.likes, [1, 8, 6, 5, 99, 4]);
  });

  test('折叠回复在本批去重并排序，不影响已读位置', () async {
    final c = _Replies();
    final first = c.queryData();
    c.answer(0, [7, 5], end: true);
    await first;
    c.appendFoldedReplies([
      for (final n in [4, 99, 5]) ReplyInfo(id: Int64(n), like: Int64(n)),
    ]);
    expect(c.likes, [7, 5, 99, 4]);
  });

  test('服务端重复返回同一游标时停止翻页', () async {
    final c = _Replies();
    final first = c.queryData();
    c.answer(0, [3, 5]);
    await Future<void>.delayed(Duration.zero);
    c.requests.last.complete(
      Success(
        MainListReply(
          paginationReply: FeedPaginationReply(nextOffset: '1'),
          replies: [ReplyInfo(id: Int64(9), like: Int64(9))],
        ),
      ),
    );
    await first;
    await c.queryData(false);
    expect(c.isEnd, isTrue);
    expect(c.requests, hasLength(2));
    expect(c.likes, [9, 5, 3]);
  });

  test('网络异常后可以切换排序重试', () async {
    final c = _Replies();
    final first = c.queryData();
    c.requests.first.completeError(Exception('offline'));
    await first;
    expect(c.isLoading, isFalse);
    final next = c.selectServerSort(ReplySortType.time);
    c.answer(1, [1, 8], end: true);
    await next;
    expect(c.likes, [1, 8]);
  });
}
