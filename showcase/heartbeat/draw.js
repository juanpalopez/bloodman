// Draws the logo with one square for each container. Shared by page.html and race.html.
const SIDES = [[215, 28, 42], [122, 12, 25]], DEAD = 255
const calm = matchMedia("(prefers-reduced-motion: reduce)").matches

class Logo {
  constructor(canvas, cells, rate) {
    Object.assign(this, { canvas, cells, rate, pen: canvas.getContext("2d"), still: calm, phases: [], at: 0, born: new Float64Array(cells.length).fill(-1e9) })
    const rows = Math.max(...cells.map(c => c[0])) + 1, cols = Math.max(...cells.map(c => c[1])) + 1
    this.size = Math.max(4, Math.floor(1400 / rows))
    canvas.width = cols * this.size; canvas.height = rows * this.size
  }
  // `phases` has a byte for each cell: where it is in its beat, from 0 to 254, or 255 when it is silent.
  set(phases, at) {
    for (let i = 0; i < phases.length; i++) if (phases[i] !== DEAD && (this.phases[i] ?? DEAD) === DEAD) this.born[i] = at
    this.phases = phases; this.at = at
  }
  draw(now) {
    const { pen, size, still } = this
    pen.fillStyle = "#100F14"; pen.fillRect(0, 0, this.canvas.width, this.canvas.height)
    this.cells.forEach(([row, col, side], i) => {
      const p = this.phases[i] ?? DEAD
      if (p === DEAD) pen.fillStyle = "#1E1D23"
      else {
        const wave = Math.max(0, Math.cos(2 * Math.PI * (p / 255 + this.rate * (now - this.at) / 1000))) ** 2
        const light = still ? .9 : .32 + .78 * wave, fresh = still ? 0 : Math.max(0, 1 - (now - this.born[i]) / 700)
        pen.fillStyle = `rgb(${SIDES[side].map(v => Math.min(255, v * light + (248 - v * light) * fresh * .8))})`
      }
      pen.fillRect(col * size, row * size, size * .86, size * .86)
    })
  }
}
