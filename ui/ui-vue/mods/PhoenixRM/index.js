// Phoenix Race Manager: registers the lobby page with the game. The game runs this
// when the mod is mounted, which is during the join, and onUnload when it goes.
// lua/ge/extensions/raceManager/lobby.lua opens the page.
import { useBridge } from "@/bridge"
import Lobby from "./Lobby.vue"

const { lua } = useBridge()

const SOURCE = "PhoenixRM.routes"

const routes = [
  {
    path: "/phoenix-lobby",
    name: "phoenixLobby", // D.ROUTE in lobby.lua
    component: Lobby,
    meta: {
      infoBar: { visible: false, showSysInfo: false },
      topBar: { visible: false },
      // Left on, behind the page: hidden, they leave the DOM, and BeamMP's Chat and
      // Session apps throw on every update until they are back.
      uiApps: { shown: true },
      // Escape goes back to the track.
      luaRoute: { title: "Phoenix Race Manager", backTarget: "play" },
    },
  },
]

export async function onLoad() {
  // The page's side first: lobby.lua takes the router knowing it as ready to draw.
  window.bngRoutes.add([{ path: SOURCE, routes }])
  const result = await lua.extensions.ui_router_routeManager.registerModRoutes(
    SOURCE,
    routes.map(({ path, name, meta }) => ({ path, name, meta })),
  )
  if (!result?.success) {
    window.bngRoutes.remove([SOURCE])
    console.error("PhoenixRM: the game refused the lobby page", result?.errors)
  }
}

export async function onUnload() {
  window.bngRoutes.remove([SOURCE])
  await lua.extensions.ui_router_routeManager.unregisterModRoutes(SOURCE, { fallbackRoute: "menu" })
}
