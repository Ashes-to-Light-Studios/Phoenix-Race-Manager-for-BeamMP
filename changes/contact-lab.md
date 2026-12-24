#### Added

- **Contact Lab (test).** A full admin can test contact detection alone, on their
  own server, with two or more cars they spawned: Admin tab, Contacts (test).
  The other cars hold still, ram you or ram each other, and six scenarios
  (head-on, rear-end, T-bone, side rub, parked car, three-car pile-up) run
  themselves and say PASS or FAIL. Lag can be simulated on one car. Every
  contact is listed with its attacker, sides, closing speed, damage, grade and
  points. It writes nothing to results, the cup, Discord or the League Manager.

#### Changed

- **Contacts log (test).** Each contact now says which car hit which, where, how
  fast they closed, the damage from that hit alone, and light, medium or heavy.
  It tells apart several cars of one player, and works on games that list no
  collisions, marking those contacts inferred. The CSV has new columns.
