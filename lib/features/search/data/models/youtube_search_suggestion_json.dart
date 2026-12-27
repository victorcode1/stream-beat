import 'package:flow_music/core/cache/storable_url.dart';
import 'package:flow_music/features/search/data/models/youtube_search_suggestion.dart';

/// Formato propio de la cache, sin la forma de las respuestas de YouTube.
/// Leer lanza si los datos no tienen la forma esperada.
Map<String, Object?> suggestionToJson(YouTubeSearchSuggestion song) => {
  'id': song.videoId,
  'title': song.displayText,
  'channel': song.channelTitle,
  'image': storableArtworkUrl(song.thumbnailUrl),
  'ms': song.duration?.inMilliseconds,
};

YouTubeSearchSuggestion suggestionFromJson(Object? json) {
  final data = json as Map<String, dynamic>;
  final milliseconds = data['ms'] as int?;
  return YouTubeSearchSuggestion(
    videoId: data['id'] as String,
    displayText: data['title'] as String,
    channelTitle: data['channel'] as String,
    thumbnailUrl: data['image'] as String? ?? '',
    duration: milliseconds == null
        ? null
        : Duration(milliseconds: milliseconds),
  );
}

List<Object?> suggestionsToJson(List<YouTubeSearchSuggestion> songs) => [
  for (final song in songs) suggestionToJson(song),
];

List<YouTubeSearchSuggestion> suggestionsFromJson(Object? json) =>
    List.unmodifiable((json as List).map(suggestionFromJson));
