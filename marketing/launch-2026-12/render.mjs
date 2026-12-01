// Native HTML/CSS campaign layout. Photographs are generated separately with image_gen.
import fs from 'node:fs/promises';
import http from 'node:http';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { createRequire } from 'node:module';

const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(here, '../..');
const require = createRequire(path.join(root, '.agent-work/campaign-runtime/package.json'));
const { chromium } = require('playwright');
const data = JSON.parse(await fs.readFile(path.join(here, 'campaign.json'), 'utf8'));
const escape = value => String(value).replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');
const lines = values => values.map(escape).join('<br>');
const baseUrl = '/marketing/launch-2026-12/';
const files = [];
await fs.mkdir(path.join(here, 'assets'), { recursive: true });
await fs.copyFile(path.join(root, 'app/assets/branding/logo.png'), path.join(here, 'assets/logo.png'));
const server = http.createServer(async (request, response) => {
  try {
    const urlPath = decodeURIComponent(new URL(request.url, 'http://localhost').pathname);
    if (!urlPath.startsWith(baseUrl) && !urlPath.startsWith('/app/assets/fonts/')) throw Error('Not available');
    const file = path.resolve(root, '.' + urlPath);
    if (!file.startsWith(root + path.sep)) throw Error('Invalid path');
    const ext = path.extname(file);
    const type = { '.png': 'image/png', '.jpg': 'image/jpeg', '.webp': 'image/webp', '.ttf': 'font/ttf' }[ext] || 'text/plain';
    response.writeHead(200, { 'Content-Type': type, 'Access-Control-Allow-Origin': '*' });
    response.end(await fs.readFile(file));
  } catch { response.writeHead(404); response.end('Not found'); }
});
await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
const origin = `http://127.0.0.1:${server.address().port}`;
const browser = await chromium.launch({ executablePath: process.env.CHROME_PATH || 'C:/Program Files/Google/Chrome/Application/chrome.exe', headless: true });
const page = await browser.newPage({ deviceScaleFactor: 1 });
const common = `
@font-face{font-family:Round;src:url('/app/assets/fonts/ResourceHanRoundedCN-Regular.ttf');font-weight:400}
@font-face{font-family:Round;src:url('/app/assets/fonts/ResourceHanRoundedCN-Bold.ttf');font-weight:700}
*{box-sizing:border-box}html,body{margin:0;padding:0;background:#fff}body{font-family:Round,'Microsoft YaHei',sans-serif;color:#203e55}
.canvas{position:relative;overflow:hidden;width:1080px;background:#f6f4ee}.brand{display:flex;align-items:center;gap:17px;font-weight:700;letter-spacing:1px;font-size:31px}
.brand img{width:58px;height:58px;border-radius:16px}.brand em{font-size:18px;font-weight:400;font-style:normal;letter-spacing:3px;margin-left:8px}
.top{position:absolute;left:64px;top:54px;right:64px;display:flex;align-items:center;justify-content:space-between;z-index:5}
.topic{border:1px solid #28485e40;border-radius:40px;padding:12px 22px;font-size:22px;background:#ffffff50}
.photo{position:absolute;object-fit:cover}.heading{position:absolute;left:65px;right:55px;margin:0;font-size:85px;line-height:1.18;letter-spacing:-3px;font-weight:700;z-index:4}
.social.a .heading{top:161px}.sub{position:absolute;left:67px;top:376px;font-size:27px;line-height:1.55;margin:0;z-index:4;color:#4f6573}
.social.a .photo{left:32px;top:490px;width:1016px;height:756px;border-radius:28px;object-position:center 67%}
.footer{position:absolute;left:64px;right:64px;bottom:42px;z-index:5}.chips{display:flex;gap:14px}.chip{border-radius:35px;border:1px solid #9db6c4;padding:13px 24px;font-size:24px;white-space:nowrap}
.signature{display:flex;align-items:center;justify-content:space-between;margin-top:28px;font-size:20px;letter-spacing:2px}.ai{font-size:15px;letter-spacing:0;font-weight:400;color:#526571}
.social.b .photo{inset:0;width:100%;height:100%;object-position:center 64%}.wash{position:absolute;inset:0;background:linear-gradient(180deg,#f6f4eeef 0%,#f6f4eedc 17%,#f6f4ee10 43%,#0000 72%,#15334599 100%)}
.social.b .heading{top:177px;font-size:91px}.social.b .footer{color:white;bottom:53px}.social.b .ai{color:#ffffffd0}
.social.b .topic{display:none}.social.b .signature{font-size:27px}.social.b .brand em{display:none}
.dy.a .photo{top:528px;height:1045px}.dy.a .heading{top:191px;font-size:88px;right:120px}.dy.a .sub{top:408px;font-size:29px}.dy .top{top:103px;right:120px}
.dy .footer{bottom:235px;right:140px}.dy.a .signature{margin-top:25px}.dy.b .heading{top:232px;right:130px;font-size:94px}.dy.b .photo{object-position:center 61%}.dy.b .wash{background:linear-gradient(180deg,#f6f4eef2,#f6f4eec9 21%,#f6f4ee00 43%,#122e4400 70%,#122e44c9)}
.dy.a .footer .chip{font-size:21px;padding:13px 19px}.dy.a .footer{bottom:203px}.social.a .ribbon{position:absolute;right:54px;top:1200px;background:#d4ebfa;transform:rotate(-7deg);padding:17px 25px;border-radius:7px;font-size:26px;z-index:6}
.dy.a .ribbon{top:1513px;right:149px}.store{background:radial-gradient(ellipse at 50% 65%,#fafdff 0%,#d6ecfa 55%,#abd5f1 100%)}
.store.cream{background:radial-gradient(ellipse at 50% 65%,#ffffff 0%,#f5f3ed 55%,#e9e6db 100%)}
.store .top{left:62px;top:53px;right:62px}.store .number{font-size:24px;letter-spacing:4px}.store .eyebrow{position:absolute;top:165px;left:66px;font-family:Arial,sans-serif;font-weight:700;letter-spacing:4px;font-size:20px}
.store .heading{top:222px;left:63px;right:30px;font-size:86px;line-height:1.2}.store .sub{top:447px;left:66px;font-size:27px;white-space:nowrap}
.phone{position:absolute;left:162px;top:584px;width:756px;height:1609px;background:#f3f8fc;border:13px solid #fbfdff;border-radius:66px;box-shadow:0 45px 85px #335b7840,0 0 0 2px #7a9ab53d;overflow:hidden}
.phone img{display:block;width:100%;height:100%;object-fit:fill}.store .orb{position:absolute;left:-140px;top:1130px;width:500px;height:500px;border:2px solid #fff8;border-radius:50%}.store .orb.two{left:auto;right:-110px;top:600px;width:310px;height:310px}
.store .pill{position:absolute;top:2250px;left:0;right:0;text-align:center;font-size:26px;font-weight:700}.store .fineprint{position:absolute;bottom:20px;left:0;right:0;text-align:center;font-size:15px;color:#627f92}
.store .tiny{font-size:20px;color:#54758b}.feature{background:#dceefb}.feature .photo{right:0;top:0;width:620px;height:500px;object-position:50% 62%}.feature .veil{position:absolute;inset:0;background:linear-gradient(90deg,#dceefb 0%,#dceefb 38%,#dceefb00 72%)}
.tablet .top{top:35px}.tablet .eyebrow{top:121px;font-size:16px}.tablet .heading{top:162px;font-size:60px;line-height:1.15}.tablet .sub{top:326px;font-size:23px}.tablet .phone{top:402px;left:180px;width:720px;height:953px;border-width:10px;border-radius:34px}.tablet .pill{top:1381px;font-size:20px}.tablet .fineprint{bottom:6px;font-size:12px}
.feature .top{left:46px;top:45px}.feature .heading{top:151px;left:45px;right:420px;font-size:49px;line-height:1.26;letter-spacing:-2px}.feature .sub{top:315px;left:49px;font-size:19px;color:#365e7b}.feature .end{position:absolute;bottom:34px;left:49px;font-size:15px;color:#486c84;letter-spacing:2px}
`;

