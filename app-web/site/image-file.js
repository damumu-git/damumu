export const imageAccept = "image/jpeg,image/png,image/webp";

export async function validateImageFile(file, limit) {
  if (!file?.size) throw new Error("请选择 JPEG、PNG 或 WebP 图片。");
  if (limit && file.size > limit) throw new Error("所选图片超过大小上限。");
  const header = new Uint8Array(await file.slice(0, 12).arrayBuffer());
  const matches = (offset, signature) =>
    signature.every((byte, index) => header[offset + index] === byte);
  const type = matches(0, [255, 216, 255]) ? "image/jpeg"
    : matches(0, [137, 80, 78, 71, 13, 10, 26, 10]) ? "image/png"
    : matches(0, [82, 73, 70, 70]) && matches(8, [87, 69, 66, 80]) ? "image/webp"
    : null;
  if (!type || (file.type && file.type !== "application/octet-stream" && file.type !== type))
    throw new Error("图片类型无效或与文件内容不符。请选择 JPEG、PNG 或 WebP。");
  return type;
}
