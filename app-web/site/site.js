import { browseSelect } from "/browse-catalogs.js";
import { createRecurringPage } from "/recurring-events.js";
import { createCommunityPages } from "/community-pages.js";
import { createMemberPages } from "/member-pages.js";
import { conversationRoute, createChatPage } from "/chat-page.js";
import { createBrowseFilters } from "/browse-filters.js";
import { dateQuery } from "/seoul-dates.js";
import { setupSchedulePicker } from "/date-picker.js";
import { createDirectContact } from "/direct-contact.js";
import { createFriends } from "/friends.js";
import { createActivitySeries } from "/activity-series.js";
import { installSelectMenus } from "/select-menu.js";
import { imageAccept, validateImageFile } from "/image-file.js";
import { loadHomeBanners } from "/home-banners.js?v=banner-drag-1";
const apiRoot = "https://api.damumu.com";
const appStoreLinks = [
  { label: "App Store", url: "" },
  { label: "Google Play", url: "" },
];
const oauth = "/api/v1/auth/web";
const $ = (selector, root = document) => root.querySelector(selector);
const dialog = $("#dialog");
const dialogTitle = $("#dialog-title", dialog);
const panel = $("#panel");
const page = $("#page");
const browse = $("#browse");
const cards = $("#cards");
const status = $("#status");
const login = $("#login");
const myMenu = $("#my-menu");
const messagesMenu = $("#messages-menu");
const messageCount = $(".message-count", messagesMenu);
const more = $("#more");
let regions = [],
  categories = [],
  options = {};
let category = "",
  query = "",
  cursor = null,
  feedRequest,
  feedCount = 0;
let dialogRequest = 0;

function readSession() {
  // Authentication is restored from the HttpOnly cookie, never browser storage.
  sessionStorage.removeItem("damu-session");
  localStorage.removeItem("damu-remembered-session");
  return null;
}
let session = readSession();
let unreadRequest;

function setSession(value) {
  const wasSignedIn = !messagesMenu.hidden;
  session = value;

  if (!value) {
    sessionStorage.removeItem("damu-session");
    localStorage.removeItem("damu-remembered-session");
  }

  login.hidden = Boolean(value);
  myMenu.hidden = !value;
  messagesMenu.hidden = !value;
  if (!value) myMenu.open = false;
  renderAvatar($(".account-avatar", myMenu), value?.user);
  if (!value) {
    unreadRequest?.abort();
    renderMessageCount(messageCount, 0);
  } else if (!wasSignedIn) refreshUnread();
}

function renderMessageCount(badge, count) {
  badge.hidden = !count;
  badge.textContent = count > 99 ? "99+" : String(count);
  badge.setAttribute("aria-label", count + " 条未读");
}

async function refreshUnread() {
  if (!session) return;
  unreadRequest?.abort();
  const controller = new AbortController();
  unreadRequest = controller;
  try {
    const summary = await request("/unread-summary", { auth: true, signal: controller.signal });
    if (controller.signal.aborted) return;
    renderMessageCount(messageCount, (summary?.message_count ?? 0) +
      (summary?.announcement_count ?? 0) + (summary?.contact_request_count ?? 0) + (summary?.friend_request_count ?? 0));
    document.dispatchEvent(new CustomEvent("damu-unread", { detail: summary }));
  } catch {
    // A later refresh can recover without interrupting the page.
  }
}

async function request(
  path,
  { data, signal, auth = false, sameOrigin = false, method } = {},
) {
  if (auth && session?.expiresAt <= Date.now()) {
    setSession(null);
    throw new Error("登录已满 7 天，请重新登录。");
  }
  const headers = {};
  const isForm = data instanceof FormData;
  if (data !== undefined && !isForm)
    headers["Content-Type"] = "application/json";
  headers["X-Damu-CSRF"] = "1";
  if ((path.startsWith("/auth/") || path.startsWith(oauth + "/")) && data && !(data instanceof FormData))
    data = { ...data, rememberMe: sessionStorage.getItem("damu-login-remember") === "true" };
  const response = await fetch((sameOrigin ? "" : "/api/v1") + path, {
    headers,
    signal,
    method: method ?? (data === undefined ? "GET" : "POST"),
    body: isForm ? data : data === undefined ? undefined : JSON.stringify(data),
  });
  if (response.status === 204) return null;
  if (response.status === 429) {
    const retryAfter = response.headers.get("Retry-After");
    const seconds = /^\d+$/.test(retryAfter ?? "") ? Number(retryAfter) : 0;
    throw new Error(seconds > 0
      ? `操作过于频繁，请在 ${seconds} 秒后再试。`
      : "操作过于频繁，请稍后再试。");
  }
  const payload = await response.json().catch(() => null);
  if (!response.ok || !payload || payload.error) {
    if (
      auth &&
      response.status === 401
    ) {
      setSession(null);
    }
    const error = new Error(payload?.error?.message ?? "请求失败，请稍后再试。");
    error.code = payload?.error?.code;
    throw error;
  }
  return payload.data;
}

async function requestPrivateImage(path, signal) {
  const url = new URL(path, apiRoot);
  if (url.origin !== apiRoot || !url.pathname.startsWith("/uploads/messages/"))
    throw new Error("图片地址无效");
  const response = await fetch(url.pathname, {
    signal,

  });
  if (!response.ok) throw new Error("图片加载失败");
  return URL.createObjectURL(await response.blob());
}

function node(tag, text, className) {
  const element = document.createElement(tag);
  if (text != null) element.textContent = text;
  if (className) element.className = className;
  return element;
}

function button(text, onClick, className = "button ghost") {
  const element = node("button", text, className);
  element.type = "button";
  element.addEventListener("click", onClick);
  return element;
}

function fillSelect(
  element,
  values,
  placeholder,
  valueKey,
  nameKey = "name_zh_cn",
) {
  const previous = element.value;
  element.replaceChildren(new Option(placeholder, ""));
  for (const value of values)
    element.add(new Option(value[nameKey] || value[valueKey], value[valueKey]));
  if (values.some((value) => value[valueKey] === previous))
    element.value = previous;
}

function region(code) {
  return regions.find((entry) => entry.code === code);
}

function regionChildren(parent, level) {
  return regions.filter(
    (entry) => entry.parent_code === parent && entry.level === level,
  );
}

function area(item) {
  const leaf = region(item.district_code);
  const middle =
    item.municipality_code || (leaf?.level === 3 ? leaf.parent_code : "");
  return [
    item.city_name || region(item.city_code)?.name_zh_cn,
    item.municipality_name || region(middle)?.name_zh_cn,
    item.district_name || leaf?.name_zh_cn,
  ]
    .filter(Boolean)
    .join(" · ");
}

function categoryChildren(parent) {
  return categories.filter((entry) => entry.level === 2 && entry.parent_id === parent);
}

const dates = new Intl.DateTimeFormat("zh-CN", {
  timeZone: "Asia/Seoul",
  month: "long",
  day: "numeric",
  hour: "2-digit",
  minute: "2-digit",
  hour12: false,
});
function time(value) {
  const date = new Date(value);
  return value && Number.isFinite(date.valueOf())
    ? dates.format(date)
    : "时间待定";
}

function cost(item) {
  const exact = item.price_amount;
  const minimum = item.price_min;
  const maximum = item.price_max;
  const won = (value) => Number(value).toLocaleString("ko-KR");
  if (exact === 0 || (exact == null && minimum === 0 && maximum === 0))
    return "预计人均：免费";
  if (exact != null) return "预计人均：" + won(exact);
  if (minimum != null && maximum == null)
    return "预计人均：" + won(minimum) + " 以上";
  if (minimum != null && maximum != null)
    return "预计人均：" + won(minimum) + "–" + won(maximum);
  return "费用待定";
}

const coverKinds = new Set([
  "culture",
  "food",
  "other",
  "outdoors",
  "social",
  "sports",
  "study",
]);
function uploadedImage(value) {
  try {
    const url = new URL(value ?? "", apiRoot);
    return url.origin === apiRoot && url.pathname.startsWith("/uploads/")
      ? url.href
      : null;
  } catch {
    return null;
  }
}
function renderAvatar(container, user) {
  container.textContent = Array.from(user?.nickname?.trim() || "搭")[0];
  const url = uploadedImage(user?.avatarImageUrl) ?? uploadedImage(user?.avatarUrl);
  if (url) {
    const image = node("img");
    image.alt = "";
    image.addEventListener("error", () => image.remove(), { once: true });
    image.src = url;
    container.append(image);
  }
}
let memberLevels = new Map([
  { name: "萌新搭", condition: "注册即获得", open: 2, recent: 4 },
  { name: "小搭主", condition: "成功组织 ≥3 场", open: 3, recent: 6 },
  { name: "优搭主", condition: "成功组织 ≥10 场且活动获赞 >50，或通过本人确认", open: 5, recent: 10, recurring: 4 },
  { name: "金牌搭主", condition: "成功组织 ≥10 场、活动获赞 >50，并通过本人确认", open: 10, recent: 30, recurring: 12 },
].map((item, index) => [index + 1, {...item, series: Boolean(item.recurring), groups: Boolean(item.recurring)}]));

async function loadMemberLevels() {
  try {
    const rows = await request("/member-levels", { signal: AbortSignal.timeout(3000) });
    if (!Array.isArray(rows) || !rows.length) return;
    memberLevels = new Map(rows.map((row) => [row.level, {
      name: row.name_zh_cn,
      condition: memberLevels.get(row.level)?.condition ?? "由管理员授予",
      badge: uploadedImage(row.badge_url),
      open: row.open_limit,
      recent: row.monthly_limit,
      recurring: row.recurring_limit,
      series: row.can_create_series,
      groups: row.can_create_groups,
    }]));
  } catch {
    // The built-in catalog also supports older API deployments.
  }
}

const brandAssets = "/assets/damumu-brand/";

function memberMedal(rank) {
  const fallback = () => {
    const image = node("img", null, "member-medal");
    image.src = brandAssets + "level-" + Math.min(rank, 4) + ".webp";
    image.alt = "";
    return image;
  };
  const badge = memberLevels.get(rank)?.badge;
  if (!badge) return fallback();
  const image = node("img", null, "member-medal");
  image.src = badge;
  image.alt = "";
  image.addEventListener("error", () => image.replaceWith(fallback()), { once: true });
  return image;
}

function memberBadge(level) {
  const rank = Number(level);
  const item = memberLevels.get(rank);
  if (!item) return "";
  return node("span", item.name, "member-badge member-level-" + Math.min(rank, 4));
}

function memberName(name, level) {
  const label = node("span", null, "ranked-member-name");
  const rank = Number(level);
  if (memberLevels.get(rank)) label.append(memberMedal(rank));
  label.append(node("span", name));
  return label;
}

function profileMemberLevelGuide(level) {
  const row = node("div", null, "profile-member-level");
  const guide = button("等级说明", () => showMemberLevelGuide(Number(level)), "text-button member-level-help");
  guide.setAttribute("aria-haspopup", "dialog");
  row.append(guide);
  return row;
}

function profileLevelMedal(level) {
  const rank = Number(level);
  const definition = memberLevels.get(rank);
  if (!definition) return document.createDocumentFragment();
  const panel = node("div", null, "profile-level-medal");
  const label = node("div");
  label.append(node("span", "资料等级"), node("strong", definition.name));
  panel.append(memberMedal(rank), label);
  return panel;
}

