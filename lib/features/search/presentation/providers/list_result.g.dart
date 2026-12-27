// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'list_result.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(searchData)
final searchDataProvider = SearchDataProvider._();

final class SearchDataProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<YouTubeSearchSuggestion>>,
          List<YouTubeSearchSuggestion>,
          FutureOr<List<YouTubeSearchSuggestion>>
        >
    with
        $FutureModifier<List<YouTubeSearchSuggestion>>,
        $FutureProvider<List<YouTubeSearchSuggestion>> {
  SearchDataProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'searchDataProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$searchDataHash();

  @$internal
  @override
  $FutureProviderElement<List<YouTubeSearchSuggestion>> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<List<YouTubeSearchSuggestion>> create(Ref ref) {
    return searchData(ref);
  }
}

String _$searchDataHash() => r'0d613e39ac1d89b94a9a3ae1e41a1f1c43f2ac53';
