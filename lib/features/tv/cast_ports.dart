/// The two things casting the phone's music needs, whatever plays it (a TV, a computer's browser).
library;

/// The line to the device that plays.
abstract interface class CastLink {
  /// What the device is called.
  String get tv;

  void send(String kind, [Map<String, Object?> data]);

  /// What the person did on the device.
  Stream<Map<String, Object?>> get messages;

  /// The line broke and is there again: true when the device must be sent the song again.
  Stream<bool> get back;

  /// Completes when the device is gone.
  Future<void> get lost;
  bool get isLost;

  Future<void> release();
}

/// Where the device gets the phone's own files from.
abstract interface class CastSource {
  Future<void> start();
  Future<void> stop();

  /// Where the song with this library number is.
  Map<String, Object?> audioAt(int songId);

  /// Where its cover is.
  String artAt(int songId);
}
