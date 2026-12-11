import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/core/audio/now_playing_provider.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/features/home/presentation/controllers/home_app_bar_action_controller.dart';
import 'package:flow_music/features/home/presentation/controllers/home_app_bar_view_state.dart';
import 'package:flow_music/features/home/presentation/providers/text_search.dart';
import 'package:flow_music/features/home/presentation/widgets/home_app_bar_title.dart';
import 'package:flow_music/features/home/presentation/widgets/now_playing_menu_button.dart';
import 'package:flow_music/features/song/presentation/controllers/song_controller.dart';
import 'package:flow_music/features/youtube_account/presentation/widgets/youtube_music_account_button.dart';
import 'package:flow_music/features/youtube_account/youtube_account_feature.dart';
import 'package:flow_music/shared/voice_search/voice_search_button.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// App bar principal de home.
///
/// Compone la vista y delega la lógica de acciones a su controller de presentación.
class AppAbarMain extends ConsumerStatefulWidget
    implements PreferredSizeWidget {
  final Function(String)? query;
  final Future Function() showSearch;
  final String? sectionSearchHint;
  final bool showNowPlayingDetails;
  final bool showNowPlayingTitle;

  /// El shell esta mostrando algo encima de las sugerencias (p. ej. la lista de
  /// una categoria). Sin esta flecha no habia como volver al home.
  final bool showBack;

  /// Que hacer al tocar la flecha cuando no estamos en el reproductor.
  final VoidCallback? onBack;

  const AppAbarMain({
    super.key,
    this.query,
    required this.showSearch,
    this.sectionSearchHint,
    this.showNowPlayingDetails = false,
    this.showNowPlayingTitle = true,
    this.showBack = false,
    this.onBack,
  });

  @override
  ConsumerState<AppAbarMain> createState() => _AppAbarMainState();

  @override
  Size get preferredSize =>
      Size.fromHeight(kToolbarHeight + (showNowPlayingDetails ? 40 : 20));
}

class _AppAbarMainState extends ConsumerState<AppAbarMain> {
  bool _isSearchingSection = false;

  void _toggleSectionSearch() {
    if (_isSearchingSection) {
      ref.read(searchProvider).clear();
    }
    setState(() => _isSearchingSection = !_isSearchingSection);
  }

  @override
  Widget build(BuildContext context) {
    final sectionSearchHint = widget.sectionSearchHint;
    final isSearchingSection = sectionSearchHint != null && _isSearchingSection;
    final songState = ref.watch(songController);
    final nowPlayingTitle = ref.watch(nowPlayingTitleProvider).asData?.value;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final actions = HomeAppBarActionController(ref: ref);
    final viewState = HomeAppBarViewState.fromSongState(
      songState: songState,
      nowPlayingTitle: nowPlayingTitle,
      showNowPlayingTitle: widget.showNowPlayingTitle,
    );
    return AppBar(
      // Transparente para integrarse con el fondo ambiente (gradiente teñido
      // por el acento); antes era un bloque solido que no combinaba con el
      // cuerpo.
      backgroundColor: Colors.transparent,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      // Sin drawer: la navegacion vive en la barra inferior. Solo mostramos el
      // boton de retroceso cuando estamos en el reproductor a pantalla completa.
      automaticallyImplyLeading: false,
      leading: widget.showNowPlayingDetails || widget.showBack
          ? IconButton(
              icon: Icon(
                Icons.arrow_back_ios_new_rounded,
                color: colorScheme.onSurface,
              ),
              onPressed: widget.showNowPlayingDetails
                  ? () => actions.handleBack(context)
                  : (widget.onBack ?? () => actions.handleBack(context)),
            )
          : null,
      title: widget.showNowPlayingDetails
          // El centro va vacio: titulo y artista ya estan grandes en el
          // reproductor, repetirlos aqui solo hacia ruido.
          ? const Row(children: [Spacer(), NowPlayingMenu()])
          : isSearchingSection
          ? TextField(
              controller: ref.watch(searchProvider),
              autofocus: true,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: sectionSearchHint,
                isDense: true,
                suffixIcon: VoiceSearchButton.isSupported
                    ? VoiceSearchButton(
                        key: ValueKey(sectionSearchHint),
                        onResult: ref.read(searchProvider.notifier).setValue,
                      )
                    : null,
              ),
            )
          : Row(
              children: [
                // Cuenta de YouTube Music junto al titulo (no existe en web).
                if (youtubeAccountAvailable) ...[
                  const YouTubeMusicAccountButton(),
                  const SizedBox(width: 12),
                ],
                Flexible(
                  child: HomeAppBarTitle(
                    titleText: viewState.titleText,
                    hasNowPlaying: viewState.hasNowPlaying,
                  ),
                ),
              ],
            ),
      actions: [
        if (viewState.playlistItem != null &&
            !widget.showNowPlayingDetails &&
            !isSearchingSection) ...[
          Container(
            margin: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              color: colorScheme.surfaceContainerHighest,
            ),
            child: IconButton(
              tooltip: LocaleKeys.add_to_playlist.tr(),
              icon: Icon(
                Icons.playlist_add_rounded,
                color: colorScheme.onSurface,
                size: 22,
              ),
              onPressed: () => actions.addToPlaylist(
                context: context,
                audio: viewState.playlistItem!,
              ),
            ),
          ),
          const SizedBox(width: 8),
        ],
        if (!widget.showNowPlayingDetails) ...[
          // Buscador como icono cuadrado (diseno StreamBeat): abre la busqueda;
          // ya no hay campo de texto grande en el header.
          Container(
            width: 40,
            height: 40,
            margin: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colorScheme.outlineVariant),
            ),
            child: IconButton(
              padding: EdgeInsets.zero,
              iconSize: 20,
              tooltip: isSearchingSection
                  ? LocaleKeys.close.tr()
                  : sectionSearchHint ?? LocaleKeys.search.tr(),
              onPressed: sectionSearchHint == null
                  ? widget.showSearch
                  : _toggleSectionSearch,
              icon: Icon(
                isSearchingSection ? Icons.close_rounded : Icons.search_rounded,
                color: colorScheme.onSurface,
              ),
            ),
          ),
          const SizedBox(width: 10),
          const SizedBox(width: 12),
        ],
      ],
    );
  }
}
