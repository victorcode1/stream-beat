import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/features/home/presentation/controllers/home_search_scope.dart';
import 'package:flow_music/features/home/presentation/widgets/app_bar.dart';
import 'package:flow_music/features/search/presentation/widgets/search_song.dart';
import 'package:flutter/material.dart' hide SearchDelegate;
import 'package:flutter/widget_previews.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class HomeMobileAppBar extends StatelessWidget implements PreferredSizeWidget {
  const HomeMobileAppBar({
    super.key,
    this.query,
    required this.showNowPlayingDetails,
    required this.showMiniPlayer,
    this.searchScope = HomeSearchScope.music,
    this.showBack = false,
    this.onBack,
  });

  final Function(String)? query;
  final bool showNowPlayingDetails;
  final bool showMiniPlayer;

  final HomeSearchScope searchScope;

  /// Hay una lista abierta encima de las sugerencias: se muestra la flecha para
  /// volver al home.
  final bool showBack;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return AppAbarMain(
      query: query,
      sectionSearchHint: searchScope == HomeSearchScope.music
          ? null
          : searchScope.hintKey.tr(),
      showSearch: () =>
          showSearch(context: context, delegate: ViewSearchDelegate()),
      showNowPlayingDetails: showNowPlayingDetails,
      showNowPlayingTitle: !showMiniPlayer,
      showBack: showBack,
      onBack: onBack,
    );
  }

  @override
  Size get preferredSize => AppAbarMain(
    query: query,
    showSearch: () async {},
    showNowPlayingDetails: showNowPlayingDetails,
    showNowPlayingTitle: !showMiniPlayer,
  ).preferredSize;
}

@Preview(name: 'Home mobile app bar')
Widget previewHomeMobileAppBar() {
  return ProviderScope(
    child: EasyLocalization(
      supportedLocales: const [Locale('es')],
      path: 'assets/translations',
      fallbackLocale: const Locale('es'),
      child: MaterialApp(
        home: Scaffold(
          appBar: const HomeMobileAppBar(
            showNowPlayingDetails: false,
            showMiniPlayer: false,
          ),
          body: const SizedBox.expand(),
        ),
      ),
    ),
  );
}
