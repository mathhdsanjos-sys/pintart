// Public files only. Run from the repository root.
const fs = require('node:fs');
const files = [
  "academy.js",
  "app-icon-180.png",
  "app-icon-192.png",
  "app-icon-512.png",
  "manifest-admin.webmanifest",
  "manifest-cliente.webmanifest",
  "accounting.js",
  "app.js",
  "attendance-report.js",
  "backup.js",
  "bio.css",
  "bio.html",
  "bio.js",
  "care.js",
  "cliente.css",
  "cliente.html",
  "cliente.js",
  "cloud.js",
  "config.js",
  "directory.js",
  "design-system.css",
  "finance-period.js",
  "finance-planning.js",
  "finance-xlsx.js",
  "fiscal.js",
  "fonts.css",
  "fonts/Ballet-OFL.txt",
  "fonts/Ballet-Variable.ttf",
  "fonts/Lato-Bold.ttf",
  "fonts/Lato-OFL.txt",
  "fonts/Lato-Regular.ttf",
  "fonts/PlayfairDisplay-Bold.ttf",
  "fonts/PlayfairDisplay-OFL.txt",
  "fonts/PlayfairDisplay-Regular.ttf",
  "index.html",
  "install-cliente.js",
  "logo-pintart-pdf.jpg",
  "logo-pintart.webp",
  "phone.js",
  "pix.js",
  "portal-cloud.js",
  "receipt.js",
  "recurring.js",
  "rules.js",
  "style.css",
  "vendor/qrcode-generator-1.4.4.js",
  "vendor/qrcode-generator-LICENSE.txt"
];
const out = 'dist/pintart';
const config = require('../vercel.json');
fs.rmSync(out,{recursive:true,force:true});
for(const name of files){
  const src='client/public/studio/'+name;
  if(!fs.lstatSync(src).isFile() || !fs.statSync(src).size) throw Error(src);
  const dest=out+'/studio/'+name;
  fs.mkdirSync(require('node:path').dirname(dest),{recursive:true});
  fs.copyFileSync(src,dest);
  // Refresh these five asset hashes: their previous upload cached an incorrect binary MIME type.
  // Comments do not alter the pages, scripts, styles or business logic.
  if (['index.html','cliente.html','app.js','cliente.js','cliente.css'].includes(name)) {
    fs.appendFileSync(dest, name.endsWith('.html')?'\n<!-- Pintart: HTML delivery MIME repair 20261226 -->\n': '\n/* Pintart: static delivery MIME repair 20261226 */\n');
  }
}
// Fail deployment rather than publishing a page with a missing local script or stylesheet.
for (const page of files.filter(name => name.endsWith('.html'))) {
  const html = fs.readFileSync(out+'/studio/'+page, 'utf8');
  for (const [, ref] of html.matchAll(/(?:src|href)="(\.\/[^"#?]+)(?:[?#][^"]*)?"/g)) {
    const asset = require('node:path').resolve(out+'/studio', ref);
    if (!fs.existsSync(asset) || !fs.statSync(asset).isFile()) {
      throw Error('Missing public asset: '+page+' -> '+ref);
    }
  }
}
fs.writeFileSync(out+'/_redirects',config.redirects.map(r=>{
  if(!['/studio/index.html','/studio/cliente.html'].includes(r.destination)) throw Error(r.destination);
  return r.source.replace(':path*','*')+' '+r.destination+' 302!';
}).join('\n')+'\n');
fs.writeFileSync(out+'/_headers','/*\n'+config.headers.find(h=>h.source==='/studio/:path*').headers.map(h=>'  '+h.key+': '+h.value).join('\n')+'\n');
/* Explicit content types protect routes and changed assets if a CDN caches incorrect metadata. */
const mimeRoutes = {
  '/studio/': 'text/html; charset=utf-8',
  '/studio/index.html': 'text/html; charset=utf-8',
  '/studio/cliente': 'text/html; charset=utf-8',
  '/studio/cliente.html': 'text/html; charset=utf-8',
  '/studio/app.js': 'application/javascript; charset=utf-8',
  '/studio/cliente.js': 'application/javascript; charset=utf-8',
  '/studio/cliente.css': 'text/css; charset=utf-8'
};
fs.appendFileSync(out+'/_headers',Object.entries(mimeRoutes).map(([route,type])=>route+'\n  Content-Type: '+type+'\n').join(''));


fs.writeFileSync(out+'/index.html','<!doctype html><html lang="pt-BR"><meta charset="utf-8"><title>Pintart Esmalteria</title><script>location.replace("/studio/cliente.html"+location.search+location.hash)</script><a href="/studio/cliente.html">Acessar o portal</a></html>');