function showMemberLevelGuide(profileLevel) {
  const content = show("等级说明", "", true);
  const brand = node("img", null, "member-guide-brand");
  brand.src = brandAssets + "app-icon.png";
  brand.alt = "DAMUMU";
  dialogTitle.prepend(brand);
  const steps = node("div", null, "member-guide-steps");
  steps.setAttribute("role", "group");
  steps.setAttribute("aria-label", "查看各等级");
  const detail = node("section", null, "member-guide-detail");
  detail.setAttribute("aria-live", "polite");
  const controls = new Map([...memberLevels].map(([rank, item]) => {
    const control = button("", () => select(rank), "member-guide-step member-guide-step-" + Math.min(rank, 4));
    const crest = node("span", null, "member-guide-tread");
    crest.append(memberMedal(rank), node("span", "Lv" + rank));
    control.append(crest, node("span", item.name, "member-step-label"));
    if (rank === profileLevel) control.setAttribute("aria-current", "step");
    steps.append(control);
    return [rank, control];
  }));
  function select(rank) {
    controls.forEach((control, key) => control.setAttribute("aria-pressed", String(key === rank)));
    const item = memberLevels.get(rank);
    const title = node("h3", item.name);
    if (rank === profileLevel) title.append(node("span", "资料等级", "member-guide-current"));
    const quotas = node("div", null, "member-guide-numbers");
    for (const [amount, label] of [[item.open, "同时开放 · 场"], [item.recent, "每 30 天发布 · 场"]]) {
      const quota = node("div");
      quota.append(node("strong", amount), node("span", label));
      quotas.append(quota);
    }
    detail.replaceChildren(title, node("p", item.condition), quotas);
    const permissions = [item.series && "可创建活动系列", item.groups && "可创建活动小组",
      item.recurring > 0 && ("可发布定期活动，每计划最多 " + item.recurring + " 场")].filter(Boolean);
    if (permissions.length) detail.append(node("p", permissions.join(" · "), "meta"));
  }
  select(memberLevels.has(profileLevel) ? profileLevel : memberLevels.keys().next().value);
  content.append(
    steps,
    detail,
    node("p", "成功组织 · 活动已结束，至少一名非组织者签到。", "meta member-guide-footnote"),
    node("p", "韩国本人确认暂未开放。", "member-guide-note"),
  );
}

function cover(item, className = "") {
  const image = node("img", null, className);
  image.alt = "";
  image.loading = "lazy";
  const kind = coverKinds.has(item.cover_category_code)
    ? item.cover_category_code
    : "other";
  const fallback = "/assets/covers/" + kind + ".webp";
  const sub = item.cover_subcategory_code;
  const specific =
    typeof sub === "string" && /^[a-z0-9_]+$/.test(sub)
      ? "/assets/covers/sub/" + sub + ".webp"
      : null;
  const candidates = [uploadedImage(item.cover_url), uploadedImage(item.category_cover_url), specific, fallback].filter(
    Boolean,
  );
  image.addEventListener("error", () => {
    if (candidates.length) image.src = candidates.shift();
  });
  image.src = candidates.shift();
  return image;
}

function appendActivityLabels(labels, item, minor = item.category_name) {
  const major = item.major_category_name || categories.find((category) => category.code === item.cover_category_code)?.name_zh_cn;
  if (major) labels.append(node("span", major, "activity-label-major"));
  if (minor && (!major || item.cover_category_code !== item.cover_subcategory_code))
    labels.append(node("span", minor, "activity-label-minor"));
  if (session?.user.id && session.user.id === item.organizer_user_id)
    labels.append(node("span", "我发布的", "activity-label-owned"));
}

function participationLabel(item) {
  if (!Number.isInteger(item.approved_count) || !Number.isInteger(item.capacity))
    return "";
  return `参与 ${item.approved_count}/${item.capacity} 人`;
}

function libraryRow(item, { href, categoryName, state, summary, action }) {
  const entry = node("li", null, "library-row");
  const link = actionLink("", href, "library-item-link");
  const thumbnail = node("span", null, "library-thumbnail");
  thumbnail.append(cover(item));
  const body = node("div", null, "library-body");
  const labels = node("div", null, "library-labels");
  appendActivityLabels(labels, item, categoryName);
  const lifecycle = libraryEventState(item);
  if (lifecycle === "活动取消" || lifecycle === "活动结束")
    labels.append(node("span", lifecycle, "library-state " +
      (lifecycle === "活动取消" ? "activity-cancelled" : "activity-ended")));
  if (state && state !== lifecycle) labels.append(node("span", state, "library-state"));
  const details = [item.starts_at && time(item.starts_at), area(item), participationLabel(item)].filter(Boolean);
  body.append(node("h3", item.title));
  if (labels.childElementCount) body.prepend(labels);
  if (details.length) body.append(node("p", details.join(" · "), "library-meta"));
  if (summary?.trim()) body.append(node("p", summary, "library-summary"));
  link.append(thumbnail, body);
  entry.append(link);
  if (action) {
    action.classList.add("library-action");
    entry.append(action);
  }
  return entry;
}

function libraryEventState(item, now = Date.now()) {
  const status = item.event_status ?? item.status;
  if (status === "cancelled") return "活动取消";
  if (status === "completed" || Date.parse(item.ends_at) <= now) return "活动结束";
  if (status === "full") return "已满员";
  return "";
}

function activityHasEnded(item, schedules, now = Date.now()) {
  const scheduled = (schedules ?? []).filter((entry) => entry.status === "scheduled");
  return (item.event_status ?? item.status) === "completed" ||
    (scheduled.length > 0 && scheduled.every((entry) => Date.parse(entry.ends_at) <= now));
}

function eventLink(id) {
  return "/activities/" + encodeURIComponent(id);
}
function card(item) {
  const article = node("article", null, "card activity-card");
  const thumbnail = node("a", null, "cover");
  thumbnail.href = eventLink(item.id);
  thumbnail.setAttribute("aria-label", item.title);
  thumbnail.append(cover(item));
  const labels = node("div", null, "activity-card-labels");
  if (item.is_series_activity === true) labels.append(node("span", "活动系列", "activity-label-recurring"));
  if (item.is_recurring === true)
    labels.append(node("span", "定期活动", "activity-label-recurring"));
  appendActivityLabels(labels, item);
  const heading = node("h3");
  const link = node("a", item.title);
  link.href = thumbnail.href;
  heading.append(link);
  const host = node("div", null, "host");
  const name = node("strong", null, "host-name");
  name.append(memberName(item.organizer_name || "活动组织者", item.organizer_level));
  host.append(name, memberBadge(item.organizer_level));
  const participation = participationLabel(item);
  article.append(
    thumbnail,
    ...(labels.childElementCount ? [labels] : []),
    heading,
    node(
      "p",
      [time(item.starts_at), area(item)].filter(Boolean).join(" · "),
      "meta",
    ),
    ...(participation ? [node("p", participation, "meta activity-participation")] : []),
    host,
    node("p", cost(item), "activity-card-price"),
  );
  return article;
}

function renderCategories(focus) {
  const selected = categories.find((entry) => entry.id === category);
  const major = selected?.level === 2 ? selected.parent_id : selected?.id ?? "";
  const majors = categories.filter((entry) => entry.level === 1);
  const minors = major ? categoryChildren(major) : [];
  const groups = $("#categories");
  function change(value, field) {
    category = value;
    renderCategories(field);
    refreshFeed();
  }
  groups.classList.add("browse-cascade");
  groups.replaceChildren(
    browseSelect("活动大分类", "全部大分类", majors.map((item) => [item.id, item.name_zh_cn]),
      major, (value) => change(value, "major-category"), "major-category"),
    browseSelect("活动小分类", "全部小分类", minors.map((item) => [item.id, item.name_zh_cn]),
      selected?.level === 2 ? category : "", (value) => change(value || major, "minor-category"), "minor-category"),
  );
  if (focus) groups.querySelector(`select[name="${focus}"]`)?.focus({ preventScroll: true });
}

async function loadFeed(append = false) {
  feedRequest?.abort();
  const controller = new AbortController();
  feedRequest = controller;
  const params = new URLSearchParams({
    limit: location.pathname === "/" ? "8" : "20",
  });
  const { city, district, ward } = browseFilters.values();
  const mine = location.pathname === "/" && new URLSearchParams(location.search).get("feed") === "mine";
  const range = browseFilters.range();
  const following = location.pathname === "/explore" && new URLSearchParams(location.search).get("feed") === "following";
  if (following) params.set("following", "true");
  for (const [key, value] of Object.entries({
    city,
    district: ward || district,
    sort: $("#sort").value,
    q: query,
    categoryId: category,
    cursor: append ? cursor : null,
    ...(range ? dateQuery(range) : {}),
  }))
    if (value) params.set(key, value);
  const maxPrice = $("#max-price").value;
  if (maxPrice) params.set("maxPrice", maxPrice);
  if (!append) {
    cards.replaceChildren();
    cursor = null;
    feedCount = 0;
  }
  status.classList.remove("error");
  status.textContent = "正在加载活动…";
  more.hidden = true;
  try {
    const myParams = new URLSearchParams({ limit: "20", confirmedOnly: "true" });
    if (append && cursor) myParams.set("cursor", cursor);
    const page = await request(mine ? "/me/activities?" + myParams : "/activities?" + params, {
      signal: controller.signal,
      auth: following || mine,
    });
    if (feedRequest !== controller) return;
    cards.append(...page.items.map(card));
    feedCount += page.items.length;
    cursor = page.hasMore ? page.nextCursor : null;
    status.textContent = feedCount
      ? "已展示 " + feedCount + " 场活动"
      : mine ? "暂无已发布或已确认参加的活动。"
      : following
        ? "你关注的人暂时没有符合筛选条件的活动。可以调整筛选，或到活动详情关注组织者。"
        : "暂时没有符合条件的活动。试试其他城市、类别或关键词。";
  } catch (error) {
    if (feedRequest !== controller) return;
    status.classList.add("error");
    status.replaceChildren(
      node("span", error.message + " "),
      button("重试", () => loadFeed(append), "text-button"),
    );
  } finally {
    if (feedRequest === controller)
      more.hidden = (!mine && location.pathname === "/") || !cursor;
  }
}

function show(title, layout = "reading", modal = false, deferred = false) {
  const content = node(
    "section",
    null,
    modal ? "dialog-body" : "page-content " + layout,
  );
  if (!modal) {
    const heading = node("h1", title);
    heading.id = "page-title";
    content.append(heading);
  }
  if (deferred) return content;
  dialogRequest++;
  if (modal) {
    dialogTitle.textContent = title;
    panel.replaceChildren(content);
    if (!dialog.open) dialog.showModal();
    panel.scrollTop = 0;
  } else {
    if (dialog.open) dialog.close();
    browse.hidden = true;
    page.hidden = false;
    page.replaceChildren(content);
    document.title = title + " · 搭木木 DAMUMU";
  }
  return content;
}

async function refreshCurrentPage(previous, render) {
  if (!previous?.isConnected) return;
  const path = currentPage();
  const refreshed = await render();
  if (!refreshed || !previous.isConnected || currentPage() !== path) return;
  const focused = document.activeElement;
  const hadFocus = previous.contains(focused) || dialog.contains(focused);
  if (dialog.open) dialog.close();
  const top = window.scrollY;
  const left = window.scrollX;
  previous.replaceWith(refreshed);
  if (hadFocus) {
    refreshed.tabIndex = -1;
    refreshed.focus({ preventScroll: true });
  }
  document.title = refreshed.querySelector("h1").textContent + " · 搭木木 DAMUMU";
  window.scrollTo({ top, left, behavior: "instant" });
}

function actionLink(label, href, style = "button ghost") {
  const link = node("a", label, style);
  link.href = href;
  return link;
}

function showError(content, error) {
  const slot = $(".form-error", content) ?? node("p", null, "form-error");
  slot.setAttribute("role", "alert");
  slot.textContent = error.message;
  if (!slot.isConnected) content.append(slot);
}

function currentPage() {
  return location.pathname + location.search;
}
function safeReturn(value) {
  if (!value || !value.startsWith("/") || value.startsWith("//")) return "/";
  let url;
  try {
    url = new URL(value, location.origin);
  } catch {
    return "/";
  }
  return url.origin === location.origin &&
    !["/login", "/register", "/auth/complete"].includes(url.pathname)
    ? url.pathname + url.search
    : "/";
}
function requireLogin(action) {
  if (session) return action();
  else location.assign("/login?next=" + encodeURIComponent(currentPage()));
}
function finishLogin(result) {
  sessionStorage.removeItem("damu-login-remember");
  localStorage.removeItem("damu-remembered-session");
  setSession(result);
  const target =
    sessionStorage.getItem("damu-return") ??
    new URLSearchParams(location.search).get("next");
  sessionStorage.removeItem("damu-return");
  location.replace(safeReturn(target));
}

function formValues(form) {
  return Object.fromEntries(new FormData(form));
}

function handleForm(form, content, action) {
  form.addEventListener("submit", async (event) => {
    event.preventDefault();
    const submit = $('button[type="submit"]', form);
    if (submit.disabled) return;
    submit.disabled = true;
    $(".form-error", content)?.remove();
    try {
      await action(formValues(form));
    } catch (error) {
      showError(content, error);
    } finally {
      submit.disabled = false;
    }
  });
}

