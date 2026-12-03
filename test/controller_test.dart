import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_platform_view/pdf_platform_view.dart';

const _codec = StandardMethodCodec();

final _position = PagePosition(
  currentPosition: const Offset(10, 20),
  zoom: 1.5,
  page: 2,
  progress: 0.25,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<MethodCall> viewCalls;
  String? viewChannel;

  setUp(() {
    viewCalls = <MethodCall>[];
    viewChannel = null;
    // Platform view ids keep increasing across tests, so the per-view
    // channel name is only known once the view is created.
    messenger.setMockMethodCallHandler(SystemChannels.platform_views,
        (call) async {
      if (call.method == 'create') {
        viewChannel = 'pdf_platform_view/view_${call.arguments['id']}';
        messenger.setMockMethodCallHandler(MethodChannel(viewChannel!),
            (call) async {
          viewCalls.add(call);
          return null;
        });
      }
      return null;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
    if (viewChannel != null) {
      messenger.setMockMethodCallHandler(MethodChannel(viewChannel!), null);
    }
  });

  Future<void> pumpPdfView(WidgetTester tester, PdfViewController controller) {
    return tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: PdfView(file: File('/tmp/doc.pdf'), controller: controller),
    ));
  }

  Future<void> sendFromPlatform(String method, [dynamic arguments]) {
    return messenger.handlePlatformMessage(viewChannel!,
        _codec.encodeMethodCall(MethodCall(method, arguments)), (_) {});
  }

  test('initialized is false before the platform view is created', () {
    expect(PdfViewController().initialized, isFalse);
  });

  test('setPagePosition before the platform view is created does not throw',
      () async {
    await expectLater(
        PdfViewController().setPagePosition(_position), completes);
  });

  testWidgets('initialized is true once the platform view is created',
      (tester) async {
    final controller = PdfViewController();
    await pumpPdfView(tester, controller);

    expect(controller.initialized, isTrue);
    expect(viewCalls.single.method, 'launch');
    expect(viewCalls.single.arguments, {'path': '/tmp/doc.pdf'});
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('a position set before creation is applied once rendered',
      (tester) async {
    final controller = PdfViewController();
    await controller.setPagePosition(_position);
    await pumpPdfView(tester, controller);
    expect(viewCalls.map((c) => c.method), ['launch']);

    await sendFromPlatform('onInitiallyRendered', 3);
    await tester.pump();

    expect(controller.rendered, isTrue);
    expect(controller.numberOfPages, 3);
    expect(viewCalls.map((c) => c.method), ['launch', 'setPagePosition']);
    expect(viewCalls.last.arguments, _position.toMap());
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('only the latest position set before creation is applied',
      (tester) async {
    final controller = PdfViewController();
    await controller.setPagePosition(PagePosition(
      currentPosition: Offset.zero,
      zoom: 1,
      page: 0,
      progress: 0,
    ));
    await controller.setPagePosition(_position);
    expect(controller.pagePosition.value, isNull);

    await pumpPdfView(tester, controller);
    await sendFromPlatform('onInitiallyRendered', 3);
    await tester.pump();

    expect(viewCalls.where((c) => c.method == 'setPagePosition').toList(),
        hasLength(1));
    expect(viewCalls.last.arguments, _position.toMap());
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('setPagePosition after rendering is sent to the platform view',
      (tester) async {
    final controller = PdfViewController();
    await pumpPdfView(tester, controller);
    await sendFromPlatform('onInitiallyRendered', 1);

    await controller.setPagePosition(_position);

    expect(viewCalls.map((c) => c.method), ['launch', 'setPagePosition']);
    expect(viewCalls.last.arguments, _position.toMap());
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
