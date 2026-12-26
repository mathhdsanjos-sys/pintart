const {test}=require("node:test"),assert=require("node:assert/strict"),fs=require("node:fs"),path=require("node:path");
const dir=path.resolve(__dirname,"../client/public/studio"),read=n=>fs.readFileSync(path.join(dir,n),"utf8");
test("admin, client and public bio declare a light-only document scheme before stylesheets",()=>{
 for(const f of ["index.html","cliente.html","bio.html"]){const s=read(f);const meta=s.indexOf('<meta name="color-scheme" content="only light">');assert.ok(meta>0&&meta<s.indexOf('rel="stylesheet"'),f);assert.match(s,f==="bio.html"?/bio\.css\?v=[^"]+/:/style\.css\?v=[^"]+/)}
});
test("both main and bio styles opt out of automatic darkening without overriding custom palette or forced colors",()=>{
 for(const f of ["style.css","bio.css"]){const s=read(f);assert.match(s,/:root\{color-scheme:light;color-scheme:only light\}/);assert.doesNotMatch(s,/forced-color-adjust\s*:\s*none/);assert.doesNotMatch(s,/prefers-color-scheme\s*:\s*dark/);}
});
