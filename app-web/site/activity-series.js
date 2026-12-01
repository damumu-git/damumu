import { addCommunityHelp, regionFields } from "/browse-catalogs.js";
import { imageAccept } from "/image-file.js";
export function createActivitySeries({ show, node, button, actionLink, request, requireLogin, handleForm, showError, session, cover, card, eventLink, cropPhoto, uploadRecapPhoto, uploadedImage }) {
  const link = (item) => "/series/" + encodeURIComponent(item.slug || item.id);
  const endpoint = (id) => "/events/" + encodeURIComponent(id);
  const slots = [["", "暂不登记"], ["saturday", "周六"], ["sunday", "周日"], ["either", "周六或周日均可"]];

  function form(content, html, save) {
    const element = node("form", null, "form");
    element.innerHTML = html + '<button type="submit" class="button primary">保存</button>';
    content.append(element);
    handleForm(element, content, save);
    return element;
  }
  function regionPicker(host, catalog, initial, onChange, required = false) {
    let value = { city: "", district: "", ward: "" };
    let item = catalog.find((region) => region.code === initial);
    while (item && item.level >= 1 && item.level <= 3) {
      value[["city", "district", "ward"][item.level - 1]] = item.code;
      item = catalog.find((region) => region.code === item.parent_code && region.level === item.level - 1);
    }
    function render(focus) {
      const fields = regionFields(catalog, value, (next) => {
        const changed = ["city", "district", "ward"].find((key) => value[key] !== next[key]);
        value = next;
        onChange(value.ward || value.district || value.city);
        render(changed);
      });
      const city = fields.querySelector('[name="city"]');
      city.required = required;
      if (required) city.options[0].textContent = "请选择市／道";
      host.replaceChildren(fields);
      if (focus) fields.querySelector(`[name="${focus}"]`)?.focus();
    }
    render();
  }
  function cards(content, items) {
    const grid = node("div", null, "series-grid");
    for (const item of items) {
      const entry = node("article", null, "activity-section series-card");
      const copy = node("div", null, "series-card-copy");
      if (item.region_name) copy.append(node("p", item.region_name, "meta"));
      copy.append(node("h2", item.title), node("p", item.description, "detail-copy"));
      entry.append(copy, actionLink("查看活动系列", link(item)));
      grid.append(entry);
    }
    content.append(items.length ? grid : node("p", "这个地区还没有活动系列。", "meta"));
  }
  async function index() {
    const content = show("活动系列", "workspace-page series-page");
    addCommunityHelp({ node, button }, content.querySelector("h1"), "series");
    const toolbar = node("div", null, "series-toolbar");
    const actions = node("div", null, "section-nav");
    actions.append(actionLink("搭木木周末", "/series/damu-weekend", "button primary"),
      actionLink("创建活动系列", "/series/new"), actionLink("组织者招募与场地合作", "/series/participate"));
    const picker = node("div", null, "series-region");
    toolbar.append(actions, node("h2", "按地区浏览"), picker);
    content.append(node("p", "「搭木木周末」是平台运营的官方活动系列。可以登记方便的周末时段，具体活动开放后再单独报名。「组织者招募与场地合作」用于向运营团队提交带活动或提供场地的申请。", "meta"));
    content.append(toolbar);
    const region = new URLSearchParams(location.search).get("region") || "";
    if (region) actions.append(actionLink("查看地区专题", "/places/" + encodeURIComponent(region)));
    try {
      const [catalog, rows] = await Promise.all([request("/regions"),
        request("/series" + (region ? "?region=" + encodeURIComponent(region) : ""))]);
      let selected = region;
      regionPicker(picker, catalog, region, (code) => { selected = code; });
      toolbar.append(button("查询", () => location.assign("/series" +
        (selected ? "?region=" + encodeURIComponent(selected) : "")), "button ghost"));
      cards(content, rows);
    } catch (error) { showError(content, error); }
  }
  function create(proposal) {
    requireLogin(async () => {
      const content = show(proposal ? "组织者招募与场地合作" : "创建活动系列", "editor-page series-page");
      if (!proposal) content.append(node("p", "创建长期活动主页后，可逐场发布或添加已发布的活动。每场独立报名，订阅者会收到新场次通知。", "meta"));
      const kind = proposal
        ? '<label>合作类型<select name="kind"><option value="organizer">成为组织者</option><option value="venue">场地合作</option></select></label>'
        : '<label>活动系列名称<input name="title" required minlength="2" maxlength="100"></label>';
      if (proposal) content.append(node("p", "提交申请后由运营团队查看。组织者可介绍想带的活动，场地方可介绍可提供的空间和时段。", "meta"));
      const editor = form(content, kind + '<div data-region-picker></div><input type="hidden" name="regionCode"><label>介绍<textarea name="description" required minlength="2" maxlength="1000"></textarea></label>',
        async ({ title, description, regionCode, kind }) => {
          if (!regionCode) throw new Error("请选择市／道。");
          const item = await request(proposal ? "/series/proposals" : "/series", {
            auth: true, data: proposal ? { kind, regionCode, body: description } : { title, description, regionCode },
          });
          if (proposal) editor.replaceWith(node("p", "申请已提交。", "notice"));
          else location.assign(link(item));
        });
      try {
        const catalog = await request("/regions");
        regionPicker(editor.querySelector("[data-region-picker]"), catalog, "", (code) => {
          editor.elements.regionCode.value = code;
        }, true);
      }
      catch (error) { showError(content, error); }
    });
  }
  function eventsSection(content, rows, ended) {
    content.append(node("h2", ended ? "往期活动" : "即将举行"));
    const grid = node("div", null, "cards");
    for (const item of rows.filter((item) => item.ended === ended)) {
      const entry = card(item);
      if (item.has_recap) entry.append(actionLink("查看活动回顾", eventLink(item.id) + "/recap"));
      grid.append(entry);
    }
    content.append(grid.childElementCount ? grid : node("p",
      ended ? "暂无往期活动。" : "下一场暂未确定，欢迎登记方便的时间。", "meta"));
  }
  async function detail(key) {
    const content = show("活动系列", "workspace-page series-page");
    try {
      const { item, events } = await request("/series/" + encodeURIComponent(key), { auth: true });
      if (!content.isConnected) return;
      content.querySelector("h1").textContent = item.title;
      document.title = item.title + " · 搭木木";
      const intro = node("section", null, "activity-section series-intro");
      const summary = node("div", null, "series-intro-summary");
      if (item.region_name) summary.append(node("p", item.region_name, "meta"));
      summary.append(node("p", item.description, "detail-copy"));
      const actions = node("div", null, "section-nav");
      if (item.guide_slug) actions.append(actionLink(item.guide_title, "/guides/" + item.guide_slug));
      if (item.owner_id) actions.append(actionLink("组织者主页", "/people/" + item.owner_id));
      if (item.can_manage) actions.append(actionLink("添加已发布活动", link(item) + "/manage", "button primary"),
        actionLink("发布新一期活动", "/activities/new?series=" + item.id));
      if (actions.children.length) summary.append(actions);
      const participation = node("div", null, "series-intro-participation");
      intro.append(summary, participation);
      const interestSummary = (row) => "已有 " + row.interest_count + " 人登记时段" +
        (row.interest_count ? " · 周六 " + row.saturday_count + " · 周日 " + row.sunday_count + " · 均可 " + row.either_count : "");
      const count = node("p", interestSummary(item), "meta");
      if (session()) {
        const editor = form(participation, '<label>方便的周末时段<select name="interestSlot"></select></label><label class="series-subscribe"><input type="checkbox" name="subscribed"> 订阅新活动的站内通知</label>', async (values) => {
          await request("/series/" + item.id + "/membership", { auth: true, method: "PUT",
            data: { subscribed: Boolean(values.subscribed), interestSlot: values.interestSlot || null } });
          const updated = await request("/series/" + encodeURIComponent(key), { auth: true });
          count.textContent = interestSummary(updated.item);
          editor.querySelector(".notice")?.remove();
          editor.append(node("p", "订阅与意向已保存。", "notice"));
        });
        for (const [value, label] of slots) editor.elements.interestSlot.append(new Option(label, value));
        editor.elements.interestSlot.value = item.interest_slot || "";
        editor.elements.subscribed.checked = item.subscribed;
      } else participation.append(button("登录后订阅或登记意向", () => requireLogin(() => {})));
      participation.append(count);
      content.append(intro);
      eventsSection(content, events, false);
      eventsSection(content, events, true);
    } catch (error) { showError(content, error); }
  }
  function manage(key) {
    requireLogin(async () => {
      const content = show("添加场次到活动系列", "editor-page series-page");
      try {
        const [{ item, events }, mine] = await Promise.all([
          request("/series/" + encodeURIComponent(key), { auth: true }),
          request("/me/activities", { auth: true }),
        ]);
        if (!item.can_manage) throw new Error("仅活动系列管理者可以添加活动。");
        const linked = new Set(events.map((event) => event.id));
        const choices = mine.filter((event) => event.organizer_user_id === session().user.id &&
          ["published", "full", "completed"].includes(event.event_status) && !linked.has(event.id));
        content.append(actionLink("返回活动系列", link(item)));
        if (!choices.length) {
          content.append(node("p", "暂无可添加活动。", "meta"), actionLink("发布活动", "/activities/new"));
          return;
        }
        const editor = form(content, '<label>已发布活动<select name="eventId" required></select></label>', async ({ eventId }) => {
          await request("/series/" + item.id + "/events/" + eventId, { auth: true, method: "PUT" });
          location.assign(link(item));
        });
        for (const event of choices) editor.elements.eventId.append(new Option(event.title, event.id));
      } catch (error) { showError(content, error); }
    });
  }
  async function recap(id, edit = false) {
    const content = show(edit ? "编辑活动回顾" : "活动回顾", "editor-page series-page");
    try {
      const item = await request(endpoint(id) + "/story");
      const actions = node("div", null, "section-nav");
      actions.append(actionLink("返回活动", eventLink(id)));
      if (item.series_id) actions.append(actionLink("查看活动系列", "/series/" + (item.series_slug || item.series_id)));
      if (item.next_event_id) actions.append(actionLink("查看下一场", eventLink(item.next_event_id), "button primary"));
      content.append(node("h2", item.title), actions);
      const owns = item.organizer_user_id === session()?.user.id;
      if (edit) {
        if (!owns || !item.ended) throw new Error("仅组织者可编辑已结束的公开活动回顾。");
        const photos = [];
        let cropping = false;
        const editor = form(content, '<label>回顾正文<textarea name="body" required minlength="2" maxlength="2000"></textarea></label><div data-recap-picker></div><label class="series-subscribe"><input type="checkbox" name="clearPhotos"> 移除现有照片</label><label class="series-subscribe"><input type="checkbox" name="photosApproved"> 已获得照片公开使用许可</label><label class="series-subscribe"><input type="checkbox" name="showCover"> 已获得许可，使用已有活动封面</label>', async ({ body, showCover, clearPhotos, photosApproved }) => {
          if (cropping) throw new Error("请先完成照片裁切。");
          const files = photos.map((photo) => photo.jpeg);
          if (files.length > 3 || (files.length && !photosApproved)) throw new Error("最多选择三张照片，并确认获得公开使用许可。");
          const uploaded = [];
          try {
            for (const file of files) uploaded.push(await uploadRecapPhoto(file));
            const photoIds = files.length || clearPhotos ? uploaded : (item.recap_photos || []).map((photo) => photo.id);
            await request(endpoint(id) + "/recap", { auth: true, method: "PUT",
              data: { body, showCover: Boolean(showCover), photoIds, photosApproved: Boolean(photosApproved) || !files.length } });
          } catch (error) {
            for (const photo of uploaded) await request("/events/covers/" + photo, { auth: true, method: "DELETE" }).catch(() => {});
            throw error;
          }
          location.assign(eventLink(id) + "/recap");
        });
        editor.elements.body.value = item.recap || "";
        editor.elements.showCover.checked = item.recap_show_cover;
        const picker = editor.querySelector("[data-recap-picker]");
        const input = node("input");
        input.type = "file";
        input.accept = imageAccept;
        input.multiple = true;
        input.hidden = true;
        const choose = button("选择并裁切照片", () => input.click(), "button ghost");
        choose.type = "button";
        const previews = node("div", null, "recap-photo-previews");
        const status = node("p", null, "meta");
        status.setAttribute("role", "status");
        function renderPreviews() {
          previews.replaceChildren();
          photos.forEach((photo, index) => {
            const figure = node("figure", null, "recap-photo-preview");
            const image = node("img");
            image.src = photo.url;
            image.alt = "已裁切照片 " + (index + 1);
            const remove = button("移除照片 " + (index + 1), () => {
              URL.revokeObjectURL(photo.url);
              photos.splice(index, 1);
              renderPreviews();
            }, "button ghost");
            remove.type = "button";
            figure.append(image, remove);
            previews.append(figure);
          });
          choose.disabled = cropping || photos.length >= 3;
          status.textContent = `已选 ${photos.length} / 3 张。上传新照片会替换原有配图。`;
        }
        input.addEventListener("change", async () => {
          const files = [...input.files];
          input.value = "";
          if (cropping || !files.length) return;
          if (files.length > 3 - photos.length)
            return showError(picker, new Error("最多可选三张照片。"));
          const submit = editor.querySelector('button[type="submit"]');
          picker.querySelector(".form-error")?.remove();
          cropping = choose.disabled = submit.disabled = true;
          try {
            for (const file of files) {
              const jpeg = await cropPhoto(file, {
                width: 1280, height: 960, titleText: "裁切活动回顾照片",
                confirmText: "确认裁切", sizeLimit: 1536000,
              });
              if (jpeg) photos.push({ jpeg, url: URL.createObjectURL(jpeg) });
              renderPreviews();
            }
          } catch (error) {
            showError(picker, error);
          } finally {
            cropping = submit.disabled = false;
            renderPreviews();
            choose.focus({ preventScroll: true });
          }
        });
        window.addEventListener("pagehide", (event) => {
          if (!event.persisted) for (const photo of photos) URL.revokeObjectURL(photo.url);
        }, { once: true });
        picker.append(node("p", "回顾照片（最多三张）"), choose, input, previews, status);
        renderPreviews();
      } else {
        if (item.recap_show_cover && item.recap) content.append(cover(item, "detail-cover"));
        content.append(node("p", item.recap || "组织者暂未发布回顾。", "detail-copy"));
        const photos = node("div", null, "series-grid");
        for (const photo of item.recap_photos || []) {
          const url = uploadedImage(photo.image_url);
          if (!url) continue;
          const image = node("img", null, "detail-cover");
          image.src = url;
          image.alt = "活动回顾照片";
          photos.append(image);
        }
        if (photos.childElementCount) content.append(photos);
        if (owns && item.ended) content.append(actionLink("编辑回顾", eventLink(id) + "/recap/edit"));
      }
    } catch (error) { showError(content, error); }
  }
  async function share(id, title) {
    const url = location.origin + eventLink(id) + "/share";
    try {
      if (navigator.share) return await navigator.share({ title, url });
      await navigator.clipboard.writeText(url);
      window.alert("活动链接已复制。");
    } catch (error) {
      if (error.name !== "AbortError") window.prompt("复制活动链接", url);
    }
  }
  async function activityLinks(id, content, deferred = false) {
    try {
      const item = await request(endpoint(id) + "/story");
      if (!deferred && !content.isConnected) return;
      const actions = node("div", null, "section-nav");
      actions.append(button("分享活动", () => share(id, item.title)));
      if (item.series_id) actions.append(actionLink(item.series_title, "/series/" + (item.series_slug || item.series_id)));
      if (item.recap) actions.append(actionLink("活动回顾", eventLink(id) + "/recap"));
      if (item.ended && item.organizer_user_id === session()?.user.id)
        actions.append(actionLink(item.recap ? "编辑活动回顾" : "写活动回顾", eventLink(id) + "/recap/edit"));
      content.append(actions);
      return item;
    } catch {
      // Private and cancelled activities have no public story.
    }
  }
  async function organizer(id, content) {
    try {
      const items = await request("/series?ownerId=" + encodeURIComponent(id));
      if (!content.isConnected || !items.length) return;
      content.append(node("h2", "组织者的活动系列"));
      cards(content, items);
    } catch {
      // Keep the public profile usable if the series directory is unavailable.
    }
  }
  return { index, create, detail, manage, recap, activityLinks, organizer };
}
