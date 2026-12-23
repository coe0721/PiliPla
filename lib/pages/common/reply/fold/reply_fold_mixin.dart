import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart'
    show FoldCard, MainListReply, MixedCard, ReplyInfo;
import 'package:PiliPlus/grpc/reply.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/pages/common/reply/reply_controller.dart';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';

mixin BaseReplyFoldMixin<R> on ReplyController<R> {
  FoldCard? foldCard;

  void getFoldCard(List<MixedCard> mixedCards) {
    if (mixedCards.isNotEmpty) {
      foldCard = mixedCards.firstWhereOrNull((e) => e.type == .FOLD)?.fold;
    }
  }

  Future<void> loadFoldList({bool toast = true}) async {
    if (isLoading || foldCard == null) return;
    final request = replyRequestId;
    isLoading = true;
    try {
      final res = await ReplyGrpc.foldList(
        oid: oid,
        type: replyType,
        pagination: foldCard!.foldPagination,
      );
      if (isClosed || request != replyRequestId) return;
      if (res case Success(:final response)) {
        foldCard = null;
        appendFoldedReplies(response.replies);
        if (toast && response.hasTitle()) {
          SmartDialog.showToast(response.title);
        }
      } else {
        res.toast();
      }
    } catch (e) {
      if (isClosed || request != replyRequestId) return;
      if (kDebugMode) rethrow;
      SmartDialog.showToast(e.toString());
    } finally {
      if (request == replyRequestId) isLoading = false;
    }
  }

  @override
  Future<void> onRefresh() {
    foldCard = null;
    return super.onRefresh();
  }
}

mixin ReplyFoldMixin on BaseReplyFoldMixin<MainListReply> {
  @override
  List<ReplyInfo>? getDataList(MainListReply response) {
    getFoldCard(response.mixedCards);
    return response.replies;
  }
}
