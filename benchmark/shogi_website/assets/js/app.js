const themeStorageKey = "shogi-theme"

const applyTheme = (theme) => {
  const normalizedTheme = theme === "dark" ? "dark" : "light"
  document.documentElement.dataset.theme = normalizedTheme
  document.querySelectorAll("[data-theme-toggle]").forEach((button) => {
    button.textContent = normalizedTheme === "dark" ? "☀" : "🌙"
    button.setAttribute(
      "aria-label",
      normalizedTheme === "dark" ? "Usar tema claro" : "Usar tema escuro"
    )
  })
}

applyTheme(localStorage.getItem(themeStorageKey) || "light")

document.addEventListener("click", (event) => {
  const button = event.target.closest("[data-theme-toggle]")

  if (!button) return

  const nextTheme = document.documentElement.dataset.theme === "dark" ? "light" : "dark"
  localStorage.setItem(themeStorageKey, nextTheme)
  applyTheme(nextTheme)
})

import "../css/app.css"
import "phoenix_html"
import { Socket } from "phoenix"
import { LiveSocket } from "phoenix_live_view"

let csrfToken = document
  .querySelector("meta[name='csrf-token']")
  .getAttribute("content")

let liveSocket = new LiveSocket("/live", Socket, {
  params: { _csrf_token: csrfToken }
})

liveSocket.connect()

window.liveSocket = liveSocket
