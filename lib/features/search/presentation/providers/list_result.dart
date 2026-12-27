import 'package:flow_music/features/home/presentation/providers/text_search.dart';
import 'package:flow_music/features/search/data/models/youtube_search_suggestion.dart';
import 'package:flow_music/features/search/presentation/providers/saved_search.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'list_result.g.dart';

@riverpod
FutureOr<List<YouTubeSearchSuggestion>> searchData(Ref ref) =>
    ref.searchSavedFirst(ref.watch(searchProvider).text);
