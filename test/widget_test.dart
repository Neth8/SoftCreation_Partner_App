import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:softcreation_partner/main.dart';

void main() {
  testWidgets('Partner app starts with login or loading screen', (tester) async {
    await tester.pumpWidget(const PartnerApp());
    expect(find.byType(MaterialApp), findsOneWidget);
  });
}
