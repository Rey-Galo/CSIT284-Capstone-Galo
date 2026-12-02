import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/canteen_order.dart';
import '../models/food_item.dart';

/// Thrown by [OrderService.placeOrder] when a dish in the order was deleted,
/// sold out or repriced after it went into the cart. No order is written.
class MenuChangedException implements Exception {
  const MenuChangedException(this.fresh);

  /// Changed item ID → its current menu entry (null if it was deleted).
  final Map<String, FoodItem?> fresh;

  @override
  String toString() => 'MenuChangedException(${fresh.keys.join(', ')})';
}

class OrderService {
  OrderService(this._db);

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> get _orders =>
      _db.collection('orders');

  CollectionReference<Map<String, dynamic>> get _menu =>
      _db.collection('menu_items');

  DocumentReference<Map<String, dynamic>> get _config =>
      _db.collection('config').doc('app');

  /// Creates a pending, cash-on-pickup order and returns its document ID.
  ///
  /// Each line is checked against the live menu in the same transaction: a
  /// deleted, sold-out or repriced dish throws [MenuChangedException].
  ///
  /// The short pickup number (`orderNo`) comes from the `config/app.nextOrderNo`
  /// counter, incremented in the same transaction so two students never get
  /// the same number.
  Future<String> placeOrder({
    required String studentId,
    required String studentName,
    required List<OrderLine> lines,
  }) async {
    if (lines.isEmpty) throw ArgumentError('Cannot place an empty order.');
    final orderRef = _orders.doc();
    final total = lines.fold<double>(0, (acc, l) => acc + l.subtotal);

    final changed = await _db.runTransaction((tx) async {
      // All reads come before any write, as Firestore transactions require.
      final changed = <String, FoodItem?>{};
      for (final line in lines) {
        final snap = await tx.get(_menu.doc(line.menuItemId));
        final item = snap.exists
            ? FoodItem.fromMap(snap.id, snap.data()!)
            : null;
        if (item == null || !item.available || item.price != line.price) {
          changed[line.menuItemId] = item;
        }
      }
      if (changed.isNotEmpty) return changed;

      final config = await tx.get(_config);
      final orderNo = (config.data()?['nextOrderNo'] as num?)?.toInt() ?? 1;
      tx.set(_config, {'nextOrderNo': orderNo + 1}, SetOptions(merge: true));
      tx.set(orderRef, {
        ...CanteenOrder(
          id: orderRef.id,
          orderNo: orderNo,
          studentId: studentId,
          studentName: studentName,
          items: lines,
          total: total,
          status: OrderStatus.pending,
        ).toMap(),
        'createdAt': FieldValue.serverTimestamp(),
      });
      return changed;
    });
    // Thrown out here, not inside the transaction, so the platform can't
    // wrap it in its own error type.
    if (changed.isNotEmpty) throw MenuChangedException(changed);
    return orderRef.id;
  }

  /// Live updates for one order (null if it was deleted).
  Stream<CanteenOrder?> watchOrder(String id) => _orders
      .doc(id)
      .snapshots()
      .map((d) => d.exists ? CanteenOrder.fromMap(d.id, d.data()!) : null);

  /// A student's orders, newest first.
  Stream<List<CanteenOrder>> watchStudentOrders(String studentId) => _orders
      .where('studentId', isEqualTo: studentId)
      .snapshots()
      .map((snap) => _sorted(snap, newestFirst: true));

  /// Staff queue: pending orders oldest first; ready orders newest first.
  Stream<List<CanteenOrder>> watchOrdersByStatus(OrderStatus status) => _orders
      .where('status', isEqualTo: status.value)
      .snapshots()
      .map((snap) => _sorted(snap, newestFirst: status == OrderStatus.ready));

  Future<void> markReady(String id) => _changeStatus(
    id,
    from: OrderStatus.pending,
    to: OrderStatus.ready,
    timestampField: 'readyAt',
  );

  /// Staff: the student collected and paid. Removes it from the staff queue.
  Future<void> markPickedUp(String id) => _changeStatus(
    id,
    from: OrderStatus.ready,
    to: OrderStatus.pickedUp,
    timestampField: 'closedAt',
  );

  /// Student or staff: cancel an order the canteen hasn't finished yet.
  Future<void> cancelOrder(String id) => _changeStatus(
    id,
    from: OrderStatus.pending,
    to: OrderStatus.cancelled,
    timestampField: 'closedAt',
  );

  /// Staff: a ready order nobody came for. Stored as cancelled.
  Future<void> markNoShow(String id) => _changeStatus(
    id,
    from: OrderStatus.ready,
    to: OrderStatus.cancelled,
    timestampField: 'closedAt',
  );

  /// Moves an order from [from] to [to] inside a transaction, so two phones
  /// can't race (e.g. a student cancelling while staff mark it ready).
  /// Throws a [StateError] if the order is no longer in [from].
  Future<void> _changeStatus(
    String id, {
    required OrderStatus from,
    required OrderStatus to,
    required String timestampField,
  }) => _db.runTransaction((tx) async {
    final ref = _orders.doc(id);
    final snap = await tx.get(ref);
    final current = OrderStatus.fromName(snap.data()?['status'] as String?);
    if (!snap.exists || current != from) {
      throw StateError('Order is already ${current.label.toLowerCase()}.');
    }
    tx.update(ref, {
      'status': to.value,
      timestampField: FieldValue.serverTimestamp(),
    });
  });

  // Sorting is done on the client so these queries need no composite index.
  List<CanteenOrder> _sorted(
    QuerySnapshot<Map<String, dynamic>> snap, {
    required bool newestFirst,
  }) {
    final orders = snap.docs
        .map((d) => CanteenOrder.fromMap(d.id, d.data()))
        .toList();
    // An order whose server timestamp hasn't arrived yet counts as newest.
    final far = DateTime(9999);
    orders.sort((a, b) {
      final cmp = (a.createdAt ?? far).compareTo(b.createdAt ?? far);
      return newestFirst ? -cmp : cmp;
    });
    return orders;
  }
}
