#### Fixed

- **Resizing the panel.** Letting go of the resize grip could drop the last
  bit of the drag and put a `Cannot read properties of null` error in the game
  log. The panel now keeps the size it had when you let go.
