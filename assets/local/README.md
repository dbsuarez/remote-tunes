Files here are bundled into builds made on this computer and are never committed (see .gitignore), so personal data
stays out of the public repository.

- `youtube_lists.json`: lists the YouTube screen offers, `{"lists": [{"name": "...", "playlist": "PL...", "videos": ["id"]}]}`.
  The app keeps its own copy once it has seen them, so they stay after an update that does not carry this file.