function showLogin(register = false, socialRegistration = false, notice = "") {
  const content = show(
    socialRegistration ? "完成注册" : register ? "创建搭木木账号" : "登录搭木木",
    "account-page",
  );
  if (notice) content.append(node("p", notice, "notice"));
  if (socialRegistration)
    content.append(node("p", "请填写搭木木昵称。注册后可在「个人资料」上传头像、填写简介和常驻区域。", "meta"));
  else if (register)
    content.append(node("p", "创建账号后即可报名或发起活动。", "meta"));
  const form = node("form", null, "form");
  if (register || socialRegistration) {
    form.insertAdjacentHTML(
      "beforeend",
      '<label>昵称<input name="nickname" autocomplete="nickname" required minlength="2" maxlength="30"></label>',
    );
  }
  if (!socialRegistration) {
    form.insertAdjacentHTML(
      "beforeend",
      '<label>邮箱<input name="email" type="email" autocomplete="username" required></label>',
    );
    const password = node("label", "密码");
    const input = node("input");
    input.type = "password";
    input.name = "password";
    input.autocomplete = register ? "new-password" : "current-password";
    input.required = true;
    if (register) input.minLength = 8;
    password.append(input);
    form.append(password);
  }
  if (!register && !socialRegistration) {
    const preferences = node("div", null, "login-preferences");
    preferences.innerHTML = '<label class="check"><input type="checkbox" name="rememberAccount">记住账号</label><label class="check"><input type="checkbox" name="rememberMe">记住我（7天）</label>';
    const remembered = localStorage.getItem("damu-remembered-email");
    form.elements.email.value = remembered ?? "";
    preferences.querySelector('[name="rememberAccount"]').checked = Boolean(remembered);
    preferences.querySelector('[name="rememberAccount"]').addEventListener("change", (event) => {
      if (!event.target.checked) localStorage.removeItem("damu-remembered-email");
    });
    form.append(preferences);
  }
  function saveLoginPreferences() {
    if (register || socialRegistration) return;
    sessionStorage.setItem("damu-login-remember", String(form.elements.rememberMe.checked));
  }
  if (register || socialRegistration) {
    form.insertAdjacentHTML(
      "beforeend",
      '<label class="check"><input type="checkbox" name="ageConfirmed" required>我已满 14 周岁</label><label class="check"><input type="checkbox" name="privacyAcknowledged" required><span>我已阅读并确认<a href="https://app.damumu.com/privacy.html" target="_blank" rel="noopener">隐私政策</a></span></label>',
    );
  }
  const submit = node(
    "button",
    register || socialRegistration ? "创建账号" : "登录",
    "button primary",
  );
  submit.type = "submit";
  form.append(submit);
  content.append(form);
  if (!socialRegistration) {
    const social = node("div", null, "social");
    for (const [provider, title] of [
      ["google", register ? "使用 Google 注册" : "使用 Google 登录"],
      ["kakao", register ? "使用 Kakao 注册" : "使用 Kakao 登录"],
    ]) {
      const control = button(
        title,
        async () => {
          try {
            saveLoginPreferences();
            options = await request(oauth + "/options", { sameOrigin: true });
            if (!options[provider])
              throw new Error(
                (provider === "google" ? "Google" : "Kakao") +
                  " 尚未在服务器启用，请先使用邮箱" +
                  (register ? "注册。" : "登录。"),
              );
            sessionStorage.setItem(
              "damu-return",
              safeReturn(new URLSearchParams(location.search).get("next")),
            );
            location.assign(oauth + "/" + provider + "/start" + (register ? "?register=true" : ""));
          } catch (error) {
            showError(content, error);
          }
        },
        "button " + (provider === "kakao" ? "kakao" : "ghost"),
      );
      const icon = node("img");
      icon.src = "/assets/" + provider + ".svg";
      icon.alt = "";
      icon.width = 20;
      icon.height = 20;
      control.prepend(icon);
      social.append(control);
    }
    content.append(node("p", "或者 / or", "auth-divider"), social);
  }

  if (!socialRegistration)
    content.append(
      button(
        register ? "已有账号？登录" : "还没有账号？注册",
        () =>
          location.assign(
            (register ? "/login" : "/register") + location.search,
          ),
        "text-button",
      ),
    );
  handleForm(form, content, async (values) => {
    saveLoginPreferences();
    if (register || socialRegistration) {
      if (!options.privacyVersion)
        options = await request(oauth + "/options", { sameOrigin: true });
      values.ageConfirmed = Boolean(values.ageConfirmed);
      values.privacyAcknowledged = Boolean(values.privacyAcknowledged);
      values.privacyVersion = options.privacyVersion;
    }
    try {
      const result = socialRegistration
        ? await request(oauth + "/complete", { data: values, sameOrigin: true })
        : await request(register ? "/auth/register" : "/auth/login", { data: values });
      if (!register && !socialRegistration) {
        if (form.elements.rememberAccount.checked)
          localStorage.setItem("damu-remembered-email", values.email.trim());
        else localStorage.removeItem("damu-remembered-email");
      }
      finishLogin(result);
    } catch (error) {
      if (!socialRegistration || error.code !== "social_already_registered") throw error;
      returnToAuth(true, error.message);
    }
  });
}

const activityActionIcons = {
  join: "M12 5v14M5 12h14",
  manage: "M9 6h11M9 12h11M9 18h11M4 6h1M4 12h1M4 18h1",
  leave: "M10 5H5v14h5m3-11 4 4-4 4m-4-4h8",
  chat: "M4 5h16v12H9l-5 3zM8 9h8m-8 4h5",
  feedback: "m12 3 2.7 5.5 6.1.9-4.4 4.3 1 6.1-5.4-2.9-5.4 2.9 1-6.1L3.2 9.4l6.1-.9z",
  report: "M5 21V4m0 1c4-4 7 3 13 0v10c-6 3-9-4-13 0",
  inquiry: "M4 5h16v12H9l-5 3zM8 9h8m-8 4h5",
};

function activityAction(control, kind) {
  const namespace = "http://www.w3.org/2000/svg";
  const icon = document.createElementNS(namespace, "svg");
  icon.setAttribute("viewBox", "0 0 24 24");
  icon.setAttribute("aria-hidden", "true");
  icon.setAttribute("focusable", "false");
  const path = document.createElementNS(namespace, "path");
  path.setAttribute("d", activityActionIcons[kind]);
  icon.append(path);
  control.classList.add("activity-action", "activity-action-" + kind);
  control.prepend(icon);
  return control;
}

async function showActivity(id, previous) {
  if (previous) return refreshCurrentPage(previous, () => renderActivity(id, true));
  return renderActivity(id, false);
}

async function renderActivity(id, deferred) {
  const content = show("活动详情", "activity-page", false, deferred);
  const marker = dialogRequest;
  const loading = node("p", "正在加载活动详情…", "meta");
  content.append(loading);
  try {
    const { item, schedules, members, feedback: feedbackAccess, customFeedbackTags } = await request(
      "/events/" + encodeURIComponent(id),
      { auth: true },
    );
    if (marker !== dialogRequest) return;
    loading.remove();
    $("h1", content).textContent = item.title;
    if (!deferred) document.title = item.title + " · 搭木木 DAMUMU";
    const layout = node("div", null, "invitation");
    const details = node("section", null, "activity-section");
    layout.append(cover(item, "detail-cover"), details);
    content.append(layout);
    const schedule =
      schedules?.find((entry) => entry.status === "scheduled") ??
      schedules?.[0];
    const organizer = item.organizer_name || "搭木木用户";
    const facts = node("dl", null, "activity-facts");
    const starts = time(schedule?.starts_at);
    const ends = schedule?.ends_at ? time(schedule.ends_at) : "";
    const addFact = (label, value) => {
      if (!value) return;
      const row = node("div");
      const description = node("dd");
      description.append(value);
      row.append(node("dt", label), description);
      facts.append(row);
    };
    addFact("分类", item.category_name);
    const ended = activityHasEnded(item, schedules);
    if (item.status === "cancelled" || ended) {
      addFact("活动状态", node("span", item.status === "cancelled" ? "活动取消" : "活动结束",
        "library-state " + (item.status === "cancelled" ? "activity-cancelled" : "activity-ended")));
    } else if (item.confirmed_at) addFact("活动状态", "已确定 · 将按计划开展");
    addFact("时间", [starts, ends].filter(Boolean).join(" 至 "));
    addFact("地区", area(item));
    addFact("人均费用", cost(item));
    const identity = item.organizer_user_id
      ? actionLink(
          "",
          "/people/" + encodeURIComponent(item.organizer_user_id),
          "activity-organizer",
        )
      : node("span", null, "activity-organizer");
    const organizerAvatar = node("span", null, "account-avatar");
    organizerAvatar.setAttribute("aria-hidden", "true");
    renderAvatar(organizerAvatar, {
      nickname: organizer,
      avatarImageUrl: item.organizer_avatar,
    });
    identity.append(organizerAvatar, memberName(organizer, item.organizer_level), memberBadge(item.organizer_level));
    addFact("组织者", identity);
    details.append(node("h2", "活动信息"), facts);
    if (item.status === "cancelled" && item.cancellation_reason)
      details.append(node("p", "取消原因：" + item.cancellation_reason, "notice"));
    const membership = item.viewer_membership_status;
    const owns = session?.user.id === item.organizer_user_id;
    const approved = ["approved", "attended"].includes(membership);
    if ((owns || approved) && (item.place_name || item.address_public)) {
      addFact(
        "集合点",
        [item.place_name, item.address_public].filter(Boolean).join(" · "),
      );
    } else if (!owns && !approved) {
      details.append(node("p", "报名通过后可查看具体集合点。", "notice"));
    }
    if (item.description?.trim()) {
      const introduction = node("section", null, "activity-section");
      introduction.append(
        node("h2", "活动介绍"),
        node("p", item.description, "detail-copy"),
      );
      layout.append(introduction);
    }
    if (customFeedbackTags?.length) {
      const feedback = node("section", null, "activity-section");
      const labels = node("ul", null, "feedback-chips feedback-summary");
      for (const { label, count } of customFeedbackTags)
        labels.append(node("li", label + " · " + count, "button ghost"));
      feedback.append(node("h2", "参与者的评价标签"), labels);
      layout.append(feedback);
    }
    const participation = node("section", null, "activity-section");
    participation.append(node("h2", "活动参与"));
    if (item.approval_mode === "manual" && !owns)
      participation.append(node("p", "确认加入一场活动后，其他时间重叠的待确认申请和候补将自动撤回。", "meta"));
    if (owns && item.recurrence_id)
      participation.append(actionLink("管理已有重复活动", "/me/recurring"));
    const actions = node("div", null, "activity-actions");
    if (item.viewer_can_open_chat === true) {
      const chat = button("进入活动群聊", async () => {
        chat.disabled = true;
        try {
          const conversation = await request("/events/" + encodeURIComponent(id) + "/conversation", { auth: true });
          location.assign("/messages/" + conversation.id);
        } catch (error) {
          showError(participation, error);
          chat.disabled = false;
        }
      }, "button primary");
      actions.append(activityAction(chat, "chat"));
    }
    const labels = {
      applied: "等待组织者确认",
      approved: "已确认加入",
      attended: "已参加",
      waitlisted: "候补中",
      rejected: "本次未能加入",
      withdrawn: "已退出",
    };
    if (membership && !owns)
      participation.append(
        node("p", labels[membership] ?? "已有报名记录", "meta"),
      );
    const active = ["published", "full"].includes(item.status) && !ended;
    if (active && !owns && (!membership || membership === "withdrawn")) {
      const join = button(
        item.approval_mode === "manual" ? "申请参加" : "报名参加",
        () => requireLogin(() => showJoin(id)),
        "button primary",
      );
      actions.append(activityAction(join, "join"));
    }
    if (active && !owns && item.visibility === "public") {
      actions.append(activityAction(button("咨询组织者", () => directContact.compose("inquiry", id)), "inquiry"));
    }
    if (
      active &&
      !owns &&
      ["approved", "applied", "waitlisted"].includes(membership)
    ) {
      const leave = button("退出活动", async (event) => {
        if (!window.confirm("确定退出这个活动？")) return;
        const action = event.currentTarget;
        action.disabled = true;
        try {
          await request("/events/" + encodeURIComponent(id) + "/leave", {
            method: "POST",
            auth: true,
          });
          await showActivity(id, content);
        } catch (error) {
          showError(content, error);
        } finally {
          action.disabled = false;
        }
      });
      actions.append(activityAction(leave, "leave"));
    }
    if (feedbackAccess?.eligible === true)
      actions.append(activityAction(actionLink("活动后评价", eventLink(id) + "/feedback"), "feedback"));
    if (!owns) {
      const report = button("举报活动", () =>
        requireLogin(() =>
          showReport("activity", id, item.organizer_user_id ?? null),
        ),
      );
      actions.append(activityAction(report, "report"));
    }
    participation.append(actions);
    if (approved && !owns) {
      const roster = node("section", null, "inline-member-management");
      roster.append(node("h3", "参与人"));
      const list = node("ul", null, "event-participant-list");
      for (const member of members ?? []) {
        const entry = node("li");
        const person = actionLink("", "/people/" + encodeURIComponent(member.user_id), "event-participant");
        const avatar = node("span", null, "account-avatar");
        avatar.setAttribute("aria-hidden", "true");
        renderAvatar(avatar, { nickname: member.nickname, avatarImageUrl: member.avatar_url });
        person.append(avatar, memberName(member.nickname || "搭木木用户", member.member_level), memberBadge(member.member_level));
        entry.append(person);
        list.append(entry);
      }
      roster.append(list.children.length ? list : node("p", "暂无参与人。", "meta"));
      participation.append(roster);
    }
    layout.append(participation);
    const links = activitySeries.activityLinks(id, participation, deferred);
    if (owns) {
      const story = await links;
      await appendOrganizerManagement({ id, item, schedules, active, ended, content, seriesId: story?.series_id });
      if (!deferred && location.hash === '#organizer-management')
        $('#organizer-management', content)?.scrollIntoView();
    } else if (deferred) await links;
    return content;
  } catch (error) {
    if (deferred) throw error;
    if (marker === dialogRequest) {
      loading.remove();
      showError(content, error);
    }
  }
}

