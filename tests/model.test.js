const test = require('node:test');
const assert = require('node:assert/strict');
const Model = require('../Model.js');

test('sanitizeLabel neutralizes markup-shaped input and control chars', () => {
  const dirty = '<img src="https://example.invalid/tracker">\n\t<b>YouTube</b>';
  const clean = Model.sanitizeLabel(dirty, 48);
  assert.equal(clean.includes('<'), false);
  assert.equal(clean.includes('>'), false);
  assert.equal(clean.includes('\n'), false);
  assert.equal(clean.includes('\t'), false);
  assert.ok(clean.length <= 48);
});

test('sanitizeLabel clamps long app names with ellipsis', () => {
  const longName = 'A'.repeat(120);
  const clean = Model.sanitizeLabel(longName, 20);
  assert.equal(clean.length, 20);
  assert.ok(clean.endsWith('…'));
});

test('parseActiveAudioApps detects uncorked, unmuted playback and ignores corked/muted streams', () => {
  const sample = [
    'Sink Input #10',
    '\tCorked: yes',
    '\tMute: no',
    '\tProperties:',
    '\t\tapplication.name = "Paused Player"',
    'Sink Input #11',
    '\tCorked: no',
    '\tMute: yes',
    '\tProperties:',
    '\t\tapplication.name = "Muted Browser"',
    'Sink Input #12',
    '\tCorked: no',
    '\tMute: no',
    '\tProperties:',
    '\t\tapplication.name = "Google Chrome"',
    'Sink Input #13',
    '\tCorked: no',
    '\tMute: no',
    '\tProperties:',
    '\t\tapplication.name = "Google Chrome"',
  ].join('\n');

  const apps = Model.parseActiveAudioApps(sample);
  assert.deepEqual(apps, ['Google Chrome']);
  assert.equal(Model.hasActiveAudio(sample), true);
  assert.equal(Model.primaryAppLabel(apps), 'Google Chrome');
});

test('parseActiveAudioApps sanitizes untrusted application.name markup', () => {
  const sample = [
    'Sink Input #99',
    '\tCorked: no',
    '\tMute: no',
    '\tProperties:',
    '\t\tapplication.name = "<a href=evil>Cast</a>"',
  ].join('\n');

  const apps = Model.parseActiveAudioApps(sample);
  assert.equal(apps.length, 1);
  assert.equal(apps[0].includes('<'), false);
  assert.equal(apps[0].includes('>'), false);
});

test('nextSilenceState never counts down while lid is open', () => {
  const res = Model.nextSilenceState(4, 10, false, false);
  assert.deepEqual(res, { checks: 0, shouldStop: false });
});

test('nextSilenceState resets when audio plays while lid is closed', () => {
  const res = Model.nextSilenceState(7, 10, true, true);
  assert.deepEqual(res, { checks: 0, shouldStop: false });
});

test('nextSilenceState increments while closed and silent and stops at threshold', () => {
  let state = { checks: 0, shouldStop: false };
  for (let i = 1; i < 10; i++) {
    state = Model.nextSilenceState(state.checks, 10, true, false);
    assert.equal(state.checks, i);
    assert.equal(state.shouldStop, false);
  }
  state = Model.nextSilenceState(state.checks, 10, true, false);
  assert.equal(state.checks, 10);
  assert.equal(state.shouldStop, true);
});

test('parsePrefs validates and clamps persisted state safely', () => {
  assert.deepEqual(Model.parsePrefs('not json'), {
    autoSleepOnSilence: true,
    timerTotalMinutes: 0,
  });
  assert.deepEqual(
    Model.parsePrefs('{"autoSleepOnSilence":false,"timerTotalMinutes":60}'),
    { autoSleepOnSilence: false, timerTotalMinutes: 60 }
  );
  assert.deepEqual(
    Model.parsePrefs('{"autoSleepOnSilence":"yes","timerTotalMinutes":999}'),
    { autoSleepOnSilence: true, timerTotalMinutes: 0 }
  );
});
