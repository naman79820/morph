import { Controller } from "@hotwired/stimulus"

// The hover layer of a line chart: a guide line, a marker on each series
// and a tooltip with the values at the point under the pointer. Everything
// it shows was computed on the server (Charts::Line#tooltip); this only
// positions it, with transforms, and touches the page only when the point
// under the pointer changes.
export default class extends Controller {
  static targets = ["plot", "hover", "guide", "marker", "tip"]
  static values = { data: Object }

  move(event) {
    const { labels, series } = this.dataValue
    if (!labels?.length) return
    const box = this.plotTarget.getBoundingClientRect()
    const last = Math.max(labels.length - 1, 1)
    const index = Math.round(Math.min(1, Math.max(0, (event.clientX - box.left) / box.width)) * last)
    if (index === this.index && !this.hoverTarget.hidden) return
    this.index = index

    const x = (index / last) * box.width
    this.guideTarget.style.transform = `translateX(${x}px)`
    this.markerTargets.forEach((marker, i) => {
      const y = series[i].y[index]
      marker.hidden = y === null
      if (y !== null) marker.style.transform = `translate(${x}px, ${(y / 100) * box.height}px)`
    })

    const title = document.createElement("strong")
    title.textContent = labels[index]
    const rows = series.map((one) => {
      const row = document.createElement("span")
      const swatch = document.createElement("i")
      swatch.className = `tone-${one.tone}`
      row.append(swatch, `${one.name}: ${one.text[index]}`)
      return row
    })
    this.tipTarget.replaceChildren(title, ...rows)
    this.hoverTarget.hidden = false
    // Beside the guide, on whichever side has room.
    const width = this.tipTarget.offsetWidth
    const left = x + 12 + width > box.width ? x - 12 - width : x + 12
    this.tipTarget.style.transform = `translateX(${Math.max(0, left)}px)`
  }

  leave() {
    this.hoverTarget.hidden = true
    this.index = null
  }
}
