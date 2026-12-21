import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

// ignore: depend_on_referenced_packages
import 'package:meta/meta.dart';
import 'package:multiview_desktop/multiview_desktop.dart';
import 'package:multiview_desktop/src/lifecycle/create_view_error.dart';
import 'package:multiview_desktop/src/lifecycle/view_create_completer.dart';
import 'package:multiview_desktop/src/lifecycle/view_owner_base.dart';
import 'package:multiview_desktop/src/log/mvd_log.dart';
import 'package:multiview_desktop/src/view_animation_config.dart';

/// Independent top-level window owner.
@internal
class WindowOwner extends ViewOwnerBase {
  WindowOwner(super.host) : super(fade: host.windowOpenCloseAnimation, openCloseType: ViewAnimationType.createWindow);

  Future<int> open({
    WindowOptions? options,
    required ViewCreatedCallback onCreated,
    AnimationSettings? animation,
  }) async {
    final opts = options ?? WindowOptions();
    final viewId = createNativeWindow(opts: opts);
    MvdLog.instance.ids('create', 'WindowOwner native created', realId: viewId, extra: {'title': opts.title});
    host.applyWindowOptions(viewId, opts);
    onCreated(viewId);
    trackUntilFirstFrame(viewId, parentId: null, isDialog: false);
    host.animationController.stageSoftOverride(viewId, ViewAnimationType.createWindow, animation);
    await showAfterFirstFrameOrWaitCompleteShow(
      viewId,
      options?.showOnInit ?? true,
      options?.fullScreen ?? false,
      options?.maximize ?? false,
    );
    return viewId;
  }

  @override
  Future<void> close(int viewId) => fadeOut(viewId);
}

/// Child window owner (`parentId` set at native create).
@internal
class ChildWindowOwner extends ViewOwnerBase {
  ChildWindowOwner(super.host)
    : super(fade: host.windowOpenCloseAnimation, openCloseType: ViewAnimationType.createWindow);

  Future<int> open({
    required int parentId,
    WindowOptions? options,
    required ViewCreatedCallback onCreated,
    AnimationSettings? animation,
  }) async {
    if (!host.isWindowRegistered(parentId)) {
      throw ArgumentError.value(parentId, 'parentId', 'Parent window is not registered');
    }

    final opts = options ?? WindowOptions();
    final viewId = createNativeWindow(opts: opts, parentId: parentId);
    MvdLog.instance.ids(
      'create',
      'ChildWindowOwner native created',
      realId: viewId,
      parentRealId: parentId,
      extra: {'title': opts.title},
    );
    host.applyWindowOptions(viewId, opts);
    onCreated(viewId);
    trackUntilFirstFrame(viewId, parentId: parentId, isDialog: false);
    host.animationController.stageSoftOverride(viewId, ViewAnimationType.createWindow, animation);
    await showAfterFirstFrameOrWaitCompleteShow(
      viewId,
      options?.showOnInit ?? true,
      options?.fullScreen ?? false,
      options?.maximize ?? false,
    );
    return viewId;
  }

  @override
  Future<void> close(int viewId) => fadeOut(viewId);
}

/// Shared dialog open pipeline.
@internal
class DialogOwner extends ViewOwnerBase {
  DialogOwner(super.host, {required this.modal, required ViewOpenCloseAnimationPolicy fadeConfig})
    : super(fade: fadeConfig, openCloseType: ViewAnimationType.createDialog);

  final bool modal;

