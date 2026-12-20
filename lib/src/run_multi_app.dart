import 'package:flutter/widgets.dart';
import 'package:meta/meta.dart';

import 'log/log_params.dart';
import 'log/mvd_log.dart';
import 'multi_view_desktop.dart';
import 'view_root.dart' show createMultiViewRoot;
import 'window_observer.dart';
import 'taskbar_menu_item.dart';
import 'view_animation_config.dart';
import 'window_options.dart';

export 'log/log_params.dart';

/// Entry point for a multiview_desktop application.
///
/// Replaces `runApp`. Internally calls `runWidget` with a `ViewCollection` root
/// that manages every OS window in a single Flutter engine and isolate.
///
/// Returns nothing; the call does not complete until the process exits.
///
/// ```dart
/// void main() {
///   runMultiApp(
///     home: (context, id) => MyHomeScreen(),
///   );
/// }
/// ```
///
/// `home` is rendered in the initial (main) OS window. Additional windows are
/// opened via `openWindow`.
void runMultiApp({
  required Widget Function(BuildContext globalScopeContext, int publicId) home,
  Widget Function(Widget child)? globalScope,
  MultiAppConfig? config,
}) {
  WidgetsFlutterBinding.ensureInitialized();
  final resolved = config ?? MultiAppConfig._defaultConfig();
  MvdLog.instance.configure(resolved.logParams);
  runWidget(createMultiViewRoot(home, globalScope, resolved));
}

/// Application-wide settings passed to `runMultiApp`.
class MultiAppConfig {
  /// Cross-platform behavior (anchor, close mode). See `MultiPlatformParams`.
  final MultiPlatformParams generalParams;

  /// macOS-specific lifecycle options. See `MacosPlatformParams`.
  final MacosPlatformParams macosParams;

  /// Windows-specific options. See `WindowsPlatformParams`.
  final WindowsPlatformParams windowsParams;

  /// Default `WindowOptions` merged into every new window. Per-window options
  /// passed to `openWindow` override these fields.
  final WindowOptions globalWindowOptions;

  /// Main window options.
  final WindowOptions mainWindowOptions;

  /// Default `DialogOptions` merged into every `openDialog` call.
  final DialogOptions globalDialogOptions;

  /// Observers notified when windows or dialogs open, close, or when the
  /// anchor changes. See `WindowObserver`.
  ///
  /// ```dart
  /// config: MultiAppConfig(
  ///   observers: [MyWindowObserver()],
  /// )
  /// ```
  final List<WindowObserver> observers;

  /// File logger. Off by default. See [LogParams].
  final LogParams logParams;

  MultiAppConfig._({
    required this.generalParams,
    required this.macosParams,
    required this.windowsParams,
    WindowOptions? globalWindowOptions,
    WindowOptions? mainWindowOptions,
    DialogOptions? globalDialogOptions,
    this.observers = const [],
    this.logParams = const LogParams(),
  }) : mainWindowOptions = mainWindowOptions ?? globalWindowOptions ?? WindowOptions(),
       globalWindowOptions = globalWindowOptions ?? WindowOptions(),
       globalDialogOptions = globalDialogOptions ?? DialogOptions();

  /// Creates configuration for `runMultiApp`.
  ///
  /// `generalParams` controls anchor promotion and `CloseMode`.
  ///
  /// `macosParams` controls macOS dock and last-window behavior.
  ///
  /// `windowsParams` controls the Windows taskbar.
  ///
  /// `mainWindowOptions` apply to main window.
  ///
  /// `globalWindowOptions` apply to the main window at startup if `mainWindowOptions` is `null`and merge into
  /// each `openWindow` call.
  ///
  /// `globalDialogOptions` merge into each `openDialog` call.
  ///
  /// `observers` receive passive lifecycle callbacks.
  ///
  /// `logParams` writes package diagnostics to a cache-directory file.
  factory MultiAppConfig({
    MultiPlatformParams? generalParams,
    MacosPlatformParams? macosParams,
    WindowsPlatformParams? windowsParams,
    WindowOptions? mainWindowOptions,
    WindowOptions? globalWindowOptions,
    DialogOptions? globalDialogOptions,
    List<WindowObserver>? observers,
    LogParams fileLogParams = const LogParams(),
  }) => MultiAppConfig._(
    mainWindowOptions: mainWindowOptions,
    globalWindowOptions: globalWindowOptions,
    globalDialogOptions: globalDialogOptions,
    generalParams: generalParams ?? MultiPlatformParams.defaultParams(),
    macosParams: macosParams ?? MacosPlatformParams.defaultParams(),
    windowsParams: windowsParams ?? WindowsPlatformParams.defaultParams(),
    observers: observers ?? const [],
    logParams: fileLogParams,
  );