function showJoin(id) {
  const previous = page.firstElementChild;
  const content = show("报名参加", "reading", true);
  const form = node("form", null, "form");
  form.innerHTML =
    '<label>参加人数<select name="partySize" required><option value="1">1 人</option><option value="2">2 人</option></select></label><label>给组织者的话（选填）<textarea name="note" maxlength="300"></textarea></label><button class="button primary" type="submit">确认报名</button>';
  content.append(form);
  handleForm(form, content, async (values) => {
    await request("/events/" + encodeURIComponent(id) + "/join", {
      auth: true,
      data: {
        partySize: Number(values.partySize),
        note: values.note.trim() || null,
        shareContact: false,
      },
    });
    await showActivity(id, previous);
  });
}

async function showMine() {
  const content = show("我的活动", "workspace-page library-page");
  const marker = dialogRequest;
  const params = new URLSearchParams(location.search);
  const owned = params.get("role") === "hosted";
  const controls = node("div", null, "my-activity-controls");
  const roles = node("nav", null, "discover-feed-tabs my-activity-roles");
  roles.setAttribute("aria-label", "我的活动类型");
  for (const [value, label] of [["joined", "我报名的"], ["hosted", "我发起的"]]) {
    const next = new URLSearchParams(params);
    next.set("role", value);
    if (value === "hosted" && next.get("status") === "feedback") next.delete("status");
    const link = actionLink(label, "/me/activities?" + next, "discover-feed-tab");
    if ((value === "hosted") === owned) link.setAttribute("aria-current", "page");
    roles.append(link);
  }
  content.append(roles, controls);
  const masthead = $(".masthead");
  if (masthead) {
    const followHeader = () => roles.style.setProperty("--my-activity-sticky-top", masthead.offsetHeight + "px");
    followHeader();
    if (typeof ResizeObserver !== "undefined") {
      const observer = new ResizeObserver(followHeader);
      observer.observe(masthead);
      window.addEventListener("pagehide", (event) => {
        if (!event.persisted) observer.disconnect();
      });
    }
  }
  const statuses = { all: "全部", upcoming: "进行中与待开始",
    ...(!owned ? { feedback: "待评价" } : {}), ended: "活动结束", cancelled: "活动取消" };
  const state = Object.hasOwn(statuses, params.get("status")) ? params.get("status") : "all";
  const query = params.get("q") || "";
  const search = node("form", null, "my-activity-search");
  search.setAttribute("role", "search");
  const label = node("label", "搜索我的活动", "friend-search");
  const input = node("input");
  input.type = "search";
  input.name = "q";
  input.maxLength = 100;
  input.placeholder = "输入活动标题或关键词";
  input.value = query;
  label.append(input);
  const submit = node("button", "搜索", "button primary");
  submit.type = "submit";
  search.append(label, submit);
  search.addEventListener("submit", (event) => {
    event.preventDefault();
    const next = new URLSearchParams({ role: owned ? "hosted" : "joined" });
    if (state !== "all") next.set("status", state);
    if (input.value.trim()) next.set("q", input.value.trim());
    location.assign("/me/activities" + (next.size ? "?" + next : ""));
  });
  controls.append(search);
  const filters = node("nav", null, "activity-status-filters");
  filters.setAttribute("aria-label", "活动状态");
  for (const [value, title] of Object.entries(statuses)) {
    const next = new URLSearchParams({ role: owned ? "hosted" : "joined" });
    if (value !== "all") next.set("status", value);
    if (query) next.set("q", query);
    const link = actionLink(title, "/me/activities" + (next.size ? "?" + next : ""),
      value === state ? "button primary" : "button ghost");
    if (value === state) link.setAttribute("aria-current", "page");
    filters.append(link);
  }
  controls.append(filters);
  const section = node("section", null, "library-section");
  const list = node("ul", null, "library-list");
  section.append(node("h2", owned ? "我发起的" : "我报名的"), list);
  content.append(section);
  let cursor = null;
  let busy = false;
  let hasMore = true;
  const more = button("加载更多", load, "button ghost");
  section.append(more);
  async function load() {
    if (busy || !hasMore || marker !== dialogRequest) return;
    busy = true;
    more.disabled = true;
    more.textContent = "正在加载…";
    $(".form-error", section)?.remove();
    try {
      const parameters = new URLSearchParams({ limit: "20", owned: String(owned), eventState: state });
      if (query) parameters.set("q", query);
      if (cursor) parameters.set("cursor", cursor);
      const result = await request("/me/activities?" + parameters, { auth: true });
      if (marker !== dialogRequest) return;
      for (const item of result.items) {
        const status = owned ? libraryEventState(item) : item.withdrawal_reason === "schedule_conflict"
          ? "行程冲突 · 已自动撤回" : membershipLabel(item.membership_status);
        list.append(libraryRow(item, {
          href: eventLink(item.id), categoryName: item.category_name, state: status,
          action: owned ? actionLink("管理活动", eventLink(item.id) + "#organizer-management") : null,
        }));
      }
      cursor = result.nextCursor;
      hasMore = result.hasMore && Boolean(cursor);
      more.hidden = !hasMore;
      if (!list.children.length) list.append(node("li", "暂无记录。", "meta"));
    } catch (error) {
      showError(section, error);
    } finally {
      busy = false;
      more.disabled = false;
      more.textContent = "加载更多";
    }
  }
  await load();
}

async function prepareCover(file) {
  if (!file?.size) return null;
  if (file.size > 15 * 1024 * 1024)
    throw new Error("请选择小于 15 MB 的图片。");
  await validateImageFile(file);
  const bitmap = await createImageBitmap(file);
  const canvas = node("canvas");
  canvas.width = 1280;
  canvas.height = 960;
  try {
    const context = canvas.getContext("2d", { alpha: false });
    const scale = Math.max(
      canvas.width / bitmap.width,
      canvas.height / bitmap.height,
    );
    const width = bitmap.width * scale;
    const height = bitmap.height * scale;
    context.fillStyle = "#ffffff";
    context.fillRect(0, 0, canvas.width, canvas.height);
    context.drawImage(
      bitmap,
      (canvas.width - width) / 2,
      (canvas.height - height) / 2,
      width,
      height,
    );
  } finally {
    bitmap.close();
  }
  const jpeg = await new Promise((resolve) =>
    canvas.toBlob(resolve, "image/jpeg", 0.82),
  );
  if (!jpeg || jpeg.size > 1536000)
    throw new Error("图片压缩后仍超过 1.5 MB。");
  const form = new FormData();
  form.append("cover", jpeg, "cover.jpg");
  return form;
}

async function sendCover(form) {
  return (await request("/events/covers", { auth: true, data: form }))
    .coverMediaId;
}

async function uploadCover(file) {
  const form = await prepareCover(file);
  return form ? sendCover(form) : null;
}

function uploadRecapPhoto(jpeg) {
  const form = new FormData();
  form.append("cover", jpeg, "recap.jpg");
  return sendCover(form);
}

