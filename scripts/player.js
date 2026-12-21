((action, expected) => {
  const spotify = location.hostname === 'open.spotify.com';
  const music = location.hostname === 'music.youtube.com';
  const kk = location.hostname === 'play.kkbox.com';
  const media = kk ? Array.from(document.querySelectorAll('audio, video')).filter(m => m.currentSrc || m.srcObject) : [];
  const video = kk ? (media.find(m => !m.paused) || media[0]) : document.querySelector('#movie_player video.html5-main-video') ||
    document.querySelector('#shorts-player video.html5-main-video') ||
    (music ? document.querySelector('ytmusic-player video') : null);
  const kkButton = pattern => Array.from(document.querySelectorAll('button, [role=button]')).find(b =>
    !b.disabled && b.getAttribute('aria-disabled') !== 'true' && b.getClientRects().length &&
    pattern.test((b.getAttribute('aria-label') || b.title || '').trim()));
  const pause = /^(pause|暫停|暂停)$/i;
  const playLabel = /^(play|播放)$/i;
  const btn = kk ? (kkButton(pause) || kkButton(playLabel)) : document.querySelector('button[data-testid=control-button-playpause]');
  const key = [performance.timeOrigin,location.pathname,new URL(location.href).searchParams.get('v')].join(':');
  const id = Array.from(key).reduce((n,c) => Math.imul(n ^ c.charCodeAt(0),16777619) >>> 0,2166136261);
  let state = 'none';
  if ((spotify || kk && !video) && btn) {
    const label = btn.getAttribute('aria-label') || btn.title || '';
    state = /pause|暫停|暂停/i.test(label) ? 'playing' : /play|播放/i.test(label) ? 'paused' : 'unknown';
  } else if (!spotify && video && (video.currentSrc || video.srcObject)) {
    state = video.paused || video.ended ? 'paused' : 'playing';
  }
  if (action === 5) return state + ':' + id;
  if (action === 4) return state === 'none' ? 'missing' : 'found';
  if (!expected || id !== expected) return 'changed';
  if (state !== 'paused' && state !== 'playing') return 'missing';
  if (action === 6 || action === 7) {
    const play = action === 6;
    if ((state === 'playing') === play) return 'ok';
    if (spotify || (kk && !video)) btn.click();
    else if (play) video.play().catch(() => {});
    else video.pause();
    return 'ok';
  }
  if (action !== 2 && action !== 3) return 'missing';
  const next = action === 2;
  const button = kk ? kkButton(next ? /^(next( track| song)?|下一首|下一曲)$/i : /^(previous( track| song)?|上一首|上一曲)$/i) : document.querySelector(spotify ?
    (next ? '[data-testid=control-button-skip-forward]' : '[data-testid=control-button-skip-back]') :
    music ? (next ? 'ytmusic-player-bar .next-button' : 'ytmusic-player-bar .previous-button') :
    (next ? '#movie_player .ytp-next-button' : '#movie_player .ytp-prev-button'));
  if (!button || button.disabled) return 'missing';
  button.click();
  return 'ok';
})(ACTION, EXPECTED)
