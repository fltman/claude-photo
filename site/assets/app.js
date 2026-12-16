// The hero animation, in two scenes that take turns:
//   0. the camera: /photo → menu → Take Photo → iPhone → saved → Claude describes it
//   1. the library: "/photo the two receipts from yesterday" → Photos picker → two picked → Claude reads them
// ?scene=0|1&step=N freezes a scene after step N (for screenshots); reduced motion shows scene 0 finished.
(() => {
  const demo = document.getElementById('demo');
  if (demo) {
    const $ = (s) => demo.querySelector(s);
    const typed = $('#t-typed');
    const L = { run: $('.t-run'), wait: $('.t-wait'), saved: $('.t-saved'), read: $('.t-read'), reply: $('.t-reply') };
    const menu = $('.cmenu'), parent = $('.cm-parent'), take = $('.cm-take'), phone = $('.phone');
    const picker = $('.picker'), pkA = $('.pk-a'), pkB = $('.pk-b'), pkCount = $('.pk-count');
    const on = (el, ...c) => el.classList.add(...c);
    const off = (el, ...c) => el.classList.remove(...c);

    const scenes = [
      {
        prompt: '/photo', speed: 110,
        lines: {
          run: '<span class="t-dot">●</span> <b>Bash</b>(claude-photo photo)',
          wait: '  ⎿ Waiting for the photo …',
          saved: '  ⎿ <span class="t-path">photos/photo-20261216-045033.jpg</span>',
          read: '<span class="t-dot">●</span> <b>Read</b>(photos/photo-20261216-045033.jpg)',
          reply: '<span class="t-dot t-claude">●</span> Got it: a whiteboard sketch of the sign-up flow. There are three screens, <i>Email</i> → <i>Code</i> → <i>Welcome</i>, with a "resend" loop on the second. I\'ll build them in <code>src/signup/</code>.',
        },
        middle: [
          [500, () => on(menu, 'on')],
          [600, () => on(parent, 'hl')],
          [350, () => on(menu, 'sub')],
          [500, () => on(take, 'hl')],
          [550, () => off(menu, 'on', 'sub')],
          [300, () => on(phone, 'on')],
          [1300, () => on(phone, 'snap')],
          [600, () => on(phone, 'use')],
          [900, () => off(phone, 'on')],
        ],
      },
      {
        prompt: '/photo the two receipts from yesterday', speed: 45,
        lines: {
          run: '<span class="t-dot">●</span> <b>Bash</b>(claude-photo pick)',
          wait: '  ⎿ Waiting for the photos …',
          saved: '  ⎿ <span class="t-path">photos/IMG_4127.jpg</span><br>     <span class="t-path">photos/IMG_4128.jpg</span>',
          read: '<span class="t-dot">●</span> <b>Read</b> 2 images',
          reply: '<span class="t-dot t-claude">●</span> Two receipts from December 15: €34.90 at the hardware store and €128.90 for car parts. I\'ve added both to <code>expenses.csv</code>.',
        },
        middle: [
          [550, () => on(picker, 'on')],
          [900, () => { on(pkA, 'sel'); pkCount.textContent = '1 selected'; on(picker, 'ready'); }],
          [650, () => { on(pkB, 'sel'); pkCount.textContent = '2 selected'; }],
          [700, () => on(picker, 'press')],
          [250, () => off(picker, 'on')],
        ],
      },
    ];

    let timers = [];
    const reset = (scene) => {
      timers.forEach(clearTimeout); timers = [];
      typed.textContent = '';
      for (const [k, el] of Object.entries(L)) { el.innerHTML = scene.lines[k]; off(el, 'on', 'gone'); }
      off(menu, 'on', 'sub'); off(parent, 'hl'); off(take, 'hl');
      off(phone, 'on', 'snap', 'use');
      off(picker, 'on', 'ready', 'press'); off(pkA, 'sel'); off(pkB, 'sel'); pkCount.textContent = '';
    };

    // [pause before the step in ms, what happens]
    const stepsOf = (scene) => [
      ...[...scene.prompt].map((ch, i) => [i ? scene.speed : 600, () => { typed.textContent += ch; }]),
      [450, () => { on(L.run, 'on'); on(L.wait, 'on'); }],
      ...scene.middle,
      [350, () => { on(L.wait, 'gone'); on(L.saved, 'on'); }],
      [700, () => on(L.read, 'on')],
      [900, () => on(L.reply, 'on')],
    ];

    const play = (n = 0) => {
      const scene = scenes[n % scenes.length];
      reset(scene);
      let t = 0;
      for (const [pause, fn] of stepsOf(scene)) { t += pause; timers.push(setTimeout(fn, t)); }
      timers.push(setTimeout(() => play(n + 1), t + 6000));   // then the other scene
    };
    const freeze = (n, step) => {
      const scene = scenes[n];
      reset(scene);
      on(demo, 'frozen');
      const steps = stepsOf(scene);
      steps.slice(0, step ?? steps.length).forEach(([, fn]) => fn());
    };

    const q = new URLSearchParams(location.search);
    if (q.has('scene') || q.has('step')) freeze(Number(q.get('scene') ?? 0), q.has('step') ? Number(q.get('step')) : undefined);
    else if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) freeze(0);
    else play();
    document.getElementById('replay')?.addEventListener('click', () => { off(demo, 'frozen'); play(); });
  }

  const copy = document.getElementById('copy');
  copy?.addEventListener('click', async () => {
    const text = document.getElementById('oneliner').textContent.trim();
    try { await navigator.clipboard.writeText(text); copy.textContent = 'Copied'; }
    catch { copy.textContent = 'Select & copy'; }
    setTimeout(() => { copy.textContent = 'Copy'; }, 1800);
  });
})();
