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

  const track = region.querySelector('.home-banner-track');
  const template = track.querySelector('.home-banner-card');
  const controls = region.querySelector('.home-banner-controls');
  const position = controls.querySelector('output');
  let index = 0;
  const reduceMotion = window.matchMedia('(prefers-reduced-motion: reduce)');
  const cards = slides.map(({ copy, image_url: image, target_path: path, theme }) => {
    const card = template.cloneNode(true);
    const artwork = card.querySelector('img');
    const title = card.querySelector('h2');
    const description = card.querySelector('p');
    const action = card.querySelector('a');
    card.dataset.theme = themes.has(theme) ? theme : 'ocean';
    artwork.hidden = false;
    artwork.addEventListener('error', () => { artwork.hidden = true; });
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
    return card;
  });
  track.replaceChildren(...cards);

  function step(change) {
    const target = (index + change + cards.length) % cards.length;
    track.scrollTo({
      left: target * track.clientWidth,
      behavior: reduceMotion.matches || target !== index + change ? 'instant' : 'smooth',
    });
  }

  function updatePosition() {
    position.value = `${index + 1} / ${cards.length}`;
    cards.forEach((card, i) => {
      card.inert = i !== index && !card.contains(document.activeElement);
    });
  }
  track.addEventListener('scroll', () => {
    if (!track.clientWidth) return;
    const next = Math.min(cards.length - 1, Math.max(0, Math.round(track.scrollLeft / track.clientWidth)));
    if (next === index) return;
    index = next;
    updatePosition();
  }, { passive: true });
  track.addEventListener('focusout', () => queueMicrotask(updatePosition));
  controls.querySelector('[data-previous]').addEventListener('click', () => step(-1));
  controls.querySelector('[data-next]').addEventListener('click', () => step(1));
  controls.hidden = cards.length < 2;
  updatePosition();
}