async function render(file, width, height, designHeight, classes, body, group, label) {
  const scale = width / 1080;
  await page.setViewportSize({ width, height });
  await page.setContent(`<!doctype html><html lang="zh-CN"><head><meta charset="utf-8"><base href="${origin}${baseUrl}"><style>${common}</style></head><body><main class="canvas ${classes}" style="height:${designHeight}px;transform:scale(${scale});transform-origin:0 0">${body}</main></body></html>`);
  await page.evaluate(async () => {
    await document.fonts.ready;
    await Promise.all([...document.images].map(image => image.decode()));
  });
  const bounds = await page.locator('.heading,.sub,.signature,.pill').evaluateAll(elements => elements.map(el => ({ text: el.textContent, x:el.getBoundingClientRect().x, right:el.getBoundingClientRect().right, width:el.scrollWidth, client:el.clientWidth })));
  if (bounds.some(b => b.x < -1 || b.right > width + 2 || b.width > b.client + 2)) throw Error(`Text overflow: ${file} ${JSON.stringify(bounds)}`);
  const destination = path.join(here, file);
  await fs.mkdir(path.dirname(destination), { recursive: true });
  const jpg = file.endsWith('.jpg');
  await page.screenshot({ path: destination, type: jpg ? 'jpeg' : 'png', ...(jpg ? { quality: 95 } : {}), clip: { x:0,y:0,width,height } });
  files.push({ file, width, height, group, label });
}