  Future<int> open({
    required int parentId,
    required DialogOptions opts,
    required ViewCreatedCallback onCreated,
    AnimationSettings? animation,
  }) async {
    if (!host.isWindowRegistered(parentId)) {
      throw ArgumentError.value(parentId, 'parentId', 'Parent window is not registered');
    }
    if (host.hasPendingDialogCreate(parentId)) {
      throw Exception('Create error: "Create dialog" was called while another dialog is creating in the same window');
    }
    if (modal && host.hasModalDialog(parentId)) {
      throw Exception('Create error: One window can has only one modal dialog');
    }

    final modalFinishedToken = host.allocateToken();
    completers[modalFinishedToken] = ViewCreateCompleter.dialog(modalFinishedToken, parentId: parentId);

    await waitAllCreatingViews(excludeTokens: [modalFinishedToken]);

    final windowSize = Size(opts.size?.width ?? 400.0, opts.size?.height ?? 300.0);
    int? newViewId;

    try {
      Offset? pos;
      if (!modal) {
        final parentBounds = host.proxies.position.getBounds(parentId);
        pos = positionCalculator.calcWindowPositionByParent(
          Alignment.center,
          windowSize: windowSize,
          parentBounds: parentBounds,
        );
      }

      newViewId = ffi.createDialog(
        token: ViewOwnerBase.nativeCreateToken,
        title: opts.title ?? '',
        titleBarStyleStr: opts.titleBarStyle?.name ?? 'normal',
        windowButtonVisibility: opts.windowButtonVisibility ?? true,
        windowSize: windowSize,
        isModal: modal,
        pos: pos,
        parentId: parentId,
      );
    } catch (e, st) {
      completers[modalFinishedToken]?.complete(CreateViewError.unhandled.code);
      completers.remove(modalFinishedToken);
      throw Exception(
        'Failed to create dialog window, tokenId: ${ViewOwnerBase.nativeCreateToken}. Error: $e, stack: $st',
      );
    }

    throwIfNativeError(newViewId, errorToken: modalFinishedToken);
    final viewId = newViewId;
    MvdLog.instance.ids(
      'create',
      'DialogOwner native created',
      realId: viewId,
      parentRealId: parentId,
      extra: {'modal': modal, 'title': opts.title, 'shell': opts.shellOverrides != null},
    );

    host.registerDialog(parentId, dialogId: viewId, isModal: modal);
    host.applyDialogOptions(viewId, opts);
    onCreated(viewId);
    trackUntilFirstFrame(viewId, parentId: parentId, isDialog: true);

    final showOnInit = opts.showOnInit ?? true;
    if (modal) {
      if (!showOnInit) {
        await host.markAsShowLaterAndWait(viewId);
      }
      await waitFirstFrame(viewId);
      await Future<void>.delayed(const Duration(milliseconds: 35));
      ffi.completeModalDialogCreate(viewId);
      //enable animation only on windows, macos and linux don't support cause has his own animation
      if (Platform.isWindows) {
        await showWithFadeIn(viewId);
      }
    } else {
      host.animationController.stageSoftOverride(viewId, ViewAnimationType.createDialog, animation);
      await showAfterFirstFrameOrWaitCompleteShow(viewId, showOnInit, false, opts.maximize ?? false);
    }

    completers[modalFinishedToken]?.complete();
    completers.remove(modalFinishedToken);
    return viewId;
  }

  @override
  Future<void> close(int viewId) async {
    final isModal = host.registry.isModalDialog(viewId);
    if (isModal && !Platform.isWindows) return;
    return fadeOut(viewId);
  }
}

/// Modeless dialog owner.
@internal
class ModelessDialogOwner extends ViewOwnerBase {
  ModelessDialogOwner(super.host)
    : _delegate = DialogOwner(host, modal: false, fadeConfig: host.modelessDialogOpenCloseAnimation),
      super(fade: host.modelessDialogOpenCloseAnimation, openCloseType: ViewAnimationType.createDialog);

  final DialogOwner _delegate;

  Future<int> open({
    required int parentId,
    DialogOptions? options,
    required ViewCreatedCallback onCreated,
    AnimationSettings? animation,
  }) => _delegate.open(parentId: parentId, opts: _asModeless(options), onCreated: onCreated, animation: animation);

  @override
  Future<void> close(int viewId) => _delegate.close(viewId);

