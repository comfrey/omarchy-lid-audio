// Pure logic for Lid Audio (shared between QML and Node unit tests).

var ALLOWED_TIMERS = [0, 30, 60, 120]
var DEFAULT_SILENCE_CHECKS = 10 // 10 * 30s = 5 minutes

function sanitizeLabel(value, maxLen) {
  var limit = maxLen > 0 ? maxLen : 48
  var text = String(value === undefined || value === null ? "" : value)
  // Neutralize HTML/XML-shaped markup and control characters before any sink.
  text = text
    .replace(/[\u0000-\u001F\u007F]/g, " ")
    .replace(/[<>]/g, "")
    .replace(/\s+/g, " ")
    .trim()
  if (text.length > limit) {
    text = text.slice(0, Math.max(1, limit - 1)).trim() + "…"
  }
  return text
}

// Parse `pactl list sink-inputs` output and return deduplicated app names
// for active streams (Corked: no and not Mute: yes).
function parseActiveAudioApps(pactlOutput) {
  var raw = String(pactlOutput || "")
  if (!raw) return []

  var blocks = raw.split(/^Sink Input #\d+/m)
  var seen = {}
  var apps = []

  for (var i = 1; i < blocks.length; i++) {
    var block = blocks[i]
    var uncorked = /^\s*Corked:\s*no\b/m.test(block)
    if (!uncorked) continue

    var muted = /^\s*Mute:\s*yes\b/m.test(block)
    if (muted) continue

    var match = block.match(/^\s*application\.name\s*=\s*"([^"\n]*)"/m)
    if (!match) {
      match = block.match(/^\s*media\.name\s*=\s*"([^"\n]*)"/m)
    }

    var name = sanitizeLabel(match ? match[1] : "", 40)
    var key = name.toLowerCase()
    if (name && !seen[key]) {
      seen[key] = true
      apps.push(name)
      if (apps.length >= 4) break
    } else if (!name && !seen["__unnamed__"]) {
      seen["__unnamed__"] = true
      apps.push("")
    }
  }

  return apps
}

function hasActiveAudio(pactlOutput) {
  return parseActiveAudioApps(pactlOutput).length > 0
}

function primaryAppLabel(apps) {
  if (!Array.isArray(apps)) return ""
  for (var i = 0; i < apps.length; i++) {
    var clean = sanitizeLabel(apps[i], 36)
    if (clean) return clean
  }
  return ""
}

// Silence countdown only advances while the lid is actually closed.
function nextSilenceState(currentChecks, thresholdChecks, lidClosed, audioPlaying) {
  var limit = thresholdChecks > 0 ? Math.floor(thresholdChecks) : DEFAULT_SILENCE_CHECKS
  var cur = currentChecks > 0 ? Math.floor(currentChecks) : 0
  if (!lidClosed || audioPlaying) {
    return { checks: 0, shouldStop: false }
  }
  var next = cur + 1
  return { checks: next, shouldStop: next >= limit }
}

function clampTimerMinutes(value) {
  var n = Number(value)
  if (!isFinite(n)) return 0
  n = Math.round(n)
  for (var i = 0; i < ALLOWED_TIMERS.length; i++) {
    if (ALLOWED_TIMERS[i] === n) return n
  }
  return 0
}

function parsePrefs(jsonText) {
  var defaults = {
    autoSleepOnSilence: true,
    timerTotalMinutes: 0
  }
  if (!jsonText) return defaults
  try {
    var parsed = JSON.parse(String(jsonText))
    if (!parsed || typeof parsed !== "object") return defaults
    return {
      autoSleepOnSilence: typeof parsed.autoSleepOnSilence === "boolean"
        ? parsed.autoSleepOnSilence
        : defaults.autoSleepOnSilence,
      timerTotalMinutes: clampTimerMinutes(parsed.timerTotalMinutes)
    }
  } catch (e) {
    return defaults
  }
}

function serializePrefs(prefs) {
  var safe = {
    autoSleepOnSilence: !!(prefs && prefs.autoSleepOnSilence),
    timerTotalMinutes: clampTimerMinutes(prefs ? prefs.timerTotalMinutes : 0)
  }
  return JSON.stringify(safe, null, 2) + "\n"
}

if (typeof module !== "undefined") {
  module.exports = {
    ALLOWED_TIMERS: ALLOWED_TIMERS,
    DEFAULT_SILENCE_CHECKS: DEFAULT_SILENCE_CHECKS,
    sanitizeLabel: sanitizeLabel,
    parseActiveAudioApps: parseActiveAudioApps,
    hasActiveAudio: hasActiveAudio,
    primaryAppLabel: primaryAppLabel,
    nextSilenceState: nextSilenceState,
    clampTimerMinutes: clampTimerMinutes,
    parsePrefs: parsePrefs,
    serializePrefs: serializePrefs
  }
}
