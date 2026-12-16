// The hero animation (/photo → menu → iPhone → saved → Claude reads it) and the copy button.
// ?step=N freezes the animation after step N (for screenshots); reduced motion shows the last step.
(() => {
  const demo = document.getElementById('demo');
  if (demo) {
    const $ = (s) => demo.querySelector(s);
    const typed = $('#t-typed');
    const lines = ['.t-run', '.t-wait', '.t-saved', '.t-read', '.t-reply'].map($);
    const menu = $('.cmenu'), parent = $('.cm-parent'), take = $('.cm-take'), phone = $('.phone');
    let timers = [];

    const reset = () => {
      timers.forEach(clearTimeout); timers = [];
      typed.textContent = '';
      lines.forEach((l) => l.classList.remove('on', 'gone'));
      menu.classList.remove('on', 'sub');
      parent.classList.remove('hl'); take.classList.remove('hl');
      phone.classList.remove('on', 'snap', 'use');
    };

    // [pause before the step in ms, what happens]
    const steps = [
      ...[...'/photo'].map((ch, i) => [i ? 110 : 600, () => { typed.textContent += ch; }]),
      [450, () => { $('.t-run').classList.add('on'); $('.t-wait').classList.add('on'); }],
      [500, () => menu.classList.add('on')],
      [600, () => parent.classList.add('hl')],
      [350, () => menu.classList.add('sub')],
      [500, () => take.classList.add('hl')],
      [550, () => menu.classList.remove('on', 'sub')],
      [300, () => phone.classList.add('on')],
      [1300, () => phone.classList.add('snap')],
      [600, () => phone.classList.add('use')],
      [900, () => phone.classList.remove('on')],
      [350, () => { $('.t-wait').classList.add('gone'); $('.t-saved').classList.add('on'); }],
      [700, () => $('.t-read').classList.add('on')],
      [900, () => $('.t-reply').classList.add('on')],
    ];

    const play = () => {
      reset();
      let t = 0;
      for (const [pause, fn] of steps) { t += pause; timers.push(setTimeout(fn, t)); }
      timers.push(setTimeout(play, t + 7000));   // loop
    };
    const freeze = (n) => {
      reset();
      demo.classList.add('frozen');
      steps.slice(0, n).forEach(([, fn]) => fn());
    };

    const frozenAt = new URLSearchParams(location.search).get('step');
    if (frozenAt !== null) freeze(Number(frozenAt));
    else if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) freeze(steps.length);
    else play();
    document.getElementById('replay')?.addEventListener('click', () => { demo.classList.remove('frozen'); play(); });
  }

  const copy = document.getElementById('copy');
  copy?.addEventListener('click', async () => {
    const text = document.getElementById('oneliner').textContent.trim();
    try { await navigator.clipboard.writeText(text); copy.textContent = 'Copied'; }
    catch { copy.textContent = 'Select & copy'; }
    setTimeout(() => { copy.textContent = 'Copy'; }, 1800);
  });
})();
