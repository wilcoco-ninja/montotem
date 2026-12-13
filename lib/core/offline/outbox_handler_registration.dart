typedef OutboxHandler = Future<bool> Function(Map<String, dynamic> payload);

class OutboxHandlerRegistration {
  const OutboxHandlerRegistration({required this.kind, required this.handler});

  final String kind;
  final OutboxHandler handler;
}
