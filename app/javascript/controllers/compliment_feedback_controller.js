import { Controller } from "@hotwired/stimulus"

const soundPreferenceKey = "suksuk-praise:compliment-sound"
const handledComplimentIds = new Set()

export default class extends Controller {
  static targets = ["audio", "soundToggle", "success"]

  initialize() {
    this.soundEnabled = true
    this.loadSoundPreference()
  }

  connect() {
    this.loadSoundPreference()
    this.updateSoundToggle()
  }

  loadSoundPreference() {
    try {
      this.soundEnabled = localStorage.getItem(soundPreferenceKey) !== "off"
    } catch {
      // The browser can block access to storage.
    }
  }

  disconnect() {
    if (this.hasAudioTarget) this.audioTarget.pause()
  }

  toggleSound() {
    this.soundEnabled = !this.soundEnabled
    this.updateSoundToggle()
    if (!this.soundEnabled && this.hasAudioTarget) this.audioTarget.pause()

    try {
      localStorage.setItem(soundPreferenceKey, this.soundEnabled ? "on" : "off")
    } catch {
      // Keep the current page preference when storage is unavailable.
    }
  }

  successTargetConnected(signal) {
    const count = signal.parentElement.querySelector("strong")
    const { complimentId, increment } = signal.dataset
    signal.remove()

    if (!count || handledComplimentIds.has(complimentId)) return
    handledComplimentIds.add(complimentId)

    const indicator = document.createElement("span")
    indicator.className = "compliment-feedback-increment"
    indicator.textContent = increment
    indicator.setAttribute("aria-hidden", "true")
    indicator.setAttribute("data-turbo-temporary", "")
    count.appendChild(indicator)
    setTimeout(() => indicator.remove(), 500)

    this.playSound()
  }

  updateSoundToggle() {
    if (this.hasSoundToggleTarget) {
      this.soundToggleTarget.setAttribute("aria-checked", String(this.soundEnabled))
    }
  }

  async playSound() {
    if (!this.soundEnabled || !this.hasAudioTarget || !this.audioTarget.paused) return

    try {
      this.audioTarget.currentTime = 0
      await this.audioTarget.play()
    } catch {
      // The browser or audio asset can prevent playback.
    }
  }
}
