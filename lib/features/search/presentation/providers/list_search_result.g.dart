// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'list_search_result.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Resultados de [search]. No se retienen al salir: la cache los devuelve al
/// instante al volver, y asi cada visita los renueva.

@ProviderFor(searchResultData)
final searchResultDataProvider = SearchResultDataFamily._();

/// Resultados de [search]. No se retienen al salir: la cache los devuelve al
/// instante al volver, y asi cada visita los renueva.

final class SearchResultDataProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<YouTubeSearchSuggestion>>,
          List<YouTubeSearchSuggestion>,
          FutureOr<List<YouTubeSearchSuggestion>>
        >
    with
        $FutureModifier<List<YouTubeSearchSuggestion>>,
        $FutureProvider<List<YouTubeSearchSuggestion>> {
  /// Resultados de [search]. No se retienen al salir: la cache los devuelve al
  /// instante al volver, y asi cada visita los renueva.
  SearchResultDataProvider._({
    required SearchResultDataFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'searchResultDataProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$searchResultDataHash();

  @override
  String toString() {
    return r'searchResultDataProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<List<YouTubeSearchSuggestion>> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<List<YouTubeSearchSuggestion>> create(Ref ref) {
    final argument = this.argument as String;
    return searchResultData(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is SearchResultDataProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$searchResultDataHash() => r'6b676a2a8aa393d210299f871d77ccec37c53a59';

/// Resultados de [search]. No se retienen al salir: la cache los devuelve al
/// instante al volver, y asi cada visita los renueva.

final class SearchResultDataFamily extends $Family
    with
        $FunctionalFamilyOverride<
          FutureOr<List<YouTubeSearchSuggestion>>,
          String
        > {
  SearchResultDataFamily._()
    : super(
        retry: null,
        name: r'searchResultDataProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Resultados de [search]. No se retienen al salir: la cache los devuelve al
  /// instante al volver, y asi cada visita los renueva.

  SearchResultDataProvider call(String search) =>
      SearchResultDataProvider._(argument: search, from: this);

  @override
  String toString() => r'searchResultDataProvider';
}
