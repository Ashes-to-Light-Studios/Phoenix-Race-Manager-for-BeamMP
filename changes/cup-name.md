#### Fixed

- **Start New Cup says when it will not take a name.** A cup name can have
  letters, digits, spaces and `- _ .` only. Anything else, an apostrophe say, was
  refused without a word, and one ending in a backslash never reached the server.
  Chat now tells you.
- **A car class ending in a backslash is saved** in the Garage List, without the
  backslash. It was ignored.
