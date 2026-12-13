/// An error whose message is written for people: the screens show it as it is (see friendlyError).
abstract interface class PlainError {
  String get message;
}

/// What to show for [error]: its own words when they are written for people, else a plain sentence (never a raw error).
String plainMessage(Object error) => error is PlainError ? error.message : 'Something went wrong. Please try again.';