function showPublish(template, seriesId) {
  const content = show("发起活动", "editor-page");
  const form = node("form", null, "form");
  form.innerHTML = `
    <label class="cover-picker">
      <span id="cover-heading">活动封面（选填）</span>
      <span class="cover-picker-tile">
        <span class="cover-camera" aria-hidden="true"></span>
        <span aria-hidden="true">选图片</span>
        <input name="cover" type="file" accept="image/jpeg,image/png,image/webp" aria-labelledby="cover-heading">
      </span>
      <span class="cover-file-name meta" role="status" hidden></span>
    </label>
    <label>活动名称<input name="title" required maxlength="80"></label>
    <label>活动介绍（选填）<textarea name="description" maxlength="3000"></textarea></label>
    <div class="form-row"><label>大分类<select name="majorCategory" required></select></label><label>小分类<select name="categoryId" required disabled></select></label></div>
    <label id="custom-label" hidden>自定义小分类<input name="customSubcategory" maxlength="15"></label>
    <div class="form-row publish-regions"><label>市／道<select name="cityCode" required></select></label><label>市／郡／区<select name="districtCode" required disabled></select></label><label>下辖区<select name="wardCode" disabled></select></label></div>
    <div class="form-row">
      <div class="schedule-field"><span id="start-label">开始时间（韩国）</span><button type="button" class="schedule-trigger" data-schedule="startsAt" aria-labelledby="start-label start-value"><span class="schedule-icon" aria-hidden="true"></span><span id="start-value" class="schedule-value">选择日期和时间</span></button><input type="hidden" name="startsAt"></div>
      <div class="schedule-field"><span id="end-label">结束时间（韩国）</span><button type="button" class="schedule-trigger" data-schedule="endsAt" aria-labelledby="end-label end-value"><span class="schedule-icon" aria-hidden="true"></span><span id="end-value" class="schedule-value">选择日期和时间</span></button><input type="hidden" name="endsAt"></div>
    </div>
    <div class="form-row"><label>人数上限（含组织者）<input name="capacity" type="number" value="6" min="2" max="100" required></label><label>预计线下人均费用（₩）<input name="price" type="text" inputmode="numeric" value="0" required></label></div>
    <label>集合点（报名通过后可见）<input name="place" required maxlength="100"></label>
    <label>报名方式<select name="approvalMode"><option value="manual">需组织者确认</option><option value="auto">直接加入</option></select></label>
    <button class="button primary" type="submit">发布活动</button>`;
  const layout = node("div", null, "publish-layout");
  const preview = node("aside", null, "invitation-summary");
  const previewTitle = node("h2", "活动卡片预览");
  const previewCover = cover({}, "detail-cover");
  const previewMeta = node("p", "选择分类与地区后显示在这里。", "meta");
  preview.append(previewCover, previewTitle, previewMeta);
  layout.append(form, preview);
  content.append(layout);
  setupSchedulePicker(form, content, { node, button });
  const price = form.elements.price;
  const majorCategory = form.elements.majorCategory;
  const publishCategory = form.elements.categoryId;
  const custom = form.elements.customSubcategory;
  const publishCity = form.elements.cityCode;
  const publishDistrict = form.elements.districtCode;
  const publishWard = form.elements.wardCode;
  const numberValue = (value) => Number(value.replaceAll(",", ""));
  const formatWon = (value) => value.replace(/[^0-9]/g, "").replace(/^0+(?=\d)/, "").replace(/\B(?=(\d{3})+(?!\d))/g, ",");
  price.addEventListener("input", () => {
    const before = price.value;
    const formatted = formatWon(before);
    if (formatted === before) return;
    let digitsAfter = before.slice(price.selectionEnd).replace(/\D/g, "").length;
    let caret = formatted.length;
    while (caret && digitsAfter) {
      caret--;
      if (formatted[caret] !== ",") digitsAfter--;
    }
    price.value = formatted;
    price.setSelectionRange(caret, caret);
  });
  let objectUrl;
  let selectedPicture;
  const fileName = $(".cover-file-name", form);
  function updatePreview() {
    const picture = form.elements.cover.files[0];
    if (picture !== selectedPicture) {
      if (objectUrl) URL.revokeObjectURL(objectUrl);
      selectedPicture = picture;
      objectUrl = picture ? URL.createObjectURL(picture) : null;
      fileName.textContent = picture?.name ?? "";
      fileName.hidden = !picture;
    }
    const selected = categories.find(
      (item) => item.id === form.elements.categoryId.value,
    );
    const code = selected?.code;
    const major = categories.find((item) => item.id === majorCategory.value);
    previewCover.src =
      objectUrl ||
      uploadedImage(selected?.cover_image_url || major?.cover_image_url) ||
      (code && /^[a-z0-9_]+$/.test(code)
        ? "/assets/covers/sub/" + code + ".webp"
        : "/assets/covers/other.webp");
    previewTitle.textContent =
      form.elements.title.value.trim() || "活动卡片预览";
    previewMeta.textContent = [
      categories.find((item) => item.id === majorCategory.value)?.name_zh_cn,
      selected?.requires_custom_label ? custom.value.trim() || selected.name_zh_cn : selected?.name_zh_cn,
      ...[publishCity, publishDistrict, publishWard].map((field) => region(field.value)?.name_zh_cn),
      cost({ price_amount: numberValue(price.value) }),
    ]
      .filter(Boolean)
      .join(" · ");
  }
  previewCover.addEventListener("error", () => {
    if (!previewCover.src.endsWith("/assets/covers/other.webp"))
      previewCover.src = "/assets/covers/other.webp";
  });
  form.addEventListener("input", updatePreview);
  form.addEventListener("change", updatePreview);
  fillSelect(
    publishCity,
    regions.filter((entry) => entry.level === 1),
    "选择市／道",
    "code",
  );
  fillSelect(
    majorCategory,
    categories.filter((entry) => entry.level === 1),
    "选择大分类",
    "id",
  );
  function syncCustomCategory() {
    const required = Boolean(
      categories.find((entry) => entry.id === publishCategory.value)
        ?.requires_custom_label,
    );
    custom.required = required;
    $("#custom-label", form).hidden = !required;
    if (!required) custom.value = "";
  }
  function fillMinorCategories() {
    const options = categoryChildren(majorCategory.value);
    publishCategory.value = "";
    fillSelect(publishCategory, options, majorCategory.value ? "选择小分类" : "先选择大分类", "id");
    publishCategory.disabled = !options.length;
    syncCustomCategory();
  }
  function fillWards() {
    const options = regionChildren(publishDistrict.value, 3);
    const placeholder = !publishDistrict.value ? "先选择市／郡／区"
      : options.length ? "整个市／郡／区" : "本地区无下辖区";
    publishWard.value = "";
    fillSelect(publishWard, options, placeholder, "code");
    publishWard.disabled = !options.length;
  }
  fillMinorCategories();
  fillSelect(publishDistrict, [], "先选择市／道", "code");
  fillWards();
  majorCategory.addEventListener("change", fillMinorCategories);
  publishCategory.addEventListener("change", syncCustomCategory);
  publishCity.addEventListener("change", () => {
    publishDistrict.value = "";
    fillSelect(
      publishDistrict,
      regionChildren(publishCity.value, 2),
      publishCity.value ? "选择市／郡／区" : "先选择市／道",
      "code",
    );
    publishDistrict.disabled = !publishCity.value;
    fillWards();
  });
  publishDistrict.addEventListener("change", fillWards);
  if (template) {
    form.elements.title.value = template.title;
    form.elements.description.value = template.description;
    form.elements.capacity.value = template.capacity;
    const previousPrice = Number(template.price_amount ?? 0);
    price.value = Number.isSafeInteger(previousPrice) && previousPrice >= 0 ? formatWon(String(previousPrice)) : "";
    form.elements.approvalMode.value = template.approval_mode;
    majorCategory.value = categories.find((entry) => entry.id === template.category_id)?.parent_id ?? "";
    fillMinorCategories();
    publishCategory.value = template.category_id;
    syncCustomCategory();
    custom.value = template.custom_subcategory ?? "";
    publishCity.value = template.city_code;
    publishCity.dispatchEvent(new Event("change"));
    publishDistrict.value = template.municipality_code ?? template.district_code;
    publishDistrict.dispatchEvent(new Event("change"));
    if (template.municipality_code) publishWard.value = template.district_code;
    updatePreview();
  }
  handleForm(form, content, async (values) => {
    if (!values.categoryId) throw new Error("请选择活动小分类。");
    if (!values.districtCode) throw new Error("请选择市／郡／区。");
    if (!values.startsAt || !values.endsAt) throw new Error("请选择活动的开始和结束日期与时间。");
    const startsAt = new Date(values.startsAt + ":00+09:00");
    const endsAt = new Date(values.endsAt + ":00+09:00");
    if (endsAt <= startsAt) throw new Error("结束时间必须晚于开始时间。");
    const amount = numberValue(values.price);
    if (!Number.isSafeInteger(amount) || amount < 0 || amount > 9_999_999_999)
      throw new Error("请输入 0 至 9,999,999,999 之间的韩元整数金额。");
    const coverMediaId = await uploadCover(values.cover);
    let item;
    try {
      item = await request("/events", {
        auth: true,
        data: {
          categoryId: values.categoryId,
          title: values.title.trim(),
          description: values.description.trim(),
          cityCode: values.cityCode,
          districtCode: values.wardCode || values.districtCode,
          startsAt: startsAt.toISOString(),
          endsAt: endsAt.toISOString(),
          minParticipants: 2,
          capacity: Number(values.capacity),
          approvalMode: values.approvalMode,
          visibility: "public",
          priceMin: amount,
          priceMax: amount,
          priceCurrency: "KRW",
          beginnerFriendly: false,
          coverMediaId,
          place: { name: values.place.trim() },
          customSubcategory: values.customSubcategory.trim() || null,
          languageCodes: ["zh"],
        },
      });
    } catch (error) {
      if (coverMediaId)
        await request("/events/covers/" + coverMediaId, {
          auth: true,
          method: "DELETE",
        }).catch(() => {});
      throw error;
    }
    if (seriesId) {
      try {
        await request("/series/" + seriesId + "/events/" + item.id, { auth: true, method: "PUT" });
      } catch {
        window.alert("活动已发布。请从系列管理页手动加入活动。");
      }
    }
    location.assign(eventLink(item.id));
  });
}

function returnToAuth(register, notice) {
  const query = new URLSearchParams(location.search);
  query.delete("register");
  const next = query.toString();
  history.replaceState(null, "", (register ? "/register" : "/login") + (next ? "?" + next : ""));
  sessionStorage.removeItem("damu-return");
  showLogin(register, false, notice);
}

async function finishSocial(register) {
  const content = show(register ? "正在验证注册信息" : "正在登录");
  const marker = dialogRequest;
  try {
    const result = await request(oauth + "/complete", {
      data: {},
      sameOrigin: true,
    });
    if (marker !== dialogRequest) return;
    if (result.registrationRequired) {
      options.privacyVersion = result.privacyVersion;
      showLogin(false, true);
    } else finishLogin(result);
  } catch (error) {
    if (marker === dialogRequest) returnToAuth(register, error.message);
  }
}

function membershipLabel(value) {
  return (
    {
      applied: "等待组织者确认",
      approved: "已确认加入",
      attended: "已参加",
      waitlisted: "候补",
      rejected: "本次未能加入",
      withdrawn: "已退出",
    }[value] ?? ""
  );
}

async function appendOrganizerManagement({ id, item, schedules, active, ended, content, seriesId }) {
  const base = "/events/" + encodeURIComponent(id);
  const management = node("section", null, "activity-section organizer-management");
  management.id = "organizer-management";
  management.append(node("h2", "组织者管理"));
  content.append(management);
  const refresh = () => showActivity(id, content);
  const withButton = (action) => async (event) => {
    const trigger = event.currentTarget;
    trigger.disabled = true;
    try {
      await action();
      await refresh();
    } catch (error) {
      showError(management, error);
    } finally {
      trigger.disabled = false;
    }
  };

  if (active) {
    const confirmation = node("section", null, "organizer-confirmation");
    const copy = node("div");
    copy.append(node("h3", item.confirmed_at ? "活动已确定举行" : "确认活动将按计划举行"),
      node("p", item.confirmed_at ? "参与者可以看到「已确定」状态。" : "确认后，参与者会看到「已确定」状态。", "meta"));
    confirmation.append(copy, button(item.confirmed_at ? "撤回举行确认" : "确认举行",
      withButton(() => request(base + "/confirmation", {
        method: "PUT", auth: true, data: { confirmed: !item.confirmed_at },
      })), item.confirmed_at ? "button ghost" : "button primary"));
    management.append(confirmation);

    const edit = node("details", null, "organizer-edit");
    edit.append(node("summary", "修改活动名称和介绍"));
    const form = node("form", null, "form");
    form.innerHTML = '<label>活动名称<input name="title" required maxlength="80"></label><label>活动介绍<textarea name="description" maxlength="3000"></textarea></label><button type="submit" class="button primary">保存文字修改</button>';
    form.elements.title.value = item.title ?? "";
    form.elements.description.value = item.description ?? "";
    edit.append(form);
    management.append(edit);
    handleForm(form, edit, async (values) => {
      await request(base, { auth: true, method: "PATCH", data: {
        title: values.title.trim(), description: values.description.trim(), rowVersion: item.row_version,
      } });
      await refresh();
    });
  }

  management.append(node("h3", "报名用户"));
  const roster = node("ul", null, "organizer-roster");
  management.append(roster);
  try {
    const rows = await request(base + "/members", { auth: true });
    const allowAttendance = ["published", "full", "completed"].includes(item.status);
    const now = Date.now();
    const checkInOpen = allowAttendance && (schedules ?? []).some((schedule) =>
      schedule.status === "scheduled" &&
      now >= (Date.parse(schedule.check_in_opens_at) || Date.parse(schedule.starts_at) - 3600000) &&
      now <= (Date.parse(schedule.check_in_closes_at) || Date.parse(schedule.ends_at) + 86400000));
    for (const member of rows.filter((entry) => entry.member_role !== "organizer")) {
      const row = node("li", null, "organizer-roster-row");
      const identity = node("div", null, "organizer-roster-copy");
      const person = actionLink("", "/people/" + encodeURIComponent(member.user_id), "event-participant");
      const avatar = node("span", null, "account-avatar");
      avatar.setAttribute("aria-hidden", "true");
      renderAvatar(avatar, { nickname: member.nickname, avatarImageUrl: member.avatar_url });
      person.append(avatar, memberName(member.nickname || "搭木木用户", member.member_level), memberBadge(member.member_level));
      const status = member.status === "attended" ? "已确认到场" : membershipLabel(member.status);
      identity.append(person, node("p", [`报名 ${member.party_size ?? 1} 人`, status, member.application_note].filter(Boolean).join(" · "), "meta"));
      row.append(identity);
      const controls = node("div", null, "detail-actions");
      const memberEndpoint = base + "/members/" + encodeURIComponent(member.user_id);
      if (active && ["applied", "waitlisted"].includes(member.status)) {
        controls.append(button("同意加入", withButton(() => request(memberEndpoint + "/approve", {
          auth: true, method: "POST",
        })), "button primary"), button("拒绝", () => reasonDialog("拒绝报名", async (reason) => {
          await request(memberEndpoint + "/reject", { auth: true, data: { reason } });
          await refresh();
        })));
      } else if (allowAttendance && member.status === "approved") {
        const attend = button("确认到场", withButton(() => request(memberEndpoint + "/check-in", {
          auth: true, method: "POST",
        })), "button ghost");
        attend.disabled = !checkInOpen;
        controls.append(attend);
        if (!checkInOpen) controls.append(node("small", "当前不在签到时段", "meta"));
      }
      if (controls.childElementCount) row.append(controls);
      roster.append(row);
    }
    if (!roster.childElementCount) roster.append(node("li", "暂无报名用户。", "meta"));
  } catch (error) {
    showError(management, error);
  }

  if (ended || item.status === "cancelled") {
    const query = new URLSearchParams({ copy: id });
    if (seriesId) query.set("series", seriesId);
    management.append(actionLink("复办活动", "/activities/new?" + query));
  }
  if (active) {
    const danger = node("div", null, "organizer-danger");
    danger.append(button("取消活动", () => reasonDialog("取消活动", async (reason) => {
      await request(base + "/cancel", { auth: true, data: { reason } });
      await refresh();
    }), "button activity-danger-button"));
    management.append(danger);
  }
}

