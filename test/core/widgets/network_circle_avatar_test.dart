import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/utils/network_image_utils.dart';
import 'package:flutter_pecha/core/widgets/cached_network_image_widget.dart';
import 'package:flutter_pecha/core/widgets/network_circle_avatar.dart';
import 'package:flutter_test/flutter_test.dart';

const _url = 'https://cdn.example.com/logo.png?X-Amz-Signature=1';

Widget _host(Widget child) => MaterialApp(home: Center(child: child));

CircleAvatar _circle(WidgetTester tester) =>
    tester.widget<CircleAvatar>(find.byType(CircleAvatar));

void main() {
  testWidgets('phones paint the picture as the circle background', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const NetworkCircleAvatar(
          imageUrl: _url,
          radius: 20,
          backgroundColor: Colors.red,
          child: Text('A'),
        ),
      ),
    );

    final circle = _circle(tester);
    expect(circle.radius, 20);
    expect(circle.backgroundColor, Colors.red);
    expect(circle.backgroundImage, _url.cachedNetworkImageProvider);
    expect(circle.onBackgroundImageError, reportImageLoadError);
    expect(circle.child, isNull);
    expect(find.byType(CachedNetworkImageWidget), findsNothing);
  });

  testWidgets('web draws the picture as a widget, never as a decoration', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const NetworkCircleAvatar(
          imageUrl: _url,
          radius: 20,
          paintAsWidget: true,
          child: Text('A'),
        ),
      ),
    );

    expect(_circle(tester).backgroundImage, isNull);
    expect(find.text('A'), findsNothing);
    final picture = find.descendant(
      of: find.byType(ClipOval),
      matching: find.byType(CachedNetworkImageWidget),
    );
    expect(tester.widget<CachedNetworkImageWidget>(picture).imageUrl, _url);
    expect(tester.getSize(picture), const Size.square(40));
    expect(tester.getSize(find.byType(CircleAvatar)), const Size.square(40));
  });

  testWidgets('web starts over for another picture, not for a new signature', (
    tester,
  ) async {
    Future<Element> pump(String url) async {
      await tester.pumpWidget(
        _host(
          NetworkCircleAvatar(imageUrl: url, radius: 20, paintAsWidget: true),
        ),
      );
      return tester.element(find.byType(CachedNetworkImageWidget));
    }

    final first = await pump(_url);
    expect(
      await pump('https://cdn.example.com/logo.png?X-Amz-Signature=2'),
      same(first),
    );
    expect(await pump('https://cdn.example.com/other.png'), isNot(same(first)));
  });

  for (final url in [null, '']) {
    testWidgets('shows the child when the URL is "$url"', (tester) async {
      await tester.pumpWidget(
        _host(
          NetworkCircleAvatar(
            imageUrl: url,
            radius: 20,
            paintAsWidget: true,
            child: const Text('A'),
          ),
        ),
      );

      expect(find.text('A'), findsOneWidget);
      expect(_circle(tester).backgroundImage, isNull);
      expect(find.byType(CachedNetworkImageWidget), findsNothing);
    });
  }
}
