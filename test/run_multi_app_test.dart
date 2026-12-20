import 'package:flutter_test/flutter_test.dart';
import 'package:multiview_desktop/multiview_desktop.dart';

void main() {
  group('MultiAppConfig', () {
    test('defaultParams uses softCascade close mode and static default anchor', () {
      final params = MultiPlatformParams.defaultParams();

      expect(params.enableDynamicAnchor, isFalse);
      expect(params.closeMode, CloseMode.softCascade);
      expect(params.menuItems, isEmpty);
    });

    test('MultiPlatformParams stores initial taskbar menu items', () {
      const items = [
        TaskbarMenuItem(title: 'Open new window'),
        TaskbarMenuItem(title: 'Settings'),
      ];

      const params = MultiPlatformParams(menuItems: items);

      expect(params.menuItems, items);
      expect(params.menuItems.first.title, 'Open new window');
    });

    test('MultiAppConfig factory merges platform params', () {
      final config = MultiAppConfig(
        generalParams: const MultiPlatformParams(
          enableDynamicAnchor: false,
          closeMode: CloseMode.destroy,
        ),
        fileLogParams: const LogParams(enable: true, sizeKb: 512),
      );

      expect(config.generalParams.enableDynamicAnchor, isFalse);
      expect(config.generalParams.closeMode, CloseMode.destroy);
      expect(config.logParams.enable, isTrue);
      expect(config.logParams.sizeKb, 512);
    });

    test('LogParams defaults to disabled', () {
      final config = MultiAppConfig();
      expect(config.logParams.enable, isFalse);
      expect(config.logParams.sizeKb, 1024);
    });

    test('MacosPlatformParams defaults', () {
      final params = MacosPlatformParams.defaultParams();

      expect(params.saveLastWindowToReopen, isTrue);
      expect(params.onTerminate, isNull);
    });

    test('WindowsPlatformParams defaults to grouped taskbar buttons', () {
      final params = WindowsPlatformParams.defaultParams();

      expect(params.separateTaskbarButtons, isFalse);
      expect(MultiAppConfig().windowsParams.separateTaskbarButtons, isFalse);
    });
  });

  group('CloseMode', () {
    test('contains all documented strategies', () {
      expect(CloseMode.values, containsAll([
        CloseMode.none,
        CloseMode.softCascade,
        CloseMode.forceSecondary,
        CloseMode.destroy,
      ]));
    });
  });

  group('DialogOptions', () {
    test('stores modal flag and shell overrides', () {
      const options = DialogOptions(
        modal: true,
        title: 'Settings',
        shellOverrides: ViewShellOverrides(title: 'Shell'),
      );

      expect(options.modal, isTrue);
      expect(options.title, 'Settings');
      expect(options.shellOverrides?.title, 'Shell');
    });
  });
}
