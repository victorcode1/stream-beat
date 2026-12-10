// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'auto_close_controller.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(AutoCloseController)
final autoCloseControllerProvider = AutoCloseControllerProvider._();

final class AutoCloseControllerProvider
    extends $NotifierProvider<AutoCloseController, bool> {
  AutoCloseControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'autoCloseControllerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$autoCloseControllerHash();

  @$internal
  @override
  AutoCloseController create() => AutoCloseController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$autoCloseControllerHash() =>
    r'0cf0c97338b4fc491a4cb9aff620cf51555ed74a';

abstract class _$AutoCloseController extends $Notifier<bool> {
  bool build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<bool, bool>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<bool, bool>,
              bool,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
