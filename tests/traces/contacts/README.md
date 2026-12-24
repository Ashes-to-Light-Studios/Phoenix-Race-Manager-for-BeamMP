# Contact Lab traces from the game

Every scenario the Contact Lab runs is saved on the admin's PC, in
`settings/raceManager/contactLab` in the BeamNG user folder (the lab's
**Traces** button opens it). Put a `.txt` from there in this folder and
`tests/contact_lab_test.lua` plays it back: the same frames, through the same
detector and the same server code.

`expect=` near the top of the file is what it has to play back to, `pass` or
`fail`. It is saved as what happened in the game. For a run that failed because
the detector was wrong, fix the detector and set it to `pass`.
