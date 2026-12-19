class ActionGuard {
  bool _active = false;

  bool tryAcquire() {
    if (_active) return false;
    _active = true;
    return true;
  }

  void release() {
    _active = false;
  }
}
