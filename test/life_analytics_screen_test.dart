import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/features/life_analytics/life_analytics_screen.dart';

void main() {
  testWidgets('analytics fits a Fold cover and distinguishes empty history', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(240, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          vaultControllerProvider.overrideWith((ref) => VaultController()),
        ],
        child: const MaterialApp(home: LifeAnalyticsScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Аналитика'), findsOneWidget);
    expect(find.text('0 зап.'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('health chart preserves a recorded zero and exposes its source', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final now = DateTime.now();
    final vault = VaultController();
    vault.index.rebuild([
      VaultDocument(
        path: 'Daily/Synthetic.md',
        bytes: Uint8List.fromList(
          utf8.encode(
            '---\ncreated: ${lifeDay(now)}\nstep: 0\n---\n# Synthetic day\n',
          ),
        ),
        modifiedAt: now,
      ),
    ]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [vaultControllerProvider.overrideWith((ref) => vault)],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: const LifeAnalyticsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Здоровье'));
    await tester.pumpAndSettle();
    expect(find.text('0 шагов'), findsWidgets);
    expect(find.textContaining('Дней с данными: 1 из 30'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Synthetic day'),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Synthetic day'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