  DialogOptions _asModeless(DialogOptions? options) {
    final base = options ?? DialogOptions();
    return DialogOptions(
      size: base.size,
      minimumSize: base.minimumSize,
      maximumSize: base.maximumSize,
      isResizable: base.isResizable,
      title: base.title,
      modal: false,
      titleBarStyle: base.titleBarStyle,
      windowButtonVisibility: base.windowButtonVisibility,
      backgroundColor: base.backgroundColor,
      alwaysOnTop: base.alwaysOnTop,
      showOnInit: base.showOnInit,
      shellOverrides: base.shellOverrides,
      maximize: base.maximize,
    );
  }
}

/// Modal dialog owner. No fade; native sheet animation on macOS.
@internal
class ModalDialogOwner extends ViewOwnerBase {
  ModalDialogOwner(super.host)
    : _delegate = DialogOwner(host, modal: true, fadeConfig: host.modalDialogOpenCloseAnimation),
      super(fade: host.modalDialogOpenCloseAnimation, openCloseType: ViewAnimationType.createDialog);

  final DialogOwner _delegate;

  Future<int> open({
    required int parentId,
    DialogOptions? options,
    required ViewCreatedCallback onCreated,
    AnimationSettings? animation,
  }) => _delegate.open(parentId: parentId, opts: _asModal(options), onCreated: onCreated, animation: animation);

  @override
  Future<void> close(int viewId) => _delegate.close(viewId);

  DialogOptions _asModal(DialogOptions? options) {
    final base = options ?? DialogOptions();
    return DialogOptions(
      size: base.size,
      minimumSize: base.minimumSize,
      maximumSize: base.maximumSize,
      isResizable: base.isResizable,
      title: base.title,
      modal: true,
      titleBarStyle: base.titleBarStyle,
      windowButtonVisibility: base.windowButtonVisibility,
      backgroundColor: base.backgroundColor,
      alwaysOnTop: base.alwaysOnTop,
      showOnInit: base.showOnInit,
      shellOverrides: base.shellOverrides,
      maximize: base.maximize,
    );
  }
}

/// Popup owner. Open fade runs on first show (after layout); close fades then destroys.
@internal
class PopupOwner extends ViewOwnerBase {
  PopupOwner(super.host) : super(fade: host.popupOpenCloseAnimation, openCloseType: ViewAnimationType.createPopup);

  int open({
    required int parentId,
    required Size size,
    required ViewCreatedCallback onCreated,
    AnimationSettings? animation,
    bool takesFocus = false,
    bool windowsBlur = false,
  }) {
    if (!host.isViewRegistered(parentId)) {
      throw ArgumentError.value(parentId, 'parentId', 'Parent view is not registered');
    }

    int? newViewId;
    try {
      newViewId = ffi.createPopupWindow(
        token: ViewOwnerBase.nativeCreateToken,
        parentId: parentId,
        windowSize: size,
        takesFocus: takesFocus,
        windowsBlur: windowsBlur,
      );
    } catch (e, st) {
      throw Exception(
        'Failed to create popup window, tokenId: ${ViewOwnerBase.nativeCreateToken}. Error: $e, stack: $st',
      );
    }

    throwIfNativeError(newViewId, errorToken: ViewOwnerBase.nativeCreateToken);
    MvdLog.instance.ids('create', 'PopupOwner native created', realId: newViewId, parentRealId: parentId);

    ffi.setPreConfirmClose(newViewId, true);
    ffi.setPreventClose(newViewId, isPreventClose: false);
    ffi.setConfirmClose(newViewId, isConfirm: true);

    onCreated(newViewId);
    host.animationController.stageSoftOverride(newViewId, ViewAnimationType.createPopup, animation);
    return newViewId;
  }

  @override
  Future<void> close(int viewId) async {
    await fadeOut(viewId);
    host.closeService.destroyPopup(viewId);
  }
}
