const regionKeys = ["city", "district", "ward"];

export function regionSelection(catalog, params) {
  const selection = {};
  for (const [index, key] of regionKeys.entries()) {
    const item = catalog.find((entry) =>
      entry.level === index + 1 && entry.code === params.get(key) &&
      (index === 0 || entry.parent_code === selection[regionKeys[index - 1]]));
    selection[key] = item?.code ?? "";
  }
  return selection;
}

export function browseSelect(labelText, all, items, value, changed, name) {
  const label = document.createElement("label");
  label.className = "browse-cascade-field";
  label.textContent = labelText;
  const select = document.createElement("select");
  if (name) select.name = name;
  select.add(new Option(all, ""));
  for (const [id, title] of items) select.add(new Option(title, id));
  select.value = [...select.options].some((option) => option.value === value) ? value : "";
  select.disabled = items.length === 0;
  select.addEventListener("change", () => changed(select.value));
  label.append(select);
  return label;
}

export function regionFields(catalog, value, changed) {
  const container = document.createElement("div");
  container.className = "browse-cascade";
  const fields = [
    ["市／道", "全部地区", catalog.filter((item) => item.level === 1)],
    ["市／郡／区", "全部市／郡／区", catalog.filter((item) => item.level === 2 && item.parent_code === value.city)],
    ["下辖区", "全部下辖区", catalog.filter((item) => item.level === 3 && item.parent_code === value.district)],
  ];
  for (const [index, [label, all, items]] of fields.entries()) {
    if (index === 2 && !items.length) continue;
    const key = regionKeys[index];
    container.append(browseSelect(label, all, items.map((item) => [item.code, item.name_zh_cn]), value[key], (code) => {
      const next = { ...value, [key]: code };
      for (const child of regionKeys.slice(index + 1)) next[child] = "";
      changed(next);
    }, key));
  }
  return container;
}

const help = {
  series: [
    "活动系列",
    "发起人把同一主题的多场活动整理在一起，可以分别发布和安排时间。",
    "打开系列可关注更新。想参加时，在该场活动详情单独报名。",
    "会员等级开放创建权限后，可创建系列，并在管理页添加自己发起的活动。",
  ],
  group: [
    "活动小组",
    "小组是围绕兴趣长期交流的社群。成员可以在组内聊天和查看置顶公告。",
    "打开小组后可直接加入，或提交申请等组主确认。参加组内活动仍需单独报名。",
    "会员等级开放创建权限后，可创建小组，设置加入方式并管理成员。",
  ],
};

export function addCommunityHelp({ node, button }, heading, kind) {
  const [title, about, join, create] = help[kind];
  const dialog = node("dialog", null, "browse-dialog community-help-dialog");
  const headingId = `community-help-${kind}`;
  dialog.setAttribute("aria-labelledby", headingId);
  const dialogTitle = node("h2", title);
  dialogTitle.id = headingId;
  const close = button("×", () => dialog.close(), "browse-close");
  close.setAttribute("aria-label", "关闭说明");
  const header = node("header", null, "browse-dialog-header");
  header.append(dialogTitle, close);
  const body = node("div", null, "browse-dialog-body");
  body.append(node("p", about), node("h3", "如何参与"), node("p", join),
    node("h3", "如何创建"), node("p", create));
  dialog.append(header, body);
  const trigger = button("?", () => dialog.showModal(), "community-help-trigger");
  trigger.setAttribute("aria-label", title + "说明");
  trigger.setAttribute("aria-haspopup", "dialog");
  dialog.addEventListener("close", () => trigger.focus({ preventScroll: true }));
  heading.classList.add("community-title");
  heading.append(trigger);
  heading.after(dialog);
}
