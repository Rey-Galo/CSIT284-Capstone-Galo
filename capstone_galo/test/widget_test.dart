import 'package:capstone_galo/app.dart';
import 'package:capstone_galo/state/student_provider.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

int? selectedTab(WidgetTester tester) =>
    tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex;

void main() {
  late FakeFirebaseFirestore db;
  late StudentProvider student;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = FakeFirebaseFirestore();
    await db.collection('menu_items').add({
      'name': 'Chicken Adobo with Rice',
      'price': 75,
      'category': 'Meals',
      'available': true,
    });
    await db.collection('menu_items').add({
      'name': 'Turon',
      'price': 20,
      'category': 'Snacks',
      'available': false,
    });
    student = StudentProvider();
    await student.load();
  });

  testWidgets('menu shows items and Add updates the cart', (tester) async {
    await tester.pumpWidget(CanteenApp(firestore: db, student: student));
    await tester.pumpAndSettle();

    expect(find.text('Chicken Adobo with Rice'), findsOneWidget);
    // "Meals" appears as a category tile and under the dish name.
    expect(find.byKey(const ValueKey('cat-Meals')), findsOneWidget);
    expect(find.text('Meals'), findsNWidgets(2));
    expect(find.text('Sold out'), findsOneWidget); // Turon is unavailable
    expect(find.textContaining('selected'), findsNothing);

    await tester.tap(find.byTooltip('Add to cart'));
    await tester.pumpAndSettle();

    expect(find.text('1 item selected'), findsOneWidget);
    expect(find.textContaining('₱75.00'), findsWidgets);
  });

  testWidgets('tapping a dish opens its details page', (tester) async {
    await tester.pumpWidget(CanteenApp(firestore: db, student: student));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Chicken Adobo with Rice'));
    await tester.pumpAndSettle();

    expect(find.text('Dish details'), findsOneWidget);
    expect(find.text('Chicken Adobo with Rice'), findsOneWidget);

    await tester.tap(find.byTooltip('Add to cart'));
    await tester.pumpAndSettle();
    expect(find.text('1 item selected'), findsOneWidget);

    // The cart bar goes back to the Cart tab, not a second cart screen.
    await tester.tap(find.text('1 item selected'));
    await tester.pumpAndSettle();
    expect(selectedTab(tester), 2);
    expect(find.text('Place Order'), findsOneWidget);
  });

  testWidgets('navbar switches between Menu, Orders and Cart', (tester) async {
    await tester.pumpWidget(CanteenApp(firestore: db, student: student));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Orders'));
    await tester.pumpAndSettle();
    expect(find.text('No orders yet.'), findsOneWidget);

    await tester.tap(find.text('Menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Add to cart'));
    await tester.pumpAndSettle();
    // Cart badge on the navbar.
    expect(
      find.descendant(of: find.byType(Badge), matching: find.text('1')),
      findsOneWidget,
    );

    await tester.tap(find.text('Cart'));
    await tester.pumpAndSettle();
    expect(find.text('Checkout'), findsOneWidget);
    expect(find.text('Place Order'), findsOneWidget);
  });

  testWidgets('category tiles and search filter the menu', (tester) async {
    await tester.pumpWidget(CanteenApp(firestore: db, student: student));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('cat-Snacks')));
    await tester.pumpAndSettle();
    expect(find.text('Turon'), findsOneWidget);
    expect(find.text('Chicken Adobo with Rice'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('cat-All')));
    await tester.enterText(find.byType(SearchBar), 'adobo');
    await tester.pumpAndSettle();
    expect(find.text('Chicken Adobo with Rice'), findsOneWidget);
    expect(find.text('Turon'), findsNothing);

    // Search also matches the category.
    await tester.enterText(find.byType(SearchBar), 'snacks');
    await tester.pumpAndSettle();
    expect(find.text('Turon'), findsOneWidget);
    expect(find.text('Chicken Adobo with Rice'), findsNothing);

    await tester.enterText(find.byType(SearchBar), 'pizza');
    await tester.pumpAndSettle();
    expect(find.text('No dishes match your search.'), findsOneWidget);

    await tester.tap(find.text('Clear filters'));
    await tester.pumpAndSettle();
    expect(find.text('Turon'), findsOneWidget);
    expect(find.text('Chicken Adobo with Rice'), findsOneWidget);
  });

  testWidgets('placing an order shows the live status screen', (tester) async {
    await tester.pumpWidget(CanteenApp(firestore: db, student: student));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Add to cart'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1 item selected'));
    await tester.pumpAndSettle();
    expect(find.text('Checkout'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Student ID'),
      '2021-00123',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Name'),
      'Juan Dela Cruz',
    );
    await tester.tap(find.text('Place Order'));
    await tester.pumpAndSettle();

    expect(find.text('#0001'), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);
    expect(student.studentId, '2021-00123');

    // Staff marks it ready -> the student's screen updates by itself.
    final order = (await db.collection('orders').get()).docs.single;
    await order.reference.update({'status': 'ready'});
    await tester.pumpAndSettle();

    expect(find.text('Ready'), findsOneWidget);
    expect(find.textContaining('ready for pickup'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('Back to menu'), 200);
    await tester.tap(find.text('Back to menu'));
    await tester.pumpAndSettle();
    expect(selectedTab(tester), 0);
  });

  testWidgets('"Not you?" forgets the saved student', (tester) async {
    await student.save('2021-00123', 'Juan Dela Cruz');
    await tester.pumpWidget(CanteenApp(firestore: db, student: student));
    await tester.pumpAndSettle();
    expect(find.text('Student 2021-00123'), findsOneWidget);

    await tester.tap(find.byType(CircleAvatar)); // opens the drawer
    await tester.pumpAndSettle();
    await tester.tap(find.text('Switch student'));
    await tester.pumpAndSettle();
    expect(find.text('Not 2021-00123?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Switch student'));
    await tester.pumpAndSettle();

    expect(student.hasStudent, isFalse);
    expect(find.text('Student'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('student_id'), isNull);

    // The checkout form no longer shows the old student.
    await tester.tap(find.byTooltip('Add to cart'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1 item selected'));
    await tester.pumpAndSettle();
    expect(find.text('2021-00123'), findsNothing);
    expect(find.text('Juan Dela Cruz'), findsNothing);
  });

  Future<void> fillCartAndPlace(
    WidgetTester tester, {
    String id = '2021-00123',
  }) async {
    await tester.tap(find.byTooltip('Add to cart'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1 item selected'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Student ID'),
      id,
    );
    await tester.enterText(find.widgetWithText(TextFormField, 'Name'), 'Juan');
    await tester.tap(find.text('Place Order'));
    await tester.pumpAndSettle();
  }

  testWidgets('Place Order works again after a successful order', (
    tester,
  ) async {
    await tester.pumpWidget(CanteenApp(firestore: db, student: student));
    await tester.pumpAndSettle();
    await fillCartAndPlace(tester);
    expect(find.text('#0001'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Add to cart'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1 item selected'));
    await tester.pumpAndSettle();

    // Regression: the button used to stay a disabled spinner.
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Place Order'),
    );
    expect(button.onPressed, isNotNull);
  });

  testWidgets('a dish repriced meanwhile updates the cart instead', (
    tester,
  ) async {
    await tester.pumpWidget(CanteenApp(firestore: db, student: student));
    await tester.pumpAndSettle();
    final adobo =
        (await db
                .collection('menu_items')
                .where('name', isEqualTo: 'Chicken Adobo with Rice')
                .get())
            .docs
            .single;

    await tester.tap(find.byTooltip('Add to cart'));
    await tester.pumpAndSettle();
    await adobo.reference.update({'price': 80});
    await tester.pumpAndSettle();
    await tester.tap(find.text('1 item selected'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Student ID'),
      '2021-00123',
    );
    await tester.enterText(find.widgetWithText(TextFormField, 'Name'), 'Juan');
    await tester.tap(find.text('Place Order'));
    await tester.pumpAndSettle();

    expect(find.text('The menu changed'), findsOneWidget);
    expect(find.textContaining('is now ₱80.00'), findsOneWidget);
    expect((await db.collection('orders').get()).docs, isEmpty);
  });

  testWidgets('student IDs are saved in uppercase', (tester) async {
    await tester.pumpWidget(CanteenApp(firestore: db, student: student));
    await tester.pumpAndSettle();
    await fillCartAndPlace(tester, id: 'abc-1');
    expect(student.studentId, 'ABC-1');
    final order = (await db.collection('orders').get()).docs.single;
    expect(order['studentId'], 'ABC-1');
  });

  testWidgets('checkout meets tap target and label guidelines', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(CanteenApp(firestore: db, student: student));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Add to cart'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1 item selected'));
    await tester.pumpAndSettle();

    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });
}
