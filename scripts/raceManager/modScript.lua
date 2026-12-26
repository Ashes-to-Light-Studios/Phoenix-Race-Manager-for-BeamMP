-- Phoenix Race Manager: mod entry point. BeamNG does NOT auto-load GE extensions
-- from a mod zip; this runs as the zip is mounted and registers the client bridge.
--
-- setExtensionUnloadMode is the whole job: the mod manager loads every 'manual'
-- extension once the mod scripts have run. NEVER queueExtensionToLoad first: BeamMP
-- replaces it with a shim that shows every joining player a red "deprecated" toast.
-- The other two branches are for builds without setExtensionUnloadMode.
if setExtensionUnloadMode then
  setExtensionUnloadMode('raceManager', 'manual')
elseif queueExtensionToLoad then
  queueExtensionToLoad('raceManager')
elseif extensions and extensions.load then
  extensions.load('raceManager')
end
