import 'package:go_router/go_router.dart';

class RouteTable {
  const RouteTable._();

  static bool containsPath(Iterable<RouteBase> routes, String path) {
    final uri = Uri.tryParse(path);
    if (uri == null) return false;
    return routes.any((route) => _matches(route, uri.path));
  }

  static bool _matches(RouteBase route, String path) {
    if (route is! GoRoute) return false;

    final expected = route.path.split('/').where((part) => part.isNotEmpty);
    final actual = path.split('/').where((part) => part.isNotEmpty).toList();
    final expectedParts = expected.toList();
    if (expectedParts.length != actual.length) return false;

    for (var index = 0; index < expectedParts.length; index++) {
      final segment = expectedParts[index];
      if (segment.startsWith(':')) {
        if (actual[index].isEmpty) return false;
      } else if (segment != actual[index]) {
        return false;
      }
    }
    return true;
  }
}
