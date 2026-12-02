import 'package:capstone_galo/models/canteen_order.dart';
import 'package:capstone_galo/models/food_item.dart';
import 'package:capstone_galo/screens/staff/staff_orders_screen.dart';
import 'package:capstone_galo/services/order_service.dart';
import 'package:capstone_galo/theme/app_theme.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets('staff queue shows counts and cancels only after confirm', (
    tester,
  ) async {
    final db = FakeFirebaseFirestore();
    await db
        .collection('menu_items')
        .doc('a')
        .set(
          const FoodItem(
            id: 'a',
            name: 'Adobo',
            price: 75,
            category: 'Meals',
          ).toMap(),
        );
    final orders = OrderService(db);
    for (final name in ['Ana', 'Ben']) {
      await orders.placeOrder(
        studentId: name,
        studentName: name,
        lines: const [
          OrderLine(menuItemId: 'a', name: 'Adobo', price: 75, qty: 1),
        ],
      );
    }

    await tester.pumpWidget(
      Provider.value(
        value: orders,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const StaffOrdersScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Pending (2)'), findsOneWidget);
    expect(find.text('Ready'), findsOneWidget); // no count when empty
    expect(find.text('Placed just now'), findsNWidgets(2));

    // Oldest first, so the first card is #0001.
    await tester.tap(find.byTooltip('More actions').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel order'));
    await tester.pumpAndSettle();
    expect(find.text('Cancel order #0001?'), findsOneWidget);

    // Backing out changes nothing.
    await tester.tap(find.text('Keep order'));
    await tester.pumpAndSettle();
    expect(find.text('Pending (2)'), findsOneWidget);

    await tester.tap(find.byTooltip('More actions').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel order'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Cancel order'));
    await tester.pumpAndSettle();

    expect(find.text('Pending (1)'), findsOneWidget);
    final cancelled = await orders
        .watchOrdersByStatus(OrderStatus.cancelled)
        .first;
    expect(cancelled.single.studentName, 'Ana');

    // Unmount so the 30 s "waiting time" timer is cancelled.
    await tester.pumpWidget(const SizedBox());
  });
}