  factory MultiAppConfig._defaultConfig() => MultiAppConfig._(
    generalParams: MultiPlatformParams.defaultParams(),
    macosParams: MacosPlatformParams.defaultParams(),
    windowsParams: WindowsPlatformParams.defaultParams(),
  );
}

/// Cross-platform parameters for `MultiAppConfig.generalParams`.
class MultiPlatformParams {
  /// When true, the library promotes another root window to anchor when the
  /// current anchor closes. When false, anchor must be set manually.
  final bool enableDynamicAnchor;

  /// Default strategy when the main window close button is pressed.
  /// Can be changed at runtime via `MultiViewDesktop.setCloseMode`.
  final CloseMode closeMode;

  /// Initial taskbar / dock / jump list menu items.
  /// Replaced entirely by `MultiViewDesktop.setMenuItems`.
  final List<TaskbarMenuItem> menuItems;

  /// When true, quitting after the last window closes terminates the process.
  ///
  /// Is not included if:
  /// - call `closeApp` with mode `CloseMode.destroy`
  final bool closeAppAfterLastWindowClosed;

  /// Native view animations: open/close fade and/or geometry (position/size).
  /// See [ViewAnimationConfig.openClose], [ViewAnimationConfig.geometry], [ViewAnimationConfig.all].
  final ViewAnimationConfig animation;

  /// Stay alive main window after close. Fully unregister, but hides his instead of close.
  /// So other plugins that depend by main window work correctly.
  ///
  /// Critical. May broke other plugins after main window close and `closeAppAfterLastWindowClosed`.
  @experimental
  final bool stayAliveMainWindow;

  const MultiPlatformParams({
    this.closeAppAfterLastWindowClosed = true,
    this.enableDynamicAnchor = false,
    this.closeMode = CloseMode.softCascade,
    this.menuItems = const [],
    this.animation = ViewAnimationConfig.defaults,
    @experimental this.stayAliveMainWindow = true,
  });

  /// Default: dynamic anchor enabled, `CloseMode.softCascade`.
  factory MultiPlatformParams.defaultParams() =>
      MultiPlatformParams(enableDynamicAnchor: false, closeMode: CloseMode.softCascade);
}

/// macOS-specific parameters for `MultiAppConfig.macosParams`.
class MacosPlatformParams {
  /// When true, the last closed window with `closeWindow` or native cross will be hide instead of close and may be restored by tap on app icon
  ///
  /// Is not included if:
  /// - call `closeApp`
  /// - onTerminate
  /// - window close mode is `destroy`
  final bool saveLastWindowToReopen;

  /// Callback on `cmd+q` shortcut. Return true to close, false to skip
  final Future<bool> Function()? onTerminate;

  /// Called when the user clicks the dock icon.
  final Function? onTaskbarTap;

  const MacosPlatformParams({this.saveLastWindowToReopen = true, this.onTaskbarTap, this.onTerminate});

  factory MacosPlatformParams.defaultParams() => MacosPlatformParams(saveLastWindowToReopen: true, onTaskbarTap: null);
}

/// Windows-specific parameters for `MultiAppConfig.windowsParams`.
class WindowsPlatformParams {
  /// When true, each top-level window gets its own taskbar button.
  ///
  /// Default is false: windows stay grouped under one application button.
  /// The jump list still uses the shared application id.
  final bool separateTaskbarButtons;

  const WindowsPlatformParams({this.separateTaskbarButtons = false});

  factory WindowsPlatformParams.defaultParams() => const WindowsPlatformParams();
}

