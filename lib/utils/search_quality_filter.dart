import 'package:PiliPlus/models/common/search/search_filter_mode.dart';
import 'package:PiliPlus/models/search/result.dart';
import 'package:PiliPlus/utils/search_quality_engine.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:get/get.dart';

/// 快速、完全本地的搜索质量判断。
///
/// 标签、简介、播放量和点赞数都来自搜索响应。这里不会调用视频详情接口，
/// 因而不会出现滚动很久后才完成判断，也不会增加账号或网络风险。
abstract final class SearchQualityFilter {
  static final _enabled = Pref.searchFilterEnabled.obs;
  static final _minPlay = Pref.searchFilterMinPlay.obs;
  static final _minLikePermille = Pref.searchFilterMinLikePermille.obs;
  static final _opacity = Pref.searchDimOpacity.obs;

  static bool get enabled => _enabled.value;
  static set enabled(bool value) => _enabled.value = value;
  static int get minPlay => _minPlay.value;
  static set minPlay(int value) => _minPlay.value = value;
  static int get minLikePermille => _minLikePermille.value;
  static set minLikePermille(int value) => _minLikePermille.value = value;
  static double get dimOpacity => _opacity.value;
  static set dimOpacity(double value) => _opacity.value = value;

  static SearchFilterMode get effectiveMode =>
      enabled ? SearchFilterMode.dim : SearchFilterMode.off;

  static SearchQualityAssessment evaluate(
    SearchVideoItemModel item,
    String keyword,
  ) => evaluateFields(
    keyword: keyword,
    title:
        keyword.trim().toLowerCase() == item.bvid?.toLowerCase() ||
            (item.aid != null &&
                {
                  'av${item.aid}',
                  '${item.aid}',
                }.contains(keyword.trim().toLowerCase()))
        ? keyword
        : item.title,
    description: item.desc,
    tags: item.tag,
    view: item.stat.view,
    like: item.stat.like,
  );

  static SearchQualityAssessment evaluateFields({
    required String keyword,
    required String title,
    String? description,
    String? tags,
    int? view,
    int? like,
    int? minPlayOverride,
    int? minLikePermilleOverride,
  }) => SearchQualityEngine.evaluate(
    keyword: keyword,
    title: title,
    description: description,
    tags: tags,
    view: view,
    like: like,
    minPlay: minPlayOverride ?? minPlay,
    minLikePermille: minLikePermilleOverride ?? minLikePermille,
  );
}
