const themes = new Set(['ocean', 'violet', 'forest']);

export async function loadHomeBanners(request) {
  const region = document.querySelector('#home-banners');
  const browse = region.parentElement;
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 5000);
  const language = document.documentElement.lang.split('-')[0];
  let slides = [];

  region.setAttribute('aria-busy', 'true');
  region.hidden = false;
  browse.classList.add('has-home-banner');
  try {
    const items = await request('/home-banners?surface=web', { signal: controller.signal });
    if (Array.isArray(items)) {
      slides = items.flatMap((item) => {
        const copy = item?.copy?.[language] ?? item?.copy?.zh;
        return copy?.title && item.image_url ? [{ ...item, copy }] : [];
      });
    }
  } catch {
    // The fallback hero remains available when the banner service cannot respond.
  } finally {
    clearTimeout(timeout);
    region.removeAttribute('aria-busy');
    if (!slides.length) {
      region.hidden = true;
      browse.classList.remove('has-home-banner');
    }
  }
  if (!slides.length) return;

  const card = region.querySelector('.home-banner-card');
  const artwork = card.querySelector('img');
  const textBlock = card.querySelector('.home-banner-copy');
  const title = card.querySelector('h2');
  const description = card.querySelector('p');
  const action = card.querySelector('a');
  const controls = region.querySelector('.home-banner-controls');
  const position = controls.querySelector('output');
  let index = 0;
  const reduceMotion = window.matchMedia('(prefers-reduced-motion: reduce)');
  let motion = [];

  function show() {
    const { copy, image_url: image, target_path: path, theme } = slides[index];
    card.dataset.theme = themes.has(theme) ? theme : 'ocean';
    artwork.hidden = false;
    artwork.src = image;
    title.textContent = copy.title;
    description.textContent = copy.description || '';
    description.hidden = !description.textContent;
    const internal = typeof path === 'string' && /^\/(?![\\/])/.test(path);
    action.hidden = !internal || !copy.action;
    if (action.hidden) action.removeAttribute('href');
    else {
      action.href = path;
      action.textContent = `${copy.action} →`;
    }
    position.value = `${index + 1} / ${slides.length}`;
  }

  function step(change) {
    if (slides.length < 2) return;
    index = (index + change + slides.length) % slides.length;
    show();
    motion.forEach((animation) => animation.cancel());
    motion = reduceMotion.matches ? [] : [artwork, textBlock].map((element) =>
      element.animate(
        [{ transform: `translateX(${change * 18}%)`, opacity: .25 }, { transform: 'none', opacity: 1 }],
        { duration: 260, easing: 'cubic-bezier(.22, .61, .36, 1)' },
      ),
    );
  }

  artwork.addEventListener('error', () => { artwork.hidden = true; });
  controls.querySelector('[data-previous]').addEventListener('click', () => step(-1));
  controls.querySelector('[data-next]').addEventListener('click', () => step(1));
  controls.hidden = slides.length < 2;
  if (slides.length > 1) {
    card.classList.add('is-swipeable');
    let start;
    let suppressClickUntil = 0;
    card.addEventListener('pointerdown', (event) => {
      if (!event.isPrimary || event.pointerType !== 'touch') return;
      suppressClickUntil = 0;
      start = { id: event.pointerId, x: event.clientX, y: event.clientY };
    });
    card.addEventListener('pointercancel', (event) => {
      if (start?.id === event.pointerId) start = undefined;
    });
    card.addEventListener('pointerup', (event) => {
      if (start?.id !== event.pointerId) return;
      const x = event.clientX - start.x;
      const y = event.clientY - start.y;
      start = undefined;
      if (Math.abs(x) < 38 || Math.abs(x) <= Math.abs(y) * 1.35) return;
      suppressClickUntil = performance.now() + 450;
      step(x < 0 ? 1 : -1);
    });
    card.addEventListener('click', (event) => {
      if (event.detail > 0 && performance.now() < suppressClickUntil) {
        event.preventDefault();
      }
    }, { capture: true });
  }
  show();
}