/// How closing the main window affects other open windows.
enum CloseMode {
  /// Only the main window goes through the soft-close cycle (prevent-close,
  /// confirm dialog, destroy). Secondary windows stay open.
  ///
  /// Experimental, does not guarantee proper operation.
  @experimental
  none,

  /// Soft-closes secondary windows one by one (newest first), then the main
  /// window. Each window runs the full close cycle. Abort from a confirmation
  /// dialog with `MultiViewDesktop.cancelCascadeClose`.
  softCascade,

  /// Force-closes all secondary windows immediately, then soft-closes the main
  /// window.
  forceSecondary,

  /// Force-closes every window without the soft-close cycle.
  destroy,

  /// macOS only: hide the last root window instead of destroying it so the app
  /// stays in the dock. Requires the corresponding hook in AppDelegate.
  // macos,
}

/// Opens a new OS window showing `childBuilder`.
///
/// Returns the public view id of the new window when creation finishes.
///
/// Convenience wrapper around `MultiViewDesktop.addWindow`. Can be called from
/// anywhere (timers, isolates callbacks, services) without a `BuildContext`.
///
/// ```dart
/// ElevatedButton(
///   onPressed: () => openWindow(
///     (context, viewId) => const SettingsPage(),
///     options: WindowOptions(title: 'Settings'),
///   ),
///   child: const Text('Open settings'),
/// )
/// ```
Future<int> openWindow(
  Widget Function(BuildContext context, int publicId) childBuilder, {
  WindowOptions? options,
  BuildContext? parentContext,
  AnimationSettings? animation,
}) => MultiViewDesktop.addWindow(childBuilder, options: options, parent: parentContext, animation: animation);

/// Opens a dialog window tied to `parentContext`.
///
/// Returns a `Future` that completes when the dialog is closed via `closeDialog`
/// or `MvdContext.closeDialog`. The optional result value comes from that close
/// call.
///
/// Unlike `openWindow`, `parentContext` is required. Dialogs cannot enter
/// full-screen mode.
///
/// ```dart
/// runMultiApp(
///   home: (context, id) => DialogModalLayer(child: MyHomeScreen()),
/// );
/// ```
///
/// ```dart
/// final result = await openDialog<String>(
///   (context, id) => const SettingsDialog(),
///   parentContext: context,
///   options: DialogOptions(title: 'Settings', modal: true),
/// );
/// // later, inside the dialog:
/// MultiViewDesktop.of(context).closeDialog('saved');
/// ```
Future<T?> openDialog<T>(
  Widget Function(BuildContext context, int publicId) childBuilder, {
  required BuildContext parentContext,
  DialogOptions? options,
  AnimationSettings? animation,
}) => MultiViewDesktop.addDialog<T>(childBuilder, parentContext: parentContext, options: options, animation: animation);

class DialogEntry<T> {
  final int id;
  final Future<T?> result;

  const DialogEntry({required this.id, required this.result});
}

/// Opens a dialog window tied to `parentContext`.
///
/// Returns a `DialogEntry` with view ID and result `future` that completes when the dialog is closed via `closeDialog`
/// or `MvdContext.closeDialog`. The optional result value comes from that close
/// call.
///
/// Unlike `openWindow`, `parentContext` is required. Dialogs cannot enter
/// full-screen mode.
///
/// ```dart
/// runMultiApp(
///   home: (context, id) => DialogModalLayer(child: MyHomeScreen()),
/// );
/// ```
///
/// ```dart
/// final result = await openDialog<String>(
///   (context, id) => const SettingsDialog(),
///   parentContext: context,
///   options: DialogOptions(title: 'Settings', modal: true),
/// );
/// // later, inside the dialog:
/// MultiViewDesktop.of(context).closeDialog('saved');
/// ```
Future<DialogEntry<T?>> openDialogEntry<T>(
  Widget Function(BuildContext context, int publicId) childBuilder, {
  required BuildContext parentContext,
  DialogOptions? options,
  AnimationSettings? animation,
}) => MultiViewDesktop.addDialogEntry<T>(
  childBuilder,
  parentContext: parentContext,
  options: options,
  animation: animation,
);
