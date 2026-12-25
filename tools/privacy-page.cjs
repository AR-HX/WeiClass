const fs=require('fs');
const blocks=fs.readFileSync('assets/privacy.txt','utf8').trim().split(/\r?\n\r?\n/);
const html=blocks.map((s,i)=>{
 const [h,...p]=s.split(/\r?\n/).map(v=>v.replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('3364268623@qq.com','<a href="mailto:3364268623@qq.com">3364268623@qq.com</a>'));
 return '<section><h'+(i?2:1)+'>'+h+'</h'+(i?2:1)+'>'+p.map(x=>'<p>'+x+'</p>').join('')+'</section>';
}).join('\n');
fs.writeFileSync(process.argv[2], '<!doctype html><html lang="zh-CN"><meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>WeiClass 隐私政策</title><style>body{margin:0;background:#f4f7fc;color:#182640;font:16px/1.85 system-ui,sans-serif}main{max-width:720px;margin:auto;padding:28px 20px 64px;overflow-wrap:anywhere}section{padding:22px 6px;border-bottom:1px solid #dce4f2}section:first-child{background:#e5edff;padding:24px;border-radius:22px}h1,h2{line-height:1.45;margin:0 0 14px}h1{font-size:28px}h2{font-size:20px}p{margin:8px 0}a{color:#2154b7}</style><main>'+html+'</main></html>');
