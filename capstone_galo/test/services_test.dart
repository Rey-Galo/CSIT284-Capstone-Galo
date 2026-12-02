import 'package:capstone_galo/models/canteen_order.dart';
import 'package:capstone_galo/models/food_item.dart';
import 'package:capstone_galo/screens/staff/menu_item_form_screen.dart';
import 'package:capstone_galo/services/config_service.dart';
import 'package:capstone_galo/services/menu_service.dart';
import 'package:capstone_galo/services/order_service.dart';
import 'package:capstone_galo/utils/format.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

const adobo = FoodItem(id: 'a', name: 'Adobo', price: 75, category: 'Meals');
const tea = FoodItem(id: 't', name: 'Iced Tea', price: 25, category: 'Drinks');

void main() {
  late FakeFirebaseFirestore db;
  setUp(() => db = FakeFirebaseFirestore());

  const lines = [
    OrderLine(menuItemId: 'a', name: 'Adobo', price: 75, qty: 2),
    OrderLine(menuItemId: 't', name: 'Iced Tea', price: 25, qty: 1),
  ];

  // fake_cloud_firestore 4.5.0 doesn't await writes made inside a transaction,
  // so runTransaction can return before the status changes. Real Firestore
  // commits first. Tests wait for the status to land before checking anything.
  Future<CanteenOrder> waitForStatus(
    OrderService service,
    String id,
    OrderStatus status,
  ) async => (await service
      .watchOrder(id)
      .firstWhere((o) => o?.status == status)
      .timeout(const Duration(seconds: 2)))!;

  group('OrderService', () {
    // placeOrder checks each line against the menu, so the dishes must exist.
    setUp(() async {
      final menu = db.collection('menu_items');
      await menu.doc('a').set(adobo.toMap());
      await menu.doc('t').set(tea.toMap());
    });

    test(
      'placeOrder creates a pending cash order with incrementing numbers',
      () async {
        final service = OrderService(db);
        final id1 = await service.placeOrder(
          studentId: 'S1',
          studentName: 'Ana',
          lines: lines,
        );
        final id2 = await service.placeOrder(
          studentId: 'S2',
          studentName: 'Ben',
          lines: lines.sublist(1),
        );

        final o1 = await service.watchOrder(id1).first;
        final o2 = await service.watchOrder(id2).first;
        expect(o1!.orderNo, 1);
        expect(o2!.orderNo, 2);
        expect(o1.status, OrderStatus.pending);
        expect(o1.total, 175);
        expect(o1.paymentMethod, CanteenOrder.cashOnPickup);
        expect(o1.items.map((l) => l.name), ['Adobo', 'Iced Tea']);
        expect(o1.createdAt, isNotNull);
      },
    );

    test('placeOrder rejects an empty cart', () {
      expect(
        () => OrderService(
          db,
        ).placeOrder(studentId: 'S1', studentName: 'Ana', lines: const []),
        throwsArgumentError,
      );
    });

    test('placeOrder refuses dishes that changed on the menu', () async {
      final service = OrderService(db);
      await db.collection('menu_items').doc('a').update({'price': 80});
      await db.collection('menu_items').doc('t').update({'available': false});

      await expectLater(
        service.placeOrder(studentId: 'S1', studentName: 'Ana', lines: lines),
        throwsA(
          isA<MenuChangedException>()
              .having((e) => e.fresh['a']?.price, 'new Adobo price', 80)
              .having((e) => e.fresh['t']?.available, 'tea available', false),
        ),
      );
      expect(await service.watchStudentOrders('S1').first, isEmpty);
    });

    test('placeOrder refuses a dish deleted from the menu', () async {
      await db.collection('menu_items').doc('t').delete();
      await expectLater(
        OrderService(
          db,
        ).placeOrder(studentId: 'S1', studentName: 'Ana', lines: lines),
        throwsA(
          isA<MenuChangedException>().having((e) => e.fresh, 'fresh', {
            't': null,
          }),
        ),
      );
    });

    test(
      'markReady moves an order from the pending to the ready queue',
      () async {
        final service = OrderService(db);
        final id = await service.placeOrder(
          studentId: 'S1',
          studentName: 'Ana',
          lines: lines,
        );
        expect(
          await service.watchOrdersByStatus(OrderStatus.pending).first,
          hasLength(1),
        );

        await service.markReady(id);
        await waitForStatus(service, id, OrderStatus.ready);

        expect(
          await service.watchOrdersByStatus(OrderStatus.pending).first,
          isEmpty,
        );
        final ready = await service
            .watchOrdersByStatus(OrderStatus.ready)
            .first;
        expect(ready.single.id, id);
        expect(ready.single.readyAt, isNotNull);
      },
    );

    test('markPickedUp closes a ready order and empties both queues', () async {
      final service = OrderService(db);
      final id = await service.placeOrder(
        studentId: 'S1',
        studentName: 'Ana',
        lines: lines,
      );
      await service.markReady(id);
      await waitForStatus(service, id, OrderStatus.ready);
      await service.markPickedUp(id);
      final order = await waitForStatus(service, id, OrderStatus.pickedUp);

      for (final s in [OrderStatus.pending, OrderStatus.ready]) {
        expect(await service.watchOrdersByStatus(s).first, isEmpty);
      }
      expect(order.closedAt, isNotNull);
      // Still in the student's history.
      expect(await service.watchStudentOrders('S1').first, hasLength(1));
    });

    test('markPickedUp refuses an order that is not ready yet', () async {
      final service = OrderService(db);
      final id = await service.placeOrder(
        studentId: 'S1',
        studentName: 'Ana',
        lines: lines,
      );
      await expectLater(service.markPickedUp(id), throwsStateError);
      expect((await service.watchOrder(id).first)!.status, OrderStatus.pending);
    });

    test('cancelOrder cancels a pending order', () async {
      final service = OrderService(db);
      final id = await service.placeOrder(
        studentId: 'S1',
        studentName: 'Ana',
        lines: lines,
      );
      await service.cancelOrder(id);

      final order = await waitForStatus(service, id, OrderStatus.cancelled);
      expect(order.closedAt, isNotNull);
      expect(
        await service.watchOrdersByStatus(OrderStatus.pending).first,
        isEmpty,
      );
    });

    test('cancelOrder refuses once the order is ready', () async {
      final service = OrderService(db);
      final id = await service.placeOrder(
        studentId: 'S1',
        studentName: 'Ana',
        lines: lines,
      );
      await service.markReady(id);
      await waitForStatus(service, id, OrderStatus.ready);
      await expectLater(service.cancelOrder(id), throwsStateError);
      expect((await service.watchOrder(id).first)!.status, OrderStatus.ready);
    });

    test('markNoShow cancels a ready order but not a pending one', () async {
      final service = OrderService(db);
      final id = await service.placeOrder(
        studentId: 'S1',
        studentName: 'Ana',
        lines: lines,
      );
      await expectLater(service.markNoShow(id), throwsStateError);

      await service.markReady(id);
      await waitForStatus(service, id, OrderStatus.ready);
      await service.markNoShow(id);
      final order = await waitForStatus(service, id, OrderStatus.cancelled);
      expect(order.closedAt, isNotNull);
      expect(
        await service.watchOrdersByStatus(OrderStatus.ready).first,
        isEmpty,
      );
    });

    test('watchStudentOrders only returns that student\'s orders', () async {
      final service = OrderService(db);
      await service.placeOrder(
        studentId: 'S1',
        studentName: 'Ana',
        lines: lines,
      );
      await service.placeOrder(
        studentId: 'S2',
        studentName: 'Ben',
        lines: lines,
      );
      final mine = await service.watchStudentOrders('S1').first;
      expect(mine.single.studentName, 'Ana');
    });
  });

  group('MenuService', () {
    test('add, toggle availability and sort by category then name', () async {
      final service = MenuService(db);
      await service.addItem(
        const FoodItem(id: '', name: 'Water', price: 15, category: 'Drinks'),
      );
      await service.addItem(
        const FoodItem(id: '', name: 'Adobo', price: 75, category: 'Meals'),
      );
      await service.addItem(
        const FoodItem(id: '', name: 'Iced Tea', price: 25, category: 'Drinks'),
      );

      var menu = await service.watchMenu().first;
      expect(menu.map((i) => i.name), ['Iced Tea', 'Water', 'Adobo']);

      await service.setAvailable(menu.first.id, false);
      menu = await service.watchMenu().first;
      expect(menu.first.available, isFalse);
    });

    test('updateItem can keep the stored availability', () async {
      final service = MenuService(db);
      await db.collection('menu_items').doc('a').set(adobo.toMap());
      await service.setAvailable('a', false); // toggled from the list
      await service.updateItem(
        const FoodItem(id: 'a', name: 'Adobo Rice', price: 75, category: 'M'),
        keepAvailability: true,
      );
      final saved = (await service.watchMenu().first).firstWhere(
        (i) => i.id == 'a',
      );
      expect(saved.name, 'Adobo Rice');
      expect(saved.available, isFalse);
    });

    test('seedSampleMenu fills the menu', () async {
      await MenuService(db).seedSampleMenu();
      expect(await MenuService(db).watchMenu().first, isNotEmpty);
    });

    test('addSamplePhotos only fills matching items without a photo', () async {
      final service = MenuService(db);
      await service.addItem(
        const FoodItem(id: '', name: 'halo-halo ', price: 50, category: 'X'),
      );
      await service.addItem(
        const FoodItem(
          id: '',
          name: 'Turon',
          price: 20,
          category: 'X',
          imageUrl: 'https://example.com/mine.jpg',
        ),
      );
      await service.addItem(
        const FoodItem(id: '', name: 'Kwek-kwek', price: 20, category: 'X'),
      );

      expect(await service.addSamplePhotos(), 1);

      final byName = {
        for (final i in await service.watchMenu().first) i.name: i.imageUrl,
      };
      expect(byName['halo-halo '], contains('Halo-Halo.jpg'));
      expect(byName['Turon'], 'https://example.com/mine.jpg');
      expect(byName['Kwek-kwek'], isNull);
    });
  });

  test('validatePrice accepts pesos with up to 2 decimals only', () {
    for (final ok in ['45', '45.5', '45.50', ' 10000 ']) {
      expect(validatePrice(ok), isNull, reason: ok);
    }
    for (final bad in [
      '',
      '0',
      '-5',
      '1.234',
      'NaN',
      'Infinity',
      '1e9',
      '10000.01',
      'abc',
    ]) {
      expect(validatePrice(bad), isNotNull, reason: bad);
    }
  });

  test('matchCategory reuses the existing spelling', () {
    const known = ['Drinks', 'Meals'];
    expect(matchCategory(' meals ', known), 'Meals');
    expect(matchCategory('Desserts', known), 'Desserts');
  });

  test('validateImageUrl allows blank or web links only', () {
    for (final ok in ['', '  ', 'https://x.com/a.jpg', 'http://x.com/a']) {
      expect(validateImageUrl(ok), isNull, reason: ok);
    }
    for (final bad in ['x.com/a.jpg', 'ftp://x.com/a', 'https://', 'adobo']) {
      expect(validateImageUrl(bad), isNotNull, reason: bad);
    }
  });

  test('formatAgo', () {
    final now = DateTime(2026, 1, 1, 12);
    String ago(int minutes) =>
        formatAgo(now.subtract(Duration(minutes: minutes)), now: now);
    expect(formatAgo(null), 'just now');
    expect(ago(0), 'just now');
    expect(ago(5), '5 min ago');
    expect(ago(60), '1 h ago');
    expect(ago(65), '1 h 5 min ago');
  });

  group('ConfigService', () {
    test('uses the default PIN until one is configured', () async {
      final service = ConfigService(db);
      expect(
        await service.verifyStaffPin(ConfigService.defaultStaffPin),
        isTrue,
      );
      await db.collection('config').doc('app').set({'staffPin': '9876'});
      expect(await service.verifyStaffPin('1234'), isFalse);
      expect(await service.verifyStaffPin('9876'), isTrue);
    });
  });

  group('Models', () {
    test('FoodItem map round-trip and blank image URL', () {
      const item = FoodItem(
        id: 'x',
        name: 'Siopao',
        price: 35,
        category: 'Snacks',
      );
      final back = FoodItem.fromMap('x', {...item.toMap(), 'imageUrl': '  '});
      expect(back.name, 'Siopao');
      expect(back.price, 35);
      expect(back.imageUrl, isNull);
      expect(back.available, isTrue);
    });

    test('CanteenOrder map round-trip', () {
      const order = CanteenOrder(
        id: 'o',
        orderNo: 7,
        studentId: 'S1',
        studentName: 'Ana',
        items: lines,
        total: 175,
        status: OrderStatus.ready,
      );
      final back = CanteenOrder.fromMap('o', order.toMap());
      expect(back.orderNo, 7);
      expect(back.status, OrderStatus.ready);
      expect(back.items.first.qty, 2);
      expect(back.total, 175);
    });

    test('OrderStatus stores snake_case names and round-trips', () {
      expect(OrderStatus.values.map((s) => s.value), [
        'pending',
        'ready',
        'picked_up',
        'cancelled',
      ]);
      for (final s in OrderStatus.values) {
        expect(OrderStatus.fromName(s.value), s);
      }
      expect(OrderStatus.fromName('bogus'), OrderStatus.pending);
      expect(OrderStatus.pickedUp.isActive, isFalse);
      expect(OrderStatus.ready.isActive, isTrue);
    });
  });
}