try {
  for (const platform of ['xiaohongshu', 'douyin']) {
    const isDy = platform === 'douyin';
    for (const variant of ['a', 'b']) for (const theme of data.themes) {
      const name = `${theme.id}-${theme.slug}-${variant.toUpperCase()}`;
      const headline = variant === 'a' ? theme.headline : theme.minimal;
      const body = `<img class="photo" src="photos/${theme.photo}" ${theme.id==='03' && variant==='a' ? 'style="object-position:center 28%"' : ''}>${variant === 'b' ? '<div class="wash"></div>' : ''}
        <div class="top"><div class="brand"><img src="assets/logo.png">搭木木<em>DAMUMU</em></div><span class="topic">${escape(theme.topic)}</span></div>
        <h1 class="heading">${lines(headline)}</h1>
        ${variant === 'a' ? `<p class="sub">${lines(theme.sub.split('\n'))}</p><div class="ribbon">从兴趣开始相遇 ↗</div>` : ''}
        <div class="footer">${variant === 'a' ? `<div class="chips">${theme.chips.map(x => `<span class="chip">${escape(x)}</span>`).join('')}</div>` : ''}<div class="signature"><span>${variant === 'a' ? '在韩国，让生活多一点同伴。' : '在韩国 · 把兴趣变成相遇'}</span><span class="ai">AI 场景示意</span></div></div>`;
      await render(`${platform}/${variant.toUpperCase()}/${name}.jpg`,1080,isDy?1920:1440,isDy?1920:1440,`social ${variant} ${isDy?'dy':''}`,body,`${platform}-${variant}`,`${theme.topic} · ${variant.toUpperCase()}`);
    }
  }
  for (const [folder,w,h] of [['app-store/iphone-medium',1179,2556],['app-store/iphone-large',1290,2796],['google-play/screenshots',1080,2340]]) {
    for (const card of data.store) {
      const designHeight = h / (w/1080);
      const body = `<div class="orb"></div><div class="orb two"></div><div class="top"><div class="brand"><img src="assets/logo.png">搭木木<em>DAMUMU</em></div><span class="number">${card.id} / 06</span></div>
      <div class="eyebrow">${escape(card.label)}</div><h1 class="heading">${lines(card.headline)}</h1><p class="sub">${escape(card.sub)}</p>
      <div class="phone"><img src="screenshots/${card.screen}"></div><div class="pill">${escape(card.pill)}</div><div class="fineprint">示例内容 · 界面以发布版本为准</div>`;
      await render(`${folder}/${card.id}-${card.screen.slice(3)}`,w,h,designHeight,`store ${card.color}`,body,folder,card.headline.join(''));
    }
  }
  for(const card of data.store.filter(x=>['01','02','04'].includes(x.id))) {
    const body=`<div class="top"><div class="brand"><img src="assets/logo.png">搭木木<em>DAMUMU</em></div><span class="number">iPad</span></div><div class="eyebrow">${escape(card.label)}</div><h1 class="heading">${lines(card.headline)}</h1><p class="sub">${escape(card.sub)}</p><div class="phone"><img src="screenshots/ipad-${card.screen}"></div><div class="pill">${escape(card.pill)}</div><div class="fineprint">示例内容 · 界面以发布版本为准</div>`;
    await render(`app-store/ipad-13/${card.id}-${card.screen.slice(3)}`,2064,2752,1440,`store tablet ${card.color}`,body,'app-store/ipad-13',`iPad · ${card.headline.join('')}`);
  }
  await render('google-play/feature-1024x500.png',1024,500,500*1080/1024,'feature',
    '<img class="photo" src="photos/01-cafe-boardgames.png"><div class="veil"></div><div class="top"><div class="brand"><img src="assets/logo.png">搭木木</div></div><h1 class="heading">让兴趣，成为<br>认识的理由。</h1><p class="sub">本地活动 · 周末结伴 · 认识同好</p><div class="end">DAMUMU · INTERESTS BRING US TOGETHER</div>', 'google-play/feature', 'Google Play 横幅');
  const icons = [
    ['app/ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png','app-store/icon-1024.png',1024],
    ['app/web/icons/Icon-512.png','google-play/icon-512.png',512],
  ];
  for (const [source,file,size] of icons) {
    await fs.copyFile(path.join(root,source),path.join(here,file));
    if(size===512){
      // Pixel-preserving native canvas export as a 32-bit PNG for Play Console.
      await page.setContent(`<html><head><base href="${origin}${baseUrl}"></head><body><img id="icon" crossorigin="anonymous" src="${file}"></body></html>`);
      const encoded=await page.evaluate(async()=>{const image=document.getElementById('icon');await image.decode();const canvas=document.createElement('canvas');canvas.width=canvas.height=512;canvas.getContext('2d',{alpha:true}).drawImage(image,0,0);return canvas.toDataURL('image/png').split(',')[1]});
      await fs.writeFile(path.join(here,file),Buffer.from(encoded,'base64'));
    }
    files.push({file,width:size,height:size,group:'icons',label:'现有品牌图标'});
  }
  await fs.writeFile(path.join(here,'manifest.json'), JSON.stringify({generatedAt:new Date().toISOString(),files},null,2));
  let text = '搭木木 DAMUMU｜小红书 / 抖音宣传文案\n\nA = 完整文案入图；B = 简约图片 + 独立配文。以下为原创宣传稿，不作为真实用户证言。\n\n';
  for (const theme of data.themes) {
    const tags = theme.tags.map(tag=>'#'+tag).join(' ');
    text += `${'='.repeat(35)}\n${theme.id} ${theme.topic}\n${'='.repeat(35)}\n\n`;
    for (const [title,body,label] of [[theme.xhsTitle,theme.xhsBody,'小红书 A'],[theme.xhsTitle,theme.xhsMinimalBody,'小红书 B'],[theme.douyinTitle,theme.douyinBody,'抖音 A'],[theme.douyinTitle,theme.douyinMinimalBody,'抖音 B']]) text += `${label}\n标题：${title}\n\n${body}\n\n${tags}\n\n`;
  }
  text += '发布提示：这是 AI 场景示意，不是用户活动纪实。按平台发布界面要求选择 AI 内容标识。商店尚未上线时不要写“已上架”或虚构下载链接；先确认网站公开访问状态。小红书/抖音正文可先用品牌词作为引导，实际链接和二维码在渠道允许且入口就绪后加入。\n';
  await fs.writeFile(path.join(here,'宣传文案.txt'),text,'utf8');
  const cards = files.filter(x=>x.group !== 'icons').map(x=>`<article data-group="${escape(x.group)}"><a href="${x.file}" target="_blank"><img loading="lazy" src="${x.file}" alt="${escape(x.label)}"></a><div class="desc"><strong>${escape(x.label)}</strong><small>${x.width} × ${x.height}</small><a href="${x.file}" download>下载原图</a></div></article>`).join('');
  const groups=[...new Set(files.filter(x=>x.group!=='icons').map(x=>x.group))];
  const labels={'xiaohongshu-a':'小红书 A 完整文案','xiaohongshu-b':'小红书 B 简约','douyin-a':'抖音 A 完整文案','douyin-b':'抖音 B 简约','app-store/iphone-medium':'苹果 · 必需中屏尺寸','app-store/iphone-large':'苹果 · 大屏尺寸','app-store/ipad-13':'苹果 · iPad 13 英寸','google-play/screenshots':'Google Play 截图','google-play/feature':'Google Play 横幅'};
  await fs.writeFile(path.join(here,'index.html'),`<!doctype html><html lang="zh-CN"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>搭木木 · 宣传素材选片</title><style>*{box-sizing:border-box}body{margin:0;background:#f4f8fb;color:#203e55;font-family:system-ui,'Microsoft YaHei',sans-serif}header,main{max-width:1500px;margin:auto;padding:34px}header{padding-bottom:12px}header h1{font-size:36px;margin:16px 0}.lead{line-height:1.8;color:#5d7386}nav{display:flex;flex-wrap:wrap;gap:9px;padding:18px 0}button{font:inherit;cursor:pointer;padding:11px 18px;border-radius:30px;border:1px solid #bdd1e0;background:white;color:#203e55}button.active{background:#203e55;color:white}section{display:grid;grid-template-columns:repeat(auto-fill,minmax(235px,1fr));gap:25px}article{background:white;border-radius:18px;overflow:hidden;box-shadow:0 8px 30px #18394d0a}article img{width:100%;display:block;max-height:650px;object-fit:contain;object-position:top;background:#eaf2f7}article[hidden]{display:none}.desc{padding:17px;display:grid;gap:9px}.desc small{color:#7c8d98}a{color:#3374a3}video{width:min(100%,320px);border-radius:18px;background:#152e3b}.videos{display:flex;gap:24px;flex-wrap:wrap;margin:25px 0}.videos a{display:block;margin-top:10px}footer{padding:30px 0;color:#647b8b;font-size:14px}</style><header><b>DAMUMU / 搭木木</b><h1>让兴趣，成为认识的理由。</h1><p class="lead">6 个主题 × 两种文案版本，分别适配小红书和抖音。点击图片查看原尺寸。<br>A：完整宣传文案入图。B：简约画面，配套文字见 <a href="宣传文案.txt">宣传文案.txt</a>。<br>商店图来自当前 Flutter 组件与虚构示例数据，提交前请与签名发布包核对。AI 场景图片不代表真实用户或活动纪实。</p><nav><button class="active" data-filter="all">全部</button>${groups.map(g=>`<button data-filter="${g}">${labels[g]||g}</button>`).join('')}</nav></header><main><section>${cards}</section><h2>竖版视频</h2><p>照片动态剪辑，不是真人动作生成。无音乐，上传后可配平台内授权音乐。</p><div class="videos"><div><video controls preload="metadata" src="video/douyin-A-18s.mp4"></video><a href="video/douyin-A-18s.mp4" download>下载 A 版 MP4</a></div><div><video controls preload="metadata" src="video/douyin-B-18s.mp4"></video><a href="video/douyin-B-18s.mp4" download>下载 B 版 MP4</a></div></div><footer>图片中的人物与场景为 AI 生成。品牌标记沿用现有搭木木图标。未自动发布到任何平台。</footer></main><script>document.querySelectorAll('[data-filter]').forEach(b=>b.onclick=()=>{document.querySelectorAll('button').forEach(x=>x.classList.toggle('active',x===b));document.querySelectorAll('article').forEach(x=>x.hidden=b.dataset.filter!=='all'&&x.dataset.group!==b.dataset.filter)})</script></html>`);
  for(const [platform,variant] of [['xiaohongshu','A'],['xiaohongshu','B'],['douyin','A'],['douyin','B']]) {
    const selection=files.filter(x=>x.group===`${platform}-${variant.toLowerCase()}`);
    await page.setViewportSize({width:1500,height:platform==='douyin'?590:490});
    await page.setContent(`<html><head><base href="${origin}${baseUrl}"><style>body{margin:0;padding:34px;background:#e9f0f5;font:20px Arial;color:#203e55}h1{font-size:28px}.grid{display:grid;grid-template-columns:repeat(6,1fr);gap:16px}img{width:100%;border-radius:10px}p{font-size:17px}</style></head><body><h1>DAMUMU / ${platform} / ${variant}</h1><div class="grid">${selection.map(x=>`<div><img src="${x.file}"><p>${escape(x.label)}</p></div>`).join('')}</div></body></html>`);
    await page.evaluate(()=>Promise.all([...document.images].map(i=>i.decode())));
    await fs.mkdir(path.join(here,'previews'),{recursive:true});
    await page.screenshot({path:path.join(here,`previews/${platform}-${variant}.jpg`),type:'jpeg',quality:94,fullPage:true});
  }
  const storeCards=files.filter(x=>x.group==='app-store/iphone-medium');
  await page.setViewportSize({width:1500,height:650});
  await page.setContent(`<html><head><base href="${origin}${baseUrl}"><style>body{margin:0;padding:34px;background:#e9f0f5;font:18px Arial;color:#203e55}h1{font-size:28px}.grid{display:grid;grid-template-columns:repeat(6,1fr);gap:16px}img{width:100%;border-radius:10px}p{font-size:15px}</style></head><body><h1>DAMUMU / App Store / 6 SCREENS</h1><div class="grid">${storeCards.map(x=>`<div><img src="${x.file}"><p>${escape(x.label)}</p></div>`).join('')}</div></body></html>`);
  await page.evaluate(()=>Promise.all([...document.images].map(i=>i.decode())));
  await page.screenshot({path:path.join(here,'previews/app-store.jpg'),type:'jpeg',quality:94,fullPage:true});
  console.log(`Exported ${files.length} images, 5 contact sheets, captions and index.html`);
} finally { await browser.close(); await new Promise(resolve=>server.close(resolve)); }
