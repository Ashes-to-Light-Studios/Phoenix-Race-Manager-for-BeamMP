#### Added

- **More from Ashes to Light Studios.** The download page has a strip with the
  studio's other projects (the League Manager, the Sim Racing Multiplayer
  Career Mode, the Prodigy Racing Association) and a link to all of them.
- **Results into the League Manager.** A league that runs on Phoenix Racing
  League Manager links its server with a link file made in League Setup
  (`Data/prlm.json`), and each race, heat, feature, derby and drag tournament
  goes to the league's review inbox as it closes. A server that goes online
  sends them itself; on a rented host, the feed's new League Manager page sends
  them from an admin's PC. A server with no link file shows nothing of it.
- **Results as JSON.** A linked server writes each session's results as
  `prm-results/1` JSON beside the text file, and sends it to admins' PCs with
  the text copy. The League Manager's Smart Import reads it.
- **Tonight's race from the League Manager.** A linked server's admin row has
  **Load tonight's race**: results sent afterwards name that race, so they
  arrive in the league's inbox with it chosen (and, where the league saves
  automatically, can save themselves). The League Manager page on the feed has
  the same button for rented servers.
- **Contacts log (test build).** Full admins can start a log of when cars
  touch: each game reports its own car's contacts, and the server writes a CSV
  in `Data/contacts` saying which contacts both games saw. Log only; nothing
  about a race changes. It is there to find out whether contact detection is
  reliable enough for stewards and results.