function reasonDialog(title, action) {
  const content = show(title, "reading", true);
  const form = node("form", null, "form");
  form.innerHTML =
    '<label>填写原因<textarea name="reason" minlength="2" maxlength="300" required></textarea></label><button class="button primary" type="submit">确认</button>';
  content.append(form);
  handleForm(form, content, (values) => action(values.reason.trim()));
}

async function cropPhoto(file, {
  width: outputWidth = 512, height: outputHeight = 512,
  titleText = "裁剪头像", confirmText = "确认并上传", sizeLimit = 1048576,
} = {}) {
  await validateImageFile(file, 15 * 1024 * 1024);
  const url = URL.createObjectURL(file);
  try {
    const photo = node("img");
    await new Promise((resolve, reject) => {
      photo.onload = resolve;
      photo.onerror = () => reject(new Error("浏览器无法读取这张图片，请换一张 JPEG、PNG 或 WebP 照片。"));
      photo.src = url;
    });
    const canvas = node("canvas");
    canvas.width = outputWidth;
    canvas.height = outputHeight;
    const context = canvas.getContext("2d", { alpha: false });
    if (!context) throw new Error("当前浏览器无法处理头像，请换一个浏览器重试。");
    const { naturalWidth: width, naturalHeight: height } = photo;
    const cropDialog = node("dialog", null, "avatar-crop-dialog");
    cropDialog.setAttribute("aria-labelledby", "avatar-crop-title");
    const title = node("h2", titleText);
    title.id = "avatar-crop-title";
    canvas.className = "avatar-crop-preview";
    canvas.setAttribute("role", "img");
    canvas.setAttribute("aria-label", "图片裁剪预览");

    const controls = node("div", null, "avatar-crop-controls");
    function slider(label, min, max, value) {
      const field = node("label", label);
      const input = node("input");
      input.type = "range";
      input.min = min;
      input.max = max;
      input.step = ".01";
      input.value = value;
      input.addEventListener("input", draw);
      field.append(input);
      controls.append(field);
      return input;
    }
    const zoom = slider("缩放", 1, 3, 1);
    const horizontal = slider("左右取景", -1, 1, 0);
    const vertical = slider("上下取景", -1, 1, 0);
    function draw() {
      const ratio = outputWidth / outputHeight;
      const cropWidth = Math.min(width, height * ratio) / zoom.valueAsNumber;
      const cropHeight = cropWidth / ratio;
      horizontal.disabled = width <= cropWidth;
      vertical.disabled = height <= cropHeight;
      const x = (width - cropWidth) * (horizontal.valueAsNumber + 1) / 2;
      const y = (height - cropHeight) * (vertical.valueAsNumber + 1) / 2;
      context.fillStyle = "#fff";
      context.fillRect(0, 0, outputWidth, outputHeight);
      context.drawImage(photo, x, y, cropWidth, cropHeight, 0, 0, outputWidth, outputHeight);
    }
    draw();

    const form = node("form", null, "avatar-crop-actions");
    form.method = "dialog";
    for (const [value, label, style] of [
      ["cancel", "取消", "button ghost"],
      ["confirm", confirmText, "button primary"],
    ]) {
      const control = node("button", label, style);
      control.type = "submit";
      control.value = value;
      form.append(control);
    }
    cropDialog.append(title, canvas, controls, form);
    document.body.append(cropDialog);
    try {
      const closed = new Promise((resolve) => cropDialog.addEventListener("close", resolve, { once: true }));
      cropDialog.showModal();
      await closed;
      if (cropDialog.returnValue !== "confirm") return null;
    } finally {
      cropDialog.remove();
    }
    const jpeg = await new Promise((resolve) => canvas.toBlob(resolve, "image/jpeg", 0.85));
    if (!jpeg || jpeg.type !== "image/jpeg" || jpeg.size > sizeLimit)
      throw new Error("无法生成可上传的图片，请换一张照片。");
    return jpeg;
  } finally {
    URL.revokeObjectURL(url);
  }
}

async function showSettings() {
  const content = show("个人资料", "settings-page personal-page");
  const user = session.user;
  const layout = node("div", null, "settings-layout");
  const columns = node("div", null, "personal-columns");
  layout.append(memberPages.accountLinks(), columns);
  content.append(layout);
  const marker = dialogRequest;
  const loading = node("p", "正在加载个人资料…", "meta");
  columns.append(loading);
  const [account, profile, member] = await Promise.all([
    request("/me", { auth: true }).catch(() => null),
    request("/users/" + encodeURIComponent(user.id) + "/public-profile", { auth: true })
      .catch(() => null),
    request("/me/member-profile", { auth: true }).catch(() => null),
    regions.length ? Promise.resolve() : request("/regions")
      .then((catalog) => { regions = catalog; }).catch(() => {}),
  ]);
  if (marker !== dialogRequest) return;
  loading.remove();
  if (session?.user.id !== user.id) {
    showError(content, new Error("请重新登录后查看个人资料。"));
    return;
  }
  if (account) {
    const { nickname, avatarUrl, avatarImageUrl } = account;
    setSession({ ...session, user: { ...user, nickname, avatarUrl, avatarImageUrl } });
  }
  const info = node("section", null, "personal-card");
  const identity = node("div", null, "personal-identity");
  const avatar = node("div", null, "account-avatar");
  avatar.setAttribute("aria-hidden", "true");
  renderAvatar(avatar, session.user);
  const avatarInput = node("input");
  avatarInput.type = "file";
  avatarInput.accept = imageAccept;
  avatarInput.hidden = true;
  const avatarButton = button("上传并裁剪头像", () => avatarInput.click(), "button ghost");
  const avatarStatus = node("p", null, "meta avatar-status");
  avatarStatus.setAttribute("role", "status");
  const systemButton = button("选择系统头像", async () => {
    const panel = show("选择系统头像", "reading", true);
    const grid = node("div", null, "system-avatar-grid");
    panel.append(grid);
    try {
      const options = await request("/system-avatars?locale=zh");
      if (!panel.isConnected || !dialog.open || session?.user.id !== user.id) return;
      for (const option of options) {
        const control = button(option.name, async (event) => {
          if (session?.user.id !== user.id) return;
          const selected = event.currentTarget;
          const choices = [...grid.querySelectorAll("button")];
          for (const choice of choices) choice.disabled = true;
          try {
            const result = await request("/me/avatar/system", {
              method: "PUT", auth: true, data: { avatarId: option.id },
            });
            if (session?.user.id !== user.id) return;
            setSession({ ...session, user: { ...session.user, ...result } });
            renderAvatar(avatar, session.user);
            avatarStatus.classList.remove("form-error");
            avatarStatus.textContent = "系统头像已更新。";
            if (panel.isConnected && dialog.open) dialog.close();
          } catch (error) {
            showError(panel, error);
            selected.focus();
          } finally {
            for (const choice of choices) choice.disabled = false;
          }
        }, "button ghost system-avatar-choice");
        const preview = node("span", null, "account-avatar");
        preview.setAttribute("aria-hidden", "true");
        renderAvatar(preview, { nickname: option.name, avatarImageUrl: option.imageUrl });
        control.prepend(preview);
        control.setAttribute("aria-pressed", String(session.user.avatarUrl === "system:" + option.id));
        grid.append(control);
      }
      if (!options.length) grid.append(node("p", "暂无可用系统头像。", "meta"));
    } catch (error) {
      showError(panel, error);
    }
  }, "button ghost");
  avatarInput.addEventListener("change", async () => {
    const file = avatarInput.files?.[0];
    if (!file) return;
    avatarButton.disabled = true;
    systemButton.disabled = true;
    avatarStatus.classList.remove("form-error");
    avatarStatus.textContent = "正在处理图片…";
    try {
      const jpeg = await cropPhoto(file);
      if (!jpeg || !content.isConnected || session?.user.id !== user.id) {
        avatarStatus.textContent = "";
        return;
      }
      avatarStatus.textContent = "正在上传头像…";
      const data = new FormData();
      data.append("avatar", jpeg, "avatar.jpg");
      const { avatarUrl, avatarImageUrl } = await request("/me/avatar", { auth: true, data });
      if (session?.user.id !== user.id) return;
      setSession({ ...session, user: { ...session.user, avatarUrl, avatarImageUrl } });
      renderAvatar(avatar, session.user);
      avatarStatus.textContent = "头像已更新。";
    } catch (error) {
      avatarStatus.classList.add("form-error");
      avatarStatus.textContent = error instanceof TypeError ? "头像上传失败，请检查网络后重试。" : error.message;
    } finally {
      avatarInput.value = "";
      avatarButton.disabled = false;
      systemButton.disabled = false;
      if (content.isConnected && document.activeElement === document.body)
        avatarButton.focus({ preventScroll: true });
    }
  });
  const identityText = node("div");
  const nickname = node("h2");
  nickname.append(memberName(session.user.nickname || "搭木木用户", account?.memberLevel ?? profile?.member_level));
  identityText.append(nickname,
    profileMemberLevelGuide(account?.memberLevel ?? profile?.member_level), systemButton, avatarButton, avatarInput, avatarStatus);
  identity.append(avatar, identityText);
  info.append(identity, profileLevelMedal(account?.memberLevel ?? profile?.member_level));
  const stats = node("dl", null, "personal-stats");
  for (const [label, count] of [
    ["已报名", account?.joined_count],
    ["已组织", account?.organized_count],
    ["已到场", account?.attended_count],
    ["获赞", profile?.like_count],
  ]) {
    const entry = node("div");
    entry.append(node("dt", label), node("dd", count ?? "—"));
    stats.append(entry);
  }
  info.append(stats);
  const fields = node("dl", null, "activity-facts");
  const memberFields = new Map();
  const joined = new Date(account?.created_at ?? "");
  const joinedOn = Number.isFinite(joined.valueOf())
    ? new Intl.DateTimeFormat("zh-CN", { dateStyle: "long", timeZone: "Asia/Seoul" }).format(joined)
    : "";
  for (const [label, value] of [
    ["注册邮箱", account?.email ?? user.email],
    ["加入日期", joinedOn],
    ["公开简介", member?.bio ?? profile?.bio],
    ["常驻区域", member && [member.home_parent_name, member.home_region_name].filter(Boolean).join(" · ")],
  ]) {
    const entry = node("div");
    const description = node("dd", value || "—");
    memberFields.set(label, description);
    entry.append(node("dt", label), description);
    fields.append(entry);
  }
  info.append(fields);
  const summary = node("aside", null, "settings-summary");
  const editor = node("div", null, "settings-editor");
  summary.append(info);
  columns.append(summary, editor);

  const form = node("form", null, "form");
  form.innerHTML =
    '<h2>编辑昵称</h2><label>昵称<input name="nickname" required minlength="2" maxlength="30"></label><button type="submit" class="button primary">保存昵称</button>';
  form.elements.nickname.value = session.user.nickname ?? "";
  const shortcuts = node("div", null, "section-nav personal-shortcuts");
  shortcuts.append(
    actionLink("我的关注", "/me/following"),
    actionLink("我的好友", "/me/friends"),
    actionLink("我的收藏", "/me/saved"),
    actionLink("查看公开主页", "/people/" + user.id),
    button("退出登录", async () => {
      await request("/auth/logout", { method: "POST", auth: true });
      setSession(null);
      location.assign("/");
    }),
  );
  summary.append(shortcuts);
  editor.append(form);
  handleForm(form, content, async (values) => {
    const updated = await request("/me", {
      method: "PATCH",
      auth: true,
      data: { nickname: values.nickname.trim() },
    });
    setSession({
      ...session,
      user: { ...session.user, nickname: updated.nickname },
    });
    $("h2", identity).textContent = updated.nickname;
    renderAvatar(avatar, session.user);
    $(".notice", content)?.remove();
    form.append(node("p", "昵称已保存。", "notice"));
  });
  if (member) {
    const details = node("form", null, "form");
    details.innerHTML = '<h2>公开主页资料</h2><label>简介（选填）<textarea name="bio" maxlength="300" rows="3"></textarea></label><label>常驻市／道（选填）<select name="city"></select></label><label>常驻市／郡／区（选填）<select name="district"></select></label><label class="check profile-visibility"><input type="checkbox" name="show">在公开主页显示常驻区域</label><p class="meta" role="status"></p><button type="submit" class="button primary">保存公开资料</button>';
    const { bio, city, district, show: visible } = details.elements;
    const regionStatus = $("[role=status]", details);
    const selected = regions.find((region) => region.code === member.home_region_code);
    bio.value = member.bio ?? "";
    city.append(new Option("不填写", ""));
    for (const region of regions.filter((item) => item.level === 1))
      city.append(new Option(region.name_zh_cn, region.code));
    city.value = selected?.parent_code ?? selected?.code ?? "";
    function syncRegion() {
      district.replaceChildren(new Option("仅填写市／道", ""));
      for (const region of regions.filter((item) => item.level === 2 && item.parent_code === city.value))
        district.append(new Option(region.name_zh_cn, region.code));
      district.disabled = !city.value || district.options.length === 1;
      visible.disabled = !city.value;
      if (visible.disabled) visible.checked = false;
    }
    syncRegion();
    if (selected?.level === 2) district.value = selected.code;
    visible.checked = !!city.value && member.show_home_region;
    city.addEventListener("change", syncRegion);
    regionStatus.textContent = visible.checked ? "当前公开可见。" : "关闭时仅自己可见。";
    if (!regions.length) {
      city.disabled = true;
      regionStatus.textContent = "地区列表暂时无法加载。仍可更新简介。";
    }
    form.after(details);
    handleForm(details, details, async (values) => {
      const updated = await request("/me/member-profile", { method: "PUT", auth: true, data: {
        bio: values.bio,
        homeRegionCode: regions.length ? district.value || city.value || null : member.home_region_code,
        showHomeRegion: regions.length ? visible.checked : member.show_home_region,
      }});
      regionStatus.textContent = !updated.home_region_code ? "已保存 · 未填写常驻区域"
        : updated.show_home_region ? "已保存 · 常驻区域公开可见" : "已保存 · 常驻区域仅自己可见";
      memberFields.get("公开简介").textContent = updated.bio || "—";
      if (regions.length) {
        const label = [city.value && city.selectedOptions[0].text, district.value && district.selectedOptions[0].text]
          .filter(Boolean).join(" · ");
        memberFields.get("常驻区域").textContent = label || "—";
      }
    });
  } else {
    content.append(node("p", "公开主页资料暂时无法加载。", "meta"));
  }
}

