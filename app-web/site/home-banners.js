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
  const title = card.querySelector('h2');
  const description = card.querySelector('p');
  const action = card.querySelector('a');
  const controls = region.querySelector('.home-banner-controls');
  const position = controls.querySelector('output');
  let index = 0;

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
    index = (index + change + slides.length) % slides.length;
    show();
  }

  artwork.addEventListener('error', () => { artwork.hidden = true; });
  controls.querySelector('[data-previous]').addEventListener('click', () => step(-1));
  controls.querySelector('[data-next]').addEventListener('click', () => step(1));
  controls.hidden = slides.length < 2;
  show();
}
