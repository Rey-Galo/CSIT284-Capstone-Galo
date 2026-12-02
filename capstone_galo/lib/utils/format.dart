import 'package:intl/intl.dart';

final _peso = NumberFormat.currency(symbol: '₱', decimalDigits: 2);
final _time = DateFormat('MMM d, h:mm a');

String formatPeso(num amount) => _peso.format(amount);

/// e.g. 42 -> "#0042"
String formatOrderNo(int orderNo) => '#${orderNo.toString().padLeft(4, '0')}';

/// Time since [time], e.g. "just now", "5 min ago", "1 h 5 min ago".
/// Null (server timestamp not arrived yet) counts as just now.
String formatAgo(DateTime? time, {DateTime? now}) {
  final minutes = time == null
      ? 0
      : (now ?? DateTime.now()).difference(time).inMinutes;
  if (minutes < 1) return 'just now';
  if (minutes < 60) return '$minutes min ago';
  final rest = minutes % 60;
  return '${minutes ~/ 60} h${rest == 0 ? '' : ' $rest min'} ago';
}

String formatTime(DateTime? time) =>
    time == null ? 'Just now' : _time.format(time);