async function showPerson(id) {
  const content = show("用户主页", "profile-page");
  const marker = dialogRequest;
  try {
    const user = await request(
      "/users/" + encodeURIComponent(id) + "/public-profile",
      { auth: true },
    );
    if (marker !== dialogRequest) return;
    const heading = $("h1", content);
    heading.replaceChildren(memberName(user.nickname ?? "搭木木用户", user.member_level));
    const layout = node("div", null, "public-profile-layout");
    const identity = node("section", null, "activity-section public-profile-summary");
    const timeline = node("div", null, "public-profile-activity");
    layout.append(identity, timeline);
    content.append(layout);
    const url = uploadedImage(user.avatar_url);
    if (url) {
      const avatar = node("img", null, "profile-avatar");
      avatar.src = url;
      avatar.alt = "";
      identity.append(avatar);
    }
    identity.append(heading, profileMemberLevelGuide(user.member_level), profileLevelMedal(user.member_level),
      node("p", "获赞 " + (user.like_count ?? 0), "meta"));
    if (user.bio) identity.append(node("p", user.bio, "detail-copy"));
    if (user.home_region_name)
      identity.append(node("p", "常驻 · " + [user.home_parent_name, user.home_region_name].filter(Boolean).join(" · "), "profile-region"));
    const tags = node("div", null, "profile-tags");
    for (const tag of user.positive_tags ?? []) {
      const label = {
        reliable: "值得信赖",
        friendly: "友善",
        respectful: "尊重他人",
        helpful: "乐于助人",
        newcomer_friendly: "新手友好",
        well_organized: "组织有序",
        clear_communication: "沟通清晰",
      }[tag.tag_code];
      if (label) tags.append(node("span", label + " ×" + tag.count));
    }
    if (tags.children.length) identity.append(tags);
    const actions = node("div", null, "section-nav");
    if (id !== session?.user.id) {
      const contactActions = node("span", null, "contact-profile-actions");
      const refresh = () => directContact.profileActions(id, content, contactActions);
      actions.append(communityPages.followButton(id, refresh), contactActions);
      if (session) refresh();
    }
    if (id !== session?.user.id)
      actions.append(
        button(
          "屏蔽用户",
          () =>
            requireLogin(async () => {
              try {
                await request("/blocks/" + encodeURIComponent(id), {
                  auth: true,
                  data: { reasonCode: "user_requested" },
                });
                content.append(
                  node("p", "已屏蔽，可在隐私设置中解除。", "notice"),
                );
              } catch (error) {
                showError(content, error);
              }
            }),
          "text-button",
        ),
      );
    if (id !== session?.user.id)
      actions.append(
        button(
          "举报用户",
          () => requireLogin(() => showReport("user", id, id)),
          "text-button",
        ),
      );
    if (actions.children.length) identity.append(actions);
    timeline.append(node("h2", "发起的活动"));
    const filters = node("nav", null, "section-nav");
    filters.setAttribute("aria-label", "活动时间与状态");
    const grid = node("div", null, "cards");
    const empty = node("p", null, "meta");
    const groups = [["upcoming", "当前活动"], ["past", "往期活动"]];
    if (id === session?.user.id) groups.push(["cancelled", "已取消"]);
    const activities = user.activities ?? [];
    const now = Date.now();
    const state = (item) => {
      if (item.event_status === "cancelled") return "cancelled";
      return libraryEventState(item, now) === "活动结束" ? "past" : "upcoming";
    };
    function selectGroup(key) {
      for (const control of filters.children)
        control.setAttribute("aria-pressed", String(control.dataset.group === key));
      const matches = activities.filter((item) => state(item) === key);
      grid.replaceChildren(...matches.map(card));
      empty.hidden = matches.length > 0;
      empty.textContent = key === "upcoming" ? "暂无当前活动。"
        : key === "past" ? "暂无往期活动。" : "暂无已取消的活动。";
    }
    for (const [key, label] of groups) {
      const control = button(label, () => selectGroup(key));
      control.dataset.group = key;
      filters.append(control);
    }
    timeline.append(filters, grid, empty);
    selectGroup("upcoming");
    activitySeries.organizer(id, timeline);
  } catch (error) {
    if (marker === dialogRequest) showError(content, error);
  }
}

function guideCard(guide) {
  const item = node("article", null, "card");
  const href = "/guides/" + encodeURIComponent(guide.slug);
  const picture = actionLink("", href, "cover");
  picture.setAttribute("aria-label", guide.title);
  picture.append(cover({ cover_category_code: guide.cover_category }));
  item.append(
    picture,
    actionLink(guide.title, href, "guide-title"),
    node("p", guide.summary, "meta"),
  );
  return item;
}
async function loadGuideCards(content, featured, filters = {}) {
  const grid = node("div", null, "cards guide-grid");
  content.append(grid);
  try {
    const entries = await request(
      "/guides?" +
        new URLSearchParams({ featured: String(featured), ...filters }),
    );
    grid.replaceChildren(...entries.map(guideCard));
    if (!entries.length) grid.append(node("p", "暂无已发布指南。", "meta"));
  } catch (error) {
    showError(grid, error);
  }
}
async function showGuides(slug) {
  const content = show(
    slug ? "周末指南 · 阅读" : "周末指南",
    slug ? "guide-article" : "workspace-page",
  );
  content.classList.add("guide-page");
  if (!slug) {
    content.append(node("p", "搭木木编辑部 · 给想出门的人一些灵感。", "meta"));
    return loadGuideCards(content, false);
  }
  try {
    const guide = await request("/guides/" + encodeURIComponent(slug));
    $("h1", content).textContent = guide.title;
    document.title = guide.title + " · 搭木木 DAMUMU";
    const layout = node("div", null, "guide-reading-layout");
    const copy = node("article", null, "activity-section guide-reading-copy");
    const sidebar = node("aside", null, "activity-section guide-reading-sidebar");
    copy.append(
      node("p", guide.summary, "meta"),
      cover({ cover_category_code: guide.cover_category }, "detail-cover"),
    );
    for (const paragraph of guide.body
      .split(/\r?\n/)
      .filter((line) => line.trim())) {
      copy.append(node("p", paragraph, "detail-copy"));
    }
    if (guide.source_url) {
      const source = actionLink(
        "查看原始来源",
        guide.source_url,
        "text-button",
      );
      source.rel = "noopener noreferrer";
      source.target = "_blank";
      copy.append(source);
    }
    sidebar.append(node("h2", "周末指南"));
    const actions = node("div", null, "section-nav");
    actions.append(
      memberPages.bookmark("guide", guide.slug),
      actionLink("发现活动", "/explore"),
      actionLink("返回指南", "/guides", "text-button"),
    );
    sidebar.append(actions);
    layout.append(copy, sidebar);
    content.append(layout);
  } catch (error) {
    showError(content, error);
    content.append(actionLink("返回指南", "/guides"));
  }
}

function showReport(targetType, targetId, reportedUserId) {
  const content = show(
    "举报" + (targetType === "activity" ? "活动" : "用户"),
    "reading",
    true,
  );
  const form = node("form", null, "form");
  form.innerHTML =
    '<label>原因<select name="categoryCode" required><option value="">请选择</option><option value="misleading">信息不实</option><option value="harassment">骚扰</option><option value="unsafe">安全问题</option><option value="other">其他</option></select></label><label>说明<textarea name="description" maxlength="500" required></textarea></label><button type="submit" class="button primary">提交举报</button>';
  content.append(form);
  handleForm(form, content, async (values) => {
    if (!values.description.trim()) throw new Error("请填写说明。");
    await request("/reports", {
      auth: true,
      data: {
        targetType,
        targetId,
        reportedUserId,
        categoryCode: values.categoryCode,
        description: values.description.trim(),
      },
    });
    form.replaceWith(node("p", "举报已提交。", "notice"));
  });
}

function showNotFound() {
  const content = show("没有找到这个页面");
  content.append(actionLink("返回发现活动", "/explore"));
}
function showDownload() {
  const content = show("下载搭木木 App", "reading download-page");
  const card = node("section", null, "download-card");
  const logo = node("img", null, "download-logo");
  logo.src = brandAssets + "app-icon.png";
  logo.alt = "";
  const copy = node("div");
  const available = appStoreLinks.filter(({ url }) => url);
  const links = node("div", null, "section-nav");
  if (available.length) {
    copy.append(node("p", "选择手机对应的应用商店。"));
    for (const { label, url } of available)
      links.append(actionLink(label, url, "button primary"));
  } else {
    copy.append(node("p", "App 下载暂未开放。你可以先在网页浏览和报名参加活动。"));
    links.append(actionLink("浏览活动", "/explore", "button primary"));
  }
  copy.append(links);
  card.append(logo, copy);
  content.append(card);
}

async function route() {
  const path = location.pathname;
  if (path === "/following") return location.replace("/explore?feed=following");
  for (const link of document.querySelectorAll(".masthead nav a, #my-menu a")) {
    if (link.pathname === path || path.startsWith(link.pathname + "/"))
      link.setAttribute("aria-current", "page");
  }
  if (path === "/download") return showDownload();
  if (path === "/series") return activitySeries.index();
  if (path === "/series/new" || path === "/series/participate")
    return activitySeries.create(path.endsWith("/participate"));
  const series = /^\/series\/([a-z0-9-]+)(\/manage)?$/i.exec(path);
  if (series) return series[2] ? activitySeries.manage(series[1]) : activitySeries.detail(series[1]);
  const recap = /^\/activities\/([0-9a-f-]{36})\/recap(\/edit)?$/i.exec(path);
  if (recap) return recap[2] ? requireLogin(() => activitySeries.recap(recap[1], true)) : activitySeries.recap(recap[1]);
  const share = /^\/activities\/([0-9a-f-]{36})\/share$/i.exec(path);
  if (share) return location.replace(eventLink(share[1]));
  const hash = location.hash;
  const legacy = /^#activity\/([0-9a-f-]{36})$/i.exec(hash);
  if (legacy) return location.replace(eventLink(legacy[1]));
  if (hash === "#social-complete" || hash === "#social-error") {
    const register = path === "/register";
    const next = sessionStorage.getItem("damu-return");
    const query = new URLSearchParams();
    if (register) query.set("register", "true");
    if (next && next !== "/") query.set("next", safeReturn(next));
    const search = query.toString();
    history.replaceState(null, "", "/auth/complete" + (search ? "?" + search : ""));
    return hash === "#social-complete"
      ? finishSocial(register)
      : returnToAuth(register, "第三方授权未完成，请重试或使用邮箱" + (register ? "注册。" : "登录。"));
  }
  if (path === "/" || path === "/explore") {
    browse.hidden = false;
    if (path === "/explore") {
      const following = new URLSearchParams(location.search).get("feed") === "following";
      if (following && !session) return requireLogin(() => {});
      browse.classList.add("discover-browse");
      void loadHomeBanners(request);
      $("#filters").append(actionLink("清除筛选", following ? "/explore?feed=following" : "/explore", "text-button"));
      const toolbar = $("#gallery .toolbar");
      const actions = node("div", null, "discover-toolbar-actions");
      actions.append(actionLink("活动日历", "/calendar"));
      toolbar.append(actions);
      if (session) {
        const tabs = node("nav", null, "discover-feed-tabs");
        tabs.setAttribute("aria-label", "活动来源");
        for (const [label, href, active] of [["全部活动", "/explore", !following], ["我关注的", "/explore?feed=following", following]]) {
          const tab = actionLink(label, href, "discover-feed-tab");
          if (active) tab.setAttribute("aria-current", "page");
          tabs.append(tab);
        }
        toolbar.after(tabs);
        if (following) {
          actions.append(actionLink("管理关注", "/me/following"));
        }
      }
      $(".hero").classList.add("explore-hero");
      $("#hero-title").textContent = "发现活动";
      $(".intro").textContent = "按地区和兴趣，找一场想参加的活动。";
    } else {
      const mine = new URLSearchParams(location.search).get("feed") === "mine";
      if (mine && !session) return requireLogin(() => {});
      if (!mine) void loadHomeBanners(request);
      $("#filters").hidden = true;
      $("#categories").hidden = true;
      $("#gallery-title").textContent = mine ? "我的活动" : "近期活动";
      const toolbar = $("#gallery .toolbar");
      if (!mine) toolbar.append($("#sort-field"), actionLink("查看全部", "/explore"));
      if (session) {
        const tabs = node("nav", null, "discover-feed-tabs");
        tabs.setAttribute("aria-label", "活动来源");
        for (const [label, href, active] of [["近期活动", "/", !mine], ["我的活动", "/?feed=mine", mine]]) {
          const tab = actionLink(label, href, "discover-feed-tab");
          if (active) tab.setAttribute("aria-current", "page");
          tabs.append(tab);
        }
        toolbar.after(tabs);
      }
      const preview = node("section", null, "gallery home-guides");
      preview.append(
        node("p", "DAMUMU EDITORIAL", "eyebrow"),
        node("h2", "周末去哪儿？"),
        node("p", "散步、看展，或和新朋友喝一杯咖啡。", "meta"),
        actionLink("浏览周末指南", "/guides"),
          actionLink("搭木木周末", "/series/damu-weekend"),
      );
      browse.append(preview);
      loadGuideCards(preview, true);
    }
    await setupFeed();
    return;
  }
  const community = communityPages.route(path);
  if (community !== null) return community;
  if (memberPages.pages.has(path)) return memberPages.pages.get(path)();
  const feedback = /^\/activities\/([0-9a-f-]{36})\/feedback$/i.exec(path);
  if (feedback) return memberPages.activityFeedback(feedback[1]);
  const topic = /^\/(places|categories)\/([a-z0-9_-]+)$/i.exec(path);
  if (topic) return memberPages.topic(topic[1], topic[2]);
  if (path === "/places" || path === "/categories")
    return memberPages.topic(path.slice(1));
  const activity = /^\/activities\/([0-9a-f-]{36})$/i.exec(path);
  if (activity) return showActivity(activity[1]);
  if (path === "/login" || path === "/register")
    return showLogin(path === "/register");
  if (path === "/auth/complete")
    return finishSocial(new URLSearchParams(location.search).get("register") === "true");
  if (path === "/guides" || path.startsWith("/guides/"))
    return showGuides(path.split("/")[2]);
  if (path === "/activities/new")
    return requireLogin(async () => {
      try {
        const copy = new URLSearchParams(location.search).get("copy");
        const seriesKey = new URLSearchParams(location.search).get("series");
        const [areaCatalog, categoryCatalog, source, series] = await Promise.all([
          request("/regions"),
          request("/categories"),
          copy
            ? request("/events/" + encodeURIComponent(copy), { auth: true })
            : null,
          seriesKey ? request("/series/" + encodeURIComponent(seriesKey), { auth: true }) : null,
        ]);
        if (source && source.item.organizer_user_id !== session.user.id)
          throw new Error("只能复办自己发起的活动。");
        if (source && source.item.status !== "cancelled" && !activityHasEnded(source.item, source.schedules))
          throw new Error("活动结束或取消后才可复办。");
        regions = areaCatalog;
        categories = categoryCatalog;
        if (series && !series.item.can_manage) throw new Error("仅系列管理者可添加活动。");
        showPublish(source?.item, series?.item.id);
      } catch (error) {
        showError(show("发起活动"), error);
      }
    });
  if (path === "/help") {
    const content = show("使用帮助");
    content.append(node("p", "可以先浏览活动，登录后报名、发起活动或查看消息。", "detail-copy"),
      actionLink("社区规则", "/terms"));
    return;
  }
  if (path === "/terms") {
    const content = show("社区规则");
    content.append(
      node(
        "p",
        "搭木木用于发现和组织线下活动。请准确填写活动内容、报名条件和预计线下人均费用。",
        "detail-copy",
      ),
      node(
        "p",
        "尊重参与者的意愿和隐私。未经允许，不公开他人的联系方式、集合信息或照片。遇到骚扰、虚假活动或安全问题，可在对应页面举报。",
        "detail-copy",
      ),
      node(
        "p",
        "费用由参与者线下处理。搭木木不代收活动费、不提供转账或资金担保。",
        "detail-copy",
      ),
      actionLink("阅读隐私政策", "/privacy"),
    );
    return;
  }
  if (path === "/unavailable") {
    const content = show("服务暂不可用");
    content.append(
      node("p", "请稍后重试。", "meta"),
      actionLink("回到首页", "/"),
    );
    return;
  }
  if (path === "/privacy")
    return location.replace("https://app.damumu.com/privacy.html");
  const organizer = /^\/organizer\/activities\/([0-9a-f-]{36})(?:\/(?:edit|check-in))?$/i.exec(path);
  if (organizer) return requireLogin(() => location.replace(eventLink(organizer[1]) + "#organizer-management"));
  const person = /^\/people\/([0-9a-f-]{36})$/i.exec(path);
  if (person) return showPerson(person[1]);
  if (path === "/me/recurring") return requireLogin(showRecurring);
  if (path === "/me/activities") return requireLogin(showMine);
  if (path === "/messages/requests") return requireLogin(directContact.showRequests);
  if (path === "/messages/friend-requests") return requireLogin(friends.showRequests);
  if (path === "/me/friends") return requireLogin(friends.showFriends);
  if (path === "/messages" || conversationRoute.test(path))
    return requireLogin(showMessages);
  if (path === "/settings/profile") return requireLogin(showSettings);
  showNotFound();
}

function syncFilters() {
  if (location.pathname === "/") {
    const params = new URLSearchParams(location.search);
    params.set("sort", $("#sort").value);
    history.replaceState(null, "", "/?" + params);
    return;
  }
  if (location.pathname !== "/explore") return;
  const params = new URLSearchParams();
  for (const [key, value] of Object.entries({
    feed: new URLSearchParams(location.search).get("feed"),
    q: query,
    ...browseFilters.values(),
    maxPrice: $("#max-price").value,
    category,
    sort: $("#sort").value,
  }))
    if (value) params.set(key, value);
  history.replaceState(
    null,
    "",
    "/explore" + (params.size ? "?" + params : ""),
  );
}
function refreshFeed() {
  syncFilters();
  loadFeed();
}
async function setupFeed() {
  const params = new URLSearchParams(location.search);
  query = params.get("q") ?? "";
  category = params.get("category") ?? "";
  $("#query").value = query;
  $("#max-price").value = params.get("maxPrice") ?? "";
  $("#sort").value = params.get("sort") === "newest" ? "newest" : "soonest";
  const [regionData, categoryData] = await Promise.allSettled([
    request("/regions"),
    request("/categories"),
  ]);
  if (regionData.status === "fulfilled") regions = regionData.value;
  browseFilters.restore(params, regions);
  if (categoryData.status === "fulfilled") categories = categoryData.value;
  renderCategories();
  loadFeed();
}

$("#search").addEventListener("submit", (event) => {
  event.preventDefault();
  query = $("#query").value.trim();
  if (location.pathname === "/")
    return location.assign("/explore?" + new URLSearchParams({ q: query }));
  refreshFeed();
});
const browseFilters = createBrowseFilters({ node, button, changed: refreshFeed });
document.addEventListener("pointerdown", (event) => {
  if (myMenu.open && !myMenu.contains(event.target)) myMenu.open = false;
});
myMenu.addEventListener("keydown", (event) => {
  if (event.key !== "Escape" || !myMenu.open) return;
  event.preventDefault();
  myMenu.open = false;
  $("summary", myMenu).focus();
});
more.addEventListener("click", () => loadFeed(true));
$("#close").addEventListener("click", () => dialog.close());
const memberPages = createMemberPages({
  show,
  refreshCurrentPage,
  node,
  button,
  actionLink,
  showError,
  handleForm,
  request,
  requireLogin,
  eventLink,
  time,
  libraryRow,
  renderAvatar,
  card,
  setSession,
  session: () => session,
  reasonDialog,
  loadGuideCards,
});
const communityPages = createCommunityPages({
  show,
  refreshCurrentPage,
  node,
  button,
  actionLink,
  showError,
  handleForm,
  request,
  requireLogin,
  eventLink,
  time,
  card,
  area,
  cover,
  renderAvatar,
  prepareCover,
  memberBadge,
  memberName,
  session: () => session,
});
const showMessages = createChatPage({
  show,
  node,
  button,
  actionLink,
  handleForm,
  request,
  requestPrivateImage,
  cover,
  reasonDialog,
  dialog,
  session: () => session,
  time,
  renderAvatar,
  memberBadge,
  memberName,
  renderMessageCount,
  refreshUnread,
});
const friends = createFriends({ show, node, button, actionLink, request, handleForm, showError, renderAvatar, refreshUnread });
const directContact = createDirectContact({
  show, node, button, actionLink, request, requireLogin, handleForm, showError,
  showReport, renderAvatar, refreshUnread, friends,
});
const showRecurring = createRecurringPage({ show, node, button, actionLink, request, showError, time, refreshCurrentPage });
const activitySeries = createActivitySeries({
  show, node, button, actionLink, request, requireLogin, handleForm, showError,
  session: () => session, cover, card, eventLink, cropPhoto, uploadRecapPhoto, uploadedImage,
});
setSession(session);
document.addEventListener("visibilitychange", () => {
  if (!document.hidden) {
    if (session?.expiresAt <= Date.now()) setSession(null);
    refreshUnread();
  }
});
window.setInterval(() => {
  if (!document.hidden) {
    if (session?.expiresAt <= Date.now()) setSession(null);
    refreshUnread();
  }
}, 45_000);
installSelectMenus();
await Promise.all([
  request("/me").then((user) => setSession({ user })).catch(() => setSession(null)),
  loadMemberLevels(),
]);
route();
